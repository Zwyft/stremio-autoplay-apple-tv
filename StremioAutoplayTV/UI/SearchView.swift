import SwiftUI

struct SearchView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [CatalogItem] = []
    @State private var isSearching = false
    @State private var message: String?
    @State private var lastQuery = ""
    @State private var route: HomeRoute?
    @State private var searchID = UUID()
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            RadialGradient(
                colors: [Color.appPurple.opacity(0.22), Color.clear],
                center: .topLeading,
                startRadius: 30,
                endRadius: 900
            )
            .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .center) {
                        Text("Search")
                            .font(.system(size: 50, weight: .heavy))
                            .foregroundStyle(.white)
                        Spacer()
                        FocusPillButton(kind: .glass, horizontalPadding: 18, verticalPadding: 10) {
                            Label("Close", systemImage: "xmark")
                                .font(.system(size: 20, weight: .semibold))
                        } action: {
                            dismiss()
                        }
                    }
                    .focusSection()

                    HStack(spacing: 14) {
                        HStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 21, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.65))
                            TextField("Movies or series", text: $query)
                                .font(.system(size: 26, weight: .medium))
                                .textFieldStyle(.plain)
                                .foregroundStyle(.white)
                                .focused($searchFocused)
                                .submitLabel(.search)
                                .onSubmit { runSearch() }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(searchFocused ? Color.appPurpleLight : Color.white.opacity(0.16), lineWidth: searchFocused ? 2 : 1))
                        .frame(maxWidth: 860)

                        FocusPillButton(kind: .primary) {
                            Label("Search", systemImage: "magnifyingglass")
                                .font(.system(size: 23, weight: .bold))
                        } action: {
                            runSearch()
                        }
                        .disabled(trimmedQuery.isEmpty)
                    }
                    .focusSection()

                    if isSearching {
                        HStack(spacing: 14) {
                            ProgressView()
                            Text("Searching…")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .padding(.top, 16)
                    } else if let message = message, !message.isEmpty {
                        Text(message)
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.top, 8)
                    } else if !results.isEmpty {
                        Text("Results for “\(lastQuery)”")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.65))
                        CatalogGrid(items: results) { item in
                            route = HomeRoute(item: item, autoPlay: false)
                        }
                    } else {
                        Text("Type a movie or series name, then press Search.")
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 48)
                .padding(.top, 48)
                .padding(.bottom, 60)
            }
        }
        .ignoresSafeArea(.container, edges: [.top, .leading, .trailing])
        .onExitCommand { dismiss() }
        .task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            searchFocused = true
        }
        .fullScreenCover(item: $route) { route in
            DetailView(item: route.item, autoPlay: route.autoPlay)
        }
    }

    private var trimmedQuery: String {
        return query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func runSearch() {
        let text = trimmedQuery
        guard !text.isEmpty else { return }
        let id = UUID()
        searchID = id
        lastQuery = text
        message = nil
        results = []
        isSearching = true
        Task {
            let combined = await withTaskGroup(of: (Int, [CatalogItem]).self) { group in
                for (index, type) in ["movie", "series"].enumerated() {
                    group.addTask {
                        let list = (try? await StremioAPI.search(type: type, query: text)) ?? []
                        return (index, list)
                    }
                }
                var lists = [[CatalogItem](), [CatalogItem]()]
                for await (index, list) in group {
                    if index < lists.count {
                        lists[index] = list
                    }
                }
                return lists[0] + lists[1]
            }
            guard searchID == id else { return }
            var seen = Set<String>()
            var unique: [CatalogItem] = []
            for item in combined where seen.insert(item.id).inserted {
                unique.append(item)
            }
            results = Array(unique.prefix(60))
            if results.isEmpty {
                message = "No results for “\(text)”. Check the spelling or try another title."
            }
            isSearching = false
        }
    }
}
