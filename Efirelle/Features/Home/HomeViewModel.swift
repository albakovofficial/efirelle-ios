import Observation

/// Состояние главного экрана: вкладка «Отслеживаемое» загружается одним запросом.
@MainActor
@Observable
final class HomeViewModel {
    private(set) var state: LoadState<HomeFeed> = .idle

    /// При обновлении старая лента остаётся на экране до получения новой.
    func load(from repository: any StreamRepository) async {
        if state.value == nil {
            state = .loading
        }
        if let result = await LoadState<HomeFeed>.result(of: { try await repository.home() }) {
            state = result
        }
    }
}
