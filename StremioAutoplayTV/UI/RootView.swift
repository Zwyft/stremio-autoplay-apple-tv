import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case library = "Library"
    case search = "Search"
    case live = "Live TV"
    case sports = "Sports"
    case settings = "Settings"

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
                MainTabsView()
            }
        }
        .task {
            await model.start()
        }
    }
}

struct MainTabsView: View {
    @EnvironmentObject var model: AppModel
    @State private var tab: AppTab = .home

    var body: some View {
        VStack(spacing: 0) {
            TopBar(tab: $tab)
            Group {
                switch tab {
                case .home:
                    HomeView()
                case .library:
                    LibraryView()
                case .search:
                    SearchView()
                case .live:
                    LiveView(isSports: false)
                case .sports:
                    LiveView(isSports: true)
                case .settings:
                    SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.appBackground.ignoresSafeArea())
    }
}

struct SignInView: View {
    @EnvironmentObject var model: AppModel
    @State private var mode = 0
    @State private var email = ""
    @State private var password = ""
    @State private var token = ""

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.appBackground, Color.appBackgroundRaised, Color.appBackground], startPoint: .topLeading, endPoint: .bottomTrailing)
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
                    Text("Your library and addons load from your account. You can also use a Stremio API token.")
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.66))
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        ModeButton(title: "Email and password", selected: mode == 0) { mode = 0 }
                        ModeButton(title: "API token", selected: mode == 1) { mode = 1 }
                    }
                    .padding(.top, 4)

                    if mode == 0 {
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

                    HStack(spacing: 16) {
                        Button {
                            Task {
                                if mode == 0 {
                                    await model.signIn(email: email, password: password)
                                } else {
                                    await model.signIn(token: token)
                                }
                            }
                        } label: {
                            HStack(spacing: 10) {
                                if model.isAuthenticating { ProgressView().tint(.white) }
                                Text(model.isAuthenticating ? "Signing in…" : "Sign in")
                                    .font(.system(size: 21, weight: .bold))
                            }
                            .padding(.horizontal, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.appPurple)
                        .disabled(model.isAuthenticating || !canSubmit)

                        Button("Browse without an account") {
                            model.skipSignIn()
                        }
                        .font(.system(size: 19, weight: .semibold))
                        .buttonStyle(.bordered)
                        .disabled(model.isAuthenticating)
                    }

                    Text("No account? The app can still use the default Cinemeta, Torrentio and OpenSubtitles addons. A library needs sign-in.")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.48))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
                .frame(maxWidth: 620, alignment: .leading)
            }
            .padding(60)
        }
    }

    private var canSubmit: Bool {
        if mode == 0 {
            return !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
        }
        return !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white.opacity(selected ? 1 : 0.7))
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Capsule().fill(selected ? Color.appPurple : Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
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
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.09)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.16), lineWidth: 1))
        .frame(maxWidth: 560)
        .autocorrectionDisabled()
    }
}
