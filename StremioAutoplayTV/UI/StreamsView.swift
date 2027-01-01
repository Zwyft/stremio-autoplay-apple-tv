import SwiftUI

struct StreamsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.resetFocus) private var resetFocus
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
    @Namespace private var listScope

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
        if !autoplay {
            DispatchQueue.main.async {
                resetFocus(in: listScope)
            }
        }
    }

    private var streamList: some View {
        ZStack {
            RemoteImage(url: safeURL(request.background ?? request.poster), contentMode: .fill, maxPixel: 1400)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .opacity(0.30)
            LinearGradient(
                colors: [Color.appBackground.opacity(0.68), Color.appBackground.opacity(0.94)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .ignoresSafeArea()

            HStack(alignment: .top, spacing: 30) {
                leftColumn
                rightPanel
            }
            .padding(.horizontal, 46)
            .padding(.top, 30)
            .padding(.bottom, 30)
        }
        .focusScope(listScope)
        .onExitCommand { dismiss() }
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            FocusPillButton(kind: .glass, horizontalPadding: 18, verticalPadding: 10) {
                Label("Back", systemImage: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
            } action: {
                dismiss()
            }

            RemoteImage(url: safeURL(request.poster), contentMode: .fill, maxPixel: 640)
                .frame(width: 250, height: 375)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.10), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 12, x: 0, y: 8)

            Text(request.title)
                .font(.system(size: 32, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(3)
                .multilineTextAlignment(.leading)

            if let episode = request.episodeLabel, !episode.isEmpty {
                Text(episode)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(Color.appGold)
            }

            Text(autoplay ? "Picking the best stream for this TV." : "\(ranked.count) streams")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white.opacity(0.58))
            Spacer(minLength: 10)
        }
        .frame(width: 400, alignment: .leading)
        .padding(.top, 4)
        .focusSection()
    }

    private var rightPanel: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Streams")
                    .font(.system(size: 40, weight: .heavy))
                    .foregroundStyle(.white)
                Text(request.fullTitle)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(2)

                if loading {
                    HStack(spacing: 14) {
                        ProgressView()
                        Text(autoplay ? "Choosing the best stream…" : "Loading streams…")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white.opacity(0.82))
                    }
                    .padding(.top, 24)
                }

                if let errorText = errorText, !errorText.isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(errorText)
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(.white.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)
                        FocusPillButton(kind: .primary) {
                            Text("Back to details")
                                .font(.system(size: 19, weight: .bold))
                        } action: {
                            dismiss()
                        }
                    }
                    .padding(22)
                    .frame(maxWidth: 800, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.065)))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    .padding(.top, 8)
                    .focusSection()
                }

                if let notice = notice, !notice.isEmpty {
                    Text(notice)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.appGold)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.appGold.opacity(0.12)))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.appGold.opacity(0.24), lineWidth: 1))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let best = best, !loading {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Best fit for this TV")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(Color.appPurpleLight)
                        BestFitCard(best: best, focusNamespace: listScope) {
                            play(best)
                        }
                    }
                    .padding(.bottom, 4)
                    .focusSection()
                }

                if !ranked.isEmpty && !loading {
                    LazyVStack(spacing: 10) {
                        ForEach(ranked) { item in
                            StreamRow(
                                item: item,
                                defaultFocusNamespace: (best == nil && item.id == ranked.first?.id) ? listScope : nil
                            ) {
                                play(item)
                            }
                        }
                    }
                    .focusSection()
                }
            }
            .padding(.leading, 30)
            .padding(.trailing, 24)
            .padding(.top, 26)
            .padding(.bottom, 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 24).fill(Color.appBackgroundRaised.opacity(0.62)))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.10), lineWidth: 1))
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

struct BestFitCard: View {
    let best: RankedStream
    let focusNamespace: Namespace.ID
    let action: () -> Void
    @FocusState private var bestFocused: Bool

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 9) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .bold))
                        Text("Play best stream")
                            .font(.system(size: 22, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    Text(best.summary)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                    Text(best.facts)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white.opacity(0.60))
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(
                            LinearGradient(
                                colors: [Color.appPurple.opacity(focused ? 0.56 : 0.40), Color.appBackgroundRaised.opacity(0.78)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(focused ? Color.white.opacity(0.92) : Color.appPurpleLight.opacity(0.55), lineWidth: focused ? 3 : 1)
                )
                .scaleEffect(focused ? 1.025 : 1.0)
                .animation(.spring(response: 0.24, dampingFraction: 0.86), value: focused)
            }
        }
        .buttonStyle(.selfFocus)
        .focused($bestFocused)
        .prefersDefaultFocus(true, in: focusNamespace)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                bestFocused = true
            }
        }
    }
}

struct StreamRow: View {
    let item: RankedStream
    let defaultFocusNamespace: Namespace.ID?
    let action: () -> Void

    private var addonTitle: String {
        return item.stream.name.replacingOccurrences(of: "\n", with: "  ·  ")
    }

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
        Button(action: action) {
            FocusReader { focused in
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
                                .foregroundStyle(Color.appInk)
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
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.50))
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
                    RoundedRectangle(cornerRadius: 14)
                        .fill(focused ? Color.appPurple.opacity(0.44) : Color.white.opacity(0.065))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(focused ? Color.appPurpleLight : Color.white.opacity(0.06), lineWidth: focused ? 2 : 1)
                )
                .scaleEffect(focused ? 1.01 : 1.0)
                .animation(.spring(response: 0.24, dampingFraction: 0.86), value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}
