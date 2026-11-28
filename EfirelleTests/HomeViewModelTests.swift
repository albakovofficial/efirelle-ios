import Testing
@testable import Efirelle

@MainActor
@Suite("Главная")
struct HomeViewModelTests {
    @Test("Загружает ленту «Отслеживаемое»")
    func load() async throws {
        let model = HomeViewModel()
        await model.load(from: MockStreamRepository.instant)
        let feed = try #require(model.state.value)
        #expect(!feed.moments.isEmpty)
        #expect(feed.following.allSatisfy { $0.stream != nil })
    }

    @Test("Ошибка загрузки переводит экран в состояние ошибки")
    func failure() async {
        let model = HomeViewModel()
        var repository = MockStreamRepository.instant
        repository.failure = .offline
        await model.load(from: repository)
        guard case .failed(let message) = model.state else {
            Issue.record("Ожидалось состояние ошибки")
            return
        }
        #expect(message == APIError.offline.message)
    }
}
