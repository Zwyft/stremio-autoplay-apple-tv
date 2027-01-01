import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            RadialGradient(
                colors: [Color.appPurple.opacity(0.20), Color.clear],
                center: .topTrailing,
                startRadius: 30,
                endRadius: 900
            )
            .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .center) {
                        Text("Settings")
                            .font(.system(size: 46, weight: .heavy))
                            .foregroundStyle(.white)
                        Spacer()
                        FocusPillButton(kind: .glass, horizontalPadding: 18, verticalPadding: 10) {
                            Label("Close", systemImage: "xmark")
                                .font(.system(size: 17, weight: .semibold))
                        } action: {
                            dismiss()
                        }
                    }
                    .focusSection()

                    settingsCard(title: "Account") {
                        if model.isSignedIn {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(model.user?.email ?? "Stremio account")
                                        .font(.system(size: 23, weight: .bold))
                                        .foregroundStyle(.white)
                                    Text("Library and addons are synced from this account.")
                                        .font(.system(size: 17))
                                        .foregroundStyle(.white.opacity(0.58))
                                }
                                Spacer()
                                FocusPillButton(kind: .glass, horizontalPadding: 18, verticalPadding: 10) {
                                    Text("Sign out")
                                        .font(.system(size: 18, weight: .semibold))
                                } action: {
                                    model.signOut()
                                    dismiss()
                                }
                            }
                            .focusSection()
                        } else {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("Browsing as guest")
                                        .font(.system(size: 23, weight: .bold))
                                        .foregroundStyle(.white)
                                    Text("Using the default Cinemeta, Torrentio and OpenSubtitles addons.")
                                        .font(.system(size: 17))
                                        .foregroundStyle(.white.opacity(0.58))
                                }
                                Spacer()
                                FocusPillButton(kind: .primary, horizontalPadding: 18, verticalPadding: 10) {
                                    Text("Sign in")
                                        .font(.system(size: 18, weight: .bold))
                                } action: {
                                    dismiss()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        model.showSignIn()
                                    }
                                }
                            }
                            .focusSection()
                        }
                    }

                    settingsCard(title: "Addons") {
                        if model.addons.isEmpty {
                            Text("No addons are loaded.")
                                .font(.system(size: 18))
                                .foregroundStyle(.white.opacity(0.6))
                        } else {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(model.addons) { addon in
                                    HStack(spacing: 12) {
                                        Image(systemName: addon.supports(resource: "stream", type: "movie") ? "play.rectangle.fill" : (addon.supports(resource: "subtitles", type: "movie") ? "captions.bubble.fill" : "square.grid.2x2.fill"))
                                            .foregroundStyle(Color.appPurpleLight)
                                            .frame(width: 24)
                                        Text(addon.name)
                                            .font(.system(size: 19, weight: .semibold))
                                            .foregroundStyle(.white)
                                        Text(addon.version)
                                            .font(.system(size: 15))
                                            .foregroundStyle(.white.opacity(0.42))
                                        Spacer()
                                        Text(addon.resourceNames.joined(separator: ", "))
                                            .font(.system(size: 15))
                                            .foregroundStyle(.white.opacity(0.5))
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }

                    settingsCard(title: "Live TV") {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Country playlist")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 240), spacing: 12)], alignment: .leading, spacing: 12) {
                                ForEach(IPTVService.countries) { country in
                                    CountryButton(name: country.name, selected: model.liveCountry == country.code) {
                                        model.setLiveCountry(country.code)
                                    }
                                }
                            }
                            .focusSection()
                            Text("Live TV uses the free iptv-org playlist and its guide. Sports uses the iptv-org Sports category, limited to English-speaking countries. Sports has guide data only when the playlist lists it.")
                                .font(.system(size: 16))
                                .foregroundStyle(.white.opacity(0.52))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    settingsCard(title: "Playback and stream picking") {
                        VStack(alignment: .leading, spacing: 12) {
                            RuleLine(title: "Play the best stream automatically", detail: "The Play button picks the best direct stream for this Apple TV.")
                            RuleLine(title: "English only", detail: "Streams that name only another language are skipped for auto-play.")
                            RuleLine(title: "No camera copies", detail: "CAM, TS, HDTS, TELESYNC, TeleCine, SCR and fake releases are never picked.")
                            RuleLine(title: "No burned-in subtitles", detail: "Copies with hardcoded subtitles are skipped. Soft English subtitles stay off until you turn them on.")
                            RuleLine(title: "Apple TV HD limits", detail: "1080p SDR, H.264 and HEVC. 4K, HDR-only, Dolby Vision-only, AV1 and VP9 copies are skipped.")
                            RuleLine(title: "Line headroom", detail: "Direct files need 15% headroom. The bitrate cap is 12 Mbps at 1080p and 6 Mbps at 720p.")
                            RuleLine(title: "Subtitles", detail: "Subtitles start off. Use the Subtitles button in the player to load English subtitles.")
                        }
                    }

                    settingsCard(title: "About") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Stremio Autoplay for Apple TV, version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown")")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.white)
                            Text("Ad-hoc signed build for a jailbroken Apple TV HD. GPL-3.0. Independent project, not affiliated with Stremio.")
                                .font(.system(size: 17))
                                .foregroundStyle(.white.opacity(0.58))
                            Text("No Ko-fi pop-ups. No QR codes.")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Color.appGold)
                            Text("tvOS does not play raw torrents. Use a debrid addon such as Torrentio with Real-Debrid for direct links. AVPlayer plays MP4, MOV and HLS; MKV files may not play.")
                                .font(.system(size: 17))
                                .foregroundStyle(.white.opacity(0.58))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 62)
                .padding(.top, 34)
                .padding(.bottom, 70)
                .frame(maxWidth: 1360, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onExitCommand { dismiss() }
    }

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 25, weight: .bold))
                .foregroundStyle(.white)
            content()
        }
        .padding(24)
        .frame(maxWidth: 1280, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color.appBackgroundRaised.opacity(0.60)))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.09), lineWidth: 1))
    }
}

struct CountryButton: View {
    let name: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                HStack(spacing: 8) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                    }
                    Text(name)
                        .lineLimit(1)
                }
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(selected || focused ? 1 : 0.76))
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(selected ? Color.appPurple.opacity(focused ? 0.95 : 0.75) : Color.white.opacity(focused ? 0.18 : 0.07))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.appPurpleLight.opacity(focused ? 1.0 : 0.0), lineWidth: 2)
                )
                .scaleEffect(focused ? 1.03 : 1.0)
                .animation(.spring(response: 0.24, dampingFraction: 0.86), value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct RuleLine: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(Color.appPurpleLight)
                .font(.system(size: 18))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
