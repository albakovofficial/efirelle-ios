import SwiftUI

/// Рекомендации: живёт всё время работы главной, поэтому при переключении вкладок и обновлении
/// карточки не исчезают — новый список просто встаёт на место старого.
@MainActor
@Observable
final class RecommendedFeed {
    static let pageSize = 20

    private(set) var streams: [LiveStream] = []
    private(set) var total: Int?
    private(set) var isLoading = false
    /// Загружали хотя бы раз — заглушку больше не показываем.
    private(set) var hasLoaded = false

    /// Первая страница; уже загружено — ничего не делаем (обновление — `refresh`).
    func loadIfNeeded(from repository: any StreamRepository) async {
        guard !hasLoaded else { return }
        await loadMore(from: repository)
    }

    /// Потянули вниз: свежая первая страница заменяет список целиком, без пустого экрана.
    func refresh(from repository: any StreamRepository) async {
        guard let page = try? await repository.recommendedStreams(offset: 0, limit: Self.pageSize) else { return }
        streams = page.streams
        total = page.total
        hasLoaded = true
    }

    func loadMore(from repository: any StreamRepository) async {
        guard !isLoading, total.map({ streams.count < $0 }) ?? true else { return }
        isLoading = true
        defer { isLoading = false }
        guard let page = try? await repository.recommendedStreams(offset: streams.count, limit: Self.pageSize) else { return }
        let known = Set(streams.map(\.id))
        streams += page.streams.filter { !known.contains($0.id) }
        total = page.total
        hasLoaded = true
    }
}

/// Вкладка «Рекомендации»: только идущие эфиры в порядке рекомендаций для зрителя, крупными карточками.
/// Подгружаются страницами по мере прокрутки.
struct LiveTabView: View {
    let feed: RecommendedFeed

    @Environment(\.streamRepository) private var repository

    var body: some View {
        VStack(spacing: Spacing.l) {
            if feed.total == 0 {
                QuietCard()
            }
            LazyVGrid(columns: AdaptiveLayout.cardColumns, spacing: Spacing.l) {
                ForEach(feed.streams) { stream in
                    ChannelLink(channel: stream.channel, stream: stream) {
                        StreamCardView(stream: stream)
                    }
                    .onAppear {
                        if stream.id == feed.streams.last?.id { Task { await feed.loadMore(from: repository) } }
                    }
                }
            }
            if !feed.hasLoaded {
                SkeletonView(kind: .cards)
            } else if feed.isLoading {
                ProgressView().frame(maxWidth: .infinity, minHeight: TapTarget.minimum)
            }
        }
        .task { await feed.loadIfNeeded(from: repository) }
    }
}
