import SwiftUI

struct HomeRoute: Identifiable {
    let id = UUID()
    let item: CatalogItem
    let autoPlay: Bool
}

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var route: HomeRoute?

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 30) {
                if let hero = model.homeRows.first?.items.first {
                    HeroView(item: hero) {
                        route = HomeRoute(item: hero, autoPlay: false)
                    } onPlay: {
                        route = HomeRoute(item: hero, autoPlay: true)
                    }
                }

                if model.isLoadingHome && model.homeRows.isEmpty {
                    HStack(spacing: 14) {
                        ProgressView()
                        Text("Loading catalogs…")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.horizontal, 50)
                    .padding(.top, 30)
                }

                if let message = model.homeMessage, !message.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(message)
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                        Button("Try again") {
                            Task { await model.loadHome() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.appPurple)
                    }
                    .padding(.horizontal, 50)
                }

                if !model.library.isEmpty {
                    ContinueWatchingRow(items: Array(model.library.prefix(14))) { item in
                        route = HomeRoute(item: item.asCatalogItem, autoPlay: false)
                    }
                }

                ForEach(model.homeRows) { row in
                    CatalogRow(row: row) { item in
                        route = HomeRoute(item: item, autoPlay: false)
                    }
                }

                if model.homeRows.isEmpty && !model.isLoadingHome && model.homeMessage == nil {
                    Text("No catalogs yet. Pull to refresh or open Settings.")
                        .font(.system(size: 21))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 50)
                }
            }
            .padding(.bottom, 60)
        }
        .task {
            if model.homeRows.isEmpty && !model.isLoadingHome {
                await model.loadHome()
            }
        }
        .fullScreenCover(item: $route) { route in
            DetailView(item: route.item, autoPlay: route.autoPlay)
        }
    }
}

struct HeroView: View {
    let item: CatalogItem
    let onOpen: () -> Void
    let onPlay: () -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: item.backgroundURL ?? item.posterURL, contentMode: .fill)
                .frame(maxWidth: .infinity)
                .frame(height: 470)
                .clipped()
            LinearGradient(
                colors: [Color.black.opacity(0.10), Color.black.opacity(0.45), Color.appBackground],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 470)

            VStack(alignment: .leading, spacing: 14) {
                Text(item.type == "series" ? "SERIES" : "MOVIE")
                    .font(.system(size: 15, weight: .heavy))
                    .tracking(2)
                    .foregroundStyle(Color.appGold)
                Text(item.name)
                    .font(.system(size: 62, weight: .heavy))
                    .lineLimit(2)
                    .shadow(color: .black.opacity(0.6), radius: 12, x: 0, y: 4)
                if !item.metaLine.isEmpty {
                    Text(item.metaLine)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.86))
                }
                if !item.description.isEmpty {
                    Text(item.description)
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(3)
                        .frame(maxWidth: 900, alignment: .leading)
                }
                HStack(spacing: 16) {
                    PrimaryActionButton(title: "Play", systemImage: "play.fill", action: onPlay)
                    SecondaryActionButton(title: "More info", systemImage: "info.circle", action: onOpen)
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 50)
            .padding(.bottom, 28)
        }
        .frame(height: 470)
        .clipped()
        .focusSection()
    }
}

struct CatalogRow: View {
    let row: HomeRow
    let onSelect: (CatalogItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(row.title)
                .font(.system(size: 27, weight: .bold))
                .padding(.horizontal, 50)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 24) {
                    ForEach(row.items) { item in
                        CatalogCard(item: item) { onSelect(item) }
                    }
                }
                .padding(.horizontal, 50)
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
        FocusableCard(action: onSelect) {
            VStack(alignment: .leading, spacing: 9) {
                ZStack(alignment: .topTrailing) {
                    RemoteImage(url: item.posterURL, contentMode: .fill)
                        .frame(width: 220, height: 330)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    if !item.imdbRating.isEmpty {
                        Text(item.imdbRating)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black)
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
                    .frame(width: 220, alignment: .leading)
                Text(item.releaseInfo.isEmpty ? " " : item.releaseInfo)
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 220, alignment: .leading)
            }
            .frame(width: 220, alignment: .leading)
        }
    }
}

struct ContinueWatchingRow: View {
    let items: [LibraryItem]
    let onSelect: (LibraryItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Continue Watching")
                .font(.system(size: 27, weight: .bold))
                .padding(.horizontal, 50)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 22) {
                    ForEach(items) { item in
                        ContinueCard(item: item) { onSelect(item) }
                    }
                }
                .padding(.horizontal, 50)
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
        FocusableCard(action: onSelect) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: safeURL(item.background ?? item.poster), contentMode: .fill)
                    .frame(width: 310, height: 176)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 18, weight: .bold))
                        .lineLimit(1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.25))
                            Capsule().fill(Color.appPurpleLight)
                                .frame(width: max(8, geo.size.width * min(1, max(0, item.progress))))
                        }
                    }
                    .frame(height: 5)
                }
                .padding(12)
            }
            .frame(width: 310, height: 176)
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject var model: AppModel
    @State private var route: HomeRoute?

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 240), spacing: 30)]

    var body: some View {
        Group {
            if !model.isSignedIn {
                VStack(spacing: 18) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 56, weight: .semibold))
                        .foregroundStyle(Color.appPurpleLight)
                    Text("Sign in to see your library")
                        .font(.system(size: 34, weight: .bold))
                    Text("Your Stremio library syncs from your account. Browse without an account from the Home tab.")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 700)
                    Button("Sign in") {
                        model.showSignIn()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.appPurple)
                    .font(.system(size: 21, weight: .bold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.isLoadingLibrary && model.library.isEmpty {
                VStack(spacing: 14) {
                    ProgressView()
                    Text("Loading your library…")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.library.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 52, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.4))
                    Text("Your library is empty")
                        .font(.system(size: 32, weight: .bold))
                    Text("Titles you add to your Stremio library appear here.")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.6))
                    Button("Reload library") {
                        Task { await model.loadLibrary() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 24) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Your Library")
                                .font(.system(size: 42, weight: .heavy))
                            Text("\(model.library.count) titles")
                                .font(.system(size: 20))
                                .foregroundStyle(.white.opacity(0.55))
                            Spacer()
                            Button {
                                Task { await model.loadLibrary() }
                            } label: {
                                Label("Reload", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(.bordered)
                        }
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 34) {
                            ForEach(model.library) { item in
                                CatalogCard(item: item.asCatalogItem) {
                                    route = HomeRoute(item: item.asCatalogItem, autoPlay: false)
                                }
                            }
                        }
                        .focusSection()
                    }
                    .padding(.horizontal, 50)
                    .padding(.top, 12)
                    .padding(.bottom, 60)
                }
            }
        }
        .task {
            if model.isSignedIn && model.library.isEmpty && !model.isLoadingLibrary {
                await model.loadLibrary()
            }
        }
        .fullScreenCover(item: $route) { route in
            DetailView(item: route.item, autoPlay: route.autoPlay)
        }
    }
}
