import SwiftUI

/// Единое отображение загрузки и ошибки. Пока грузится — заготовка в форме будущего контента (`skeleton`).
/// Готовый контент рисует замыкание.
struct LoadStateView<Value, Content: View>: View {
    let state: LoadState<Value>
    let retry: @MainActor () async -> Void
    var skeleton: SkeletonKind? = .cards
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        switch state {
        case .idle, .loading:
            if let skeleton {
                SkeletonView(kind: skeleton)
                    .padding(Spacing.m)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
            } else {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .loaded(let value):
            content(value)
        case .failed(let message):
            ContentUnavailableView {
                Label("Не удалось загрузить", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Повторить") {
                    Task { await retry() }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}
