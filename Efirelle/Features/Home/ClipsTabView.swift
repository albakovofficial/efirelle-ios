import SwiftUI

/// Вкладка «Клипы»: популярные клипы недели во всю ширину.
struct ClipsTabView: View {
    @Environment(\.streamRepository) private var repository
    @State private var state: LoadState<[Clip]> = .idle

    var body: some View {
        Group {
            switch state {
            case .loaded(let clips) where clips.isEmpty:
                ContentUnavailableView(
                    "Клипов пока нет",
                    systemImage: "scissors",
                    description: Text("Нажмите «Клип» во время эфира — лучшие 30 секунд появятся здесь.")
                )
            case .loaded(let clips):
                ClipsStripView(clips: clips, isVertical: true)
            case .failed(let message):
                ContentUnavailableView("Клипы не загрузились", systemImage: "wifi.exclamationmark", description: Text(message))
            default:
                ProgressView().frame(maxWidth: .infinity).padding()
            }
        }
        .task { await load() }
    }

    private func load() async {
        if let result = await LoadState<[Clip]>.result(of: { try await repository.popularClips() }) {
            state = result
        }
    }
}
