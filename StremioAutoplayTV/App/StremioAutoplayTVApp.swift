import SwiftUI

@main
struct StremioAutoplayTVApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.03, blue: 0.06).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "play.tv.fill")
                    .font(.system(size: 84, weight: .semibold))
                    .foregroundStyle(Color(red: 0.36, green: 0.29, blue: 0.88))
                Text("Stremio Autoplay")
                    .font(.system(size: 56, weight: .bold))
                Text("Press Play. The best stream starts by itself.")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
