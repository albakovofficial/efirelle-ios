import SwiftUI

/// Вкладка «Рекомендации»: только идущие эфиры в порядке рекомендаций для зрителя, крупными карточками.
/// Подгружаются страницами по мере прокрутки.
struct LiveTabView: View {
    static let pageSize = 20

    @Environment(\.streamRepository) private var repository
    @State private var streams: [LiveStream] = []
    @State private var total: Int?
    @State private var isLoading = false

    var body: some View {
        VStack(spacing: Spacing.l) {
            if total == 0 {
                QuietCard()
            }
            LazyVGrid(columns: AdaptiveLayout.cardColumns, spacing: Spacing.l) {
                ForEach(streams) { stream in
                    ChannelLink(channel: stream.channel, stream: stream) {
                        StreamCardView(stream: stream)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if stream.id == streams.last?.id { Task { await loadMore() } }
                    }
                }
            }
            if isLoading {
                if streams.isEmpty {
                    SkeletonView(kind: .cards)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: TapTarget.minimum)
                }
            }
        }
        .task { if streams.isEmpty { await loadMore() } }
    }

    private func loadMore() async {
        guard !isLoading, total.map({ streams.count < $0 }) ?? true else { return }
        isLoading = true
        defer { isLoading = false }
        guard let page = try? await repository.recommendedStreams(offset: streams.count, limit: Self.pageSize) else { return }
        let known = Set(streams.map(\.id))
        streams += page.streams.filter { !known.contains($0.id) }
        total = page.total
    }
}
