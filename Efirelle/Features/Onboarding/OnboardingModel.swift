import Foundation
import Observation

/// Первый запуск: интересные категории → кого отслеживать → уведомления.
/// После него главная и «Отслеживаемые» сразу не пустые, а уведомления разрешают охотнее, когда понятна польза.
@MainActor
@Observable
final class OnboardingModel {
    enum Step: Int, CaseIterable, Sendable {
        case categories, channels, notifications
    }

    /// Сколько каналов предложить.
    static let suggestionsLimit = 12

    private(set) var step: Step = .categories
    private(set) var categories: LoadState<[StreamCategory]> = .idle
    private(set) var channels: LoadState<[ChannelStatus]> = .idle
    private(set) var pickedCategories: Set<StreamCategory.ID> = []
    private(set) var pickedChannels: Set<Channel.ID> = []
    private(set) var isFinishing = false
    /// Для какого набора категорий загружены каналы — вернулись и поменяли выбор, значит грузим заново.
    private var channelsFor: Set<StreamCategory.ID>?

    func loadCategories(from repository: any StreamRepository) async {
        guard categories.value == nil else { return }
        categories = .loading
        if let result = await LoadState<[StreamCategory]>.result(of: { try await repository.categories() }) {
            categories = result
        }
    }

    func loadChannels(from repository: any StreamRepository) async {
        guard channelsFor != pickedCategories || channels.value == nil else { return }
        let picked = pickedCategories
        channels = .loading
        let ordered = (categories.value ?? []).map(\.id).filter(picked.contains)
        if let result = await LoadState<[ChannelStatus]>.result(of: {
            try await repository.suggestedChannels(categories: ordered, limit: Self.suggestionsLimit)
        }) {
            channels = result
            channelsFor = picked
            // Тех, кто сейчас в эфире в выбранных категориях, отмечаем сразу — снять можно одним касанием.
            pickedChannels = Set(result.value?.filter { $0.stream != nil && picked.contains($0.stream?.categoryID ?? "") }.prefix(3).map(\.id) ?? [])
        }
    }

    func toggle(category id: StreamCategory.ID) {
        if pickedCategories.contains(id) { pickedCategories.remove(id) } else { pickedCategories.insert(id) }
    }

    func toggle(channel id: Channel.ID) {
        if pickedChannels.contains(id) { pickedChannels.remove(id) } else { pickedChannels.insert(id) }
    }

    func isPicked(category id: StreamCategory.ID) -> Bool { pickedCategories.contains(id) }
    func isPicked(channel id: Channel.ID) -> Bool { pickedChannels.contains(id) }

    var canContinue: Bool {
        switch step {
        case .categories: !pickedCategories.isEmpty
        case .channels, .notifications: true
        }
    }

    func next() {
        if let following = Step(rawValue: step.rawValue + 1) { step = following }
    }

    func back() {
        if let previous = Step(rawValue: step.rawValue - 1) { step = previous }
    }

    /// Подписывается на отмеченные каналы. Гость — запоминаем выбор и подпишемся после входа.
    /// Возвращает, на сколько каналов подписались (или подпишемся).
    @discardableResult
    func applyFollows(signedIn: Bool, repository: any StreamRepository) async -> Int {
        let slugs = (channels.value ?? []).map(\.id).filter(pickedChannels.contains)
        guard !slugs.isEmpty else { return 0 }
        guard signedIn else {
            PendingFollows.save(slugs)
            return slugs.count
        }
        isFinishing = true
        defer { isFinishing = false }
        return await PendingFollows.follow(slugs, using: repository)
    }
}

/// Показан ли первый запуск. Один раз на установку.
enum OnboardingStore {
    private static let key = "efirelle.onboarding.done"

    static func isNeeded(_ defaults: UserDefaults = .standard) -> Bool { !defaults.bool(forKey: key) }
    static func markDone(_ defaults: UserDefaults = .standard) { defaults.set(true, forKey: key) }
}

/// Каналы, отмеченные в первом запуске до входа: подписываемся на них, как только человек войдёт.
enum PendingFollows {
    private static let key = "efirelle.onboarding.pendingFollows"

    static func save(_ slugs: [Channel.ID], defaults: UserDefaults = .standard) {
        defaults.set(slugs, forKey: key)
    }

    /// Забирает отложенные подписки (повторно не вернёт).
    static func take(defaults: UserDefaults = .standard) -> [Channel.ID] {
        let slugs = defaults.stringArray(forKey: key) ?? []
        defaults.removeObject(forKey: key)
        return slugs
    }

    /// Подписывается по очереди; ошибки отдельных каналов не мешают остальным. Возвращает, сколько получилось.
    @discardableResult
    static func follow(_ slugs: [Channel.ID], using repository: any StreamRepository) async -> Int {
        var followed = 0
        for slug in slugs {
            if (try? await repository.setFollowing(true, channel: slug))?.isFollowing == true {
                followed += 1
                Analytics.track(.follow, ["source": "onboarding"])
            }
        }
        if followed > 0 { NotificationCenter.default.post(name: .followingChanged, object: nil) }
        return followed
    }
}

extension Notification.Name {
    /// Подписки изменились («Отслеживать» на канале, выбор каналов при первом запуске) — главная и «Отслеживаемые» обновляются.
    static let followingChanged = Notification.Name("EfirelleFollowingChanged")
}
