import Observation

/// Вкладка «Поиск»: категории крупной сеткой и результаты поиска.
@MainActor
@Observable
final class SearchViewModel {
    private(set) var categories: LoadState<[StreamCategory]> = .idle
    private(set) var results: SearchResults?
    var query = ""

    var isSearching: Bool { !query.isBlank }

    func load(from repository: any StreamRepository) async {
        if categories.value == nil { categories = .loading }
        if let list = await LoadState<[StreamCategory]>.result(of: { try await repository.categories() }) {
            categories = list
        }
    }

    /// Ищем, когда пользователь перестал печатать.
    func search(using repository: any StreamRepository) async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            results = nil
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(350))
            results = try await repository.search(text)
        } catch {
            // Отмена (печатают дальше) или нет сети — оставляем прошлые результаты.
        }
    }
}
