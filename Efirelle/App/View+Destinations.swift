import SwiftUI

extension View {
    /// Переходы по `NavigationLink(value:)`: категория → её эфиры. Каналы открываются поверх вкладок (`ChannelLink`).
    /// Подключается в каждом `NavigationStack`.
    func appDestinations() -> some View {
        navigationDestination(for: StreamCategory.self) { category in
            CategoryView(category: category)
        }
    }
}
