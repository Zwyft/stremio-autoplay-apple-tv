import SwiftUI

struct HomeRoute: Identifiable {
    let id = UUID()
    let item: CatalogItem
    let autoPlay: Bool
}

enum LiveRoute: String, Identifiable {
    case live
    case sports

    var id: String { rawValue }
    var isSports: Bool { self == .sports }
}

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var route: HomeRoute?
    @State private var streamRoute: PlayRoute?
    @State private var liveRoute: LiveRoute?
    @State private var liveChannel: LiveChannel?
    @Namespace private var focusScope

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if let hero = model.homeRows.first?.items.first {
                    HeroView(item: hero, focusScope: focusScope) {
                        if hero.type == "series" {
                            // Series need the episode list before Streams can start.
                            route = HomeRoute(item: hero, autoPlay: true)
                        } else {
                            // Movie Play opens Streams at once, without the title page
                            // or the title details reply in the way.
                            streamRoute = PlayRoute(request: model.makePlayRequest(for: hero), autoplay: true)
                        }
                    } onOpen: {
                        route = HomeRoute(item: hero, autoPlay: false)
                    }
                } else if model.isLoadingHome || model.homeRows.isEmpty {
                    if model.isLoadingHome {
                        HomeSkeletonView()
                    }
                }

                if let message = model.homeMessage, !message.isEmpty {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(message)
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(.white.opacity(0.86))
                        FocusPillButton(kind: .primary) {
                            Label("Try again", systemImage: "arrow.clockwise")
                                .font(.system(size: 22, weight: .bold))
                        } action: {
                            Task { await model.loadHome() }
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: 900, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 22).fill(Color.appPanel))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.10), lineWidth: 1))
                    .padding(.horizontal, 48)
                    .padding(.top, model.homeRows.isEmpty ? 124 : 0)
                    .focusSection()
                }

                if !model.library.isEmpty {
                    ContinueWatchingRow(items: Array(model.library.prefix(14))) { item in
                        route = HomeRoute(item: item.asCatalogItem, autoPlay: false)
                    }
                }

                LivePreviewRow(channels: Array(model.liveChannels.prefix(14))) {
                    liveRoute = .live
                } onChannel: { channel in
                    liveChannel = channel
                }

                ForEach(model.homeRows) { row in
                    CatalogRow(row: row) { item in
                        route = HomeRoute(item: item, autoPlay: false)
                    }
                }

                if model.homeRows.isEmpty && !model.isLoadingHome && model.homeMessage == nil {
                    Text("No catalogs yet. Open Settings or try again in a moment.")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .padding(.horizontal, 48)
                        .padding(.top, 140)
                }
            }
            .padding(.bottom, 64)
        }
        .ignoresSafeArea(.container, edges: [.top, .leading, .trailing])
        .focusScope(focusScope)
        .task {
            if model.homeRows.isEmpty && !model.isLoadingHome {
                await model.loadHome()
            }
            if model.liveChannels.isEmpty {
                Task { await model.loadLivePreview() }
            }
        }
        .fullScreenCover(item: $route) { route in
            DetailView(item: route.item, autoPlay: route.autoPlay)
        }
        .fullScreenCover(item: $streamRoute) { route in
            StreamsView(request: route.request, autoplay: route.autoplay && model.autoPlayBestStream)
        }
        .fullScreenCover(item: $liveRoute) { route in
            LiveView(isSports: route.isSports)
        }
        .fullScreenCover(item: $liveChannel) { channel in
            LiveView(isSports: false, initialChannel: channel)
        }
    }
}

struct HeroView: View {
    let item: CatalogItem
    let focusScope: Namespace.ID
    let onPlay: () -> Void
    let onOpen: () -> Void
    @FocusState private var playFocused: Bool
    @State private var didRequestInitialFocus = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            RemoteImage(url: item.backgroundURL ?? item.posterURL, contentMode: .fill, maxPixel: 1800)
                .frame(maxWidth: .infinity)
                .frame(height: 560)
                .clipped()
                .offset(y: -8)

            LinearGradient(
                colors: [Color.black.opacity(0.30), Color.clear, Color.black.opacity(0.50)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 560)
            .allowsHitTesting(false)

            LinearGradient(
                colors: [Color.clear, Color.clear, Color.appBackground.opacity(0.78), Color.appBackground],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 560)
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 0) {
                BrandLogoView(url: item.logoURL, title: item.name, maxWidth: 480, maxHeight: 120, fontSize: 76)
                    .frame(height: 120, alignment: .bottomLeading)

                HStack(spacing: 10) {
                    if !item.imdbRating.isEmpty {
                        MetaBadge(text: "IMDb \(item.imdbRating)", gold: true)
                    }
                    if !item.releaseInfo.isEmpty {
                        Text(item.releaseInfo)
                    }
                    if !item.runtime.isEmpty {
                        Text("·")
                        Text(item.runtime)
                    }
                    if !item.genres.isEmpty {
                        Text("·")
                        Text(item.genres.prefix(2).joined(separator: ", "))
                    }
                }
                .font(.system(size: 25, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
                .padding(.top, 14)

                if !item.description.isEmpty, item.description.lowercased() != "plot unknown." {
                    Text(item.description)
                        .font(.system(size: 27, weight: .regular))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(3)
                        .lineSpacing(7)
                        .frame(maxWidth: 998, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }

                HStack(spacing: 20) {
                    FocusPillButton(kind: .white, horizontalPadding: 28, verticalPadding: 12, defaultFocusNamespace: focusScope, focusBinding: $playFocused) {
                        Label("Play", systemImage: "play.fill")
                            .font(.system(size: 27, weight: .bold))
                    } action: {
                        onPlay()
                    }

                    HeroHintButton(action: onOpen)
                }
                .padding(.top, 16)
                .focusSection()
            }
            .padding(.horizontal, 48)
            .padding(.top, 108)
        }
        .frame(height: 478)
        .clipped()
        .focusSection()
        .onAppear {
            guard !didRequestInitialFocus else { return }
            didRequestInitialFocus = true
            DispatchQueue.main.async {
                playFocused = true
            }
        }
    }
}

struct HeroHintButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                HStack(spacing: 10) {
                    Text("OK")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 32, height: 32)
                        .background(Circle().stroke(Color.white.opacity(0.78), lineWidth: 2))
                    Text("Hold for more")
                        .font(.system(size: 22, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(focused ? 1.0 : 0.74))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(focused ? Color.white.opacity(0.16) : Color.clear))
                .overlay(Capsule().stroke(focused ? Color.appPurpleLight : Color.clear, lineWidth: 2.5))
                .scaleEffect(focused ? 1.05 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct HomeSkeletonView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color.appBackgroundRaised.opacity(0.75), Color.appBackground], startPoint: .top, endPoint: .bottom)
                    .frame(height: 478)
                VStack(alignment: .leading, spacing: 16) {
                    RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.13)).frame(width: 420, height: 110)
                    RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.10)).frame(width: 620, height: 26)
                    RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07)).frame(width: 860, height: 52)
                    RoundedRectangle(cornerRadius: 28).fill(Color.white.opacity(0.14)).frame(width: 190, height: 54)
                }
                .padding(.horizontal, 48)
                .padding(.top, 108)
            }
            .frame(height: 478)

            HStack(spacing: 28) {
                ForEach(0..<5, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.08)).frame(width: 300, height: 450)
                        RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07)).frame(width: 210, height: 20)
                    }
                }
            }
            .padding(.horizontal, 48)
            .padding(.top, 84)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ContinueWatchingRow: View {
    let items: [LibraryItem]
    let onSelect: (LibraryItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Continue Watching")
                .font(.system(size: 33, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 48)
                .padding(.top, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 28) {
                    ForEach(items) { item in
                        ContinueCard(item: item) { onSelect(item) }
                    }
                }
                .padding(.horizontal, 48)
                .padding(.top, 20)
                .padding(.bottom, 34)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }
}

struct ContinueCard: View {
    let item: LibraryItem
    let onSelect: () -> Void

    var body: some View {
        FocusableCard(cornerRadius: 22, focusedScale: 1.045, action: onSelect) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: safeURL(item.background ?? item.poster), contentMode: .fill, maxPixel: 900)
                    .frame(width: 500, height: 281)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .center, endPoint: .bottom)
                if let remaining = item.remainingText {
                    Text(remaining)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                        .padding(20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text(item.name)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.28))
                            Capsule().fill(Color.appPurpleLight)
                                .frame(width: max(10, geo.size.width * min(1, max(0, item.progress))))
                        }
                    }
                    .frame(height: 6)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 18)
            }
            .frame(width: 500, height: 281)
            .clipShape(RoundedRectangle(cornerRadius: 22))
        }
    }
}

struct LivePreviewRow: View {
    let channels: [LiveChannel]
    let onAll: () -> Void
    let onChannel: (LiveChannel) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("Live TV")
                    .font(.system(size: 33, weight: .bold))
                    .foregroundStyle(.white)
                Circle()
                    .fill(Color.appRed)
                    .frame(width: 11, height: 11)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 48)
            .padding(.top, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 24) {
                    LiveCircleCard(
                        title: "All channels",
                        subtitle: "",
                        logo: nil,
                        systemImage: "dot.radiowaves.left.and.right",
                        badge: "LIVE"
                    ) {
                        onAll()
                    }
                    ForEach(channels) { channel in
                        LiveCircleCard(
                            title: channel.name,
                            subtitle: "",
                            logo: channel.logo,
                            systemImage: nil,
                            badge: nil
                        ) {
                            onChannel(channel)
                        }
                    }
                }
                .padding(.horizontal, 48)
                .padding(.top, 18)
                .padding(.bottom, 28)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }
}

struct LiveCircleCard: View {
    let title: String
    let subtitle: String
    let logo: URL?
    let systemImage: String?
    let badge: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color.appPurple.opacity(0.72), Color(red: 0.12, green: 0.10, blue: 0.18)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        if let logo = logo {
                            RemoteImage(url: logo, contentMode: .fit, maxPixel: 220)
                                .frame(width: 132, height: 132)
                                .clipShape(Circle())
                        } else if let systemImage = systemImage {
                            Image(systemName: systemImage)
                                .font(.system(size: 52, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        if let badge = badge {
                            Text(badge)
                                .font(.system(size: 17, weight: .heavy))
                                .tracking(0.8)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.appRed))
                                .offset(y: 46)
                        }
                    }
                    .frame(width: 178, height: 178)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.white.opacity(focused ? 0.95 : 0.18), lineWidth: focused ? 4 : 1.5))
                    .scaleEffect(focused ? 1.055 : 1.0)

                    Text(title)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white.opacity(focused ? 1.0 : 0.88))
                        .lineLimit(1)
                        .frame(width: 196)
                }
                .padding(.bottom, 2)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct CatalogRow: View {
    let row: HomeRow
    let onSelect: (CatalogItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(row.title)
                .font(.system(size: 33, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 48)
                .padding(.top, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 28) {
                    ForEach(row.items) { item in
                        CatalogCard(item: item) { onSelect(item) }
                    }
                }
                .padding(.horizontal, 48)
                .padding(.top, 20)
                .padding(.bottom, 34)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }
}

struct CatalogCard: View {
    let item: CatalogItem
    let onSelect: () -> Void

    var body: some View {
        FocusableCard(cornerRadius: 18, focusedScale: 1.045, action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .topTrailing) {
                    RemoteImage(url: item.posterURL, contentMode: .fill, maxPixel: 520)
                        .frame(width: 300, height: 450)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                    if !item.imdbRating.isEmpty {
                        Text(item.imdbRating)
                            .font(.system(size: 20, weight: .heavy))
                            .foregroundStyle(Color.appInk)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.appGold))
                            .padding(14)
                    }
                }
                .frame(width: 300, height: 450)
                Text(item.name)
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(width: 300, height: 62, alignment: .topLeading)
                Text(item.releaseInfo.isEmpty ? " " : item.releaseInfo)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)
                    .frame(width: 300, alignment: .leading)
            }
            .frame(width: 300, alignment: .leading)
        }
    }
}

struct CatalogGrid: View {
    let items: [CatalogItem]
    let onSelect: (CatalogItem) -> Void

    private let columns = [GridItem(.adaptive(minimum: 300, maximum: 300), spacing: 28, alignment: .topLeading)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 36) {
            ForEach(items) { item in
                CatalogCard(item: item) { onSelect(item) }
            }
        }
        .focusSection()
    }
}

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var route: HomeRoute?

    var body: some View {
        Group {
            if !model.isSignedIn {
                emptyState(
                    icon: "books.vertical",
                    title: "Your library is empty",
                    detail: "Sign in with Stremio to sync your library and Continue Watching. Guest browsing shows popular movies and series on Home.",
                    primaryTitle: "Sign in"
                ) {
                    model.showSignIn()
                }
            } else if model.isLoadingLibrary && model.library.isEmpty {
                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.3)
                    Text("Loading your library…")
                        .font(.system(size: 25, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 80)
            } else if model.library.isEmpty {
                emptyState(
                    icon: "books.vertical",
                    title: "Your library is empty",
                    detail: "Titles you add to your Stremio library appear here.",
                    primaryTitle: "Reload library"
                ) {
                    Task { await model.loadLibrary() }
                }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 30) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Library")
                                .font(.system(size: 50, weight: .heavy))
                                .foregroundStyle(.white)
                            Text("\(model.library.count) titles")
                                .font(.system(size: 23, weight: .medium))
                                .foregroundStyle(.white.opacity(0.58))
                            Spacer()
                            FocusPillButton(kind: .glass, horizontalPadding: 22, verticalPadding: 12) {
                                Label("Reload", systemImage: "arrow.clockwise")
                                    .font(.system(size: 20, weight: .semibold))
                            } action: {
                                Task { await model.loadLibrary() }
                            }
                        }
                        CatalogGrid(items: model.library.map { $0.asCatalogItem }) { item in
                            route = HomeRoute(item: item, autoPlay: false)
                        }
                    }
                    .padding(.horizontal, 48)
                    .padding(.top, 122)
                    .padding(.bottom, 60)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            if model.isSignedIn && model.library.isEmpty && !model.isLoadingLibrary {
                await model.loadLibrary()
            }
        }
        .fullScreenCover(item: $route) { route in
            DetailView(item: route.item, autoPlay: route.autoPlay)
        }
    }

    private func emptyState(icon: String, title: String, detail: String, primaryTitle: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 20) {
            ZStack {
                Circle().fill(Color.appPurple.opacity(0.22)).frame(width: 132, height: 132)
                Image(systemName: icon)
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(Color.appPurpleLight)
            }
            Text(title)
                .font(.system(size: 40, weight: .heavy))
                .foregroundStyle(.white)
            Text(detail)
                .font(.system(size: 23, weight: .regular))
                .foregroundStyle(.white.opacity(0.68))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 820)
                .fixedSize(horizontal: false, vertical: true)
            FocusPillButton(kind: .primary) {
                Text(primaryTitle)
                    .font(.system(size: 23, weight: .bold))
            } action: {
                action()
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 48)
        .padding(.top, 90)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusSection()
    }
}
