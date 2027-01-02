import Foundation

// MARK: - JSON helpers

func jsonDict(_ value: Any?) -> [String: Any]? {
    if let dict = value as? [String: Any] { return dict }
    return nil
}

extension Dictionary where Key == String, Value == Any {
    func string(_ key: String, default fallback: String = "") -> String {
        if let value = self[key] as? String { return value }
        if let value = self[key] as? NSNumber { return value.stringValue }
        return fallback
    }

    func optString(_ key: String) -> String? {
        if let value = self[key] as? String, !value.isEmpty { return value }
        return nil
    }

    func int(_ key: String) -> Int? {
        if let value = self[key] as? Int { return value }
        if let value = self[key] as? NSNumber { return value.intValue }
        if let value = self[key] as? String { return Int(value) }
        return nil
    }

    func double(_ key: String) -> Double? {
        if let value = self[key] as? Double { return value }
        if let value = self[key] as? NSNumber { return value.doubleValue }
        if let value = self[key] as? String { return Double(value) }
        return nil
    }

    func bool(_ key: String, default fallback: Bool = false) -> Bool {
        if let value = self[key] as? Bool { return value }
        if let value = self[key] as? NSNumber { return value.boolValue }
        return fallback
    }

    func dict(_ key: String) -> [String: Any]? {
        return jsonDict(self[key])
    }

    func array(_ key: String) -> [Any]? {
        return self[key] as? [Any]
    }
}

func safeURL(_ raw: String?) -> URL? {
    guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
    if let url = URL(string: raw) { return url }
    let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? raw
    return URL(string: encoded)
}

// MARK: - Account

struct StremioUser: Equatable {
    let id: String
    let email: String

    static func from(json: [String: Any]) -> StremioUser? {
        let id = json.string("_id")
        let email = json.string("email")
        guard !id.isEmpty || !email.isEmpty else { return nil }
        return StremioUser(id: id, email: email)
    }
}

// MARK: - Addons

struct AddonCatalog: Identifiable, Equatable, Hashable {
    let type: String
    let id: String
    let name: String
}

struct Addon: Identifiable, Equatable {
    let id: String
    let name: String
    let version: String
    let transportUrl: String
    let resourceNames: [String]
    let types: [String]
    let catalogs: [AddonCatalog]

    var baseAndQuery: (base: String, query: String?) {
        let marker = "/manifest.json"
        if let range = transportUrl.range(of: marker) {
            let after = String(transportUrl[range.upperBound...])
            let query = after.hasPrefix("?") ? String(after.dropFirst()) : nil
            return (String(transportUrl[..<range.lowerBound]), query)
        }
        return (transportUrl, nil)
    }

    func requestURL(path: String) -> URL? {
        let parts = baseAndQuery
        let base = parts.base.hasSuffix("/") ? String(parts.base.dropLast()) : parts.base
        var text = base + "/" + path
        if let query = parts.query, !query.isEmpty {
            text += "?" + query
        }
        return URL(string: text)
    }

    func supports(resource: String, type: String) -> Bool {
        guard resourceNames.contains(resource) else { return false }
        if types.isEmpty { return true }
        return types.contains(type) || types.contains("other")
    }

    static func from(json: [String: Any]) -> Addon? {
        guard let manifest = json.dict("manifest") else { return nil }
        let transport = json.string("transportUrl")
        let id = manifest.string("id")
        let name = manifest.string("name", default: "Addon")
        guard !transport.isEmpty, !id.isEmpty else { return nil }
        var resources: [String] = []
        if let rawResources = manifest.array("resources") {
            for raw in rawResources {
                if let text = raw as? String {
                    resources.append(text)
                } else if let dict = raw as? [String: Any] {
                    let name = dict.string("name")
                    if !name.isEmpty { resources.append(name) }
                }
            }
        }
        let types = manifest["types"] as? [String] ?? []
        var catalogs: [AddonCatalog] = []
        if let rawCatalogs = manifest.array("catalogs") {
            for raw in rawCatalogs {
                guard let dict = raw as? [String: Any] else { continue }
                let type = dict.string("type")
                let catalogId = dict.string("id")
                let catalogName = dict.string("name", default: catalogId)
                if !type.isEmpty && !catalogId.isEmpty {
                    catalogs.append(AddonCatalog(type: type, id: catalogId, name: catalogName))
                }
            }
        }
        return Addon(id: id, name: name, version: manifest.string("version"), transportUrl: transport, resourceNames: resources, types: types, catalogs: catalogs)
    }

    static let cinemeta = Addon(
        id: "com.linvo.cinemeta",
        name: "Cinemeta",
        version: "3.0.14",
        transportUrl: "https://v3-cinemeta.strem.io/manifest.json",
        resourceNames: ["catalog", "meta"],
        types: ["movie", "series"],
        catalogs: [
            AddonCatalog(type: "movie", id: "top", name: "Popular Movies"),
            AddonCatalog(type: "series", id: "top", name: "Popular Series")
        ]
    )

    static let torrentio = Addon(
        id: "com.stremio.torrentio.addon",
        name: "Torrentio",
        version: "0.0.15",
        transportUrl: "https://torrentio.strem.fun/manifest.json",
        resourceNames: ["stream"],
        types: ["movie", "series"],
        catalogs: []
    )

    static let openSubtitles = Addon(
        id: "org.stremio.opensubtitlesv3",
        name: "OpenSubtitles v3",
        version: "1.0.0",
        transportUrl: "https://opensubtitles-v3.strem.io/manifest.json",
        resourceNames: ["subtitles"],
        types: ["movie", "series"],
        catalogs: []
    )

    static let defaults: [Addon] = [cinemeta, torrentio, openSubtitles]
}

// MARK: - Catalog and metadata

struct MetaVideo: Identifiable, Equatable, Hashable {
    let id: String
    let title: String
    let overview: String
    let thumbnail: String?
    let season: Int?
    let episode: Int?
    let released: String?

    var code: String {
        if let season = season, let episode = episode {
            return "S\(season) E\(episode)"
        }
        return title
    }

    static func from(json: [String: Any]) -> MetaVideo? {
        let id = json.string("id")
        guard !id.isEmpty else { return nil }
        return MetaVideo(
            id: id,
            title: json.string("title", default: json.string("name", default: "Episode")),
            overview: json.string("overview", default: json.string("description")),
            thumbnail: json.optString("thumbnail"),
            season: json.int("season"),
            episode: json.int("episode") ?? json.int("number"),
            released: json.optString("released")
        )
    }
}

struct CatalogItem: Identifiable, Equatable, Hashable {
    let id: String
    let type: String
    let name: String
    let poster: String?
    let background: String?
    let logo: String?
    let description: String
    let releaseInfo: String
    let imdbRating: String
    let runtime: String
    let cast: [String]
    let genres: [String]
    let videos: [MetaVideo]

    var posterURL: URL? { safeURL(poster) }
    var backgroundURL: URL? { safeURL(background) }
    var logoURL: URL? { safeURL(logo) }

    var metaLine: String {
        var parts: [String] = []
        if !imdbRating.isEmpty { parts.append("IMDb \(imdbRating)") }
        if !releaseInfo.isEmpty { parts.append(releaseInfo) }
        if !runtime.isEmpty { parts.append(runtime) }
        if !genres.isEmpty { parts.append(genres.prefix(3).joined(separator: ", ")) }
        return parts.joined(separator: "  ·  ")
    }

    static func from(json: [String: Any]) -> CatalogItem? {
        let id = json.string("id")
        let name = json.string("name")
        guard !id.isEmpty, !name.isEmpty else { return nil }
        let type = json.string("type", default: "movie")
        let isImdb = id.hasPrefix("tt")
        let poster = json.optString("poster") ?? (isImdb ? "https://images.metahub.space/poster/medium/\(id)/img" : nil)
        let background = json.optString("background") ?? (isImdb ? "https://images.metahub.space/background/medium/\(id)/img" : nil)
        let logo = json.optString("logo") ?? (isImdb ? "https://images.metahub.space/logo/medium/\(id)/img" : nil)
        var releaseInfo = json.string("releaseInfo", default: json.string("year"))
        if releaseInfo.isEmpty, let year = json.int("year") { releaseInfo = String(year) }
        var runtime = json.string("runtime")
        if runtime.isEmpty, let minutes = json.int("runtime") { runtime = "\(minutes) min" }
        let cast = (json["cast"] as? [String]) ?? []
        let genres = (json["genres"] as? [String]) ?? []
        var videos: [MetaVideo] = []
        if let rawVideos = json.array("videos") {
            videos = rawVideos.compactMap { raw in
                guard let dict = raw as? [String: Any] else { return nil }
                return MetaVideo.from(json: dict)
            }
            videos.sort { lhs, rhs in
                let ls = lhs.season ?? 0, rs = rhs.season ?? 0
                if ls != rs { return ls < rs }
                let le = lhs.episode ?? 0, re = rhs.episode ?? 0
                if le != re { return le < re }
                return lhs.id < rhs.id
            }
        }
        return CatalogItem(
            id: id,
            type: type,
            name: name,
            poster: poster,
            background: background,
            logo: logo,
            description: json.string("description"),
            releaseInfo: releaseInfo,
            imdbRating: json.string("imdbRating"),
            runtime: runtime,
            cast: cast,
            genres: genres,
            videos: videos
        )
    }
}

extension CatalogItem {
    /// Episodes after the given episode, in season and episode order.
    func episodesAfter(_ video: MetaVideo?) -> [MetaVideo] {
        guard type == "series", let video = video,
              let index = videos.firstIndex(where: { $0.id == video.id }),
              index + 1 < videos.count else { return [] }
        return Array(videos[(index + 1)...])
    }
}

enum PlaybackResume {
    /// Keep the highest valid position when a fallback stream fails before it reaches the last time.
    static func nextStartSeconds(failedAt seconds: Double, previousStart: Double) -> Double {
        let failed = seconds.isFinite ? max(0, seconds) : 0
        let previous = previousStart.isFinite ? max(0, previousStart) : 0
        return max(failed, previous)
    }

    /// Playback position in milliseconds for VLC.
    static func milliseconds(for seconds: Double) -> Int32 {
        let value = nextStartSeconds(failedAt: seconds, previousStart: 0)
        let raw = (value * 1000).rounded()
        if raw >= Double(Int32.max) { return Int32.max }
        return Int32(raw)
    }
}

struct LibraryItem: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let type: String
    let poster: String?
    let background: String?
    let progress: Double
    let lastWatched: Date?
    let timeOffset: Double?
    let duration: Double?

    var remainingText: String? {
        let total = duration ?? 0
        guard total > 60 else { return nil }
        let elapsed = timeOffset ?? (total * progress)
        let remaining = max(0, total - elapsed)
        guard remaining > 30 else { return nil }
        // Stremio stores duration and timeOffset in milliseconds.
        let seconds = total >= 100_000 ? remaining / 1000 : remaining
        let minutes = Int((seconds / 60).rounded())
        guard minutes >= 1 else { return nil }
        if minutes >= 60 {
            let hours = minutes / 60
            let mins = minutes % 60
            return mins > 0 ? "\(hours)h \(mins)m left" : "\(hours)h left"
        }
        return "\(minutes)m left"
    }

    var asCatalogItem: CatalogItem {
        let isImdb = id.hasPrefix("tt")
        return CatalogItem(
            id: id,
            type: type,
            name: name,
            poster: poster ?? (isImdb ? "https://images.metahub.space/poster/medium/\(id)/img" : nil),
            background: background ?? (isImdb ? "https://images.metahub.space/background/medium/\(id)/img" : nil),
            logo: isImdb ? "https://images.metahub.space/logo/medium/\(id)/img" : nil,
            description: "",
            releaseInfo: "",
            imdbRating: "",
            runtime: "",
            cast: [],
            genres: [],
            videos: []
        )
    }

    static func from(json: [String: Any]) -> LibraryItem? {
        let id = json.string("_id", default: json.string("id"))
        let name = json.string("name", default: json.string("title"))
        guard !id.isEmpty, !name.isEmpty else { return nil }
        let type = json.string("type", default: "movie")
        if type == "other" { return nil }
        let state = json.dict("state") ?? [:]
        var progress = state.double("progress") ?? 0
        if progress > 1 { progress = progress / 100.0 }
        if progress == 0, let offset = state.double("timeOffset"), let duration = state.double("duration"), duration > 0 {
            progress = offset / duration
        }
        progress = max(0, min(1, progress))
        var lastWatched: Date?
        if let raw = state.optString("lastWatched") {
            lastWatched = ISO8601DateFormatter().date(from: raw)
        }
        if lastWatched == nil, let stamp = state.double("lastWatched") {
            lastWatched = Date(timeIntervalSince1970: stamp > 10_000_000_000 ? stamp / 1000 : stamp)
        }
        return LibraryItem(
            id: id,
            name: name,
            type: type,
            poster: json.optString("poster"),
            background: json.optString("background"),
            progress: progress,
            lastWatched: lastWatched,
            timeOffset: state.double("timeOffset"),
            duration: state.double("duration")
        )
    }
}

struct HomeRow: Identifiable {
    let id: String
    let title: String
    let items: [CatalogItem]
}

// MARK: - Streams and subtitles

struct SubtitleTrack: Identifiable, Equatable, Hashable {
    let id = UUID()
    let url: URL
    let lang: String
    let label: String
}

struct StreamSource: Identifiable, Equatable {
    let id = UUID()
    let addonName: String
    let name: String
    let title: String
    let url: URL?
    let infoHash: String?
    let fileIdx: Int?
    let filename: String?
    let subtitles: [SubtitleTrack]

    var isDirect: Bool {
        guard let scheme = url?.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }
    var combinedText: String {
        [name, title, filename ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func from(json: [String: Any], addonName: String) -> StreamSource? {
        let name = json.string("name", default: addonName)
        let title = json.string("title")
        let rawURL = json.string("url", default: json.string("externalUrl"))
        let infoHash = json.optString("infoHash")
        let behavior = json.dict("behaviorHints") ?? [:]
        let filename = behavior.optString("filename") ?? json.optString("filename")
        var subtitles: [SubtitleTrack] = []
        if let rawSubs = json.array("subtitles") {
            for raw in rawSubs {
                guard let dict = raw as? [String: Any], let url = safeURL(dict.optString("url")) else { continue }
                let lang = dict.string("lang", default: dict.string("language", default: "en"))
                let label = dict.string("subtitleFileName", default: dict.string("label", default: lang))
                subtitles.append(SubtitleTrack(url: url, lang: lang, label: label))
            }
        }
        let url = safeURL(rawURL)
        guard url != nil || (infoHash != nil && !(infoHash ?? "").isEmpty) else { return nil }
        return StreamSource(
            addonName: addonName,
            name: name,
            title: title,
            url: url,
            infoHash: infoHash,
            fileIdx: json.int("fileIdx"),
            filename: filename,
            subtitles: subtitles
        )
    }
}

// MARK: - Playback request

struct PlayRequest: Identifiable {
    let id = UUID()
    let type: String
    let metaId: String
    let videoId: String
    let title: String
    let episodeLabel: String?
    let runtimeMinutes: Double
    let poster: String?
    let background: String?

    var fullTitle: String {
        if let episodeLabel = episodeLabel, !episodeLabel.isEmpty {
            return "\(title) · \(episodeLabel)"
        }
        return title
    }
}

// MARK: - Live TV and TV guide

struct LiveChannel: Identifiable, Equatable, Hashable {
    let id: String
    let tvgId: String
    let name: String
    let logo: URL?
    let group: String
    let url: URL

    static func makeId(tvgId: String, url: String) -> String {
        return (tvgId.isEmpty ? "channel" : tvgId) + "|" + url
    }
}

struct EPGProgram: Identifiable, Equatable, Hashable {
    let id: String
    let channelId: String
    let title: String
    let description: String
    let start: Date
    let stop: Date

    func isCurrent(at date: Date) -> Bool {
        return start <= date && date < stop
    }
}

struct TVGuide: Equatable {
    let programsByChannel: [String: [EPGProgram]]
    let updatedAt: Date

    static let empty = TVGuide(programsByChannel: [:], updatedAt: Date(timeIntervalSince1970: 0))

    var isEmpty: Bool { programsByChannel.isEmpty }

    func programs(for channel: LiveChannel) -> [EPGProgram] {
        if let exact = programsByChannel[channel.tvgId], !exact.isEmpty { return exact }
        // Some playlists use "id@SD" or "id@HD"; fall back to the base id.
        if let at = channel.tvgId.firstIndex(of: "@") {
            let base = String(channel.tvgId[..<at])
            if let byBase = programsByChannel[base], !byBase.isEmpty { return byBase }
        }
        return []
    }

    func current(for channel: LiveChannel, at date: Date = Date()) -> EPGProgram? {
        return programs(for: channel).first { $0.isCurrent(at: date) }
    }

    func next(for channel: LiveChannel, at date: Date = Date()) -> EPGProgram? {
        return programs(for: channel).first { $0.start > date }
    }
}

// MARK: - Small formatting helpers

enum AppInfo {
    static let version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    static let build: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    static let userAgent: String = "StremioAutoplayTV/\(version) (tvOS)"
}

enum AppFormat {
    static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        return formatter
    }()

    static let weekdayTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE h:mm a"
        return formatter
    }()

    static func minutes(from runtime: String) -> Double? {
        if runtime.isEmpty { return nil }
        var total: Double = 0
        let lower = runtime.lowercased()
        if let hours = firstNumber(in: lower, before: "h") {
            total += hours * 60
        }
        if let mins = firstNumber(in: lower, before: "m") {
            total += mins
        }
        if total == 0, let number = firstNumber(in: lower, before: nil) {
            total = number
        }
        return total > 0 ? total : nil
    }

    private static func firstNumber(in text: String, before suffix: String?) -> Double? {
        let pattern = suffix == nil ? "([0-9]+(?:\\.[0-9]+)?)" : "([0-9]+(?:\\.[0-9]+)?)\\s*\(suffix!)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 else { return nil }
        return Double(ns.substring(with: match.range(at: 1)))
    }
}
