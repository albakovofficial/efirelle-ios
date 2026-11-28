import SwiftUI

/// Главная: шапка, вкладки «Отслеживаемые · Рекомендации», под ними «Продолжить просмотр» и «Популярные клипы».
struct HomeView: View {
    @Environment(\.streamRepository) private var repository
    @Environment(Session.self) private var session
    @State private var model = HomeViewModel()
    @State private var tab: HomeTab = .following
    /// Меняется при обновлении — «Рекомендации» загружаются заново.
    @State private var refreshID = UUID()

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.l) {
                    HomeHeader(sparks: session.viewer?.sparks)
                    HomeTabPills(selection: $tab)
                    content
                }
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.s)
                .centered(maxWidth: AdaptiveLayout.contentWidth)
            }
            .background(Palette.background)
            .refreshable {
                refreshID = UUID()
                await model.load(from: repository)
            }
            // Своя шапка с логотипом вместо панели навигации; на следующих экранах панель обычная.
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
        }
        .task { await model.load(from: repository) }
        // Гостю отслеживать некого — сразу показываем рекомендации.
        .task(id: session.state) {
            if session.state == .guest { tab = .recommended }
        }
    }

    /// Вкладка, а под ней — общие для обеих вкладок «Продолжить просмотр» и «Популярные клипы».
    @ViewBuilder
    private var content: some View {
        switch tab {
        case .following:
            LoadStateView(state: model.state, retry: { await model.load(from: repository) }) { feed in
                FollowingTabView(feed: feed)
            }
        case .recommended:
            LiveTabView().id(refreshID)
        }
        if let feed = model.state.value {
            if !feed.continueWatching.isEmpty {
                ContinueWatchingStrip(items: feed.continueWatching)
                    .padding(.top, Spacing.s)
            }
            if !feed.clips.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionHeader(title: "Популярные клипы")
                    ClipsStripView(clips: feed.clips, style: .tall)
                }
                .padding(.top, Spacing.s)
            }
        }
    }
}

/// «Отслеживаемые»: все ваши каналы в эфире — крупными карточками (или «Эфиров сейчас нет»),
/// и анонсы, если они есть.
private struct FollowingTabView: View {
    let feed: HomeFeed

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            let live = feed.following.compactMap(\.stream)
            if live.isEmpty {
                QuietCard()
            } else {
                LazyVGrid(columns: AdaptiveLayout.cardColumns, spacing: Spacing.xl) {
                    ForEach(live) { stream in
                        NavigationLink(value: stream.channel) { StreamCardView(stream: stream) }
                            .buttonStyle(.plain)
                    }
                }
            }
            if !feed.upcoming.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionHeader(title: "Скоро в эфире", subtitle: "Нажмите «Напомнить» — пришлём уведомление")
                    ScheduleStripView(items: feed.upcoming)
                }
            }
        }
    }
}

#Preview {
    HomeView()
        .environment(Session())
        .environment(PushNotifications())
}
