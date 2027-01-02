import SwiftUI

struct PlayRoute: Identifiable {
    let id = UUID()
    let request: PlayRequest
    let autoplay: Bool
}

struct DetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: CatalogItem
    let autoPlay: Bool

    @State private var details: CatalogItem
    @State private var selectedSeason: Int = 1
    @State private var selectedVideo: MetaVideo?
    @State private var playRoute: PlayRoute?
    @State private var didAutoOpen = false
    @State private var didRequestInitialFocus = false
    @FocusState private var playFocused: Bool
    @FocusState private var chooseStreamFocused: Bool
    @Namespace private var focusScope

    init(item: CatalogItem, autoPlay: Bool) {
        self.item = item
        self.autoPlay = autoPlay
        _details = State(initialValue: item)
    }

    private var display: CatalogItem {
        return CatalogItem(
            id: details.id.isEmpty ? item.id : details.id,
            type: details.type.isEmpty ? item.type : details.type,
            name: details.name.isEmpty ? item.name : details.name,
            poster: details.poster ?? item.poster,
            background: details.background ?? item.background,
            logo: details.logo ?? item.logo,
            description: details.description.isEmpty ? item.description : details.description,
            releaseInfo: details.releaseInfo.isEmpty ? item.releaseInfo : details.releaseInfo,
            imdbRating: details.imdbRating.isEmpty ? item.imdbRating : details.imdbRating,
            runtime: details.runtime.isEmpty ? item.runtime : details.runtime,
            cast: details.cast.isEmpty ? item.cast : details.cast,
            genres: details.genres.isEmpty ? item.genres : details.genres,
            videos: details.videos.isEmpty ? item.videos : details.videos
        )
    }

    private var seasons: [Int] {
        let values = Set(display.videos.compactMap { $0.season })
        let sorted = values.sorted()
        if sorted.isEmpty { return [1] }
        return sorted
    }

    private var episodes: [MetaVideo] {
        return display.videos.filter { ($0.season ?? 0) == selectedSeason }
    }

    private var firstEpisode: MetaVideo? {
        return display.videos.first(where: { ($0.season ?? 0) > 0 }) ?? display.videos.first
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.appBackground.ignoresSafeArea()
            RemoteImage(url: display.backgroundURL ?? display.posterURL, contentMode: .fill, maxPixel: 1700)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()
            LinearGradient(
                colors: [Color.black.opacity(0.58), Color.appBackground.opacity(0.78), Color.appBackground],
                startPoint: .topLeading,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            LinearGradient(
                colors: [Color.appBackground.opacity(0.80), Color.clear, Color.clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 16) {
                        BrandLogoView(url: display.logoURL, title: display.name, maxWidth: 600, maxHeight: 174, fontSize: 78)
                            .frame(height: 176, alignment: .bottomLeading)

                        HStack(spacing: 12) {
                            Text(display.type == "series" ? "SERIES" : "MOVIE")
                                .font(.system(size: 19, weight: .heavy))
                                .tracking(2.0)
                                .foregroundStyle(Color.appGold)
                            if !display.imdbRating.isEmpty {
                                MetaBadge(text: "IMDb \(display.imdbRating)", gold: true)
                            }
                            if !display.releaseInfo.isEmpty {
                                Text(display.releaseInfo)
                            }
                            if !display.runtime.isEmpty {
                                Text("·")
                                Text(display.runtime)
                            }
                            if !display.genres.isEmpty {
                                Text("·")
                                Text(display.genres.prefix(3).joined(separator: ", "))
                            }
                        }
                        .font(.system(size: 25, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)

                        if !display.description.isEmpty, display.description.lowercased() != "plot unknown." {
                            Text(display.description)
                                .font(.system(size: 28, weight: .regular))
                                .foregroundStyle(.white.opacity(0.90))
                                .lineLimit(3)
                                .lineSpacing(10)
                                .frame(maxWidth: 1240, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if !display.cast.isEmpty {
                            CastRow(cast: Array(display.cast.prefix(6)))
                                .padding(.top, 4)
                        }

                        HStack(spacing: 16) {
                            DetailActionButton(
                                title: playTitle,
                                systemImage: "play.fill",
                                primary: true,
                                defaultFocusNamespace: focusScope,
                                focusBinding: $playFocused
                            ) {
                                openStreams(autoplay: true)
                            }
                            .disabled(display.type == "series" && selectedVideo == nil)

                            DetailActionButton(
                                title: "Choose stream",
                                systemImage: "list.bullet",
                                primary: false,
                                focusBinding: $chooseStreamFocused
                            ) {
                                openStreams(autoplay: false)
                            }
                        }
                        .padding(.top, 6)
                        .focusSection()
                    }
                    .frame(maxWidth: 1240, alignment: .leading)
                    .focusSection()

                    if display.type == "series" {
                        Divider().overlay(Color.white.opacity(0.14))
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text("Episodes")
                                    .font(.system(size: 36, weight: .bold))
                                    .foregroundStyle(.white)
                                if let video = selectedVideo {
                                    Text("\(video.code) · \(video.title)")
                                        .font(.system(size: 23, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.58))
                                        .lineLimit(1)
                                }
                            }
                            if seasons.count > 1 || (seasons.first ?? 1) != 0 {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(seasons, id: \.self) { season in
                                            SeasonButton(title: "Season \(season)", selected: selectedSeason == season) {
                                                selectedSeason = season
                                                selectedVideo = display.videos.first(where: { ($0.season ?? 0) == season })
                                            }
                                        }
                                    }
                                    .padding(.vertical, 6)
                                }
                                .scrollClipDisabled()
                                .focusSection()
                            }
                            if episodes.isEmpty {
                                Text("No episodes were found for this season.")
                                    .font(.system(size: 24))
                                    .foregroundStyle(.white.opacity(0.6))
                            } else {
                                LazyVStack(spacing: 12) {
                                    ForEach(episodes) { video in
                                        EpisodeRow(video: video, selected: selectedVideo?.id == video.id) {
                                            selectedVideo = video
                                        }
                                    }
                                }
                                .focusSection()
                            }
                        }
                        .frame(maxWidth: 1240, alignment: .leading)
                    }
                }
                .padding(.horizontal, 48)
                .padding(.top, 96)
                .padding(.bottom, 72)
            }
        }
        .ignoresSafeArea(.container, edges: [.top, .leading, .trailing])
        .focusScope(focusScope)
        .onExitCommand { dismiss() }
        .task {
            // Focus at once. A series without episodes focuses Choose stream;
            // it moves to Play after the episode list arrives if the user has
            // not moved.
            requestInitialFocus()
            // Movie auto-play opens Streams now so a slow details reply does not
            // hold up Play. The details still load behind Streams. Series wait for
            // the details so the first episode is chosen before Streams opens.
            if autoPlay && item.type != "series" && !didAutoOpen {
                didAutoOpen = true
                openStreams(autoplay: true)
            }
            let loaded = await model.loadDetails(for: item)
            details = loaded
            if selectedVideo == nil {
                selectedVideo = firstEpisode
            }
            if let season = selectedVideo?.season {
                selectedSeason = season
            } else if let first = seasons.first {
                selectedSeason = first
            }
            if autoPlay && !didAutoOpen {
                didAutoOpen = true
                openStreams(autoplay: true)
            }
            if display.type == "series", selectedVideo != nil, chooseStreamFocused, playRoute == nil {
                chooseStreamFocused = false
                playFocused = true
            }
        }
        .fullScreenCover(item: $playRoute) { route in
            StreamsView(request: route.request, autoplay: route.autoplay && model.autoPlayBestStream)
        }
    }

    private var playTitle: String {
        if display.type == "series", let video = selectedVideo {
            return "Play \(video.code)"
        }
        return "Play"
    }

    /// Focus the enabled action on the next run loop so it does not wait behind
    /// a timer. A series without episodes focuses Choose stream instead.
    private func requestInitialFocus() {
        guard !didRequestInitialFocus else { return }
        didRequestInitialFocus = true
        let seriesNeedsEpisode = display.type == "series" && selectedVideo == nil
        DispatchQueue.main.async {
            if seriesNeedsEpisode {
                chooseStreamFocused = true
            } else {
                playFocused = true
            }
        }
    }

    private func openStreams(autoplay: Bool) {
        let request = model.makePlayRequest(for: display, video: display.type == "series" ? selectedVideo : nil)
        playRoute = PlayRoute(request: request, autoplay: autoplay)
    }
}

struct DetailActionButton: View {
    let title: String
    let systemImage: String
    let primary: Bool
    var defaultFocusNamespace: Namespace.ID? = nil
    var focusBinding: FocusState<Bool>.Binding? = nil
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Group {
            if let namespace = defaultFocusNamespace {
                button.prefersDefaultFocus(true, in: namespace)
            } else {
                button
            }
        }
    }

    private var button: some View {
        Group {
            if let focusBinding = focusBinding {
                rawButton.focused(focusBinding)
            } else {
                rawButton
            }
        }
    }

    private var rawButton: some View {
        Button(action: action) {
            FocusReader { focused in
                HStack(spacing: 12) {
                    Image(systemName: systemImage)
                        .font(.system(size: 28, weight: .bold))
                    if focused {
                        Text(title)
                            .font(.system(size: 27, weight: .bold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .foregroundStyle(primary ? Color.appInk : Color.white.opacity(focused ? 1.0 : 0.92))
                .padding(.horizontal, focused ? 32 : 0)
                .frame(width: focused ? nil : 76, height: 76)
                .background(
                    Capsule().fill(
                        primary
                            ? (focused ? Color.appGoldBright : Color.appGold)
                            : (focused ? Color.appPurple.opacity(0.86) : Color.white.opacity(0.13))
                    )
                )
                .overlay(
                    Capsule().stroke(
                        focused ? Color.white.opacity(0.95) : Color.white.opacity(0.20),
                        lineWidth: focused ? 3 : 1.5
                    )
                )
                .scaleEffect(focused ? 1.05 : 1.0)
                .opacity(isEnabled ? 1.0 : 0.42)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct CastRow: View {
    let cast: [String]

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(Array(cast.enumerated()), id: \.offset) { _, name in
                CastAvatar(name: name)
            }
        }
    }
}

struct SeasonButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                Text(title)
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white.opacity(selected || focused ? 1 : 0.72))
                    .padding(.horizontal, 26)
                    .padding(.vertical, 13)
                    .background(
                        Capsule().fill(
                            selected ? Color.appPurple.opacity(focused ? 0.95 : 0.78) : Color.white.opacity(focused ? 0.18 : 0.08)
                        )
                    )
                    .overlay(Capsule().stroke(Color.appPurpleLight.opacity(focused ? 1.0 : 0.0), lineWidth: 2))
                    .scaleEffect(focused ? 1.05 : 1.0)
                    .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct EpisodeRow: View {
    let video: MetaVideo
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                HStack(alignment: .top, spacing: 18) {
                    Text(video.code)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Color.appGold)
                        .frame(width: 100, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(video.title)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.white)
                        if !video.overview.isEmpty {
                            Text(video.overview)
                                .font(.system(size: 20))
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(Color.appPurpleLight)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 18)
                        .fill(focused ? Color.appPurple.opacity(0.55) : Color.white.opacity(selected ? 0.11 : 0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(focused ? Color.appPurpleLight : (selected ? Color.appPurple.opacity(0.65) : Color.white.opacity(0.05)), lineWidth: focused ? 2.5 : 1)
                )
                .scaleEffect(focused ? 1.01 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}
