import SwiftUI

extension LiveChannel {
    var streamSource: StreamSource {
        return StreamSource(
            addonName: "iptv-org",
            name: name,
            title: group,
            url: url,
            infoHash: nil,
            fileIdx: nil,
            filename: nil,
            subtitles: []
        )
    }

    var initials: String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "-" }).prefix(3)
        let letters = words.compactMap { $0.first }.map(String.init).joined()
        return letters.isEmpty ? "TV" : letters.uppercased()
    }
}

struct LiveView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let isSports: Bool

    @State private var playing: LiveChannel?
    @State private var pendingChannel: LiveChannel?
    @State private var guideOpen = false

    init(isSports: Bool, initialChannel: LiveChannel? = nil) {
        self.isSports = isSports
        _playing = State(initialValue: nil)
        _pendingChannel = State(initialValue: initialChannel)
    }

    private var channels: [LiveChannel] {
        return isSports ? model.sportsChannels : model.liveChannels
    }

    private var guide: TVGuide {
        return isSports ? model.sportsGuide : model.tvGuide
    }

    private var isLoading: Bool {
        return isSports ? model.isLoadingSports : model.isLoadingLive
    }

    private var guideIsLoading: Bool {
        return isSports ? model.sportsGuideLoading : model.guideLoading
    }

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            RadialGradient(
                colors: [Color.appPurple.opacity(0.20), Color.clear],
                center: .topTrailing,
                startRadius: 30,
                endRadius: 950
            )
            .ignoresSafeArea()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if isLoading && channels.isEmpty {
                        HStack(spacing: 14) {
                            ProgressView()
                            Text(isSports ? "Loading sports channels…" : "Loading live channels…")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(.white.opacity(0.72))
                        }
                        .padding(.horizontal, 62)
                        .padding(.top, 20)
                    } else if channels.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("No channels are loaded yet.")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(.white)
                            Text("Check the internet connection, then reload. Live TV and Sports come from iptv-org.")
                                .font(.system(size: 18))
                                .foregroundStyle(.white.opacity(0.62))
                            FocusPillButton(kind: .primary) {
                                Label("Reload", systemImage: "arrow.clockwise")
                                    .font(.system(size: 19, weight: .bold))
                            } action: {
                                Task { await reload() }
                            }
                        }
                        .padding(.horizontal, 62)
                        .padding(.top, 10)
                        .focusSection()
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 330, maximum: 350), spacing: 20)], alignment: .leading, spacing: 20) {
                            ForEach(channels) { channel in
                                ChannelCard(channel: channel, guide: guide) {
                                    playing = channel
                                }
                            }
                        }
                        .padding(.horizontal, 62)
                        .padding(.bottom, 64)
                        .focusSection()
                    }
                }
            }
            .disabled(guideOpen)
            .allowsHitTesting(!guideOpen)

            if guideOpen {
                GuideView(
                    channels: channels,
                    guide: guide,
                    isLoading: guideIsLoading,
                    isSports: isSports,
                    onSelect: { channel in
                        guideOpen = false
                        playing = channel
                    },
                    onClose: { guideOpen = false }
                )
                .zIndex(10)
                .transition(.opacity)
            }
        }
        .ignoresSafeArea(.container, edges: [.leading, .trailing])
        .onExitCommand {
            if guideOpen {
                guideOpen = false
            } else {
                dismiss()
            }
        }
        .task {
            if isSports {
                await model.loadSports()
            } else {
                await model.loadLive()
            }
        }
        .task(id: pendingChannel?.id) {
            guard let pending = pendingChannel else { return }
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            playing = pending
            pendingChannel = nil
        }
        .fullScreenCover(item: $playing) { channel in
            LivePlayerScreen(
                initialChannel: channel,
                channels: channels,
                guide: guide,
                guideLoading: guideIsLoading,
                isSports: isSports
            )
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 9) {
                        Circle().fill(Color.appRed).frame(width: 10, height: 10)
                        Text(isSports ? "SPORTS" : "LIVE")
                            .font(.system(size: 17, weight: .heavy))
                            .tracking(1.6)
                        Text("·")
                        Text("\(channels.count) channels")
                            .font(.system(size: 17, weight: .medium))
                        if !isSports {
                            Text("·")
                            Text(IPTVService.countryName(model.liveCountry))
                                .font(.system(size: 17, weight: .medium))
                        }
                    }
                    .foregroundStyle(.white.opacity(0.72))

                    Text(isSports ? "SPORTS" : "ALL CHANNELS")
                        .font(.system(size: 58, weight: .heavy))
                        .foregroundStyle(.white)

                    Text(isSports ? "Sports channels from iptv-org in English-speaking countries." : "Free channels from iptv-org. Select a channel to watch. Open the TV Guide for what is on now and next.")
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.65))
                }
                Spacer()
                FocusPillButton(kind: .glass, horizontalPadding: 18, verticalPadding: 10) {
                    Label("Close", systemImage: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                } action: {
                    dismiss()
                }
            }

            HStack(spacing: 14) {
                FocusPillButton(kind: .primary) {
                    Label("TV Guide", systemImage: "calendar")
                        .font(.system(size: 19, weight: .bold))
                } action: {
                    guideOpen = true
                }
                .disabled(channels.isEmpty)

                FocusPillButton(kind: .glass) {
                    Label("Reload", systemImage: "arrow.clockwise")
                        .font(.system(size: 19, weight: .semibold))
                } action: {
                    Task { await reload() }
                }
                .disabled(isLoading)
            }
            .padding(.top, 2)
            .focusSection()
        }
        .padding(.horizontal, 62)
        .padding(.top, 34)
    }

    private func reload() async {
        if isSports {
            await model.loadSports(force: true)
        } else {
            await model.loadLive(force: true)
        }
    }
}

struct ChannelCard: View {
    let channel: LiveChannel
    let guide: TVGuide
    let action: () -> Void

    var body: some View {
        FocusableCard(cornerRadius: 16, focusedScale: 1.04, action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 13) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.white.opacity(0.08))
                        if channel.logo != nil {
                            RemoteImage(url: channel.logo, contentMode: .fit, maxPixel: 128)
                                .frame(width: 64, height: 64)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        } else {
                            Text(channel.initials)
                                .font(.system(size: 22, weight: .heavy))
                                .foregroundStyle(Color.appPurpleLight)
                        }
                    }
                    .frame(width: 64, height: 64)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(channel.name)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(channel.group.isEmpty ? "Live" : channel.group)
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }

                if let current = guide.current(for: channel) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Circle().fill(Color.appRed).frame(width: 6, height: 6)
                            Text("NOW \(AppFormat.time.string(from: current.start))")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white.opacity(0.62))
                            Text(current.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1)
                        }
                        if let next = guide.next(for: channel) {
                            Text("Next: \(next.title) · \(AppFormat.time.string(from: next.start))")
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.48))
                                .lineLimit(1)
                        }
                    }
                } else {
                    Text(guide.isEmpty ? "TV guide loads after channels" : "No TV guide data")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.4))
                }
            }
            .padding(16)
            .frame(width: 334, height: 150, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.appBackgroundRaised.opacity(0.62)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
    }
}

struct LivePlayerScreen: View {
    @Environment(\.dismiss) private var dismiss
    let channels: [LiveChannel]
    let guide: TVGuide
    let guideLoading: Bool
    let isSports: Bool
    @State private var channel: LiveChannel
    @State private var showGuide = false

    init(initialChannel: LiveChannel, channels: [LiveChannel], guide: TVGuide, guideLoading: Bool, isSports: Bool) {
        self.channels = channels
        self.guide = guide
        self.guideLoading = guideLoading
        self.isSports = isSports
        _channel = State(initialValue: initialChannel)
    }

    var body: some View {
        PlayerView(
            stream: channel.streamSource,
            title: channel.name,
            isLive: true,
            request: nil,
            onExit: { dismiss() },
            onGuide: { showGuide = true }
        )
        .id(channel.id)
        .fullScreenCover(isPresented: $showGuide) {
            GuideView(
                channels: channels,
                guide: guide,
                isLoading: guideLoading,
                isSports: isSports,
                onSelect: { selected in
                    channel = selected
                    showGuide = false
                },
                onClose: { showGuide = false }
            )
        }
    }
}
