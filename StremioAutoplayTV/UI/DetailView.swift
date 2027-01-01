import SwiftUI

struct PlayRoute: Identifiable {
    let id = UUID()
    let request: PlayRequest
    let autoplay: Bool
}

private enum DetailFocus: Hashable {
    case back
    case play
    case choose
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
    @Namespace private var focusScope
    @FocusState private var focusedAction: DetailFocus?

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
            RemoteImage(url: display.backgroundURL ?? display.posterURL, contentMode: .fill)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()
            LinearGradient(
                colors: [Color.black.opacity(0.55), Color.appBackground.opacity(0.88), Color.appBackground],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            Label("Back", systemImage: "chevron.left")
                                .font(.system(size: 18, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .focused($focusedAction, equals: .back)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .focusSection()

                    HStack(alignment: .top, spacing: 36) {
                        RemoteImage(url: display.posterURL, contentMode: .fill)
                            .frame(width: 250, height: 375)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.5), radius: 18, x: 0, y: 10)

                        VStack(alignment: .leading, spacing: 14) {
                            Text(display.type == "series" ? "SERIES" : "MOVIE")
                                .font(.system(size: 15, weight: .heavy))
                                .tracking(2)
                                .foregroundStyle(Color.appGold)
                            Text(display.name)
                                .font(.system(size: 54, weight: .heavy))
                                .lineLimit(2)
                            if !display.metaLine.isEmpty {
                                Text(display.metaLine)
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.82))
                            }
                            if !display.cast.isEmpty {
                                Text("Starring \(display.cast.prefix(4).joined(separator: ", "))")
                                    .font(.system(size: 17))
                                    .foregroundStyle(.white.opacity(0.62))
                            }
                            if !display.description.isEmpty {
                                Text(display.description)
                                    .font(.system(size: 19))
                                    .foregroundStyle(.white.opacity(0.84))
                                    .lineLimit(6)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            HStack(spacing: 16) {
                                PrimaryActionButton(title: playTitle, systemImage: "play.fill") {
                                    openStreams(autoplay: true)
                                }
                                .disabled(display.type == "series" && selectedVideo == nil)
                                .focused($focusedAction, equals: .play)
                                .prefersDefaultFocus(true, in: focusScope)
                                SecondaryActionButton(title: "Choose stream", systemImage: "list.bullet") {
                                    openStreams(autoplay: false)
                                }
                                .focused($focusedAction, equals: .choose)
                            }
                            .padding(.top, 4)
                            .focusSection()
                            Text("Play picks the best English stream for this Apple TV. Choose stream shows the full list.")
                                .font(.system(size: 15))
                                .foregroundStyle(.white.opacity(0.48))
                        }
                        .frame(maxWidth: 900, alignment: .leading)
                    }
                    .focusSection()

                    if display.type == "series" {
                        Divider().overlay(Color.white.opacity(0.15))
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Episodes")
                                .font(.system(size: 28, weight: .bold))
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
                                .focusSection()
                            }
                            if episodes.isEmpty {
                                Text("No episodes were found for this season.")
                                    .font(.system(size: 19))
                                    .foregroundStyle(.white.opacity(0.6))
                            } else {
                                LazyVStack(spacing: 12) {
                                    ForEach(episodes) { video in
                                        EpisodeRow(video: video, selected: selectedVideo?.id == video.id) {
                                            selectedVideo = video
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 50)
                .padding(.top, 30)
                .padding(.bottom, 60)
            }
        }
        .focusScope(focusScope)
        .defaultFocus($focusedAction, defaultFocusAction)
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
            }
        }
        .fullScreenCover(item: $playRoute) { route in
            StreamsView(request: route.request, autoplay: route.autoplay)
        }
    }

    private var playTitle: String {
        if display.type == "series", let video = selectedVideo {
            return "Play \(video.code)"
        }
        return "Play"
    }

    private var defaultFocusAction: DetailFocus? {
        if display.type == "series" && selectedVideo == nil { return .back }
        return .play
    }

    private func openStreams(autoplay: Bool) {
        let request = model.makePlayRequest(for: display, video: display.type == "series" ? selectedVideo : nil)
        playRoute = PlayRoute(request: request, autoplay: autoplay)
    }
}

struct SeasonButton: View {
    @Environment(\.isFocused) private var isFocused
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(selected || isFocused ? 1 : 0.72))
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(Capsule().fill(selected ? Color.appPurple : Color.white.opacity(isFocused ? 0.18 : 0.08)))
                .overlay(Capsule().stroke(isFocused ? Color.appPurpleLight : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .scaleEffect(isFocused ? 1.04 : 1.0)
    }
}

struct EpisodeRow: View {
    @Environment(\.isFocused) private var isFocused
    let video: MetaVideo
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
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
                            .foregroundStyle(.white.opacity(0.6))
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
                RoundedRectangle(cornerRadius: 12)
                    .fill(isFocused ? Color.appPurple.opacity(0.42) : Color.white.opacity(selected ? 0.12 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isFocused ? Color.appPurpleLight : (selected ? Color.appPurple.opacity(0.7) : Color.clear), lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .scaleEffect(isFocused ? 1.01 : 1.0)
        .animation(.easeOut(duration: 0.12), value: isFocused)
    }
}
