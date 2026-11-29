import SwiftUI

/// Вкладка «Поиск»: категории крупной сеткой в 2 колонки, название — на самой обложке.
/// Недавние запросы появляются подсказками, когда открываешь поле поиска.
struct SearchView: View {
    @Environment(\.streamRepository) private var repository
    @State private var model = SearchViewModel()
    @State private var recent = RecentSearches()

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Group {
                if model.isSearching {
                    SearchResultsView(results: model.results) { recent.add(model.query) }
                } else {
                    LoadStateView(state: model.categories, retry: { await model.load(from: repository) }, skeleton: .grid) { categories in
                        ScrollView {
                            LazyVGrid(columns: AdaptiveLayout.tileColumns, spacing: Spacing.l) {
                                ForEach(categories) { category in
                                    NavigationLink(value: category) { CategoryCardView(category: category) }
                                        .buttonStyle(.plain)
                                }
                            }
                            .padding(Spacing.m)
                            .centered(maxWidth: AdaptiveLayout.contentWidth)
                        }
                    }
                    .refreshable { await model.load(from: repository) }
                }
            }
            .background(Palette.background)
            .navigationTitle("Поиск")
            .searchable(text: $model.query, prompt: "Каналы, эфиры, категории")
            .searchSuggestions {
                if model.query.isEmpty, !recent.items.isEmpty {
                    Section {
                        ForEach(recent.items, id: \.self) { item in
                            Label(item, systemImage: "clock")
                                .searchCompletion(item)
                                .swipeActions {
                                    Button("Убрать", systemImage: "xmark", role: .destructive) { recent.remove(item) }
                                }
                        }
                        Button("Очистить недавние", role: .destructive, action: recent.clear)
                    } header: {
                        Text("Недавние")
                    }
                }
            }
            .onSubmit(of: .search) { recent.add(model.query) }
            .appDestinations()
        }
        .task { await model.load(from: repository) }
        .task(id: model.query) { await model.search(using: repository) }
    }
}

/// Результаты поиска: каналы и категории. Нажатие на результат запоминает запрос в недавних.
private struct SearchResultsView: View {
    let results: SearchResults?
    let onOpen: () -> Void

    var body: some View {
        if let results {
            if results.isEmpty {
                ContentUnavailableView.search(text: results.query)
            } else {
                List {
                    if !results.channels.isEmpty {
                        Section("Каналы") {
                            ForEach(results.channels) { status in
                                ChannelLink(channel: status.channel, stream: status.stream) { ChannelStatusRow(status: status) }
                                    .simultaneousGesture(TapGesture().onEnded(onOpen))
                            }
                        }
                    }
                    if !results.categories.isEmpty {
                        Section("Категории") {
                            ForEach(results.categories) { category in
                                NavigationLink(value: category) { Label(category.name, systemImage: category.symbol) }
                                    .simultaneousGesture(TapGesture().onEnded(onOpen))
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        } else {
            SkeletonView(kind: .rows)
                .padding(Spacing.m)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

#Preview {
    SearchView()
}
