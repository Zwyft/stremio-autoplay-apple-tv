import SwiftUI
import AVKit
import Combine

final class PlayerController: ObservableObject {
    let player = AVPlayer()

    @Published var subtitlesOn = false
    @Published var subtitleLabel = "Subtitles: Off"
    @Published var subtitleMessage: String?
    @Published var currentCue: String?
    @Published var errorMessage: String?

    private var timeObserver: Any?
    private var statusCancellable: AnyCancellable?
    private var failedObserver: NSObjectProtocol?
    private var cues: [SubtitleCue] = []
    private var didLoad = false

    func load(stream: StreamSource, isLive: Bool) {
        guard !didLoad else { return }
        guard let url = stream.url else {
            errorMessage = "This stream has no direct video link."
            return
        }
        didLoad = true
        subtitleMessage = nil
        errorMessage = nil
        let item = AVPlayerItem(url: url)
        player.automaticallyWaitsToMinimizeStalling = true
        player.replaceCurrentItem(with: item)

        statusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self = self else { return }
                if status == .failed {
                    let detail = item.error?.localizedDescription ?? "The stream did not start."
                    self.errorMessage = detail
                }
            }

        failedObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] note in
            let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            self?.errorMessage = error?.localizedDescription ?? "Playback stopped with an error."
        }

        let interval = CMTime(seconds: 0.35, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self, self.subtitlesOn else { return }
            let seconds = CMTimeGetSeconds(time)
            if seconds.isFinite {
                self.currentCue = SubtitleService.cue(at: seconds, in: self.cues)?.text
            } else {
                self.currentCue = nil
            }
        }
        player.play()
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
            let seconds = CMTimeGetSeconds(player.currentTime())
            if seconds.isFinite {
                currentCue = SubtitleService.cue(at: seconds, in: cues)?.text
            }
        } catch {
            subtitlesOn = false
            subtitleLabel = "Subtitles: Off"
            currentCue = nil
            subtitleMessage = "Could not load English subtitles."
        }
    }

    func stop() {
        player.pause()
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
            timeObserver = nil
        }
        statusCancellable?.cancel()
        statusCancellable = nil
        if let observer = failedObserver {
            NotificationCenter.default.removeObserver(observer)
            failedObserver = nil
        }
        player.replaceCurrentItem(with: nil)
        didLoad = false
        currentCue = nil
    }
}

struct PlayerSurface: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
    }
}

struct PlayerView: View {
    @EnvironmentObject var model: AppModel
    let stream: StreamSource
    let title: String
    let isLive: Bool
    let request: PlayRequest?
    let onExit: () -> Void
    var onGuide: (() -> Void)? = nil

    @StateObject private var controller = PlayerController()
    @State private var subtitleTracks: [SubtitleTrack] = []
    @State private var loadingSubtitles = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerSurface(player: controller.player)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    PlayerControlButton(action: { onExit() }) {
                        Label("Back", systemImage: "chevron.left")
                    }

                    HStack(spacing: 8) {
                        if isLive {
                            Circle().fill(Color.appRed).frame(width: 10, height: 10)
                            Text("LIVE")
                                .font(.system(size: 15, weight: .heavy))
                                .tracking(1.2)
                        }
                        Text(title)
                            .font(.system(size: 20, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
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
                .padding(.horizontal, 38)
                .padding(.top, 26)

                if let message = controller.subtitleMessage {
                    Text(message)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                        .padding(.top, 10)
                }

                Spacer()

                if let cue = controller.currentCue, controller.subtitlesOn {
                    Text(cue)
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.68)))
                        .padding(.horizontal, 90)
                        .padding(.bottom, 70)
                        .allowsHitTesting(false)
                }
            }

            if let error = controller.errorMessage {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(Color.appGold)
                    Text("Cannot play this stream")
                        .font(.system(size: 34, weight: .bold))
                    Text(error)
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 760)
                    HStack(spacing: 16) {
                        PlayerControlButton(prominent: true, action: { onExit() }) {
                            Text("Back")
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
        }
        .onAppear {
            controller.load(stream: stream, isLive: isLive)
        }
        .onDisappear {
            controller.stop()
        }
        .onExitCommand {
            onExit()
        }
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
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(
                            Capsule().fill(
                                prominent ? Color.appPurple.opacity(focused ? 0.95 : 0.80) : (tint ?? Color.black.opacity(0.58)).opacity(focused ? 0.95 : 0.80)
                            )
                        )
                        .overlay(
                            Capsule().stroke(focused ? Color.appPurpleLight : Color.white.opacity(0.18), lineWidth: focused ? 2.5 : 1)
                        )
                        .scaleEffect(focused ? 1.06 : 1.0)
                        .animation(.spring(response: 0.22, dampingFraction: 0.86), value: focused)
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
