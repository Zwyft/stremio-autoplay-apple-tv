import SwiftUI

extension Color {
    static let appBackground = Color(red: 0.035, green: 0.03, blue: 0.06)
    static let appBackgroundRaised = Color(red: 0.075, green: 0.06, blue: 0.14)
    static let appPurple = Color(red: 0.357, green: 0.294, blue: 0.878)
    static let appPurpleLight = Color(red: 0.61, green: 0.56, blue: 1.0)
    static let appGold = Color(red: 0.96, green: 0.79, blue: 0.38)
    static let appPanel = Color.white.opacity(0.075)
    static let appPanelStrong = Color.white.opacity(0.14)
    static let appRed = Color(red: 0.96, green: 0.24, blue: 0.30)
}

struct FocusableCard<Content: View>: View {
    @Environment(\.isFocused) private var isFocused
    let action: () -> Void
    let content: () -> Content

    init(action: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.action = action
        self.content = content
    }

    var body: some View {
        Button(action: action) {
            content()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(isFocused ? 1.055 : 1.0)
        .shadow(color: isFocused ? Color.appPurple.opacity(0.55) : Color.black.opacity(0.25), radius: isFocused ? 14 : 7, x: 0, y: 8)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isFocused)
    }
}

struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill

    var body: some View {
        AsyncImage(url: url, transaction: Transaction(animation: .easeIn(duration: 0.18))) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: contentMode)
            case .failure:
                placeholder
            case .empty:
                placeholder
            @unknown default:
                placeholder
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Color.appBackgroundRaised, Color.appPurple.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "film")
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.35))
        }
    }
}

struct TopBar: View {
    @EnvironmentObject var model: AppModel
    @Binding var tab: AppTab

    var body: some View {
        HStack(spacing: 20) {
            HStack(spacing: 10) {
                Image(systemName: "play.tv.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Color.appPurpleLight)
                Text("STREMIO AUTOPLAY")
                    .font(.system(size: 18, weight: .heavy))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.9))
            }
            Spacer(minLength: 10)
            HStack(spacing: 6) {
                ForEach(AppTab.allCases) { item in
                    TopTabButton(title: item.rawValue, selected: tab == item) {
                        tab = item
                    }
                }
            }
            Spacer(minLength: 10)
            Button {
                tab = .settings
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: model.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
                    Text(model.accountLabel.isEmpty ? "Sign in" : model.accountLabel)
                        .lineLimit(1)
                }
                .font(.system(size: 16, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Capsule().fill(Color.white.opacity(0.09)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 48)
        .padding(.top, 26)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .focusSection()
    }
}

struct TopTabButton: View {
    @Environment(\.isFocused) private var isFocused
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 19, weight: selected ? .bold : .medium))
                .foregroundStyle(.white.opacity(selected || isFocused ? 1.0 : 0.72))
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
                .background(
                    Capsule().fill(selected ? Color.appPurple.opacity(0.9) : Color.white.opacity(isFocused ? 0.18 : 0.055))
                )
                .overlay(
                    Capsule().stroke(isFocused ? Color.appPurpleLight : Color.clear, lineWidth: 2)
                )
        }
        .buttonStyle(.plain)
        .scaleEffect(isFocused ? 1.04 : 1.0)
        .animation(.spring(response: 0.26, dampingFraction: 0.84), value: isFocused)
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
            if let subtitle = subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 17))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

struct PrimaryActionButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 22, weight: .bold))
                .padding(.horizontal, 10)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.appPurple)
    }
}

struct SecondaryActionButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 22, weight: .semibold))
                .padding(.horizontal, 10)
        }
        .buttonStyle(.bordered)
        .tint(.white.opacity(0.75))
    }
}
