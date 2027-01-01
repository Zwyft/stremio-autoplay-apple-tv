import SwiftUI
import UIKit
import ImageIO

extension Color {
    static let appBackground = Color(red: 0.027, green: 0.024, blue: 0.059)
    static let appBackgroundRaised = Color(red: 0.10, green: 0.075, blue: 0.20)
    static let appPurple = Color(red: 0.357, green: 0.294, blue: 0.878)
    static let appPurpleLight = Color(red: 0.61, green: 0.56, blue: 1.0)
    static let appGold = Color(red: 0.93, green: 0.79, blue: 0.49)
    static let appGoldBright = Color(red: 1.0, green: 0.90, blue: 0.72)
    static let appPanel = Color.white.opacity(0.075)
    static let appPanelStrong = Color.white.opacity(0.14)
    static let appRed = Color(red: 0.96, green: 0.24, blue: 0.30)
    static let appInk = Color(red: 0.09, green: 0.075, blue: 0.06)
}

// MARK: - Image loading and cache

final class RemoteImageCache {
    static let shared = RemoteImageCache()
    private let cache = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let lock = NSLock()

    private init() {
        cache.countLimit = 180
        cache.totalCostLimit = 80 * 1024 * 1024
        URLCache.shared = URLCache(memoryCapacity: 24 * 1024 * 1024, diskCapacity: 160 * 1024 * 1024, diskPath: "stremio-autoplay-images")
    }

    func cached(for key: String) -> UIImage? {
        return cache.object(forKey: key as NSString)
    }

    func image(url: URL, maxPixel: Int) async -> UIImage? {
        let key = "\(url.absoluteString)#\(maxPixel)"
        if let hit = cache.object(forKey: key as NSString) { return hit }

        lock.lock()
        let task: Task<UIImage?, Never>
        if let existing = inFlight[key] {
            task = existing
            lock.unlock()
        } else {
            task = Task.detached(priority: .utility) {
                return await RemoteImageCache.fetch(url: url, maxPixel: maxPixel)
            }
            inFlight[key] = task
            lock.unlock()
        }

        let loaded = await task.value
        if let loaded = loaded {
            let cost = max(1, Int(loaded.size.width * loaded.size.height * 4))
            cache.setObject(loaded, forKey: key as NSString, cost: cost)
        }
        lock.lock()
        inFlight.removeValue(forKey: key)
        lock.unlock()
        return loaded
    }

    private static func fetch(url: URL, maxPixel: Int) async -> UIImage? {
        var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
        request.setValue("StremioAutoplayTV/0.2 (tvOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        guard !data.isEmpty else { return nil }
        return downsample(data: data, maxPixel: maxPixel)
    }

    private static func downsample(data: Data, maxPixel: Int) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return UIImage(data: data)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return UIImage(cgImage: cgImage)
        }
        return UIImage(data: data)
    }
}

struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    var maxPixel: Int = 900
    var showsPlaceholder: Bool = true
    @State private var image: UIImage?

    init(url: URL?, contentMode: ContentMode = .fill, maxPixel: Int = 900, showsPlaceholder: Bool = true) {
        self.url = url
        self.contentMode = contentMode
        self.maxPixel = maxPixel
        self.showsPlaceholder = showsPlaceholder
        if let url = url, let cached = RemoteImageCache.shared.cached(for: "\(url.absoluteString)#\(maxPixel)") {
            _image = State(initialValue: cached)
        }
    }

    var body: some View {
        ZStack {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if showsPlaceholder {
                placeholder
            }
        }
        .task(id: "\(url?.absoluteString ?? "")#\(maxPixel)") {
            guard let url = url else { return }
            let key = "\(url.absoluteString)#\(maxPixel)"
            if let cached = RemoteImageCache.shared.cached(for: key) {
                image = cached
                return
            }
            let loaded = await RemoteImageCache.shared.image(url: url, maxPixel: maxPixel)
            guard !Task.isCancelled, let loaded = loaded else { return }
            image = loaded
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Color.appBackgroundRaised, Color.appPurple.opacity(0.28)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "film")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.28))
        }
    }
}

struct BrandLogoView: View {
    let url: URL?
    let title: String
    var maxWidth: CGFloat = 440
    var maxHeight: CGFloat = 150
    var fontSize: CGFloat = 62
    @State private var image: UIImage?

    private var pixelSize: Int { max(200, Int(maxHeight * 2)) }

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: maxWidth, maxHeight: maxHeight, alignment: .leading)
            } else {
                Text(title)
                    .font(.system(size: fontSize, weight: .heavy))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(.white)
                    .frame(maxWidth: maxWidth, alignment: .leading)
                    .shadow(color: .black.opacity(0.7), radius: 10, x: 0, y: 4)
            }
        }
        .task(id: "\(url?.absoluteString ?? "")#\(pixelSize)") {
            guard let url = url else { return }
            let key = "\(url.absoluteString)#\(pixelSize)"
            if let cached = RemoteImageCache.shared.cached(for: key) {
                image = cached
                return
            }
            let loaded = await RemoteImageCache.shared.image(url: url, maxPixel: pixelSize)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}

// MARK: - Focusable controls

struct FocusableCard<Content: View>: View {
    @Environment(\.isFocused) private var isFocused
    let cornerRadius: CGFloat
    let focusedScale: CGFloat
    let defaultFocusNamespace: Namespace.ID?
    let action: () -> Void
    let content: () -> Content

    init(cornerRadius: CGFloat = 16, focusedScale: CGFloat = 1.06, defaultFocusNamespace: Namespace.ID? = nil, action: @escaping () -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.cornerRadius = cornerRadius
        self.focusedScale = focusedScale
        self.defaultFocusNamespace = defaultFocusNamespace
        self.action = action
        self.content = content
    }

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
        Button(action: action) {
            content()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .scaleEffect(isFocused ? focusedScale : 1.0)
        .shadow(color: .black.opacity(0.34), radius: 10, x: 0, y: 8)
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius + 2)
                .stroke(Color.white.opacity(isFocused ? 0.92 : 0.0), lineWidth: 3)
                .padding(-3)
                .allowsHitTesting(false)
        )
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: isFocused)
    }
}

struct FocusPillButton<Label: View>: View {
    enum Kind {
        case primary
        case glass
    }

    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled
    var kind: Kind = .glass
    var horizontalPadding: CGFloat = 22
    var verticalPadding: CGFloat = 12
    let defaultFocusNamespace: Namespace.ID?
    let action: () -> Void
    let label: () -> Label

    init(kind: Kind = .glass, horizontalPadding: CGFloat = 22, verticalPadding: CGFloat = 12, defaultFocusNamespace: Namespace.ID? = nil, @ViewBuilder label: @escaping () -> Label, action: @escaping () -> Void) {
        self.kind = kind
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.defaultFocusNamespace = defaultFocusNamespace
        self.label = label
        self.action = action
    }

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
        Button(action: action) {
            label()
                .foregroundStyle(foreground)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .background(Capsule().fill(fill))
                .overlay(Capsule().stroke(border, lineWidth: isFocused ? 3 : 1))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .scaleEffect(isFocused ? 1.06 : 1.0)
        .opacity(isEnabled ? 1.0 : 0.42)
        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: isFocused)
    }

    private var fill: Color {
        switch kind {
        case .primary:
            return isFocused ? Color.appGoldBright : Color.appGold
        case .glass:
            return isFocused ? Color.appPurple.opacity(0.58) : Color.white.opacity(0.10)
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary:
            return Color.appInk
        case .glass:
            return Color.white.opacity(isFocused ? 1.0 : 0.92)
        }
    }

    private var border: Color {
        if isFocused {
            return kind == .primary ? Color.white.opacity(0.95) : Color.appPurpleLight
        }
        return kind == .primary ? Color.white.opacity(0.25) : Color.white.opacity(0.18)
    }
}

// MARK: - Top bar

struct TopBar: View {
    @EnvironmentObject var model: AppModel
    @Binding var tab: AppTab
    var onSearch: () -> Void = {}
    var onSettings: () -> Void = {}

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color.black.opacity(0.62), Color.black.opacity(0.28), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 132)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)

            HStack(spacing: 12) {
                HStack(spacing: 2) {
                    TopIconButton(systemImage: "slider.horizontal.3", label: "Settings", action: onSettings)
                    TopIconButton(systemImage: "magnifyingglass", label: "Search", action: onSearch)
                }
                .padding(5)
                .background(Capsule().fill(Color.black.opacity(0.34)))
                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))

                Spacer(minLength: 10)

                HStack(spacing: 4) {
                    ForEach(AppTab.allCases) { item in
                        TopTabButton(title: item.rawValue, selected: tab == item) {
                            tab = item
                        }
                    }
                }
                .padding(5)
                .background(Capsule().fill(Color.black.opacity(0.34)))
                .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))

                Spacer(minLength: 10)

                HStack(spacing: 10) {
                    TimelineView(.periodic(from: Date(), by: 30)) { context in
                        Text(AppFormat.time.string(from: context.date))
                            .font(.system(size: 18, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    TopProfileButton(isSignedIn: model.isSignedIn, initial: profileInitial, action: onSettings)
                }
                .padding(.leading, 18)
                .padding(.trailing, 5)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.black.opacity(0.34)))
                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
            }
            .padding(.horizontal, 42)
            .padding(.top, 22)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .focusSection()
    }

    private var profileInitial: String {
        if let email = model.user?.email, let first = email.first {
            return String(first).uppercased()
        }
        return "G"
    }
}

struct TopIconButton: View {
    @Environment(\.isFocused) private var isFocused
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white.opacity(isFocused ? 1.0 : 0.86))
                .frame(width: 46, height: 46)
                .background(Circle().fill(Color.white.opacity(isFocused ? 0.20 : 0.0)))
                .overlay(Circle().stroke(Color.appPurpleLight.opacity(isFocused ? 1.0 : 0.0), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .scaleEffect(isFocused ? 1.06 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.86), value: isFocused)
        .accessibilityLabel(label)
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
                .font(.system(size: 20, weight: selected ? .bold : .medium))
                .foregroundStyle(.white.opacity(selected || isFocused ? 1.0 : 0.68))
                .padding(.horizontal, 26)
                .padding(.vertical, 10)
                .background(
                    Capsule().fill(
                        selected ? Color.white.opacity(isFocused ? 0.26 : 0.17) :
                            (isFocused ? Color.white.opacity(0.14) : Color.clear)
                    )
                )
                .overlay(Capsule().stroke(Color.appPurpleLight.opacity(isFocused ? 0.9 : 0.0), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .scaleEffect(isFocused ? 1.04 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.86), value: isFocused)
    }
}

struct TopProfileButton: View {
    @Environment(\.isFocused) private var isFocused
    let isSignedIn: Bool
    let initial: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.appPurpleLight, Color.appPurple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                if isSignedIn {
                    Text(initial)
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(.white)
                } else {
                    Image(systemName: "person.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 38, height: 38)
            .overlay(Circle().stroke(Color.white.opacity(isFocused ? 0.95 : 0.25), lineWidth: isFocused ? 3 : 1))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .scaleEffect(isFocused ? 1.1 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.86), value: isFocused)
        .accessibilityLabel(isSignedIn ? "Account and settings" : "Settings")
    }
}

// MARK: - Shared building blocks

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 27, weight: .bold))
                .foregroundStyle(.white)
            if let subtitle = subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
            }
        }
    }
}

struct MetaBadge: View {
    let text: String
    var gold: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .heavy))
            .foregroundStyle(gold ? Color.appInk : Color.white.opacity(0.88))
            .padding(.horizontal, gold ? 9 : 0)
            .padding(.vertical, gold ? 4 : 0)
            .background(RoundedRectangle(cornerRadius: 5).fill(gold ? Color.appGold : Color.clear))
    }
}

struct CastAvatar: View {
    let name: String

    private var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    private var tint: Color {
        let palette: [Color] = [Color.appPurple, Color(red: 0.23, green: 0.42, blue: 0.78), Color(red: 0.62, green: 0.30, blue: 0.64), Color(red: 0.20, green: 0.48, blue: 0.46)]
        let sum = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[sum % palette.count]
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().fill(
                    LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                Text(initials)
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .frame(width: 64, height: 64)
            .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
            Text(name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 96)
        }
    }
}
