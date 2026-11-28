import Foundation
import Testing
@testable import Efirelle

@MainActor
@Suite("Первый запуск")
struct OnboardingTests {
    @Test("Дальше — только с выбранной категорией")
    func needsCategory() async {
        let model = OnboardingModel()
        await model.loadCategories(from: MockStreamRepository.instant)
        #expect(model.categories.value?.isEmpty == false)
        #expect(!model.canContinue)
        model.toggle(category: "music")
        #expect(model.canContinue)
        model.toggle(category: "music")
        #expect(!model.canContinue)
    }

    @Test("Каналы выбранных категорий — первыми, кто в эфире — уже отмечен")
    func suggestsChannels() async throws {
        let model = OnboardingModel()
        await model.loadCategories(from: MockStreamRepository.instant)
        model.toggle(category: "music")
        model.next()
        #expect(model.step == .channels)
        await model.loadChannels(from: MockStreamRepository.instant)
        let channels = try #require(model.channels.value)
        #expect(channels.first?.stream?.categoryID == "music")
        #expect(model.isPicked(channel: channels[0].id))
        model.toggle(channel: channels[0].id)
        #expect(!model.isPicked(channel: channels[0].id))
    }

    @Test("Шаги вперёд и назад не выходят за границы")
    func steps() {
        let model = OnboardingModel()
        model.back()
        #expect(model.step == .categories)
        model.next()
        model.next()
        model.next()
        #expect(model.step == .notifications)
        model.back()
        #expect(model.step == .channels)
    }

    @Test("Вошедший — подписываемся сразу; гость — после входа")
    func follows() async {
        let model = OnboardingModel()
        await model.loadCategories(from: MockStreamRepository.instant)
        model.toggle(category: "music")
        await model.loadChannels(from: MockStreamRepository.instant)
        let picked = (model.channels.value ?? []).filter { model.isPicked(channel: $0.id) }.map(\.id)
        #expect(!picked.isEmpty)

        let followed = await model.applyFollows(signedIn: true, repository: MockStreamRepository.instant)
        #expect(followed == picked.count)

        _ = PendingFollows.take()
        let saved = await model.applyFollows(signedIn: false, repository: MockStreamRepository.instant)
        #expect(saved == picked.count)
        #expect(PendingFollows.take() == picked)
        #expect(PendingFollows.take().isEmpty)
    }

    @Test("Первый запуск показывается один раз")
    func shownOnce() throws {
        let defaults = try #require(UserDefaults(suiteName: "OnboardingTests-\(UUID().uuidString)"))
        #expect(OnboardingStore.isNeeded(defaults))
        OnboardingStore.markDone(defaults)
        #expect(!OnboardingStore.isNeeded(defaults))
    }
}
