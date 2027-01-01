import SwiftUI

struct StreamsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let request: PlayRequest
    let autoplay: Bool

    @State private var ranked: [RankedStream] = []
    @State private var best: RankedStream?
    @State private var loading = true
    @State private var errorText: String?
    @State private var notice: String?
    @State private var playing: RankedStream?
    @State private var didAutoPlay = false
    @State private var didLoad = false

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            if let playing = playing {
                PlayerView(stream: playing.stream, title: request.fullTitle, isLive: false, request: request) {
                    self.playing = nil
                    if autoplay && didAutoPlay {
                        dismiss()
                    }
                }
            } else {
                streamList
            }
        }
        .task {
            await load()
        }
    }

    private func load() async {
        guard !didLoad else { return }
        didLoad = true
        loading = true
        errorText = nil
        notice = nil
        let result = await model.rankedStreams(for: request)
        ranked = result
        best = result.first(where: { $0.eligible && $0.playable })
        if result.isEmpty {
            errorText = "No streams were found for this title. Check that a stream addon, such as Torrentio, is in your Stremio addons."
        }
        if autoplay {
            if let best = best {
                didAutoPlay = true
                playing = best
            } else if !result.isEmpty {
                notice = "No stream suits this TV for automatic play. Pick a direct stream from the list."
            }
        }
        loading = false
    }

    private var streamList: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Button {
                    dismiss()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                }
                .buttonStyle(.bordered)

                RemoteImage(url: safeURL(request.poster), contentMode: .fill)
                    .frame(width: 260, height: 390)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 8)

                Text(request.title)
                    .font(.system(size: 30, weight: .heavy))
                    .lineLimit(3)
                if let episode = request.episodeLabel, !episode.isEmpty {
                    Text(episode)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(Color.appGold)
                }
                Text(autoplay ? "Picking the best stream for this TV." : "\(ranked.count) streams")
                    .font(.system(size: 17))
                    .foregroundStyle(.white.opacity(0.58))
                Spacer(minLength: 10)
            }
            .frame(width: 360, alignment: .leading)
            .padding(.leading, 42)
            .padding(.top, 34)
            .focusSection()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Streams")
                        .font(.system(size: 40, weight: .heavy))
                    Text(request.fullTitle)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(2)

                    if loading {
                        HStack(spacing: 14) {
                            ProgressView()
                            Text(autoplay ? "Choosing the best stream…" : "Loading streams…")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        .padding(.top, 24)
                    }

                    if let errorText = errorText, !errorText.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(errorText)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(.white.opacity(0.8))
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Back to details") {
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.appPurple)
                        }
                        .padding(20)
                        .frame(maxWidth: 800, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.appPanel))
                        .padding(.top, 10)
                    }

                    if let notice = notice, !notice.isEmpty {
                        Text(notice)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color.appGold)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.appGold.opacity(0.12)))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let best = best, !loading {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Best fit for this TV")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(Color.appPurpleLight)
                            FocusableCard(action: { play(best) }) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Play best stream")
                                        .font(.system(size: 22, weight: .bold))
                                    Text(best.summary)
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.82))
                                    Text(best.facts)
                                        .font(.system(size: 16))
                                        .foregroundStyle(.white.opacity(0.58))
                                }
                                .padding(20)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 14).fill(Color.appPurple.opacity(0.32)))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.appPurpleLight.opacity(0.55), lineWidth: 1))
                            }
                        }
                        .padding(.bottom, 6)
                    }

                    if !ranked.isEmpty && !loading {
                        LazyVStack(spacing: 12) {
                            ForEach(ranked) { item in
                                StreamRow(item: item) {
                                    play(item)
                                }
                            }
                        }
                    }
                }
                .padding(.leading, 36)
                .padding(.trailing, 46)
                .padding(.top, 34)
                .padding(.bottom, 60)
            }
            .focusSection()
        }
        .onExitCommand { dismiss() }
    }

    private func play(_ item: RankedStream) {
        guard item.stream.url != nil else {
            notice = "This stream is a torrent with no direct video link. tvOS cannot play raw torrents. Add a debrid service to Torrentio, such as Real-Debrid, to get direct links."
            return
        }
        notice = nil
        playing = item
    }
}

struct StreamRow: View {
    @Environment(\.isFocused) private var isFocused
    let item: RankedStream
    let action: () -> Void

    private var addonTitle: String {
        return item.stream.name.replacingOccurrences(of: "\n", with: "  ·  ")
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text(addonTitle)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                    Spacer()
                    if item.eligible && item.playable {
                        Text("Best fit")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.appGold))
                    } else if !item.playable {
                        Text("Torrent only")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                    }
                }
                Text(item.stream.title)
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.76))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 12) {
                    Text(item.facts)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.62))
                    Text(item.meta)
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.5))
                }
                if let warning = item.warning, !warning.isEmpty {
                    Text(warning)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(item.eligible ? Color.appGold : Color.appRed.opacity(0.95))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isFocused ? Color.appPurple.opacity(0.4) : Color.white.opacity(0.065))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isFocused ? Color.appPurpleLight : Color.white.opacity(0.06), lineWidth: isFocused ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .scaleEffect(isFocused ? 1.01 : 1.0)
        .animation(.spring(response: 0.26, dampingFraction: 0.84), value: isFocused)
    }
}
