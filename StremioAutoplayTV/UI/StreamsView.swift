import SwiftUI

struct StreamsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var request: PlayRequest
    @State private var autoplay: Bool
    @State private var upNext: [PlayRequest]

    @State private var ranked: [RankedStream] = []
    @State private var best: RankedStream?
    @State private var loading = true
    @State private var errorText: String?
    @State private var notice: String?
    @State private var playing: RankedStream?
    @State private var selectedAddon: String?
    @State private var didAutoPlay = false
    @State private var didAutoFocusBest = false
    @State private var didLoad = false
    @State private var autoplayStatus: String?
    @State private var speedNote: String?
    @State private var fallbackQueue: [RankedStream] = []
    @State private var fallbackStartSeconds: Double = 0
    @State private var attemptedCount = 0
    @Namespace private var listScope

    init(request: PlayRequest, autoplay: Bool, upNext: [PlayRequest] = []) {
        _request = State(initialValue: request)
        _autoplay = State(initialValue: autoplay)
        _upNext = State(initialValue: upNext)
    }

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            if let playing = playing {
                PlayerView(
                    stream: playing.stream,
                    title: request.fullTitle,
                    isLive: false,
                    request: request,
                    onExit: {
                        self.playing = nil
                        self.fallbackQueue = []
                        self.fallbackStartSeconds = 0
                        if self.notice?.hasPrefix("Stream ") == true { self.notice = nil }
                    },
                    onFailure: autoplay ? { _, seconds in handlePlaybackFailure(failedAt: seconds) } : nil,
                    nextEpisodeLabel: nextEpisodeLabel,
                    onNextEpisode: upNext.isEmpty ? nil : { startNextEpisode() },
                    nextEpisodeAutoStarts: model.autoPlayBestStream,
                    startSeconds: fallbackStartSeconds
                )
                .id(playing.id)
            } else {
                streamBrowser
            }
        }
        .ignoresSafeArea(.container, edges: [.leading, .trailing])
        .task {
            await load()
        }
    }

    private func clearEpisodeResults() {
        ranked = []
        best = nil
        errorText = nil
        notice = nil
        autoplayStatus = nil
        speedNote = nil
        fallbackQueue = []
        fallbackStartSeconds = 0
        attemptedCount = 0
        selectedAddon = nil
        didAutoPlay = false
        didAutoFocusBest = false
    }

    private func load() async {
        guard !didLoad else { return }
        didLoad = true
        clearEpisodeResults()
        loading = true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-showStreams") {
            let preview = StreamSmokeData.ranked
            ranked = preview
            best = preview.first(where: { $0.eligible && $0.playable })
            loading = false
            return
        }
        #endif
        let result = await model.rankedStreams(for: request)
        ranked = result
        best = StreamPicker.playableOrder(from: result).first
        if result.isEmpty {
            errorText = "No streams were found for this title. Check that a stream addon, such as Torrentio, is in your Stremio addons."
        }
        if autoplay {
            let playable = StreamPicker.playableOrder(from: result)
            if playable.isEmpty {
                if !result.isEmpty {
                    notice = "No stream suits this TV for automatic play. Pick a direct stream from the list."
                }
            } else {
                let plan = await AutoPlayEngine.preparePlan(ranked: result) { status in
                    autoplayStatus = status
                }
                autoplayStatus = nil
                fallbackQueue = plan.fallbacks
                if let chosen = plan.chosen {
                    best = chosen
                    didAutoPlay = true
                    attemptedCount = 1
                    if let speed = plan.measuredMbps {
                        let prefix = plan.usedSavedSpeed ? "Saved line check" : "Line check"
                        speedNote = "\(prefix) \(formatMbps(speed)) Mbps · stream needs \(formatMbps(chosen.needMbps)) Mbps"
                    }
                    loading = false
                    playing = chosen
                    return
                } else {
                    notice = "The best direct streams did not answer or could not be checked. Pick a direct stream from the list, or try again in a moment."
                }
            }
        }
        loading = false
    }

    private func handlePlaybackFailure(failedAt seconds: Double) {
        guard autoplay, let current = playing else { return }
        fallbackStartSeconds = PlaybackResume.nextStartSeconds(failedAt: seconds, previousStart: fallbackStartSeconds)
        if let next = fallbackQueue.first {
            fallbackQueue.removeFirst()
            attemptedCount += 1
            notice = "Stream \(attemptedCount - 1) did not play. Trying the next best stream."
            DispatchQueue.main.async {
                if self.playing?.id == current.id {
                    self.playing = next
                }
            }
        } else {
            fallbackQueue = []
            if attemptedCount > 1 {
                notice = "Tried \(attemptedCount) streams. None could play. Pick another link from the list."
            } else {
                notice = "The best stream did not play. Pick another link from the list."
            }
        }
    }

    private var nextEpisodeLabel: String? {
        guard let next = upNext.first else { return nil }
        if let label = next.episodeLabel, !label.isEmpty { return label }
        return "Next episode"
    }

    private func startNextEpisode() {
        guard let next = upNext.first else { return }
        upNext.removeFirst()
        request = next
        // Up next uses the normal Play rules: auto-play when the setting is on,
        // otherwise open the stream list for the next episode.
        autoplay = model.autoPlayBestStream
        playing = nil
        didLoad = false
        loading = true
        Task { await load() }
    }

    private func formatMbps(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    // MARK: - Addon filters

    private struct AddonFilter: Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    private enum StreamListItem: Identifiable {
        case header(String)
        case stream(RankedStream)

        var id: String {
            switch self {
            case .header(let name): return "header-\(name)"
            case .stream(let item): return "stream-\(item.id.uuidString)"
            }
        }
    }

    private func groupName(for stream: StreamSource) -> String {
        let firstLine = stream.name.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !firstLine.isEmpty { return firstLine }
        return stream.addonName.isEmpty ? "Streams" : stream.addonName
    }

    private var addonFilters: [AddonFilter] {
        var order: [String] = []
        var counts: [String: Int] = [:]
        for item in ranked {
            let key = groupName(for: item.stream)
            if counts[key] == nil { order.append(key) }
            counts[key, default: 0] += 1
        }
        return order.map { AddonFilter(name: $0, count: counts[$0] ?? 0) }
    }

    private var visibleItems: [StreamListItem] {
        var order: [String] = []
        var buckets: [String: [RankedStream]] = [:]
        for item in ranked {
            let key = groupName(for: item.stream)
            if let selected = selectedAddon, key != selected { continue }
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(item)
        }
        var items: [StreamListItem] = []
        for name in order {
            if selectedAddon == nil {
                items.append(.header(name))
            }
            items.append(contentsOf: (buckets[name] ?? []).map(StreamListItem.stream))
        }
        return items
    }

    private var metaLine: String {
        if let episode = request.episodeLabel, !episode.isEmpty {
            return episode
        }
        if request.runtimeMinutes > 0 {
            return "\(Int(request.runtimeMinutes)) min"
        }
        return request.type == "series" ? "Series" : "Movie"
    }

    // MARK: - Stream browser

    private var streamBrowser: some View {
        GeometryReader { geo in
            ZStack(alignment: .trailing) {
                backdrop
                sheet
                    .frame(width: min(960, geo.size.width - 120))
                    .frame(maxHeight: .infinity)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .trailing)
        }
        .ignoresSafeArea()
        .onExitCommand { dismiss() }
    }

    private var backdrop: some View {
        ZStack(alignment: .topLeading) {
            RemoteImage(url: safeURL(request.background ?? request.poster), contentMode: .fill, maxPixel: 1600)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .opacity(0.42)
            LinearGradient(
                colors: [Color.black.opacity(0.34), Color.appBackground.opacity(0.72), Color.appBackground.opacity(0.94)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 16) {
                if let poster = safeURL(request.poster) {
                    RemoteImage(url: poster, contentMode: .fill, maxPixel: 440)
                        .frame(width: 220, height: 330)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.10), lineWidth: 1))
                        .shadow(color: .black.opacity(0.45), radius: 16, x: 0, y: 10)
                }
                Text(request.title)
                    .font(.system(size: 44, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: 760, alignment: .leading)
                Text(metaLine)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
            }
            .padding(.leading, 48)
            .padding(.top, 148)
            .frame(maxWidth: 820, alignment: .leading)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Streams")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white.opacity(0.62))
                .padding(.top, 42)
            Text(request.title)
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.top, 4)
            Text(metaLine)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
                .padding(.top, 6)

            if let speedNote = speedNote, !speedNote.isEmpty {
                Text(speedNote)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.appGold.opacity(0.88))
                    .lineLimit(1)
                    .padding(.top, 4)
            }

            filterChips
                .padding(.top, 22)

            ScrollView(.vertical, showsIndicators: false) {
                listContent
            }
            .padding(.top, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 52)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.115, green: 0.090, blue: 0.20).opacity(0.97),
                    Color(red: 0.060, green: 0.050, blue: 0.105).opacity(0.98)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 40, bottomLeadingRadius: 40))
        .overlay(
            UnevenRoundedRectangle(topLeadingRadius: 40, bottomLeadingRadius: 40)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 34, x: -12, y: 0)
        .focusScope(listScope)
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                StreamFilterChip(title: "All", count: ranked.count, selected: selectedAddon == nil) {
                    selectedAddon = nil
                }
                ForEach(addonFilters) { filter in
                    StreamFilterChip(title: filter.name, count: filter.count, selected: selectedAddon == filter.name) {
                        selectedAddon = selectedAddon == filter.name ? nil : filter.name
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.trailing, 12)
        }
        .scrollClipDisabled()
        .focusSection()
    }

    @ViewBuilder
    private var listContent: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            if loading {
                HStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.15)
                    Text(autoplay ? (autoplayStatus ?? "Choosing the best stream…") : "Loading streams…")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.white.opacity(0.82))
                }
                .padding(.top, 36)
                .padding(.leading, 4)
            }

            if let errorText = errorText, !errorText.isEmpty {
                VStack(alignment: .leading, spacing: 18) {
                    Text(errorText)
                        .font(.system(size: 25, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .fixedSize(horizontal: false, vertical: true)
                    FocusPillButton(kind: .primary) {
                        Text("Back to details")
                            .font(.system(size: 22, weight: .bold))
                    } action: {
                        dismiss()
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.065)))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.08), lineWidth: 1))
                .padding(.top, 8)
                .focusSection()
            }

            if let notice = notice, !notice.isEmpty {
                Text(notice)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.appGold)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.appGold.opacity(0.12)))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.appGold.opacity(0.26), lineWidth: 1))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let best = best, !loading, selectedAddon == nil {
                BestFitCard(best: best, focusNamespace: listScope, autoFocus: !didAutoFocusBest, onAutoFocus: {
                    didAutoFocusBest = true
                }) {
                    play(best)
                }
                .padding(.top, 4)
                .padding(.bottom, 4)
                .focusSection()
            }

            if !ranked.isEmpty && !loading {
                ForEach(visibleItems) { entry in
                    switch entry {
                    case .header(let name):
                        Text(name)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.62))
                            .padding(.top, 10)
                            .padding(.leading, 4)
                    case .stream(let item):
                        StreamRow(item: item) {
                            play(item)
                        }
                    }
                }
            }
        }
        .padding(.bottom, 44)
    }

    private func play(_ item: RankedStream) {
        guard item.stream.isDirect else {
            notice = "This stream has no direct video link. Add a debrid service to Torrentio, such as Real-Debrid, to get direct links."
            return
        }
        notice = nil
        fallbackQueue = []
        fallbackStartSeconds = 0
        attemptedCount = 1
        playing = item
    }
}

struct StreamFilterChip: View {
    let title: String
    let count: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 24, weight: .semibold))
                        .lineLimit(1)
                    Text("\(count)")
                        .font(.system(size: 20, weight: .semibold))
                        .opacity(0.62)
                }
                .foregroundStyle(selected ? Color.appInk : Color.white.opacity(focused ? 1.0 : 0.82))
                .padding(.horizontal, 22)
                .padding(.vertical, 11)
                .background(
                    Capsule().fill(
                        selected ? (focused ? Color.appGoldBright : Color.appGold) :
                            (focused ? Color.appPurple.opacity(0.86) : Color.clear)
                    )
                )
                .overlay(
                    Capsule().stroke(
                        focused ? Color.white.opacity(0.92) : Color.clear,
                        lineWidth: focused ? 2.5 : 0
                    )
                )
                .scaleEffect(focused ? 1.05 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct BestFitCard: View {
    let best: RankedStream
    let focusNamespace: Namespace.ID
    let autoFocus: Bool
    let onAutoFocus: () -> Void
    let action: () -> Void
    @FocusState private var bestFocused: Bool

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 23, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Best fit for this TV")
                            .font(.system(size: 29, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text(best.summary)
                        .font(.system(size: 25, weight: .regular))
                        .foregroundStyle(.white.opacity(0.90))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 16) {
                        Text(best.facts)
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.68))
                        Text(best.meta)
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(.white.opacity(0.52))
                    }
                    .lineLimit(1)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 18)
                        .fill(
                            LinearGradient(
                                colors: [
                                    focused ? Color.appPurple.opacity(0.82) : Color.appPurple.opacity(0.32),
                                    focused ? Color.appPurple.opacity(0.52) : Color.appBackgroundRaised.opacity(0.80)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(focused ? Color.white.opacity(0.95) : Color.appPurpleLight.opacity(0.42), lineWidth: focused ? 3 : 1)
                )
                .scaleEffect(focused ? 1.018 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
        .focused($bestFocused)
        .prefersDefaultFocus(true, in: focusNamespace)
        .onAppear {
            guard autoFocus else { return }
            DispatchQueue.main.async {
                bestFocused = true
                onAutoFocus()
            }
        }
    }
}

struct StreamRow: View {
    let item: RankedStream
    let action: () -> Void

    private var addonTitle: String {
        return item.stream.name.replacingOccurrences(of: "\n", with: "  ·  ")
    }

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(addonTitle)
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(.white.opacity(0.96))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if item.stream.url == nil {
                            Text("Torrent only")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.76))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Color.white.opacity(0.13)))
                        }
                    }
                    Text(item.stream.title)
                        .font(.system(size: 25, weight: .regular))
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 16) {
                        Text(item.facts)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.66))
                        Text(item.meta)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.white.opacity(0.50))
                    }
                    .lineLimit(1)
                    if let warning = item.warning, !warning.isEmpty {
                        Text(warning)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(item.eligible ? Color.appGold : Color(red: 1.0, green: 0.48, blue: 0.48))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 17)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 18)
                        .fill(focused ? Color.appPurple.opacity(0.78) : Color.white.opacity(0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(focused ? Color.white.opacity(0.95) : Color.white.opacity(0.06), lineWidth: focused ? 3 : 1)
                )
                .scaleEffect(focused ? 1.015 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}
