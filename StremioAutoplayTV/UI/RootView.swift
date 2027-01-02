import SwiftUI
import UIKit

enum AppTab: String, CaseIterable, Identifiable {
    case discover = "Discover"
    case home = "Home"
    case library = "Library"

    var id: String { rawValue }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            if model.isBootstrapping {
                VStack(spacing: 18) {
                    ProgressView()
                    Text("Loading Stremio Autoplay")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
            } else if !model.canEnterApp {
                SignInView()
            } else {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-showSignIn") {
                    SignInView()
                } else if ProcessInfo.processInfo.arguments.contains("-showPlayer") {
                    PlayerSmokeHarness()
                } else if ProcessInfo.processInfo.arguments.contains("-showDetail") {
                    DetailSmokeHarness()
                } else if ProcessInfo.processInfo.arguments.contains("-showStreams") {
                    StreamsSmokeHarness()
                } else {
                    MainTabsView()
                }
                #else
                MainTabsView()
                #endif
            }
        }
        .ignoresSafeArea(.container, edges: [.leading, .trailing])
        .task {
            await model.start()
        }
    }
}

#if DEBUG
struct PlayerSmokeHarness: View {
    private let stream = StreamSource(
        addonName: "Smoke Test",
        name: "Smoke Test",
        title: "VLC player check",
        url: URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8"),
        infoHash: nil,
        fileIdx: nil,
        filename: nil,
        subtitles: []
    )

    var body: some View {
        PlayerView(stream: stream, title: "VLC Player Smoke Test", isLive: false, request: nil, onExit: {})
    }
}

struct DetailSmokeHarness: View {
    private let item = CatalogItem(
        id: "tt0111161",
        type: "movie",
        name: "The Shawshank Redemption",
        poster: "https://images.metahub.space/poster/medium/tt0111161/img",
        background: "https://images.metahub.space/background/medium/tt0111161/img",
        logo: "https://images.metahub.space/logo/medium/tt0111161/img",
        description: "Over the course of several years, two convicts form a friendship, seeking consolation and, eventually, redemption through basic compassion.",
        releaseInfo: "1994",
        imdbRating: "9.3",
        runtime: "2h 22min",
        cast: ["Tim Robbins", "Morgan Freeman", "Bob Gunton", "William Sadler"],
        genres: ["Drama"],
        videos: []
    )

    var body: some View {
        DetailView(item: item, autoPlay: false)
    }
}

struct StreamsSmokeHarness: View {
    private let request = PlayRequest(
        type: "movie",
        metaId: "tt0111161",
        videoId: "tt0111161",
        title: "The Shawshank Redemption",
        episodeLabel: nil,
        runtimeMinutes: 142,
        poster: "https://images.metahub.space/poster/medium/tt0111161/img",
        background: "https://images.metahub.space/background/medium/tt0111161/img"
    )

    var body: some View {
        StreamsView(request: request, autoplay: false)
    }
}

enum StreamSmokeData {
    static let ranked: [RankedStream] = {
        func source(_ name: String, _ title: String, direct: Bool) -> StreamSource {
            StreamSource(
                addonName: "Smoke Test",
                name: name,
                title: title,
                url: direct ? URL(string: "https://example.com/video.mkv") : nil,
                infoHash: direct ? nil : "abc123",
                fileIdx: nil,
                filename: nil,
                subtitles: []
            )
        }
        func ranked(_ stream: StreamSource, eligible: Bool, playable: Bool, summary: String, facts: String, meta: String, warning: String? = nil) -> RankedStream {
            RankedStream(stream: stream, score: eligible ? 400 : -9999, eligible: eligible, playable: playable, resolution: 1080, needMbps: 8, capMbps: 12, summary: summary, facts: facts, meta: meta, warning: warning)
        }
        return [
            ranked(source("Torrentio PM\n1080p", "Jumanji.Open.World.2026.1080p.WEB.h264-ETHEL\nreadme/readme.mkv", direct: true), eligible: true, playable: true, summary: "1080p  ·  1.9 GB  ·  Direct", facts: "127  ·  1.91 GB", meta: "TorrentGalaxy  ·  Direct"),
            ranked(source("Torrentio PM\n1080p", "Jumanji.Open.World.2026.1080p.WEB.h264-CAKES\nreadme/readme.mkv", direct: true), eligible: true, playable: true, summary: "1080p  ·  1.4 GB  ·  Direct", facts: "84  ·  1.38 GB", meta: "TorrentGalaxy  ·  Direct"),
            ranked(source("Torrentio PM\n1080p", "Jumanji.Open.World.2026.1080p.HDR.H264", direct: true), eligible: false, playable: true, summary: "1080p  ·  HDR  ·  2.1 GB", facts: "61  ·  2.1 GB", meta: "RARBG  ·  Direct", warning: "HDR; this TV has no HDR"),
            ranked(source("Torrentio PM\n1080p", "Jumanji.Open.World.2026.HC.1080p.CAM.x264-DKS", direct: false), eligible: false, playable: false, summary: "1080p  ·  6.17 GB", facts: "676  ·  6.17 GB", meta: "TorrentGalaxy", warning: "Torrent only; needs a debrid addon"),
            ranked(source("AIOMetadata | ElfHosted\n1080p", "Jumanji.Open.World.2026.1080p.WEB-DL.DDP5.1.H.264", direct: true), eligible: true, playable: true, summary: "1080p  ·  H.264  ·  1.7 GB  ·  Direct", facts: "42  ·  1.7 GB", meta: "ElfHosted  ·  Direct"),
            ranked(source("NoTorrent\n1080p", "Jumanji.Open.World.2026.1080p.WEBRip.x264", direct: false), eligible: false, playable: false, summary: "1080p  ·  1.2 GB", facts: "18  ·  1.2 GB", meta: "NoTorrent", warning: "Torrent only; needs a debrid addon")
        ]
    }()
}
#endif

struct MainTabsView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: AppTab = .home
    @State private var loadedTabs: Set<AppTab> = [.home]
    @State private var showSearch = false
    @State private var showSettings = false

    /// Load a tab before it becomes visible, so the first visit does not show a
    /// blank frame while the view is created.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { tab },
            set: { newValue in
                loadedTabs.insert(newValue)
                tab = newValue
            }
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.appBackground.ignoresSafeArea()

            // Keep each tab alive after its first visit so switching keeps the
            // loaded content and scroll position.
            ZStack {
                if loadedTabs.contains(.discover) {
                    DiscoverView()
                        .opacity(tab == .discover ? 1 : 0)
                        .disabled(tab != .discover)
                        .allowsHitTesting(tab == .discover)
                        .accessibilityHidden(tab != .discover)
                }
                if loadedTabs.contains(.home) {
                    HomeView()
                        .opacity(tab == .home ? 1 : 0)
                        .disabled(tab != .home)
                        .allowsHitTesting(tab == .home)
                        .accessibilityHidden(tab != .home)
                }
                if loadedTabs.contains(.library) {
                    LibraryView()
                        .opacity(tab == .library ? 1 : 0)
                        .disabled(tab != .library)
                        .allowsHitTesting(tab == .library)
                        .accessibilityHidden(tab != .library)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            TopBar(tab: tabSelection, onSearch: { showSearch = true }, onSettings: { showSettings = true })
                .zIndex(10)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: [.top, .leading, .trailing])
        .task {
            await model.checkForUpdates()
        }
        .fullScreenCover(isPresented: $showSearch) {
            SearchView()
        }
        .fullScreenCover(isPresented: $showSettings) {
            SettingsView()
        }
        .onAppear {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-showSettings") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    showSettings = true
                }
            }
            #endif
        }
    }
}

private enum SignInMode: Hashable {
    case qr
    case email
    case token
}

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var mode: SignInMode = .qr
    @State private var email = ""
    @State private var password = ""
    @State private var token = ""
    @State private var qr = QRLoginController()
    @State private var qrRequest = 0
    @Namespace private var signInFocus

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            RadialGradient(
                colors: [Color.appPurple.opacity(0.24), Color.clear],
                center: .topLeading,
                startRadius: 30,
                endRadius: 900
            )
            .ignoresSafeArea()

            HStack(spacing: 70) {
                VStack(alignment: .leading, spacing: 22) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 34)
                            .fill(LinearGradient(colors: [Color.appPurple, Color.appPurpleLight], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 130, height: 130)
                        Image(systemName: "play.tv.fill")
                            .font(.system(size: 58, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text("Stremio Autoplay")
                        .font(.system(size: 58, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("Press Play. The best stream starts by itself.")
                        .font(.system(size: 27, weight: .medium))
                        .foregroundStyle(.white.opacity(0.76))
                    VStack(alignment: .leading, spacing: 14) {
                        FeatureLine(icon: "sparkles.tv", text: "Best English 1080p stream picked for this Apple TV")
                        FeatureLine(icon: "captions.bubble", text: "Subtitles off by default, turn them on in the player")
                        FeatureLine(icon: "tv", text: "Live TV, TV guide and Sports from iptv-org")
                    }
                    .padding(.top, 10)
                }
                .frame(maxWidth: 640, alignment: .leading)

                VStack(alignment: .leading, spacing: 18) {
                    Text("Sign in to Stremio")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Scan a code with your phone. You can also use your email, password, or API token.")
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.66))
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        ModeButton(title: "QR code", selected: mode == .qr) { selectMode(.qr) }
                            .prefersDefaultFocus(true, in: signInFocus)
                        ModeButton(title: "Email and password", selected: mode == .email) { selectMode(.email) }
                        ModeButton(title: "API token", selected: mode == .token) { selectMode(.token) }
                    }
                    .disabled(model.isAuthenticating)
                    .padding(.top, 4)

                    if mode == .qr {
                        qrLoginPanel
                    } else {
                        if mode == .email {
                            SignInField(title: "Email", text: $email, secure: false)
                            SignInField(title: "Password", text: $password, secure: true)
                        } else {
                            SignInField(title: "Stremio API token", text: $token, secure: true)
                        }

                        if let error = model.errorMessage, !error.isEmpty {
                            Text(error)
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(Color.appRed)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    HStack(spacing: 14) {
                        if mode == .qr {
                            FocusPillButton(kind: .glass) {
                                Label("New code", systemImage: "arrow.clockwise")
                                    .font(.system(size: 19, weight: .semibold))
                            } action: {
                                qrRequest += 1
                            }
                            .disabled(model.isAuthenticating)
                        } else {
                            FocusPillButton(kind: .primary) {
                                HStack(spacing: 10) {
                                    if model.isAuthenticating {
                                        ProgressView().tint(Color.appInk)
                                    }
                                    Text(model.isAuthenticating ? "Signing in…" : "Sign in")
                                        .font(.system(size: 21, weight: .bold))
                                }
                            } action: {
                                Task {
                                    if mode == .email {
                                        await model.signIn(email: email, password: password)
                                    } else {
                                        await model.signIn(token: token)
                                    }
                                }
                            }
                            .disabled(model.isAuthenticating || !canSubmit)
                        }

                        FocusPillButton(kind: .glass) {
                            Text("Browse without an account")
                                .font(.system(size: 19, weight: .semibold))
                        } action: {
                            model.skipSignIn()
                        }
                        .disabled(model.isAuthenticating)
                    }
                    .focusSection()

                    Text("No account? The app can still use the default Cinemeta, Torrentio and OpenSubtitles addons. A library needs sign-in.")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.48))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
                .frame(maxWidth: 620, alignment: .leading)
                .focusScope(signInFocus)
            }
            .padding(60)
        }
        .task(id: "\(mode)-\(qrRequest)") {
            if mode == .qr {
                qr.start(model: model)
            } else {
                qr.stop()
            }
        }
        .onDisappear {
            qr.stop()
        }
    }

    private var qrLoginPanel: some View {
        HStack(alignment: .center, spacing: 24) {
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color.white)
                if let qrImage = qr.image {
                    Image(uiImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(12)
                } else if qr.error != nil {
                    Image(systemName: "qrcode")
                        .font(.system(size: 74, weight: .medium))
                        .foregroundStyle(Color.appInk.opacity(0.35))
                } else {
                    ProgressView()
                        .tint(Color.appInk)
                }
            }
            .frame(width: 250, height: 250)
            .clipShape(RoundedRectangle(cornerRadius: 18))

            VStack(alignment: .leading, spacing: 10) {
                if let qrCode = qr.code {
                    Text("Code \(qrCode)")
                        .font(.system(size: 27, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.white)
                    if let qrLink = qr.link {
                        Text(qrLink)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(2)
                    }
                }
                Text("Scan this code with your phone camera, then approve the sign-in for Stremio.")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                if let error = qr.error, !error.isEmpty {
                    Text(error)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.appRed)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !qr.status.isEmpty {
                    Text(qr.status)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.appGoldBright)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.12), lineWidth: 1))
        .frame(maxWidth: 620, alignment: .leading)
    }

    private func selectMode(_ newMode: SignInMode) {
        guard mode != newMode else { return }
        mode = newMode
        model.errorMessage = nil
    }

    private var canSubmit: Bool {
        switch mode {
        case .qr:
            return false
        case .email:
            return !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
        case .token:
            return !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

private struct FeatureLine: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.appPurpleLight)
                .frame(width: 30)
            Text(text)
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.8))
        }
    }
}

private struct ModeButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white.opacity(selected || focused ? 1 : 0.7))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(
                        Capsule().fill(
                            selected ? Color.appPurple.opacity(focused ? 0.95 : 0.80) : Color.white.opacity(focused ? 0.18 : 0.08)
                        )
                    )
                    .overlay(Capsule().stroke(Color.appPurpleLight.opacity(focused ? 1.0 : 0.0), lineWidth: 2))
                    .scaleEffect(focused ? 1.04 : 1.0)
                    .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

private struct SignInField: View {
    let title: String
    @Binding var text: String
    let secure: Bool

    var body: some View {
        Group {
            if secure {
                SecureField(title, text: $text)
            } else {
                TextField(title, text: $text)
            }
        }
        .font(.system(size: 21))
        .textFieldStyle(.plain)
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.16), lineWidth: 1))
        .frame(maxWidth: 560)
        .autocorrectionDisabled()
    }
}
