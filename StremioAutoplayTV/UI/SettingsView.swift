import SwiftUI

enum SettingsCategory: String, CaseIterable, Identifiable, Hashable {
    case playback
    case liveTV
    case addons
    case account
    case updates
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playback: return "Playback"
        case .liveTV: return "Live TV"
        case .addons: return "Addons"
        case .account: return "Account"
        case .updates: return "Updates"
        case .about: return "About"
        }
    }

    var subtitle: String {
        switch self {
        case .playback: return "Best stream and stream rules"
        case .liveTV: return "iptv-org channels and countries"
        case .addons: return "Stream and catalog addons"
        case .account: return "Your Stremio account"
        case .updates: return "Automatic app updates"
        case .about: return "Version and diagnostics"
        }
    }

    var panelSubtitle: String {
        switch self {
        case .playback: return "Play checks the best streams for this Apple TV, uses a saved line speed when it is recent, and starts the best one that fits."
        case .liveTV: return "Free channels and TV guide from iptv-org. Sports uses English-speaking countries."
        case .addons: return "Addons give the app its catalogs, streams and subtitles."
        case .account: return "Your Stremio account syncs your library and addons. Signing in is optional."
        case .updates: return "Check the Sileo source for a newer build and see how automatic updates work."
        case .about: return "Version, license and playback notes for this Apple TV build."
        }
    }

    var icon: String {
        switch self {
        case .playback: return "slider.horizontal.3"
        case .liveTV: return "dot.radiowaves.left.and.right"
        case .addons: return "square.grid.2x2.fill"
        case .account: return "person.crop.circle.fill"
        case .updates: return "arrow.triangle.2.circlepath"
        case .about: return "info.circle.fill"
        }
    }
}

enum SettingsCategoryGroup: String, CaseIterable, Identifiable {
    case general
    case accountSystem

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .accountSystem: return "Account and system"
        }
    }

    var categories: [SettingsCategory] {
        switch self {
        case .general: return [.playback, .liveTV, .addons]
        case .accountSystem: return [.account, .updates, .about]
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var selected: SettingsCategory
    @State private var focusSelectionEnabled = false
    @State private var reloadingAddons = false
    private let initialCategory: SettingsCategory

    init() {
        let showUpdates = ProcessInfo.processInfo.arguments.contains("-showUpdates")
        let initial: SettingsCategory = showUpdates ? .updates : .playback
        initialCategory = initial
        _selected = State(initialValue: initial)
    }
    @FocusState private var focusedCategory: SettingsCategory?
    @FocusState private var panelEntry: Bool
    @FocusState private var closeFocused: Bool
    @Namespace private var highlightNamespace
    @Namespace private var categoryScope

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            RadialGradient(
                colors: [Color.appPurple.opacity(0.22), Color.clear],
                center: .topTrailing,
                startRadius: 30,
                endRadius: 980
            )
            .ignoresSafeArea()

            HStack(alignment: .top, spacing: 48) {
                sidebar
                panel
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 84)
            .padding(.top, 48)
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(.container, edges: [.top, .leading, .trailing])
        .onExitCommand { dismiss() }
        .onAppear {
            guard initialCategory != .playback else {
                focusSelectionEnabled = true
                return
            }
            DispatchQueue.main.async {
                focusedCategory = initialCategory
                selected = initialCategory
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                focusedCategory = initialCategory
                selected = initialCategory
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                focusSelectionEnabled = true
            }
        }
        .onChange(of: focusedCategory) { _, newValue in
            guard focusSelectionEnabled, let newValue = newValue, newValue != selected else { return }
            withAnimation(.focus) {
                selected = newValue
            }
        }
    }

    private func select(_ category: SettingsCategory) {
        guard selected != category else { return }
        withAnimation(.focus) {
            selected = category
        }
    }

    /// OK on a left category moves focus into its panel, so the remote never stops on a dead row.
    private func enterPanel() {
        let target = selected
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if target == .about {
                closeFocused = true
            } else {
                panelEntry = true
            }
        }
    }

    // MARK: - Left category rail

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Settings")
                    .font(.system(size: 50, weight: .heavy))
                    .foregroundStyle(.white)
                Text("Choose a category")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(.white.opacity(0.50))
            }
            .padding(.bottom, 26)

            VStack(alignment: .leading, spacing: 22) {
                ForEach(SettingsCategoryGroup.allCases) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.title.uppercased())
                            .font(.system(size: 13, weight: .heavy))
                            .tracking(1.5)
                            .foregroundStyle(.white.opacity(0.42))
                            .padding(.leading, 6)

                        VStack(spacing: 7) {
                            ForEach(group.categories) { category in
                                SettingsCategoryRow(
                                    category: category,
                                    selected: selected == category,
                                    focusBinding: $focusedCategory,
                                    highlightNamespace: highlightNamespace,
                                    onSelect: {
                                        select(category)
                                        enterPanel()
                                    },
                                    defaultFocusNamespace: category == initialCategory ? categoryScope : nil
                                )
                            }
                        }
                    }
                }
            }
            .animation(.focus, value: selected)

            Spacer(minLength: 12)

            Text("Up / Down: choose  ·  Right or OK: open  ·  Menu: close")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.38))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 6)
        }
        .frame(width: 400, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .focusScope(categoryScope)
    }

    // MARK: - Right glass panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(selected.title)
                        .font(.system(size: 40, weight: .heavy))
                        .foregroundStyle(.white)
                    Text(selected.panelSubtitle)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white.opacity(0.58))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 10)
                FocusPillButton(kind: .glass, horizontalPadding: 18, verticalPadding: 10, focusBinding: $closeFocused) {
                    Label("Close", systemImage: "xmark")
                        .font(.system(size: 20, weight: .semibold))
                } action: {
                    dismiss()
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 26)
            .padding(.bottom, 18)

            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 1)
                .padding(.horizontal, 28)

            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    switch selected {
                    case .playback:
                        playbackPage
                    case .liveTV:
                        liveTVPage
                    case .addons:
                        addonsPage
                    case .account:
                        accountPage
                    case .updates:
                        updatesPage
                    case .about:
                        aboutPage
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 20)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 26).fill(Color.appBackgroundRaised.opacity(0.58)))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    // MARK: - Pages

    private var playbackPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            groupTitle("Best stream")
            SettingsToggleRow(
                icon: "play.circle.fill",
                title: "Play the best stream automatically",
                detail: model.autoPlayBestStream ? "Play checks the best direct streams and starts the first stream that fits. It measures line speed once, then reuses it for 30 minutes." : "Play opens the stream list so you can pick a stream yourself.",
                isOn: model.autoPlayBestStream,
                focusBinding: $panelEntry
            ) {
                model.setAutoPlayBestStream(!model.autoPlayBestStream)
            }
            SettingsInfoRow(
                icon: "waveform.path.ecg",
                title: "Stream check before play",
                detail: "Auto-play tests the top direct links with a small video sample. Dead links are skipped, and a stream that fails or stalls switches to the next best link. The line speed is saved for 30 minutes, so later plays only check stream health."
            )
            SettingsInfoRow(
                icon: "captions.bubble.fill",
                title: "English only",
                detail: "Streams that name only another language are skipped for auto-play."
            )
            SettingsInfoRow(
                icon: "video.slash.fill",
                title: "No camera copies",
                detail: "CAM, TS, HDTS, TELESYNC, TeleCine, SCR and fake releases are never picked."
            )
            SettingsInfoRow(
                icon: "captions.bubble",
                title: "No burned-in subtitles",
                detail: "Copies with hardcoded subtitles are skipped. Soft English subtitles stay off until you turn them on."
            )

            groupTitle("Limits and subtitles")
                .padding(.top, 6)
            SettingsInfoRow(
                icon: "tv.fill",
                title: "Apple TV HD limits",
                detail: "1080p SDR, H.264 and HEVC. 4K, HDR, Dolby Vision, AV1 and VP9 copies are skipped."
            )
            SettingsInfoRow(
                icon: "speedometer",
                title: "Line speed and headroom",
                detail: "Direct files need 15% headroom. The bitrate cap is 12 Mbps at 1080p and 6 Mbps at 720p. If your line is slower, auto-play picks a lower bitrate stream."
            )
            SettingsInfoRow(
                icon: "captions.bubble",
                title: "Subtitles start off",
                detail: "Use the Subtitles button in the player to load English subtitles."
            )
        }
    }

    private var liveTVPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            groupTitle("Country playlist")
            Text("Live TV uses the free iptv-org playlist and its guide. Sports uses the iptv-org Sports category, limited to English-speaking countries.")
                .font(.system(size: 16))
                .foregroundStyle(.white.opacity(0.56))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 330), spacing: 12)], alignment: .leading, spacing: 12) {
                ForEach(IPTVService.countries) { country in
                    CountryButton(
                        name: country.name,
                        selected: model.liveCountry == country.code,
                        focusBinding: country.code == IPTVService.countries.first?.code ? $panelEntry : nil
                    ) {
                        model.setLiveCountry(country.code)
                    }
                }
            }
            .focusSection()

            SettingsInfoRow(
                icon: "calendar",
                title: "TV guide",
                detail: "Sports has guide data only when the playlist lists it. The guide shows now and the next three hours."
            )
            .padding(.top, 4)
        }
    }

    private var addonsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            groupTitle("Addons")
            SettingsActionRow(
                title: "Reload addons",
                detail: reloadingAddons ? "Fetching your addon list…" : (model.isSignedIn ? "Fetch your addon list from your Stremio account." : "Guest mode keeps the default Cinemeta, Torrentio and OpenSubtitles addons."),
                icon: "arrow.clockwise",
                style: .primary,
                focusBinding: $panelEntry
            ) {
                guard !reloadingAddons else { return }
                reloadingAddons = true
                Task {
                    await model.loadAddons()
                    reloadingAddons = false
                }
            }

            groupTitle("Loaded addons")
                .padding(.top, 4)
            if model.addons.isEmpty {
                SettingsInfoRow(
                    icon: "square.grid.2x2",
                    title: "No addons are loaded",
                    detail: "Sign in to load your Stremio addons, or use the default addons in guest mode."
                )
            } else {
                VStack(spacing: 10) {
                    ForEach(model.addons) { addon in
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 11)
                                    .fill(Color.appPurple.opacity(0.20))
                                Image(systemName: addonIcon(addon))
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(Color.appPurpleLight)
                            }
                            .frame(width: 40, height: 40)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(addon.name)
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text(addonDetail(addon))
                                    .font(.system(size: 15))
                                    .foregroundStyle(.white.opacity(0.52))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("Active")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(Color.appGold)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.055)))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.06), lineWidth: 1))
                    }
                }
            }
            Text(model.isSignedIn ? "Addons sync from your Stremio account." : "Browsing as guest uses the default Cinemeta, Torrentio and OpenSubtitles addons.")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.48))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .padding(.top, 2)
        }
    }

    private var accountPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            groupTitle(model.isSignedIn ? "Signed in" : "Guest")
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.appPurpleLight, Color.appPurple],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    if let email = model.user?.email, let first = email.first {
                        Text(String(first).uppercased())
                            .font(.system(size: 24, weight: .heavy))
                            .foregroundStyle(.white)
                    } else {
                        Image(systemName: "person.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 58, height: 58)

                VStack(alignment: .leading, spacing: 4) {
                    Text(model.isSignedIn ? (model.user?.email ?? "Stremio account") : "Browsing as guest")
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(model.isSignedIn ? "Library and addons are synced from this account." : "The default Cinemeta, Torrentio and OpenSubtitles addons are ready.")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.56))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.055)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.07), lineWidth: 1))

            if model.isSignedIn {
                SettingsActionRow(
                    title: "Log out",
                    detail: "Sign this Apple TV out of your Stremio account.",
                    icon: "rectangle.portrait.and.arrow.right",
                    style: .danger,
                    focusBinding: $panelEntry
                ) {
                    model.signOut()
                    dismiss()
                }
            } else {
                SettingsActionRow(
                    title: "Sign in",
                    detail: "Sign in to sync your library and addons from your Stremio account.",
                    icon: "person.fill",
                    style: .primary,
                    focusBinding: $panelEntry
                ) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        model.showSignIn()
                    }
                }
            }

            Text("Signing in is optional. Guest browsing uses the default addons and shows popular movies and series on Home.")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.48))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private var updatesPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            groupTitle("Automatic updates")
            SettingsInfoRow(
                icon: "checkmark.shield.fill",
                title: "Background updater",
                detail: UpdaterService.isBackgroundUpdaterInstalled
                    ? "On. Checks the Sileo source every hour and installs newer versions without opening PurePKG."
                    : "Not active in this side-loaded build. Install the .deb from the Sileo source once to turn on automatic updates."
            )
            SettingsActionRow(
                title: "Check for updates now",
                detail: updateCheckDetail,
                icon: "arrow.clockwise",
                style: .primary,
                focusBinding: $panelEntry
            ) {
                guard !model.isCheckingForUpdates else { return }
                Task { await model.checkForUpdates(manual: true) }
            }
            SettingsInfoRow(
                icon: "shippingbox.fill",
                title: "Current version",
                detail: "Version \(appVersion) (build \(appBuild)). Updates come from the Sileo source over HTTPS and are checked against its SHA256 checksum before install."
            )
            SettingsInfoRow(
                icon: "info.circle.fill",
                title: "After an update",
                detail: "The new version installs on disk. Close and reopen the app to use it. Your Stremio sign-in and settings stay."
            )
            if let update = model.availableUpdate {
                SettingsInfoRow(
                    icon: "arrow.down.circle.fill",
                    title: "Version \(update.version) is ready",
                    detail: UpdaterService.isBackgroundUpdaterInstalled
                        ? "The background updater installs it within an hour. To install now, refresh the Sileo source in PurePKG."
                        : "Get it from the Sileo source. Background updates start after you install the .deb once."
                )
            }
            Text("Sileo source: https://zwyft.github.io/stremio-autoplay-apple-tv/")
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.48))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .padding(.top, 2)
        }
    }

    private var updateCheckDetail: String {
        if model.isCheckingForUpdates { return "Checking the Sileo source…" }
        if let message = model.updateMessage, !message.isEmpty { return message }
        return "Check the Sileo source for a newer version."
    }

    private var aboutPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            groupTitle("About")
            SettingsInfoRow(
                icon: "info.circle.fill",
                title: "Stremio Autoplay for Apple TV",
                detail: "Version \(appVersion) (build \(appBuild))"
            )
            SettingsInfoRow(
                icon: "checkmark.seal.fill",
                title: "Ad-hoc signed build",
                detail: "For a jailbroken Apple TV HD. GPL-3.0. Independent project, not affiliated with Stremio."
            )
            SettingsInfoRow(
                icon: "hand.raised.fill",
                title: "No Ko-fi pop-ups or donation codes.",
                detail: "No donation card opens on Home and no support payment codes appear in the app."
            )
            SettingsInfoRow(
                icon: "exclamationmark.triangle.fill",
                title: "Playback notes",
                detail: "The built-in VLC player plays MKV, MP4, MOV, HLS, 1080p H.264 and HEVC, with DTS and TrueHD sound. Raw torrents still need a debrid addon such as Torrentio with Real-Debrid."
            )
        }
    }

    // MARK: - Helpers

    private var appVersion: String { AppInfo.version }

    private var appBuild: String { AppInfo.build }

    private func groupTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 13, weight: .heavy))
            .tracking(1.4)
            .foregroundStyle(.white.opacity(0.42))
            .padding(.leading, 4)
            .padding(.top, 2)
    }

    private func addonIcon(_ addon: Addon) -> String {
        if addon.supports(resource: "stream", type: "movie") {
            return "play.rectangle.fill"
        }
        if addon.supports(resource: "subtitles", type: "movie") {
            return "captions.bubble.fill"
        }
        return "square.grid.2x2.fill"
    }

    private func addonDetail(_ addon: Addon) -> String {
        var parts: [String] = []
        if !addon.version.isEmpty {
            parts.append("v\(addon.version)")
        }
        let resources = addon.resourceNames.joined(separator: ", ")
        if !resources.isEmpty {
            parts.append(resources)
        }
        return parts.joined(separator: "  ·  ")
    }
}

// MARK: - Category row

struct SettingsCategoryRow: View {
    let category: SettingsCategory
    let selected: Bool
    let focusBinding: FocusState<SettingsCategory?>.Binding
    let highlightNamespace: Namespace.ID
    let onSelect: () -> Void
    var defaultFocusNamespace: Namespace.ID? = nil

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
        Button(action: onSelect) {
            FocusReader { focused in
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11)
                            .fill(Color.white.opacity(focused ? 0.18 : 0.08))
                        Image(systemName: category.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(focused ? Color.white : (selected ? Color.appPurpleLight : Color.white.opacity(0.68)))
                    }
                    .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.title)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white.opacity(selected || focused ? 1.0 : 0.82))
                        Text(category.subtitle)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(focused ? 0.78 : 0.45))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white.opacity(focused ? 0.95 : 0.22))
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: 18)
                            .fill(Color.white.opacity(selected ? 0.075 : 0.035))
                        if focused {
                            RoundedRectangle(cornerRadius: 18)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.appPurple.opacity(0.84), Color.appPurple.opacity(0.42)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .matchedGeometryEffect(id: "settingsCategoryHighlight", in: highlightNamespace)
                        }
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(
                            focused ? Color.appPurpleLight : Color.white.opacity(0.07),
                            lineWidth: focused ? 2 : 1
                        )
                )
                .scaleEffect(focused ? 1.02 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
        .focused(focusBinding, equals: category)
    }
}

// MARK: - Information and action rows

struct SettingsInfoRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.appPurple.opacity(0.18))
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.appPurpleLight)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.56))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.055)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.06), lineWidth: 1))
    }
}

struct SettingsToggleRow: View {
    let icon: String
    let title: String
    let detail: String
    let isOn: Bool
    var focusBinding: FocusState<Bool>.Binding? = nil
    let action: () -> Void

    var body: some View {
        Group {
            if let focusBinding = focusBinding {
                button.focused(focusBinding)
            } else {
                button
            }
        }
    }

    private var button: some View {
        Button(action: action) {
            FocusReader { focused in
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.appPurple.opacity(0.30))
                        Image(systemName: icon)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Color.appPurpleLight)
                    }
                    .frame(width: 38, height: 38)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                        Text(detail)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(focused ? 0.86 : 0.54))
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 10)
                    ZStack(alignment: isOn ? .trailing : .leading) {
                        Capsule()
                            .fill(isOn ? Color.appPurple : Color.white.opacity(0.18))
                            .frame(width: 58, height: 32)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 24, height: 24)
                            .padding(4)
                            .shadow(color: .black.opacity(0.30), radius: 2, x: 0, y: 1)
                    }
                    .frame(width: 58, height: 32)
                    .animation(.focus, value: isOn)
                    Text(isOn ? "On" : "Off")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(isOn ? Color.appGold : Color.white.opacity(0.55))
                        .frame(width: 30, alignment: .trailing)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(focused ? Color.appPurple.opacity(0.60) : Color.white.opacity(0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(focused ? Color.appPurpleLight : Color.white.opacity(0.07), lineWidth: focused ? 2.5 : 1)
                )
                .scaleEffect(focused ? 1.012 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct SettingsActionRow: View {
    enum Style {
        case primary
        case danger
    }

    let title: String
    let detail: String
    let icon: String
    let style: Style
    var focusBinding: FocusState<Bool>.Binding? = nil
    let action: () -> Void

    var body: some View {
        Group {
            if let focusBinding = focusBinding {
                button.focused(focusBinding)
            } else {
                button
            }
        }
    }

    private var button: some View {
        Button(action: action) {
            FocusReader { focused in
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(style == .danger ? Color.appRed.opacity(0.22) : Color.appPurple.opacity(0.30))
                        Image(systemName: icon)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(style == .danger ? Color.appRed : Color.appPurpleLight)
                    }
                    .frame(width: 38, height: 38)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(style == .danger ? (focused ? Color.white : Color.appRed) : Color.white)
                        Text(detail)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(style == .danger ? Color.white.opacity(focused ? 0.86 : 0.50) : Color.white.opacity(focused ? 0.86 : 0.54))
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white.opacity(focused ? 0.92 : 0.28))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(
                            style == .danger
                                ? (focused ? Color.appRed.opacity(0.72) : Color.appRed.opacity(0.10))
                                : (focused ? Color.appPurple.opacity(0.74) : Color.appPurple.opacity(0.16))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(
                            focused ? Color.white.opacity(0.90) : (style == .danger ? Color.appRed.opacity(0.30) : Color.appPurpleLight.opacity(0.35)),
                            lineWidth: focused ? 2.5 : 1
                        )
                )
                .scaleEffect(focused ? 1.012 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

// MARK: - Country button

struct CountryButton: View {
    let name: String
    let selected: Bool
    var focusBinding: FocusState<Bool>.Binding? = nil
    let action: () -> Void

    var body: some View {
        Group {
            if let focusBinding = focusBinding {
                button.focused(focusBinding)
            } else {
                button
            }
        }
    }

    private var button: some View {
        Button(action: action) {
            FocusReader { focused in
                HStack(spacing: 11) {
                    ZStack {
                        Circle()
                            .fill(selected ? Color.appPurpleLight : Color.white.opacity(focused ? 0.18 : 0.08))
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(Color.appInk)
                        }
                    }
                    .frame(width: 24, height: 24)

                    Text(name)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(selected || focused ? 1.0 : 0.78))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(
                            selected ? Color.appPurple.opacity(focused ? 0.86 : 0.64) :
                                Color.white.opacity(focused ? 0.16 : 0.055)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(
                            focused ? Color.appPurpleLight : (selected ? Color.appPurpleLight.opacity(0.45) : Color.white.opacity(0.06)),
                            lineWidth: focused ? 2.5 : 1
                        )
                )
                .scaleEffect(focused ? 1.02 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}
