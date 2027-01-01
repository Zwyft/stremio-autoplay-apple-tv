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
    @EnvironmentObject var model: AppModel
    @State private var route: HomeRoute?
    @State private var liveRoute: LiveRoute?
    @State private var liveChannel: LiveChannel?
    @Environment(\.resetFocus) private var resetFocus
    @Namespace private var focusScope

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 26) {
                if let hero = model.homeRows.first?.items.first {
                    HeroView(item: hero, focusScope: focusScope) {
                        route = HomeRoute(item: hero, autoPlay: true)
                    } onOpen: {
                        route = HomeRoute(item: hero, autoPlay: false)
                    }
                    .padding(.bottom, 2)
                } else if model.isLoadingHome || model.homeRows.isEmpty {
                    if model.isLoadingHome {
                        HomeSkeletonView()
                    }
                }

                if let message = model.homeMessage, !message.isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(message)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white.opacity(0.84))
                        FocusPillButton(kind: .primary) {
                            Label("Try again", systemImage: "arrow.clockwise")
                                .font(.system(size: 20, weight: .bold))
                        } action: {
                            Task { await model.loadHome() }
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: 760, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Color.appPanel))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.10), lineWidth: 1))
                    .padding(.horizontal, 62)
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
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .padding(.horizontal, 62)
                        .padding(.top, 130)
                }
            }
            .padding(.bottom, 64)
        }
        .ignoresSafeArea(edges: .top)
        .focusScope(focusScope)
        .task {
            if model.homeRows.isEmpty && !model.isLoadingHome {
                await model.loadHome()
            }
            if model.liveChannels.isEmpty {
                Task { await model.loadLivePreview() }
            }
        }
        .onChange(of: model.homeRows.first?.items.first?.id) { _, newValue in
            guard newValue != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                resetFocus(in: focusScope)
            }
        }
        .fullScreenCover(item: $route) { route in
            DetailView(item: route.item, autoPlay: route.autoPlay)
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

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: item.backgroundURL ?? item.posterURL, contentMode: .fill, maxPixel: 1600)
                .frame(maxWidth: .infinity)
                .frame(height: 550)
                .clipped()

            LinearGradient(
                colors: [Color.black.opacity(0.62), Color.black.opacity(0.20), Color.clear],
                startPoint: .top,
                endPoint: .center
            )
            .frame(height: 550)
            .allowsHitTesting(false)

            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.58), Color.appBackground],
                startPoint: .center,
                endPoint: .bottom
            )
            .frame(height: 550)
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 11) {
                BrandLogoView(url: item.logoURL, title: item.name, maxWidth: 470, maxHeight: 140, fontSize: 58)
                    .frame(height: 142, alignment: .bottomLeading)

                HStack(spacing: 9) {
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
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(0.84))
                .lineLimit(1)

                if !item.description.isEmpty, item.description.lowercased() != "plot unknown." {
                    Text(item.description)
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(.white.opacity(0.80))
                        .lineLimit(2)
                        .frame(maxWidth: 900, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 14) {
                    FocusPillButton(kind: .primary, horizontalPadding: 28, verticalPadding: 13, defaultFocusNamespace: focusScope) {
                        Label("Play", systemImage: "play.fill")
                            .font(.system(size: 22, weight: .bold))
                    } action: {
                        onPlay()
                    }

                    FocusPillButton(kind: .glass) {
                        Label("More info", systemImage: "info.circle")
                            .font(.system(size: 20, weight: .semibold))
                    } action: {
                        onOpen()
                    }
                }
                .padding(.top, 5)
                .focusSection()
            }
            .padding(.horizontal, 62)
            .padding(.bottom, 22)
        }
        .frame(height: 550)
        .clipped()
        .focusSection()
    }
}

struct HomeSkeletonView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Color.appBackgroundRaised.opacity(0.75), Color.appBackground], startPoint: .top, endPoint: .bottom)
                    .frame(height: 550)
                VStack(alignment: .leading, spacing: 14) {
                    RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.13)).frame(width: 420, height: 110)
                    RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.10)).frame(width: 520, height: 20)
                    RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07)).frame(width: 760, height: 44)
                    RoundedRectangle(cornerRadius: 28).fill(Color.white.opacity(0.14)).frame(width: 170, height: 50)
                }
                .padding(.horizontal, 62)
                .padding(.bottom, 28)
            }

            HStack(spacing: 22) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.08)).frame(width: 220, height: 330)
                        RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07)).frame(width: 160, height: 16)
                    }
                }
            }
            .padding(.horizontal, 62)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ContinueWatchingRow: View {
    let items: [LibraryItem]
    let onSelect: (LibraryItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Continue Watching")
                .font(.system(size: 27, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 62)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 20) {
                    ForEach(items) { item in
                        ContinueCard(item: item) { onSelect(item) }
                    }
                }
                .padding(.horizontal, 62)
                .padding(.vertical, 10)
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
        FocusableCard(cornerRadius: 12, focusedScale: 1.07, action: onSelect) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: safeURL(item.background ?? item.poster), contentMode: .fill, maxPixel: 800)
                    .frame(width: 320, height: 180)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.84)], startPoint: .center, endPoint: .bottom)
                if let remaining = item.remainingText {
                    Text(remaining)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.72)))
                        .padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text(item.name)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.28))
                            Capsule().fill(Color.appPurpleLight)
                                .frame(width: max(8, geo.size.width * min(1, max(0, item.progress))))
                        }
                    }
                    .frame(height: 4)
                }
                .padding(12)
            }
            .frame(width: 320, height: 180)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}

struct LivePreviewRow: View {
    let channels: [LiveChannel]
    let onAll: () -> Void
    let onChannel: (LiveChannel) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Text("Live TV")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(.white)
                Circle()
                    .fill(Color.appRed)
                    .frame(width: 8, height: 8)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 62)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 18) {
                    LiveCircleCard(
                        title: "All channels",
                        subtitle: channels.isEmpty ? "Open Live TV" : "\(channels.count)+ channels",
                        logo: nil,
                        systemImage: "dot.radiowaves.left.and.right",
                        badge: "LIVE"
                    ) {
                        onAll()
                    }
                    ForEach(channels) { channel in
                        LiveCircleCard(
                            title: channel.name,
                            subtitle: channel.group.isEmpty ? "Live" : channel.group,
                            logo: channel.logo,
                            systemImage: nil,
                            badge: nil
                        ) {
                            onChannel(channel)
                        }
                    }
                }
                .padding(.horizontal, 62)
                .padding(.vertical, 10)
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
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color.appPurple.opacity(0.88), Color.appBackgroundRaised],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        if let logo = logo {
                            RemoteImage(url: logo, contentMode: .fit, maxPixel: 220)
                                .frame(width: 96, height: 96)
                                .clipShape(Circle())
                        } else if let systemImage = systemImage {
                            Image(systemName: systemImage)
                                .font(.system(size: 32, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        if let badge = badge {
                            Text(badge)
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.appRed))
                                .offset(y: 30)
                        }
                    }
                    .frame(width: 104, height: 104)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.white.opacity(focused ? 0.95 : 0.20), lineWidth: focused ? 3 : 1))
                    .scaleEffect(focused ? 1.08 : 1.0)

                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(focused ? 1.0 : 0.82))
                        .lineLimit(1)
                        .frame(width: 124)

                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.50))
                            .lineLimit(1)
                            .frame(width: 124)
                    }
                }
                .padding(.bottom, 2)
                .animation(.spring(response: 0.24, dampingFraction: 0.86), value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct CatalogRow: View {
    let row: HomeRow
    let onSelect: (CatalogItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(row.title)
                .font(.system(size: 27, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 62)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 22) {
                    ForEach(row.items) { item in
                        CatalogCard(item: item) { onSelect(item) }
                    }
                }
                .padding(.horizontal, 62)
                .padding(.vertical, 10)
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
        FocusableCard(cornerRadius: 12, focusedScale: 1.06, action: onSelect) {
            VStack(alignment: .leading, spacing: 9) {
                ZStack(alignment: .topTrailing) {
                    RemoteImage(url: item.posterURL, contentMode: .fill, maxPixel: 640)
                        .frame(width: 220, height: 330)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    if !item.imdbRating.isEmpty {
                        Text(item.imdbRating)
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundStyle(Color.appInk)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.appGold))
                            .padding(9)
                    }
                }
                .frame(width: 220, height: 330)
                Text(item.name)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(width: 220, height: 46, alignment: .topLeading)
                Text(item.releaseInfo.isEmpty ? " " : item.releaseInfo)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .frame(width: 220, alignment: .leading)
            }
            .frame(width: 220, alignment: .leading)
        }
    }
}

struct CatalogGrid: View {
    let items: [CatalogItem]
    let onSelect: (CatalogItem) -> Void

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 240), spacing: 26, alignment: .topLeading)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 30) {
            ForEach(items) { item in
                CatalogCard(item: item) { onSelect(item) }
            }
        }
        .focusSection()
    }
}

struct LibraryView: View {
    @EnvironmentObject var model: AppModel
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
                VStack(spacing: 14) {
                    ProgressView()
                    Text("Loading your library…")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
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
                    VStack(alignment: .leading, spacing: 24) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Library")
                                .font(.system(size: 44, weight: .heavy))
                                .foregroundStyle(.white)
                            Text("\(model.library.count) titles")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                            Spacer()
                            FocusPillButton(kind: .glass, horizontalPadding: 18, verticalPadding: 10) {
                                Label("Reload", systemImage: "arrow.clockwise")
                                    .font(.system(size: 18, weight: .semibold))
                            } action: {
                                Task { await model.loadLibrary() }
                            }
                        }
                        CatalogGrid(items: model.library.map { $0.asCatalogItem }) { item in
                            route = HomeRoute(item: item, autoPlay: false)
                        }
                    }
                    .padding(.horizontal, 62)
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
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(Color.appPurple.opacity(0.22)).frame(width: 120, height: 120)
                Image(systemName: icon)
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundStyle(Color.appPurpleLight)
            }
            Text(title)
                .font(.system(size: 36, weight: .heavy))
                .foregroundStyle(.white)
            Text(detail)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.white.opacity(0.64))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 760)
            FocusPillButton(kind: .primary) {
                Text(primaryTitle)
                    .font(.system(size: 20, weight: .bold))
            } action: {
                action()
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 62)
        .padding(.top, 90)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusSection()
    }
}
