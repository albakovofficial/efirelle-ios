import SwiftUI

extension View {
    /// Вибрация на «Отслеживать»: подписались — короткий «успех», отписались — лёгкий щелчок.
    /// Одна и та же на канале, в первом запуске и в списках, чтобы действие ощущалось одинаково.
    func followFeedback(isFollowing: Bool) -> some View {
        sensoryFeedback(trigger: isFollowing) { _, following in
            following ? .success : .impact(weight: .light)
        }
    }
}
