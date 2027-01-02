import SwiftUI

struct GuideView: View {
    let channels: [LiveChannel]
    let guide: TVGuide
    let isLoading: Bool
    let isSports: Bool
    let onSelect: (LiveChannel) -> Void
    let onClose: () -> Void

    @State private var now = Date()
    @State private var didRequestInitialFocus = false
    @FocusState private var closeFocused: Bool
    @Namespace private var guideScope

    private let channelColumnWidth: CGFloat = 260
    private let pointsPerMinute: CGFloat = 4.0

    private var orderedChannels: [LiveChannel] {
        let withGuide = channels.filter { !guide.programs(for: $0).isEmpty }
        let withoutGuide = channels.filter { guide.programs(for: $0).isEmpty }
        return withGuide + withoutGuide
    }

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(isSports ? "SPORTS TV GUIDE" : "TV GUIDE")
                            .font(.system(size: 46, weight: .heavy))
                        Text(isSports ? "Sports channels from iptv-org. Guide data shows when the playlist lists it." : "Now and the next three hours. \(guide.programsByChannel.count) channels have guide data.")
                            .font(.system(size: 18))
                            .foregroundStyle(.white.opacity(0.62))
                    }
                    Spacer()
                    FocusPillButton(kind: .glass, horizontalPadding: 18, verticalPadding: 10, defaultFocusNamespace: guideScope, focusBinding: $closeFocused) {
                        Label("Close", systemImage: "xmark")
                            .font(.system(size: 17, weight: .semibold))
                    } action: {
                        onClose()
                    }
                }
                .focusSection()

                timeHeader

                if isLoading {
                    HStack(spacing: 14) {
                        ProgressView()
                        Text("Loading TV guide…")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .padding(.top, 24)
                } else if guide.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("No TV guide data for these channels.")
                            .font(.system(size: 26, weight: .bold))
                        Text("You can still watch every channel. Close the guide and pick a channel from the grid.")
                            .font(.system(size: 19))
                            .foregroundStyle(.white.opacity(0.62))
                    }
                    .padding(.top, 24)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 8) {
                            ForEach(orderedChannels) { channel in
                                GuideRow(
                                    channel: channel,
                                    guide: guide,
                                    now: now,
                                    channelColumnWidth: channelColumnWidth,
                                    pointsPerMinute: pointsPerMinute
                                ) {
                                    onSelect(channel)
                                }
                            }
                        }
                        .padding(.bottom, 40)
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 30)
        }
        .focusScope(guideScope)
        .onExitCommand {
            onClose()
        }
        .onAppear {
            guard !didRequestInitialFocus else { return }
            didRequestInitialFocus = true
            DispatchQueue.main.async {
                closeFocused = true
            }
        }
    }

    private var timeHeader: some View {
        HStack(spacing: 0) {
            Text("CHANNEL")
                .font(.system(size: 14, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: channelColumnWidth, alignment: .leading)
            Text("NOW")
                .frame(width: 240, alignment: .leading)
            Text("+1 HOUR")
                .frame(width: 240, alignment: .leading)
            Text("+2 HOURS")
                .frame(width: 240, alignment: .leading)
            Text("+3 HOURS")
                .frame(width: 100, alignment: .leading)
        }
        .font(.system(size: 14, weight: .bold))
        .tracking(1.0)
        .foregroundStyle(.white.opacity(0.5))
        .padding(.bottom, 4)
        .overlay(Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1), alignment: .bottom)
    }
}

struct GuideRow: View {
    let channel: LiveChannel
    let guide: TVGuide
    let now: Date
    let channelColumnWidth: CGFloat
    let pointsPerMinute: CGFloat
    let onSelect: () -> Void

    private var programs: [EPGProgram] {
        let end = now.addingTimeInterval(3 * 3600)
        return guide.programs(for: channel).filter { $0.stop > now && $0.start < end }
    }

    var body: some View {
        HStack(spacing: 0) {
            GuideChannelButton(channel: channel, action: onSelect)
                .frame(width: channelColumnWidth - 10, height: 64)
                .padding(.trailing, 10)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if programs.isEmpty {
                        Text("No TV guide data")
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.4))
                            .frame(width: 320, height: 64, alignment: .leading)
                    } else {
                        ForEach(programs) { program in
                            GuideProgramButton(program: program, now: now, pointsPerMinute: pointsPerMinute, action: onSelect)
                        }
                    }
                }
            }
        }
        .frame(height: 66)
    }
}

struct GuideChannelButton: View {
    let channel: LiveChannel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08))
                        if channel.logo != nil {
                            RemoteImage(url: channel.logo, contentMode: .fit, maxPixel: 128)
                                .frame(width: 42, height: 42)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } else {
                            Text(channel.initials)
                                .font(.system(size: 15, weight: .heavy))
                                .foregroundStyle(Color.appPurpleLight)
                        }
                    }
                    .frame(width: 42, height: 42)
                    Text(channel.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(focused ? Color.appPurple.opacity(0.42) : Color.white.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(focused ? Color.appPurpleLight : Color.clear, lineWidth: 2)
                )
                .scaleEffect(focused ? 1.03 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct GuideProgramButton: View {
    let program: EPGProgram
    let now: Date
    let pointsPerMinute: CGFloat
    let action: () -> Void

    private var width: CGFloat {
        let windowEnd = now.addingTimeInterval(3 * 3600)
        let overlapStart = max(program.start, now)
        let overlapEnd = min(program.stop, windowEnd)
        let minutes = max(1, overlapEnd.timeIntervalSince(overlapStart) / 60)
        return max(110, CGFloat(minutes) * pointsPerMinute)
    }

    var body: some View {
        let current = program.isCurrent(at: now)
        Button(action: action) {
            FocusReader { focused in
                VStack(alignment: .leading, spacing: 5) {
                    Text(program.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text("\(AppFormat.time.string(from: program.start)) – \(AppFormat.time.string(from: program.stop))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(width: width, height: 64, alignment: .topLeading)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(focused ? Color.appPurple.opacity(0.5) : (current ? Color.appPurple.opacity(0.2) : Color.white.opacity(0.06)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(
                            focused ? Color.appPurpleLight : (current ? Color.appPurpleLight.opacity(0.85) : Color.white.opacity(0.07)),
                            lineWidth: current || focused ? 2 : 1
                        )
                )
                .scaleEffect(focused ? 1.03 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}
