import SwiftUI
import UIKit

enum AppTab: String, CaseIterable, Identifiable {
    case discover = "Discover"
    case home = "Home"
    case library = "Library"

    var id: String { rawValue }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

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

struct MainTabsView: View {
    @EnvironmentObject var model: AppModel
    @State private var tab: AppTab = .home
    @State private var showSearch = false
    @State private var showSettings = false

    var body: some View {
        ZStack(alignment: .top) {
            Color.appBackground.ignoresSafeArea()

            Group {
                switch tab {
                case .discover:
                    DiscoverView()
                case .home:
                    HomeView()
                case .library:
                    LibraryView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            TopBar(tab: $tab, onSearch: { showSearch = true }, onSettings: { showSettings = true })
                .zIndex(10)
        }
        .background(Color.appBackground.ignoresSafeArea())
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
    @EnvironmentObject var model: AppModel
    @State private var mode: SignInMode = .qr
    @State private var email = ""
    @State private var password = ""
    @State private var token = ""
    @State private var qrCode: String?
    @State private var qrLink: String?
    @State private var qrImage: UIImage?
    @State private var qrStatus = ""
    @State private var qrError: String?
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
            guard mode == .qr else { return }
            await runQRLogin()
        }
    }

    private var qrLoginPanel: some View {
        HStack(alignment: .center, spacing: 24) {
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color.white)
                if let qrImage = qrImage {
                    Image(uiImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(12)
                } else if qrError != nil {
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
                if let qrCode = qrCode {
                    Text("Code \(qrCode)")
                        .font(.system(size: 27, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.white)
                    if let qrLink = qrLink {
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
                if let error = qrError, !error.isEmpty {
                    Text(error)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.appRed)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !qrStatus.isEmpty {
                    Text(qrStatus)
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

    @MainActor
    private func runQRLogin() async {
        model.errorMessage = nil
        qrCode = nil
        qrLink = nil
        qrImage = nil
        qrError = nil
        qrStatus = "Getting a sign-in code…"
        while !Task.isCancelled && mode == .qr {
            do {
                let link = try await StremioAPI.createDeviceLink()
                if Task.isCancelled || mode != .qr { return }
                qrCode = link.code
                qrLink = link.link
                qrImage = QRCodeGenerator.image(from: link.link)
                qrError = nil
                qrStatus = "Waiting for you to approve on your phone…"
                let deadline = Date().addingTimeInterval(240)
                var approvedKey: String?
                var failures = 0
                while !Task.isCancelled && mode == .qr && Date() < deadline {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    if Task.isCancelled || mode != .qr { return }
                    do {
                        if let key = try await StremioAPI.readDeviceLinkAuthKey(code: link.code) {
                            approvedKey = key
                            break
                        }
                        failures = 0
                    } catch {
                        failures += 1
                        if failures >= 3 {
                            qrError = error.localizedDescription
                            qrStatus = ""
                            return
                        }
                    }
                }
                if Task.isCancelled || mode != .qr { return }
                if let key = approvedKey {
                    qrStatus = "Approved. Signing you in…"
                    qrError = nil
                    await model.signIn(authKey: key)
                    if model.isSignedIn { return }
                    qrError = model.errorMessage ?? "Sign-in failed. Get a new code and try again."
                    qrStatus = ""
                    return
                }
                qrStatus = "Code expired. Getting a new code…"
            } catch {
                if Task.isCancelled || mode != .qr { return }
                qrError = error.localizedDescription
                qrStatus = ""
                return
            }
        }
    }

    private func selectMode(_ newMode: SignInMode) {
        guard mode != newMode else { return }
        mode = newMode
        model.errorMessage = nil
    }

    private var canSubmit: Bool {
        switch mode {
        case .qr:
            return true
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
