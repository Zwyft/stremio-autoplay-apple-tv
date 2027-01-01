import SwiftUI

struct PlayRoute: Identifiable {
    let id = UUID()
    let request: PlayRequest
    let autoplay: Bool
}

struct DetailView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let item: CatalogItem
    let autoPlay: Bool

    @State private var details: CatalogItem
    @State private var selectedSeason: Int = 1
    @State private var selectedVideo: MetaVideo?
    @State private var playRoute: PlayRoute?
    @State private var didAutoOpen = false
    @FocusState private var playFocused: Bool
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
            RemoteImage(url: display.backgroundURL ?? display.posterURL, contentMode: .fill, maxPixel: 1600)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()
            LinearGradient(
                colors: [Color.black.opacity(0.58), Color.appBackground.opacity(0.80), Color.appBackground],
                startPoint: .topLeading,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        FocusPillButton(kind: .glass, horizontalPadding: 18, verticalPadding: 10) {
                            Label("Back", systemImage: "chevron.left")
                                .font(.system(size: 17, weight: .semibold))
                        } action: {
                            dismiss()
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .focusSection()

                    VStack(alignment: .leading, spacing: 14) {
                        BrandLogoView(url: display.logoURL, title: display.name, maxWidth: 560, maxHeight: 168, fontSize: 58)
                            .frame(height: 170, alignment: .bottomLeading)

                        HStack(spacing: 9) {
                            Text(display.type == "series" ? "SERIES" : "MOVIE")
                                .font(.system(size: 14, weight: .heavy))
                                .tracking(1.6)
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
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)

                        if !display.description.isEmpty, display.description.lowercased() != "plot unknown." {
                            Text(display.description)
                                .font(.system(size: 21, weight: .regular))
                                .foregroundStyle(.white.opacity(0.84))
                                .lineLimit(6)
                                .frame(maxWidth: 1080, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if !display.cast.isEmpty {
                            CastRow(cast: Array(display.cast.prefix(6)))
                                .padding(.top, 2)
                        }

                        HStack(spacing: 14) {
                            FocusPillButton(kind: .primary, horizontalPadding: 28, verticalPadding: 13, defaultFocusNamespace: focusScope, focusBinding: $playFocused) {
                                Label(playTitle, systemImage: "play.fill")
                                    .font(.system(size: 22, weight: .bold))
                            } action: {
                                openStreams(autoplay: true)
                            }
                            .disabled(display.type == "series" && selectedVideo == nil)

                            FocusPillButton(kind: .glass) {
                                Label("Choose stream", systemImage: "list.bullet")
                                    .font(.system(size: 20, weight: .semibold))
                            } action: {
                                openStreams(autoplay: false)
                            }
                        }
                        .padding(.top, 4)
                        .focusSection()
                    }
                    .frame(maxWidth: 1120, alignment: .leading)
                    .focusSection()

                    if display.type == "series" {
                        Divider().overlay(Color.white.opacity(0.14))
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text("Episodes")
                                    .font(.system(size: 28, weight: .bold))
                                    .foregroundStyle(.white)
                                if let video = selectedVideo {
                                    Text("\(video.code) · \(video.title)")
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.58))
                                        .lineLimit(1)
                                }
                            }
                            if seasons.count > 1 || (seasons.first ?? 1) != 0 {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 10) {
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
                                    .font(.system(size: 19))
                                    .foregroundStyle(.white.opacity(0.6))
                            } else {
                                LazyVStack(spacing: 10) {
                                    ForEach(episodes) { video in
                                        EpisodeRow(video: video, selected: selectedVideo?.id == video.id) {
                                            selectedVideo = video
                                        }
                                    }
                                }
                                .focusSection()
                            }
                        }
                    }
                }
                .padding(.horizontal, 62)
                .padding(.top, 28)
                .padding(.bottom, 70)
            }
        }
        .ignoresSafeArea(.container, edges: [.leading, .trailing])
        .focusScope(focusScope)
        .onExitCommand { dismiss() }
        .task {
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
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    if display.type != "series" || selectedVideo != nil {
                        playFocused = true
                    }
                }
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                if display.type != "series" || selectedVideo != nil {
                    playFocused = true
                }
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

    private func openStreams(autoplay: Bool) {
        let request = model.makePlayRequest(for: display, video: display.type == "series" ? selectedVideo : nil)
        playRoute = PlayRoute(request: request, autoplay: autoplay)
    }
}

struct CastRow: View {
    let cast: [String]

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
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
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(selected || focused ? 1 : 0.72))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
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
                HStack(alignment: .top, spacing: 16) {
                    Text(video.code)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Color.appGold)
                        .frame(width: 82, alignment: .leading)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(video.title)
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(.white)
                        if !video.overview.isEmpty {
                            Text(video.overview)
                                .font(.system(size: 16))
                                .foregroundStyle(.white.opacity(0.60))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(Color.appPurpleLight)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(focused ? Color.appPurple.opacity(0.46) : Color.white.opacity(selected ? 0.11 : 0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(focused ? Color.appPurpleLight : (selected ? Color.appPurple.opacity(0.65) : Color.white.opacity(0.05)), lineWidth: focused ? 2 : 1)
                )
                .scaleEffect(focused ? 1.01 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}
