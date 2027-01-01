import SwiftUI

struct SearchView: View {
    @State private var query = ""
    @State private var results: [CatalogItem] = []
    @State private var isSearching = false
    @State private var message: String?
    @State private var lastQuery = ""
    @State private var route: HomeRoute?
    @State private var searchID = UUID()

    private let columns = [GridItem(.adaptive(minimum: 220, maximum: 240), spacing: 28)]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 24) {
                Text("Search")
                    .font(.system(size: 46, weight: .heavy))
                    .padding(.horizontal, 50)

                HStack(spacing: 14) {
                    TextField("Movies or series", text: $query)
                        .font(.system(size: 23))
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.09)))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.16), lineWidth: 1))
                        .frame(maxWidth: 760)
                        .submitLabel(.search)
                        .onSubmit { runSearch() }
                    Button {
                        runSearch()
                    } label: {
                        Label("Search", systemImage: "magnifyingglass")
                            .font(.system(size: 20, weight: .bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.appPurple)
                    .disabled(trimmedQuery.isEmpty)
                }
                .padding(.horizontal, 50)
                .focusSection()

                if isSearching {
                    HStack(spacing: 14) {
                        ProgressView()
                        Text("Searching…")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .padding(.horizontal, 50)
                    .padding(.top, 20)
                } else if let message = message, !message.isEmpty {
                    Text(message)
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 50)
                        .padding(.top, 12)
                } else if !results.isEmpty {
                    Text("Results for “\(lastQuery)”")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.horizontal, 50)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 30) {
                        ForEach(results) { item in
                            CatalogCard(item: item) {
                                route = HomeRoute(item: item, autoPlay: false)
                            }
                        }
                    }
                    .padding(.horizontal, 50)
                    .padding(.bottom, 40)
                    .focusSection()
                } else {
                    Text("Type a movie or series name, then press Search.")
                        .font(.system(size: 21))
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.horizontal, 50)
                        .padding(.top, 12)
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 60)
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
