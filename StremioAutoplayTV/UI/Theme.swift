import SwiftUI
import UIKit
import ImageIO

extension Animation {
    /// Short, quick focus move so cards react as soon as the remote moves.
    static let focus = Animation.easeOut(duration: 0.16)
}

extension Color {
    static let appBackground = Color(red: 0.047, green: 0.043, blue: 0.067)
    static let appBackgroundRaised = Color(red: 0.10, green: 0.085, blue: 0.17)
    static let appPurple = Color(red: 0.549, green: 0.361, blue: 1.0)
    static let appPurpleLight = Color(red: 0.718, green: 0.580, blue: 1.0)
    static let appGold = Color(red: 0.93, green: 0.79, blue: 0.49)
    static let appGoldBright = Color(red: 1.0, green: 0.90, blue: 0.72)
    static let appPanel = Color.white.opacity(0.075)
    static let appPanelStrong = Color.white.opacity(0.14)
    static let appRed = Color(red: 0.96, green: 0.24, blue: 0.30)
    static let appInk = Color(red: 0.071, green: 0.067, blue: 0.102)
}

// MARK: - Image loading and cache

final class RemoteImageCache {
    static let shared = RemoteImageCache()
    private let cache = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let lock = NSLock()
    private let session: URLSession

    private init() {
        cache.countLimit = 320
        cache.totalCostLimit = 80 * 1024 * 1024
        let urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 220 * 1024 * 1024, diskPath: "stremio-autoplay-images")
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = urlCache
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.httpMaximumConnectionsPerHost = 6
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 40
        session = URLSession(configuration: configuration)
    }

    func cached(for key: String) -> UIImage? {
        return cache.object(forKey: key as NSString)
    }

    func image(url: URL, maxPixel: Int) async -> UIImage? {
        let key = "\(url.absoluteString)#\(maxPixel)"
        if let hit = cache.object(forKey: key as NSString) { return hit }
        let session = self.session

        let task: Task<UIImage?, Never> = sync {
            if let existing = inFlight[key] {
                return existing
            }
            let created = Task.detached(priority: .userInitiated) {
                return await RemoteImageCache.fetch(url: url, maxPixel: maxPixel, session: session)
            }
            inFlight[key] = created
            return created
        }

        let loaded = await task.value
        if let loaded = loaded {
            let cost = max(1, Int(loaded.size.width * loaded.size.height * 4))
            cache.setObject(loaded, forKey: key as NSString, cost: cost)
        }
        _ = sync {
            inFlight.removeValue(forKey: key)
        }
        return loaded
    }

    private func sync<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private static func fetch(url: URL, maxPixel: Int, session: URLSession) async -> UIImage? {
        var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request) else { return nil }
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
                    .transition(.opacity)
            } else if showsPlaceholder {
                placeholder
            }
        }
        .animation(.easeOut(duration: 0.12), value: image != nil)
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

    private var pixelSize: Int { max(420, Int(max(maxWidth, maxHeight * 2))) }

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
                    .minimumScaleFactor(0.55)
                    .foregroundStyle(.white)
                    .frame(maxWidth: maxWidth, maxHeight: maxHeight, alignment: .leading)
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

// MARK: - Focus helpers

/// Custom button style that removes the tvOS white focus platter while keeping focus and press handling.
struct SelfFocusButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        SelfFocusButtonBody(configuration: configuration, pressedScale: pressedScale)
    }
}

private struct SelfFocusButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let pressedScale: CGFloat

    var body: some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
            .focusEffectDisabled()
    }
}

extension ButtonStyle where Self == SelfFocusButtonStyle {
    static var selfFocus: SelfFocusButtonStyle { SelfFocusButtonStyle() }
}

/// Reads the focus state from inside a Button label, where the focus environment is valid.
struct FocusReader<Content: View>: View {
    @Environment(\.isFocused) private var isFocused
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(isFocused)
    }
}

// MARK: - Focusable controls

struct FocusableCard<Content: View>: View {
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
            FocusReader { focused in
                content()
                    .contentShape(Rectangle())
                    .scaleEffect(focused ? focusedScale : 1.0)
                    .shadow(color: .black.opacity(focused ? 0.40 : 0), radius: focused ? 14 : 0, x: 0, y: focused ? 8 : 0)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius + 2)
                            .stroke(Color.white.opacity(focused ? 0.92 : 0.0), lineWidth: 3)
                            .padding(-3)
                            .allowsHitTesting(false)
                    )
                    .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct FocusPillButton<Label: View>: View {
    enum Kind {
        case primary
        case white
        case glass
    }

    @Environment(\.isEnabled) private var isEnabled
    var kind: Kind = .glass
    var horizontalPadding: CGFloat = 22
    var verticalPadding: CGFloat = 12
    let defaultFocusNamespace: Namespace.ID?
    let focusBinding: FocusState<Bool>.Binding?
    let action: () -> Void
    let label: () -> Label

    init(kind: Kind = .glass, horizontalPadding: CGFloat = 22, verticalPadding: CGFloat = 12, defaultFocusNamespace: Namespace.ID? = nil, focusBinding: FocusState<Bool>.Binding? = nil, @ViewBuilder label: @escaping () -> Label, action: @escaping () -> Void) {
        self.kind = kind
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.defaultFocusNamespace = defaultFocusNamespace
        self.focusBinding = focusBinding
        self.label = label
        self.action = action
    }

    var body: some View {
        Group {
            if let namespace = defaultFocusNamespace {
                focusableButton.prefersDefaultFocus(true, in: namespace)
            } else {
                focusableButton
            }
        }
    }

    private var focusableButton: some View {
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
                label()
                    .foregroundStyle(foreground(focused))
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, verticalPadding)
                    .background(Capsule().fill(fill(focused)))
                    .overlay(Capsule().stroke(border(focused), lineWidth: focused ? 3 : 1))
                    .scaleEffect(focused ? 1.06 : 1.0)
                    .opacity(isEnabled ? 1.0 : 0.42)
                    .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }

    private func fill(_ focused: Bool) -> Color {
        switch kind {
        case .primary:
            return focused ? Color.appGoldBright : Color.appGold
        case .white:
            return focused ? Color.white : Color.white.opacity(0.93)
        case .glass:
            return focused ? Color.appPurple.opacity(0.78) : Color.white.opacity(0.10)
        }
    }

    private func foreground(_ focused: Bool) -> Color {
        switch kind {
        case .primary, .white:
            return Color.appInk
        case .glass:
            return Color.white.opacity(focused ? 1.0 : 0.92)
        }
    }

    private func border(_ focused: Bool) -> Color {
        if focused {
            return kind == .glass ? Color.appPurpleLight : Color.white.opacity(0.95)
        }
        return kind == .glass ? Color.white.opacity(0.18) : Color.white.opacity(0.25)
    }
}

// MARK: - Top bar

struct TopBar: View {
    @Environment(AppModel.self) private var model
    @Binding var tab: AppTab
    var onSearch: () -> Void = {}
    var onSettings: () -> Void = {}

    private static let clockStart: Date = {
        let calendar = Calendar.current
        let now = Date()
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        return calendar.date(from: parts) ?? now
    }()

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color.black.opacity(0.62), Color.black.opacity(0.28), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 150)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)

            HStack(spacing: 14) {
                HStack(spacing: 0) {
                    TopIconButton(systemImage: "slider.horizontal.3", label: "Settings", action: onSettings)
                    Spacer(minLength: 0)
                    Rectangle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 1, height: 28)
                    Spacer(minLength: 0)
                    TopIconButton(systemImage: "magnifyingglass", label: "Search", action: onSearch)
                }
                .padding(.horizontal, 18)
                .frame(width: 264, height: 68)
                .background(Capsule().fill(Color.black.opacity(0.34)))
                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))

                Spacer(minLength: 10)

                HStack(spacing: 14) {
                    ForEach(AppTab.allCases) { item in
                        TopTabButton(title: item.rawValue, selected: tab == item) {
                            tab = item
                        }
                    }
                }
                .padding(6)
                .background(Capsule().fill(Color.black.opacity(0.34)))
                .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))

                Spacer(minLength: 10)

                HStack(spacing: 12) {
                    TimelineView(.periodic(from: Self.clockStart, by: 60)) { context in
                        Text(AppFormat.time.string(from: context.date))
                            .font(.system(size: 36, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    TopProfileButton(isSignedIn: model.isSignedIn, initial: profileInitial, action: onSettings)
                }
                .padding(.leading, 24)
                .padding(.trailing, 6)
                .frame(height: 68)
                .background(Capsule().fill(Color.black.opacity(0.34)))
                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
            }
            .padding(.horizontal, 40)
            .padding(.top, 16)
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
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                Image(systemName: systemImage)
                    .font(.system(size: 27, weight: .semibold))
                    .foregroundStyle(.white.opacity(focused ? 1.0 : 0.86))
                    .frame(width: 54, height: 54)
                    .background(Circle().fill(Color.white.opacity(focused ? 0.20 : 0.0)))
                    .overlay(Circle().stroke(Color.appPurpleLight.opacity(focused ? 1.0 : 0.0), lineWidth: 2))
                    .scaleEffect(focused ? 1.06 : 1.0)
                    .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
        .accessibilityLabel(label)
    }
}

struct TopTabButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
                Text(title)
                    .font(.system(size: 32, weight: selected ? .bold : .regular))
                    .foregroundStyle(.white.opacity(selected || focused ? 1.0 : 0.72))
                    .padding(.horizontal, 40)
                    .padding(.vertical, 8)
                    .background(
                        Capsule().fill(
                            selected ? Color.white.opacity(focused ? 0.26 : 0.18) :
                                (focused ? Color.white.opacity(0.16) : Color.clear)
                        )
                    )
                    .overlay(Capsule().stroke(Color.appPurpleLight.opacity(focused ? 0.9 : 0.0), lineWidth: 2))
                    .scaleEffect(focused ? 1.04 : 1.0)
                    .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
    }
}

struct TopProfileButton: View {
    let isSignedIn: Bool
    let initial: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FocusReader { focused in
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
                            .font(.system(size: 24, weight: .heavy))
                            .foregroundStyle(.white)
                    } else {
                        Image(systemName: "person.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 56, height: 56)
                .overlay(Circle().stroke(Color.white.opacity(focused ? 0.95 : 0.25), lineWidth: focused ? 3 : 1))
                .scaleEffect(focused ? 1.1 : 1.0)
                .animation(.focus, value: focused)
            }
        }
        .buttonStyle(.selfFocus)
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
            .font(.system(size: 20, weight: .heavy))
            .foregroundStyle(gold ? Color.appInk : Color.white.opacity(0.88))
            .padding(.horizontal, gold ? 10 : 0)
            .padding(.vertical, gold ? 5 : 0)
            .background(RoundedRectangle(cornerRadius: 6).fill(gold ? Color.appGold : Color.clear))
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
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(
                    LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                Text(initials)
                    .font(.system(size: 38, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .frame(width: 124, height: 124)
            .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
            Text(name)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.80))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 168)
        }
    }
}
