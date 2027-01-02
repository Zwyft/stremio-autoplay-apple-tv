import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    var authKey: String?
    var user: StremioUser?
    var addons: [Addon] = Addon.defaults
    var library: [LibraryItem] = []
    var homeRows: [HomeRow] = []

    var liveChannels: [LiveChannel] = []
    var sportsChannels: [LiveChannel] = []
    var tvGuide: TVGuide = .empty
    var sportsGuide: TVGuide = .empty
    var liveCountry: String = "us"
    var guideLoading = false
    var sportsGuideLoading = false

    var isBootstrapping = true
    var isAuthenticating = false
    var isLoadingHome = false
    var isLoadingLibrary = false
    var isLoadingLive = false
    var isLoadingSports = false
    var guestMode = false
    var errorMessage: String?
    var homeMessage: String?
    var autoPlayBestStream = true
    var availableUpdate: AppUpdate?
    var isCheckingForUpdates = false
    var updateMessage: String?
    var lastUpdateCheck: Date?

    private var didStart = false
    private var liveEPGURLs: [URL] = []
    private var didStartLiveGuide = false

    var isSignedIn: Bool { authKey != nil && user != nil }
    var canEnterApp: Bool { isSignedIn || guestMode }
    var accountLabel: String { user?.email ?? (guestMode ? "Guest" : "") }
    var canSignOut: Bool { authKey != nil || guestMode }

    init() {
        let defaults = UserDefaults.standard
        authKey = defaults.string(forKey: "authKey")
        if let email = defaults.string(forKey: "userEmail"), !email.isEmpty {
            user = StremioUser(id: defaults.string(forKey: "userId") ?? "", email: email)
        }
        guestMode = defaults.bool(forKey: "guestMode")
        liveCountry = defaults.string(forKey: "liveCountry") ?? "us"
        if defaults.object(forKey: "autoPlayBestStream") != nil {
            autoPlayBestStream = defaults.bool(forKey: "autoPlayBestStream")
        }
        if let stamp = defaults.object(forKey: "lastUpdateCheck") as? Double, stamp > 0 {
            lastUpdateCheck = Date(timeIntervalSince1970: stamp)
        }
    }

    // MARK: Startup and account

    func start() async {
        guard !didStart else { return }
        didStart = true
        isBootstrapping = true

        if let key = authKey {
            // Check the account and fetch addons at the same time so the app opens sooner.
            async let userTask = StremioAPI.getUser(authKey: key)
            async let addonsTask = fetchAddons(authKey: key)
            do {
                let loadedUser = try await userTask
                let loadedAddons = await addonsTask
                guard authKey == key else {
                    isBootstrapping = false
                    return
                }
                user = loadedUser
                addons = loadedAddons
                persistUser(loadedUser)
                isBootstrapping = false
                Task { [weak self] in await self?.loadLibrary() }
                Task { [weak self] in await self?.loadHome() }
            } catch {
                clearAccount()
                guestMode = false
                addons = Addon.defaults
                errorMessage = "This sign-in has ended. Sign in again."
                isBootstrapping = false
            }
        } else {
            addons = Addon.defaults
            guestMode = true
            UserDefaults.standard.set(true, forKey: "guestMode")
            isBootstrapping = false
            await loadHome()
        }
    }

    func skipSignIn() {
        guestMode = true
        UserDefaults.standard.set(true, forKey: "guestMode")
        authKey = nil
        user = nil
        addons = Addon.defaults
        Task { await loadHome() }
    }

    func signIn(email: String, password: String) async {
        isAuthenticating = true
        errorMessage = nil
        defer { isAuthenticating = false }
        do {
            let result = try await StremioAPI.login(email: email, password: password)
            await acceptAccount(authKey: result.authKey, user: result.user)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func signIn(token: String) async {
        await signIn(authKey: token)
    }

    func signIn(authKey key: String) async {
        isAuthenticating = true
        errorMessage = nil
        defer { isAuthenticating = false }
        do {
            let loadedUser = try await StremioAPI.getUser(authKey: key)
            await acceptAccount(authKey: key, user: loadedUser)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func acceptAccount(authKey key: String, user loadedUser: StremioUser) async {
        authKey = key
        user = loadedUser
        guestMode = false
        let defaults = UserDefaults.standard
        defaults.set(key, forKey: "authKey")
        defaults.set(false, forKey: "guestMode")
        persistUser(loadedUser)
        isBootstrapping = true
        addons = await fetchAddons(authKey: key)
        isBootstrapping = false
        Task { [weak self] in await self?.loadLibrary() }
        Task { [weak self] in await self?.loadHome() }
    }

    private func persistUser(_ loadedUser: StremioUser) {
        let defaults = UserDefaults.standard
        defaults.set(loadedUser.email, forKey: "userEmail")
        defaults.set(loadedUser.id, forKey: "userId")
    }

    private func clearAccount() {
        authKey = nil
        user = nil
        library = []
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "authKey")
        defaults.removeObject(forKey: "userEmail")
        defaults.removeObject(forKey: "userId")
        addons = Addon.defaults
    }

    func signOut() {
        if let key = authKey {
            Task {
                _ = try? await StremioAPI.postPublic("/api/logout", body: ["authKey": key])
            }
        }
        clearAccount()
        guestMode = false
        UserDefaults.standard.set(false, forKey: "guestMode")
        homeRows = []
        errorMessage = nil
    }

    func showSignIn() {
        guestMode = false
        UserDefaults.standard.set(false, forKey: "guestMode")
        authKey = nil
        user = nil
        library = []
        addons = Addon.defaults
        errorMessage = nil
    }

    // MARK: Addons

    func loadAddons() async {
        guard let key = authKey else {
            addons = Addon.defaults
            return
        }
        addons = await fetchAddons(authKey: key)
    }

    private func fetchAddons(authKey key: String) async -> [Addon] {
        do {
            var loaded = try await StremioAPI.getAddons(authKey: key)
            if loaded.isEmpty { return Addon.defaults }
            if !loaded.contains(where: { $0.supports(resource: "subtitles", type: "movie") }) {
                loaded.append(Addon.openSubtitles)
            }
            return loaded
        } catch {
            return Addon.defaults
        }
    }

    // MARK: Home

    func loadHome() async {
        if isLoadingHome { return }
        isLoadingHome = true
        homeMessage = nil
        defer { isLoadingHome = false }

        let previousRows = homeRows
        var failures = 0
        var slots: [Int: HomeRow] = [:]
        var slotCount = 2

        // Load the two Cinemeta rows in parallel. Keep the row order fixed while
        // each row appears as soon as it arrives.
        await withTaskGroup(of: (Int, HomeRow?, Bool).self) { group in
            group.addTask {
                do {
                    let movies = try await StremioAPI.fetchCatalog(addon: Addon.cinemeta, type: "movie", catalogId: "top", timeout: 20)
                    let limited = Array(movies.prefix(30))
                    return (0, limited.isEmpty ? nil : HomeRow(id: "cinemeta-movies", title: "Popular Movies", items: limited), false)
                } catch {
                    return (0, nil, true)
                }
            }
            group.addTask {
                do {
                    let series = try await StremioAPI.fetchCatalog(addon: Addon.cinemeta, type: "series", catalogId: "top", timeout: 20)
                    let limited = Array(series.prefix(30))
                    return (1, limited.isEmpty ? nil : HomeRow(id: "cinemeta-series", title: "Popular Series", items: limited), false)
                } catch {
                    return (1, nil, true)
                }
            }
            for await (index, row, failed) in group {
                if let row = row {
                    slots[index] = row
                    homeRows = (0..<slotCount).compactMap { slots[$0] }
                }
                if failed {
                    failures += 1
                }
            }
        }

        // Load a few account addon rows in parallel and append them as they finish.
        if isSignedIn {
            var candidates: [(addon: Addon, catalog: AddonCatalog)] = []
            for addon in addons where addon.id != Addon.cinemeta.id {
                for catalog in addon.catalogs where catalog.type == "movie" || catalog.type == "series" {
                    candidates.append((addon, catalog))
                    if candidates.count >= 8 { break }
                }
                if candidates.count >= 8 { break }
            }
            if !candidates.isEmpty {
                let baseIndex = slotCount
                slotCount += candidates.count
                var extraRows = 0
                await withTaskGroup(of: (Int, HomeRow?).self) { group in
                    for (offset, candidate) in candidates.enumerated() {
                        let addon = candidate.addon
                        let catalog = candidate.catalog
                        let index = baseIndex + offset
                        group.addTask {
                            guard let items = try? await StremioAPI.fetchCatalog(addon: addon, type: catalog.type, catalogId: catalog.id, timeout: 15), !items.isEmpty else {
                                return (index, nil)
                            }
                            let limited = Array(items.prefix(30))
                            return (index, HomeRow(id: "\(addon.id)-\(catalog.type)-\(catalog.id)", title: "\(addon.name) · \(catalog.name)", items: limited))
                        }
                    }
                    for await (index, row) in group {
                        guard let row = row, extraRows < 4 else { continue }
                        slots[index] = row
                        homeRows = (0..<slotCount).compactMap { slots[$0] }
                        extraRows += 1
                        if extraRows >= 4 { group.cancelAll() }
                    }
                }
            }
        }

        if slots.isEmpty {
            if !previousRows.isEmpty {
                homeRows = previousRows
            }
            if failures > 0 {
                homeMessage = "Could not load the catalogs. Check the internet connection and try again."
            } else {
                homeMessage = "No catalogs are available."
            }
        }
    }

    // MARK: Library

    func loadLibrary() async {
        guard let key = authKey else {
            library = []
            return
        }
        isLoadingLibrary = true
        defer { isLoadingLibrary = false }
        do {
            library = try await StremioAPI.getLibrary(authKey: key)
        } catch {
            errorMessage = "Could not load your library: \(error.localizedDescription)"
        }
    }

    func loadDetails(for item: CatalogItem) async -> CatalogItem {
        if item.type == "movie" && !item.videos.isEmpty { return item }
        if item.type == "series" || item.videos.isEmpty {
            if let full = try? await StremioAPI.fetchMeta(type: item.type, id: item.id) {
                // Keep catalog art if the metadata has none.
                return full
            }
        }
        return item
    }

    // MARK: Live TV and Sports

    func setLiveCountry(_ code: String) {
        guard liveCountry != code else { return }
        liveCountry = code
        UserDefaults.standard.set(code, forKey: "liveCountry")
        liveChannels = []
        liveEPGURLs = []
        tvGuide = .empty
        didStartLiveGuide = false
        guideLoading = false
        Task { await loadLive(force: true) }
    }

    /// Load the channel list in the background for the Home live row. The TV guide waits until Live TV opens.
    func loadLivePreview() async {
        if !liveChannels.isEmpty || isLoadingLive { return }
        let code = liveCountry
        isLoadingLive = true
        defer { isLoadingLive = false }
        do {
            let playlist = try await IPTVService.fetchPlaylist(url: IPTVService.playlistURL(country: code))
            guard code == liveCountry else { return }
            liveChannels = playlist.channels
            liveEPGURLs = playlist.epgURLs
        } catch {
            // The Live TV page shows the error and the retry button.
        }
    }

    func loadLive(force: Bool = false) async {
        if !force && !liveChannels.isEmpty {
            startLiveGuideIfNeeded()
            return
        }
        let code = liveCountry
        isLoadingLive = true
        defer { isLoadingLive = false }
        do {
            let playlist = try await IPTVService.fetchPlaylist(url: IPTVService.playlistURL(country: code))
            guard code == liveCountry else { return }
            liveChannels = playlist.channels
            liveEPGURLs = playlist.epgURLs
            didStartLiveGuide = false
            startLiveGuideIfNeeded()
        } catch {
            if code == liveCountry {
                errorMessage = "Could not load Live TV: \(error.localizedDescription)"
            }
        }
    }

    private func startLiveGuideIfNeeded() {
        guard !didStartLiveGuide, !liveChannels.isEmpty, !liveEPGURLs.isEmpty else { return }
        didStartLiveGuide = true
        let code = liveCountry
        let epgURLs = liveEPGURLs
        let channels = liveChannels
        guideLoading = true
        Task { [weak self] in
            let guide = await IPTVService.fetchGuide(epgURLs: epgURLs, channels: channels)
            guard let self = self else { return }
            if code == self.liveCountry {
                self.tvGuide = guide
                self.guideLoading = false
            } else {
                self.didStartLiveGuide = false
            }
        }
    }

    func loadSports(force: Bool = false) async {
        if !force && !sportsChannels.isEmpty { return }
        isLoadingSports = true
        defer { isLoadingSports = false }
        do {
            let playlist = try await IPTVService.fetchPlaylist(url: IPTVService.sportsPlaylistURL)
            let filtered = IPTVService.filterSportsChannels(playlist.channels)
            sportsChannels = filtered
            sportsGuideLoading = true
            Task { [weak self] in
                let guide = await IPTVService.fetchGuide(epgURLs: playlist.epgURLs, channels: filtered)
                guard let self = self else { return }
                self.sportsGuide = guide
                self.sportsGuideLoading = false
            }
        } catch {
            errorMessage = "Could not load Sports: \(error.localizedDescription)"
        }
    }

    // MARK: Playback requests

    func setAutoPlayBestStream(_ enabled: Bool) {
        autoPlayBestStream = enabled
        UserDefaults.standard.set(enabled, forKey: "autoPlayBestStream")
    }

    /// Check the Sileo source for a newer build. Manual checks always run; the
    /// launch check runs at most every six hours.
    func checkForUpdates(manual: Bool = false) async {
        guard !isCheckingForUpdates else { return }
        if !manual, let last = lastUpdateCheck, Date().timeIntervalSince(last) < 6 * 3600 { return }
        isCheckingForUpdates = true
        if manual { updateMessage = nil }
        defer { isCheckingForUpdates = false }
        do {
            let update = try await UpdaterService.fetchLatestUpdate(currentVersion: AppInfo.version)
            availableUpdate = update
            let now = Date()
            lastUpdateCheck = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: "lastUpdateCheck")
            if let update = update {
                if UpdaterService.isBackgroundUpdaterInstalled {
                    updateMessage = "Version \(update.version) is available. The background updater installs it within an hour. Close and reopen the app after it installs."
                } else {
                    updateMessage = "Version \(update.version) is available. Get it from the Sileo source. Background updates start after you install the .deb once."
                }
            } else {
                updateMessage = "Version \(AppInfo.version) is the newest version."
            }
        } catch {
            if manual {
                updateMessage = "Could not check for updates. Check the internet connection and try again."
            }
        }
    }

    func makePlayRequest(for item: CatalogItem, video: MetaVideo? = nil) -> PlayRequest {
        if item.type == "series" {
            let chosen = video ?? item.videos.first(where: { ($0.season ?? 0) > 0 }) ?? item.videos.first
            var videoId = item.id
            var label: String?
            if let chosen = chosen {
                if chosen.id.contains(":") {
                    videoId = chosen.id
                } else if let season = chosen.season, let episode = chosen.episode {
                    videoId = "\(item.id):\(season):\(episode)"
                } else {
                    videoId = chosen.id
                }
                label = chosen.code
            }
            return PlayRequest(
                type: "series",
                metaId: item.id,
                videoId: videoId,
                title: item.name,
                episodeLabel: label,
                runtimeMinutes: 45,
                poster: item.poster,
                background: item.background
            )
        }
        return PlayRequest(
            type: "movie",
            metaId: item.id,
            videoId: item.id,
            title: item.name,
            episodeLabel: nil,
            runtimeMinutes: AppFormat.minutes(from: item.runtime) ?? 110,
            poster: item.poster,
            background: item.background
        )
    }

    func upNextRequests(for item: CatalogItem, after video: MetaVideo?) -> [PlayRequest] {
        return item.episodesAfter(video).map { makePlayRequest(for: item, video: $0) }
    }

    func rankedStreams(for request: PlayRequest) async -> [RankedStream] {
        let streams = await StremioAPI.fetchStreams(type: request.type, id: request.videoId, addons: addons)
        return StreamPicker.rank(streams: streams, runtimeMinutes: request.runtimeMinutes)
    }

    func subtitleTracks(for request: PlayRequest, stream: StreamSource) async -> [SubtitleTrack] {
        var tracks: [SubtitleTrack] = []
        var seen = Set<String>()
        for track in stream.subtitles {
            let lang = track.lang.lowercased()
            let label = track.label.lowercased()
            let isEnglish = lang.hasPrefix("en") || lang == "eng" || label.contains("english")
            if isEnglish && !seen.contains(track.url.absoluteString) {
                seen.insert(track.url.absoluteString)
                tracks.append(track)
            }
        }
        let remote = await StremioAPI.fetchEnglishSubtitles(type: request.type, id: request.videoId, addons: addons)
        for track in remote where !seen.contains(track.url.absoluteString) {
            seen.insert(track.url.absoluteString)
            tracks.append(track)
        }
        return tracks
    }
}
