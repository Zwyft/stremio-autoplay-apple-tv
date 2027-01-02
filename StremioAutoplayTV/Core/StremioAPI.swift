import Foundation

enum StremioError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

struct DeviceLinkCode {
    let code: String
    let link: String
}

struct StremioAPI {
    static let apiBase = "https://api.strem.io"
    static let linkBase = "https://link.stremio.com/api/v2"

    private static func requestJSON(_ url: URL, method: String = "GET", body: [String: Any]? = nil, timeout: TimeInterval = 30) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("StremioAutoplayTV/0.1 (tvOS)", forHTTPHeaderField: "User-Agent")
        if let body = body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw StremioError.message("The server did not answer.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw StremioError.message("The server answered with error \(http.statusCode).")
        }
        guard let object = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            throw StremioError.message("The server sent an answer the app could not read.")
        }
        return object
    }

    private static func post(_ path: String, body: [String: Any]) async throws -> [String: Any] {
        let url = URL(string: apiBase + path)!
        let object = try await requestJSON(url, method: "POST", body: body)
        if let error = object["error"] as? [String: Any] {
            let message = error["message"] as? String ?? "Stremio returned an error."
            throw StremioError.message(message)
        }
        return object
    }

    static func postPublic(_ path: String, body: [String: Any]) async throws -> [String: Any] {
        return try await post(path, body: body)
    }

    // MARK: Account

    static func createDeviceLink() async throws -> DeviceLinkCode {
        guard let url = URL(string: "\(linkBase)/create?type=Create") else {
            throw StremioError.message("Bad sign-in address.")
        }
        let object = try await requestJSON(url, timeout: 20)
        if let error = object["error"] as? [String: Any] {
            let message = error["message"] as? String ?? "Stremio did not return a sign-in code."
            throw StremioError.message(message)
        }
        guard let result = object["result"] as? [String: Any],
              let code = result["code"] as? String, !code.isEmpty,
              let link = result["link"] as? String, !link.isEmpty else {
            throw StremioError.message("Stremio did not return a sign-in code. Try again.")
        }
        return DeviceLinkCode(code: code, link: link)
    }

    /// Returns the auth key once the phone approves the code, or nil while it waits.
    static func readDeviceLinkAuthKey(code: String) async throws -> String? {
        guard let url = URL(string: "\(linkBase)/read?type=Read&code=\(encoded(code))") else {
            throw StremioError.message("Bad sign-in address.")
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("StremioAutoplayTV/0.1 (tvOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw StremioError.message("The server did not answer.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw StremioError.message("Stremio sign-in answered with error \(http.statusCode).")
        }
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: []),
              let object = raw as? [String: Any] else {
            throw StremioError.message("Stremio sign-in sent an answer the app could not read.")
        }
        if let result = object["result"] as? [String: Any],
           let authKey = (result["authKey"] as? String) ?? (result["auth_key"] as? String),
           !authKey.isEmpty {
            return authKey
        }
        if let error = object["error"] as? [String: Any] {
            let errorCode = error["code"] as? Int ?? 0
            if errorCode == 101 { return nil }
            let message = error["message"] as? String ?? "Stremio sign-in failed."
            throw StremioError.message(message)
        }
        return nil
    }

    static func login(email: String, password: String) async throws -> (authKey: String, user: StremioUser) {
        let object = try await post("/api/login", body: ["email": email, "password": password])
        guard let result = object["result"] as? [String: Any], let authKey = result["authKey"] as? String, !authKey.isEmpty else {
            throw StremioError.message("Sign-in failed. Check the email and password.")
        }
        let rawUser = result["user"] as? [String: Any] ?? [:]
        let user = StremioUser.from(json: rawUser) ?? StremioUser(id: "", email: email)
        return (authKey, user)
    }

    static func getUser(authKey: String) async throws -> StremioUser {
        let object = try await post("/api/getUser", body: ["authKey": authKey])
        guard let result = object["result"] as? [String: Any], let user = StremioUser.from(json: result) else {
            throw StremioError.message("This API token is not valid.")
        }
        return user
    }

    static func getAddons(authKey: String) async throws -> [Addon] {
        let object = try await post("/api/addonCollectionGet", body: ["authKey": authKey, "update": true])
        var rawAddons: [Any] = []
        if let result = object["result"] as? [String: Any], let addons = result["addons"] as? [Any] {
            rawAddons = addons
        } else if let result = object["result"] as? [Any] {
            rawAddons = result
        }
        return rawAddons.compactMap { raw in
            guard let dict = raw as? [String: Any] else { return nil }
            return Addon.from(json: dict)
        }
    }

    static func getLibrary(authKey: String) async throws -> [LibraryItem] {
        do {
            let metaObject = try await post("/api/datastoreMeta", body: ["authKey": authKey, "collection": "libraryItem"])
            var rows: [[String: Any]] = []
            if let result = metaObject["result"] as? [Any] {
                rows = result.compactMap { $0 as? [String: Any] }
            }
            var ids: [String] = []
            for row in rows {
                let id = row.string("_id", default: row.string("id"))
                if !id.isEmpty { ids.append(id) }
            }
            // Keep the newest items first when the server gives a changed time.
            if rows.contains(where: { $0["modified"] != nil }) {
                rows.sort { ($0.double("modified") ?? 0) > ($1.double("modified") ?? 0) }
                ids = rows.map { $0.string("_id", default: $0.string("id")) }.filter { !$0.isEmpty }
            }
            var items: [LibraryItem] = []
            var offset = 0
            while offset < ids.count {
                let end = min(offset + 100, ids.count)
                let batch = Array(ids[offset..<end])
                let object = try await post("/api/datastoreGet", body: [
                    "authKey": authKey,
                    "collection": "libraryItem",
                    "ids": batch,
                    "all": false
                ])
                if let result = object["result"] as? [Any] {
                    for raw in result {
                        if let dict = raw as? [String: Any], let item = LibraryItem.from(json: dict) {
                            items.append(item)
                        }
                    }
                }
                offset = end
            }
            return items.sorted { lhs, rhs in
                let ld = lhs.lastWatched ?? Date.distantPast
                let rd = rhs.lastWatched ?? Date.distantPast
                if ld != rd { return ld > rd }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        } catch {
            // Some accounts answer only the "all" form. Try it before giving up.
            let object = try await post("/api/datastoreGet", body: ["authKey": authKey, "collection": "libraryItem", "all": true])
            let result = object["result"] as? [Any] ?? []
            let items = result.compactMap { raw -> LibraryItem? in
                guard let dict = raw as? [String: Any] else { return nil }
                return LibraryItem.from(json: dict)
            }
            return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    // MARK: Catalogs and metadata

    static func fetchCatalog(addon: Addon, type: String, catalogId: String, search: String? = nil, timeout: TimeInterval = 30) async throws -> [CatalogItem] {
        var path = "catalog/\(encoded(type))/\(encoded(catalogId))"
        if let search = search?.trimmingCharacters(in: .whitespacesAndNewlines), !search.isEmpty {
            path += "/search=\(encoded(search))"
        }
        path += ".json"
        guard let url = addon.requestURL(path: path) else { throw StremioError.message("Bad addon address.") }
        let object = try await requestJSON(url, timeout: timeout)
        let rawMetas = object["metas"] as? [Any] ?? []
        return rawMetas.compactMap { raw in
            guard let dict = raw as? [String: Any] else { return nil }
            return CatalogItem.from(json: dict)
        }
    }

    static func fetchMeta(type: String, id: String) async throws -> CatalogItem {
        let path = "meta/\(encoded(type))/\(encoded(id)).json"
        guard let url = Addon.cinemeta.requestURL(path: path) else { throw StremioError.message("Bad catalog address.") }
        let object = try await requestJSON(url)
        guard let meta = object["meta"] as? [String: Any], let item = CatalogItem.from(json: meta) else {
            throw StremioError.message("No details were found for this title.")
        }
        return item
    }

    static func search(type: String, query: String) async throws -> [CatalogItem] {
        return try await fetchCatalog(addon: Addon.cinemeta, type: type, catalogId: "top", search: query)
    }

    // MARK: Streams

    static func fetchStreams(type: String, id: String, addons: [Addon]) async -> [StreamSource] {
        let streamAddons = addons.filter { $0.supports(resource: "stream", type: type) }
        guard !streamAddons.isEmpty else { return [] }
        return await withTaskGroup(of: [StreamSource].self) { group in
            for addon in streamAddons {
                guard let url = addon.requestURL(path: "stream/\(encoded(type))/\(encoded(id)).json") else { continue }
                let addonName = addon.name
                group.addTask {
                    do {
                        let object = try await requestJSON(url)
                        let rawStreams = object["streams"] as? [Any] ?? []
                        return rawStreams.compactMap { raw in
                            guard let dict = raw as? [String: Any] else { return nil }
                            return StreamSource.from(json: dict, addonName: addonName)
                        }
                    } catch {
                        return []
                    }
                }
            }
            var all: [StreamSource] = []
            for await list in group {
                all.append(contentsOf: list)
            }
            return all
        }
    }

    // MARK: Subtitles

    static func fetchEnglishSubtitles(type: String, id: String, addons: [Addon]) async -> [SubtitleTrack] {
        var subtitleAddons = addons.filter { $0.supports(resource: "subtitles", type: type) }
        if !subtitleAddons.contains(where: { $0.id == Addon.openSubtitles.id }) {
            subtitleAddons.append(Addon.openSubtitles)
        }
        var tracks: [SubtitleTrack] = []
        var seen = Set<String>()
        for addon in subtitleAddons {
            guard let url = addon.requestURL(path: "subtitles/\(encoded(type))/\(encoded(id)).json") else { continue }
            do {
                let object = try await requestJSON(url)
                let rawSubtitles = object["subtitles"] as? [Any] ?? []
                for raw in rawSubtitles {
                    guard let dict = raw as? [String: Any], let subtitleURL = safeURL(dict.optString("url")) else { continue }
                    let lang = dict.string("lang", default: dict.string("language", default: "en")).lowercased()
                    let isEnglish = lang.hasPrefix("en") || lang == "eng"
                    guard isEnglish else { continue }
                    let key = subtitleURL.absoluteString
                    if seen.contains(key) { continue }
                    seen.insert(key)
                    let label = dict.string("subtitleFileName", default: dict.string("label", default: "English"))
                    tracks.append(SubtitleTrack(url: subtitleURL, lang: "en", label: label))
                }
            } catch {
                continue
            }
        }
        return tracks
    }

    static func fetchSubtitleText(url: URL) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue("StremioAutoplayTV/0.1 (tvOS)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw StremioError.message("Subtitle download failed (\(http.statusCode)).")
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .isoLatin1) { return text }
        throw StremioError.message("The subtitle file is not text.")
    }

    static func encoded(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}
