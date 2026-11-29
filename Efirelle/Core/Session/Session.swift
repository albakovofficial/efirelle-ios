import Foundation
import Observation

/// Кто сейчас в приложении. Один объект на всё приложение, лежит в окружении SwiftUI.
@MainActor
@Observable
final class Session {
    enum State: Equatable {
        /// Проверяем сохранённый ключ при запуске.
        case restoring
        case guest
        case signedIn(Viewer)
    }

    private(set) var state: State = .restoring
    /// Каналы, которые вы отслеживаете: экран эфира сразу показывает верную кнопку, не дожидаясь сервера.
    /// nil — список ещё не загрузили.
    private(set) var followed: Set<Channel.ID>?

    var viewer: Viewer? {
        if case .signedIn(let viewer) = state { viewer } else { nil }
    }

    /// Сохранённая сессия при запуске. Без сети остаёмся гостем — экраны покажут ошибку сами.
    func restore(using repository: any StreamRepository) async {
        let viewer = try? await repository.currentViewer()
        state = viewer.map(State.signedIn) ?? .guest
    }

    /// Обновить данные пользователя (например, искры после прогноза).
    func refresh(using repository: any StreamRepository) async {
        guard viewer != nil, let fresh = try? await repository.currentViewer() else { return }
        state = .signedIn(fresh)
    }

    /// Отслеживаете ли канал и ваш ли он; nil — пока неизвестно.
    func followStatus(of channel: Channel.ID) -> (isFollowing: Bool, isOwner: Bool)? {
        switch state {
        case .restoring:
            return nil
        case .guest:
            return (false, false)
        case .signedIn(let viewer):
            if viewer.username.caseInsensitiveCompare(channel) == .orderedSame { return (false, true) }
            guard let followed else { return nil }
            return (followed.contains(channel), false)
        }
    }

    /// Список отслеживаемых: после входа и когда подписки изменились.
    func loadFollowed(using repository: any StreamRepository) async {
        guard viewer != nil else {
            followed = nil
            return
        }
        guard let channels = try? await repository.followedChannels() else { return }
        followed = Set(channels.map(\.id))
    }

    func setFollowing(_ following: Bool, channel: Channel.ID) {
        guard followed != nil else { return }
        if following { followed?.insert(channel) } else { followed?.remove(channel) }
    }

    func signIn(_ viewer: Viewer) {
        state = .signedIn(viewer)
    }

    func signOut(using repository: any StreamRepository) async {
        await repository.logout()
        state = .guest
    }

    func deleteAccount(password: String, using repository: any StreamRepository) async throws {
        try await repository.deleteAccount(password: password)
        state = .guest
    }
}
