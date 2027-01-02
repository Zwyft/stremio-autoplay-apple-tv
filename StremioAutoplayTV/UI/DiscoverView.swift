import SwiftUI

struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @State private var route: HomeRoute?
    @State private var liveRoute: LiveRoute?

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Discover")
                        .font(.system(size: 50, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("Live TV, Sports and popular catalogs in one place.")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(.white.opacity(0.60))
                }
                .padding(.horizontal, 48)

                HStack(spacing: 24) {
                    DiscoverHubCard(
                        title: "Live TV",
                        subtitle: liveSubtitle,
                        systemImage: "dot.radiowaves.left.and.right",
                        tint: Color.appRed
                    ) {
                        liveRoute = .live
                    }
                    DiscoverHubCard(
                        title: "Sports",
                        subtitle: "Live sports channels and TV guide",
                        systemImage: "sportscourt.fill",
                        tint: Color.appPurpleLight
                    ) {
                        liveRoute = .sports
                    }
                }
                .padding(.horizontal, 48)
                .focusSection()

                if model.isLoadingHome && model.homeRows.isEmpty {
                    HStack(spacing: 14) {
                        ProgressView()
                        Text("Loading catalogs…")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white.opacity(0.70))
                    }
                    .padding(.horizontal, 48)
                }

                ForEach(model.homeRows) { row in
                    CatalogRow(row: row) { item in
                        route = HomeRoute(item: item, autoPlay: false)
                    }
                }

                if model.homeRows.isEmpty && !model.isLoadingHome {
                    Text(model.homeMessage ?? "No catalogs are available yet.")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.horizontal, 48)
                }
            }
            .padding(.top, 122)
            .padding(.bottom, 64)
        }
        .task {
            if model.homeRows.isEmpty && !model.isLoadingHome {
                await model.loadHome()
            }
        }
        .fullScreenCover(item: $route) { route in
            DetailView(item: route.item, autoPlay: route.autoPlay)
        }
        .fullScreenCover(item: $liveRoute) { route in
            LiveView(isSports: route.isSports)
        }
    }

    private var liveSubtitle: String {
        if model.liveChannels.isEmpty {
            return "Free channels from iptv-org"
        }
        return "\(model.liveChannels.count)+ free channels"
    }
}

struct DiscoverHubCard: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        FocusableCard(cornerRadius: 20, focusedScale: 1.04, action: action) {
            HStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(0.95), tint.opacity(0.45)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: systemImage)
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 82, height: 82)

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(26)
            .frame(width: 520, height: 150, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(
                        LinearGradient(
                            colors: [Color.appBackgroundRaised.opacity(0.92), Color.appBackgroundRaised.opacity(0.62)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.10), lineWidth: 1))
        }
    }
}
