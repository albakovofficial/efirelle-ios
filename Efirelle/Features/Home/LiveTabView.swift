import SwiftUI

/// Вкладка «Рекомендации»: идущие эфиры в порядке рекомендаций для зрителя, крупными карточками.
/// Сначала несколько, остальные — по кнопке «Показать ещё», чтобы ниже были видны записи и клипы.
struct LiveTabView: View {
    static let pageSize = 6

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
                    NavigationLink(value: stream.channel) {
                        StreamCardView(stream: stream)
                    }
                    .buttonStyle(.plain)
                }
            }
            if isLoading {
                if streams.isEmpty {
                    SkeletonView(kind: .cards)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: TapTarget.minimum)
                }
            } else if let total, streams.count < total {
                Button {
                    Task { await loadMore() }
                } label: {
                    Text("Показать ещё")
                        .font(.brandCallout)
                        .frame(maxWidth: .infinity, minHeight: TapTarget.minimum)
                }
                .buttonStyle(.bordered)
                .tint(Palette.accent)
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
