import SwiftUI
import UIKit
import AVFAudio
import Observation
import VLCKit

@MainActor
@Observable
final class PlayerController: NSObject, VLCMediaPlayerDelegate {
    let player = VLCMediaPlayer()

    var subtitlesOn = false
    var subtitleLabel = "Subtitles: Off"
    var subtitleMessage: String?
    var currentCue: String?
    var errorMessage: String?
    var isPlaying = false
    var didEnd = false
    var isBuffering = true
    var currentSeconds: Double = 0
    var durationSeconds: Double = 0

    @ObservationIgnored private var cues: [SubtitleCue] = []
    @ObservationIgnored private var didLoad = false
    @ObservationIgnored private var didStart = false
    @ObservationIgnored private var didReportPlayback = false
    @ObservationIgnored private var didDisableVLCSubtitles = false
    @ObservationIgnored private var isStopping = false
    @ObservationIgnored private var didReportFailure = false
    @ObservationIgnored private var isVLCBuffering = false
    @ObservationIgnored private var live = false
    @ObservationIgnored var onFailure: ((String, Double) -> Void)?
    @ObservationIgnored private var pendingStream: StreamSource?
    @ObservationIgnored private var pendingStartSeek: Double?
    @ObservationIgnored private var didRequestStartSeek = false
    @ObservationIgnored private weak var drawable: UIView?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var stallWatchdog: Task<Void, Never>?

    override init() {
        super.init()
        player.delegate = self
    }

    func attach(_ view: UIView) {
        drawable = view
        player.drawable = view
        startIfReady()
    }

    func load(stream: StreamSource, isLive: Bool, startSeconds: Double = 0) {
        guard !didLoad else { return }
        guard stream.isDirect, stream.url != nil else {
            errorMessage = "This stream has no direct video link."
            return
        }
        let resume = isLive ? 0 : PlaybackResume.clamped(startSeconds)
        didLoad = true
        isStopping = false
        didReportFailure = false
        didReportPlayback = false
        live = isLive
        pendingStream = stream
        pendingStartSeek = resume > 0 ? resume : nil
        didRequestStartSeek = false
        currentSeconds = resume
        durationSeconds = 0
        subtitleMessage = nil
        errorMessage = nil
        didEnd = false
        isBuffering = true
        startIfReady()
    }

    private func startIfReady() {
        guard didLoad, !didStart, drawable != nil, let stream = pendingStream, let url = stream.url else { return }
        didStart = true
        let media = VLCMedia(url: url)
        // VLCKit handles MKV, H.264, HEVC, AC3, DTS and TrueHD, and HLS live streams.
        // A 2.5 second network buffer keeps 1080p playback smooth on Wi-Fi.
        media.addOption(":network-caching=\(live ? 1500 : 2500)")
        media.addOption(":live-caching=1500")
        media.addOption(":no-video-title-show")
        media.addOption(":no-sub-autodetect-file")
        player.media = media
        player.play()
        armWatchdog()
    }

    private func armWatchdog() {
        watchdog?.cancel()
        let seconds: UInt64 = live ? 30 : 25
        watchdog = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.watchdogFired()
        }
    }

    private func watchdogFired() {
        guard !isStopping, errorMessage == nil, !didReportPlayback else { return }
        reportFailure(live
            ? "This channel is taking too long to start. Pick another channel or try a different link."
            : "This stream is taking too long to start. Pick another stream or try a different link.")
    }

    private func cancelWatchdog() {
        watchdog?.cancel()
        watchdog = nil
    }

    private func armStallWatchdog() {
        guard stallWatchdog == nil else { return }
        stallWatchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.stallWatchdogFired()
        }
    }

    private func cancelStallWatchdog() {
        stallWatchdog?.cancel()
        stallWatchdog = nil
    }

    private func stallWatchdogFired() {
        stallWatchdog = nil
        guard !isStopping, errorMessage == nil, didReportPlayback, isVLCBuffering else { return }
        reportFailure(live
            ? "This channel stopped sending video. Pick another channel or try a different link."
            : "This stream stopped sending video. Pick another stream or try a different link.")
    }

    private func applyPendingStartSeekIfNeeded() {
        guard let target = pendingStartSeek, player.isPlaying, player.isSeekable else { return }
        pendingStartSeek = nil
        didRequestStartSeek = true
        player.time = VLCTime(int: PlaybackResume.milliseconds(for: target))
        currentSeconds = target
    }

    private func reportFailure(_ message: String) {
        guard !isStopping, !didReportFailure else { return }
        didReportFailure = true
        cancelWatchdog()
        cancelStallWatchdog()
        isBuffering = false
        isPlaying = false
        errorMessage = message
        onFailure?(message, currentSeconds)
    }

    func togglePlayPause() {
        if player.isPlaying {
            player.pause()
        } else {
            player.play()
        }
    }

    private func updateTime() {
        applyPendingStartSeekIfNeeded()
        let milliseconds = Double(player.time.value?.doubleValue ?? 0)
        var seconds = max(0, milliseconds / 1000)
        if didRequestStartSeek {
            if seconds > 0 {
                didRequestStartSeek = false
            } else if currentSeconds > 0 {
                // Keep the resume time until VLC reports the seek result.
                seconds = currentSeconds
            }
        }
        // VLC reports time many times each second. Update the progress bar at 4 Hz
        // so the player view does not redraw on every VLC callback.
        if abs(seconds - currentSeconds) >= 0.25 || (seconds == 0 && currentSeconds != 0) {
            currentSeconds = seconds
        }
        let total = Double(player.media?.length.value?.doubleValue ?? 0) / 1000
        if total > 0 && abs(total - durationSeconds) >= 0.5 {
            durationSeconds = total
        }
        if player.isPlaying {
            if !didReportPlayback {
                didReportPlayback = true
                cancelWatchdog()
            }
            isVLCBuffering = false
            cancelStallWatchdog()
            if !isPlaying { isPlaying = true }
            if isBuffering { isBuffering = false }
        }
        guard subtitlesOn else {
            if currentCue != nil { currentCue = nil }
            return
        }
        let cue = SubtitleService.cue(at: seconds, in: cues)?.text
        if cue != currentCue { currentCue = cue }
    }

    private func handleState() {
        guard !isStopping else { return }
        switch player.state {
        case .opening:
            isVLCBuffering = true
            if !player.isPlaying { isBuffering = true }
        case .buffering:
            isVLCBuffering = true
            isBuffering = true
            if didReportPlayback {
                armStallWatchdog()
            }
        case .playing:
            didReportPlayback = true
            isVLCBuffering = false
            cancelWatchdog()
            cancelStallWatchdog()
            isBuffering = false
            isPlaying = true
            didEnd = false
            errorMessage = nil
            if !didDisableVLCSubtitles {
                player.currentVideoSubTitleIndex = -1
                didDisableVLCSubtitles = true
            }
            applyPendingStartSeekIfNeeded()
        case .paused:
            isVLCBuffering = false
            cancelStallWatchdog()
            isBuffering = false
            isPlaying = false
        case .ended:
            didReportPlayback = true
            isVLCBuffering = false
            cancelWatchdog()
            cancelStallWatchdog()
            isBuffering = false
            isPlaying = false
            didEnd = true
        case .error:
            reportFailure(live
                ? "This channel could not be played. Pick another channel or try a different link."
                : "This stream could not be played. Pick another stream or try a different link.")
        case .stopped:
            isVLCBuffering = false
            cancelStallWatchdog()
            isBuffering = false
            isPlaying = false
            if didStart && !didReportPlayback && errorMessage == nil {
                reportFailure(live
                    ? "This channel stopped before it could play. Pick another channel or try a different link."
                    : "This stream stopped before it could play. Pick another stream or try a different link.")
            }
        case .esAdded:
            player.currentVideoSubTitleIndex = -1
        @unknown default:
            break
        }
    }

    @objc func mediaPlayerStateChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.handleState()
        }
    }

    @objc func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.updateTime()
        }
    }

    func enableSubtitles(tracks: [SubtitleTrack]) async {
        if subtitlesOn {
            subtitlesOn = false
            currentCue = nil
            subtitleLabel = "Subtitles: Off"
            subtitleMessage = nil
            return
        }
        guard let first = tracks.first else {
            subtitleLabel = "Subtitles: Off"
            subtitleMessage = "No English subtitles were found for this video."
            return
        }
        subtitleMessage = nil
        subtitleLabel = "Subtitles: loading…"
        do {
            let loaded = try await SubtitleService.loadCues(from: first.url)
            guard !loaded.isEmpty else {
                subtitleLabel = "Subtitles: Off"
                subtitleMessage = "The English subtitle file was empty or could not be read."
                return
            }
            cues = loaded
            subtitlesOn = true
            subtitleLabel = "Subtitles: English"
            let seconds = Double(player.time.value?.doubleValue ?? 0) / 1000
            currentCue = SubtitleService.cue(at: seconds, in: cues)?.text
        } catch {
            subtitlesOn = false
            subtitleLabel = "Subtitles: Off"
            currentCue = nil
            subtitleMessage = "Could not load English subtitles."
        }
    }

    func stop() {
        isStopping = true
        cancelWatchdog()
        cancelStallWatchdog()
        isVLCBuffering = false
        player.stop()
        player.drawable = nil
        player.media = nil
        pendingStream = nil
        pendingStartSeek = nil
        didRequestStartSeek = false
        didLoad = false
        didStart = false
        didReportPlayback = false
        didDisableVLCSubtitles = false
        currentCue = nil
        isPlaying = false
        didEnd = false
        isBuffering = false
    }
}

struct VLCVideoSurface: UIViewRepresentable {
    let controller: PlayerController

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        controller.attach(view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// Shows the time bar in its own view so the 4 Hz time updates redraw only
/// this strip, not the player controls around it.
private struct PlayerProgressView: View {
    let controller: PlayerController
    var nearEndLeadSeconds: Double = 20
    var onNearEnd: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.24))
                    Capsule().fill(Color.appPurpleLight)
                        .frame(width: max(6, geo.size.width * progressFraction))
                }
            }
            .frame(height: 6)
            HStack {
                Text(formatTime(controller.currentSeconds))
                Spacer()
                Text(controller.isPlaying ? "Playing" : "Paused")
                Spacer()
                Text(formatTime(controller.durationSeconds))
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white.opacity(0.82))
            .monospacedDigit()
        }
        .onChange(of: controller.currentSeconds) { _, current in
            guard let onNearEnd, controller.errorMessage == nil else { return }
            let remaining = controller.durationSeconds - current
            if remaining > 0, remaining <= nearEndLeadSeconds {
                onNearEnd()
            }
        }
    }

    private var progressFraction: Double {
        guard controller.durationSeconds > 0 else { return 0 }
        return max(0, min(1, controller.currentSeconds / controller.durationSeconds))
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }
}

struct PlayerView: View {
    @Environment(AppModel.self) private var model
    let stream: StreamSource
    let title: String
    let isLive: Bool
    let request: PlayRequest?
    let onExit: () -> Void
    var onGuide: (() -> Void)? = nil
    var onFailure: ((String, Double) -> Void)? = nil
    var nextEpisodeLabel: String? = nil
    var onNextEpisode: (() -> Void)? = nil
    var nextEpisodeAutoStarts = true
    var startSeconds: Double = 0

    @State private var controller = PlayerController()
    @State private var subtitleTracks: [SubtitleTrack] = []
    @State private var loadingSubtitles = false
    @State private var upNextScheduled = false
    @State private var upNextCountdown: Int?
    @State private var upNextTask: Task<Void, Never>?

    private let upNextLeadSeconds: Double = 10
    private let upNextCountdownSeconds = 10

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VLCVideoSurface(controller: controller)
                .ignoresSafeArea()

            if controller.isBuffering && !controller.isPlaying && controller.errorMessage == nil {
                VStack(spacing: 14) {
                    ProgressView()
                        .scaleEffect(1.3)
                    Text(isLive ? "Starting the channel…" : "Starting the stream…")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 22)
                .background(RoundedRectangle(cornerRadius: 18).fill(Color.black.opacity(0.55)))
            }

            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 14) {
                    PlayerControlButton(action: { onExit() }) {
                        Label("Back", systemImage: "chevron.left")
                    }

                    HStack(spacing: 8) {
                        if isLive {
                            Circle().fill(Color.appRed).frame(width: 10, height: 10)
                            Text("LIVE")
                                .font(.system(size: 16, weight: .heavy))
                                .tracking(1.2)
                        }
                        Text(title)
                            .font(.system(size: 22, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.62)))

                    Spacer()

                    if let onGuide = onGuide {
                        PlayerControlButton(action: onGuide) {
                            Label("TV Guide", systemImage: "calendar")
                        }
                    }

                    if !isLive {
                        PlayerControlButton(tint: controller.subtitlesOn ? Color.appPurple : nil) {
                            Task { await toggleSubtitles() }
                        } label: {
                            Label(subtitleButtonTitle, systemImage: "captions.bubble")
                        }
                        .disabled(loadingSubtitles)
                    }
                }
                .padding(.horizontal, 52)
                .padding(.top, 26)

                if let message = controller.subtitleMessage {
                    Text(message)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                        .padding(.top, 10)
                }

                Spacer()

                if let cue = controller.currentCue, controller.subtitlesOn {
                    Text(cue)
                        .font(.system(size: 38, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.68)))
                        .padding(.horizontal, 90)
                        .padding(.bottom, 70)
                        .allowsHitTesting(false)
                }

                if controller.errorMessage == nil && !isLive {
                    PlayerProgressView(
                        controller: controller,
                        nearEndLeadSeconds: upNextLeadSeconds,
                        onNearEnd: (nextEpisodeLabel != nil && onNextEpisode != nil) ? { scheduleUpNext() } : nil
                    )
                    .padding(.horizontal, 52)
                    .padding(.bottom, 26)
                    .allowsHitTesting(false)
                }
            }

            if let error = controller.errorMessage {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(Color.appGold)
                    Text(isLive ? "Cannot play this channel" : "Cannot play this stream")
                        .font(.system(size: 36, weight: .bold))
                    Text(error)
                        .font(.system(size: 21))
                        .foregroundStyle(.white.opacity(0.78))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 760)
                    HStack(spacing: 16) {
                        PlayerControlButton(prominent: true, action: { onExit() }) {
                            Text(isLive ? "Back to channels" : "Back to streams")
                        }
                        if isLive, let onGuide = onGuide {
                            PlayerControlButton(action: onGuide) {
                                Text("TV Guide")
                            }
                        }
                    }
                }
                .padding(40)
                .background(RoundedRectangle(cornerRadius: 20).fill(Color.black.opacity(0.9)))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.12), lineWidth: 1))
                .padding(40)
            }

            if let seconds = upNextCountdown, let label = nextEpisodeLabel, controller.errorMessage == nil {
                upNextCard(label: label, seconds: seconds)
                    .transition(.opacity)
            }
        }
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            controller.onFailure = onFailure
            controller.load(stream: stream, isLive: isLive, startSeconds: startSeconds)
        }
        .onDisappear {
            upNextTask?.cancel()
            upNextTask = nil
            controller.stop()
        }
        .onExitCommand {
            if upNextCountdown != nil {
                cancelUpNext()
            } else {
                onExit()
            }
        }
        .onPlayPauseCommand {
            controller.togglePlayPause()
        }
        .onChange(of: controller.didEnd) { _, ended in
            guard ended else { return }
            if upNextCountdown != nil {
                finishUpNextNow()
            } else {
                // If the stream ends before the near-end card starts, go to the next episode now.
                scheduleUpNext()
            }
        }
    }

    private func upNextCard(label: String, seconds: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("UP NEXT")
                .font(.system(size: 15, weight: .heavy))
                .tracking(1.6)
                .foregroundStyle(Color.appGoldBright)
            Text(label)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(upNextCountdownText(seconds))
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white.opacity(0.84))
                .monospacedDigit()
            Text("Press Menu to cancel")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(width: 380, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.black.opacity(0.82)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.16), lineWidth: 1))
        .padding(.trailing, 52)
        .padding(.bottom, 104)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .allowsHitTesting(false)
    }

    private func scheduleUpNext() {
        guard !upNextScheduled, nextEpisodeLabel != nil, onNextEpisode != nil else { return }
        upNextScheduled = true
        withAnimation(.easeOut(duration: 0.2)) {
            upNextCountdown = upNextCountdownSeconds
        }
        upNextTask?.cancel()
        upNextTask = Task { @MainActor in
            while let remaining = upNextCountdown, remaining > 0 {
                if controller.didEnd { break }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                if controller.didEnd { break }
                // Hold the countdown while paused or buffering.
                if controller.isBuffering || !controller.isPlaying { continue }
                upNextCountdown = remaining - 1
            }
            guard !Task.isCancelled else { return }
            upNextTask = nil
            guard controller.errorMessage == nil else { return }
            onNextEpisode?()
        }
    }

    private func cancelUpNext() {
        upNextTask?.cancel()
        upNextTask = nil
        withAnimation(.easeOut(duration: 0.2)) {
            upNextCountdown = nil
        }
    }

    private func finishUpNextNow() {
        guard nextEpisodeLabel != nil, onNextEpisode != nil, controller.errorMessage == nil else { return }
        upNextTask?.cancel()
        upNextTask = nil
        withAnimation(.easeOut(duration: 0.2)) {
            upNextCountdown = nil
        }
        onNextEpisode?()
    }

    private func upNextCountdownText(_ seconds: Int) -> String {
        if seconds > 0 {
            return nextEpisodeAutoStarts ? "Starts in \(seconds)" : "Next in \(seconds)"
        }
        return nextEpisodeAutoStarts ? "Starting…" : "Opening streams…"
    }

    private var subtitleButtonTitle: String {
        if loadingSubtitles { return "Subtitles: loading…" }
        return controller.subtitleLabel
    }

    private struct PlayerControlButton<Label: View>: View {
        var prominent: Bool = false
        var tint: Color? = nil
        let action: () -> Void
        let label: () -> Label

        init(prominent: Bool = false, tint: Color? = nil, action: @escaping () -> Void, @ViewBuilder label: @escaping () -> Label) {
            self.prominent = prominent
            self.tint = tint
            self.action = action
            self.label = label
        }

        var body: some View {
            Button(action: action) {
                FocusReader { focused in
                    label()
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(
                            Capsule().fill(
                                prominent ? Color.appPurple.opacity(focused ? 0.95 : 0.80) : (tint ?? Color.black.opacity(0.58)).opacity(focused ? 0.95 : 0.80)
                            )
                        )
                        .overlay(
                            Capsule().stroke(focused ? Color.appPurpleLight : Color.white.opacity(0.18), lineWidth: focused ? 2.5 : 1)
                        )
                        .scaleEffect(focused ? 1.06 : 1.0)
                        .animation(.focus, value: focused)
                }
            }
            .buttonStyle(.selfFocus)
        }
    }

    private func toggleSubtitles() async {
        if controller.subtitlesOn {
            await controller.enableSubtitles(tracks: [])
            return
        }
        guard let request = request else {
            await controller.enableSubtitles(tracks: [])
            return
        }
        loadingSubtitles = true
        if subtitleTracks.isEmpty {
            subtitleTracks = await model.subtitleTracks(for: request, stream: stream)
        }
        await controller.enableSubtitles(tracks: subtitleTracks)
        loadingSubtitles = false
    }
}
