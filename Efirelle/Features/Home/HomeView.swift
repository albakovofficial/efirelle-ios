import SwiftUI

/// Главная: шапка, вкладки-таблетки «Отслеживаемое · В эфире · Клипы».
/// Отслеживаемое — ваши каналы в эфире крупными карточками, «Продолжить просмотр», расписание и моменты.
struct HomeView: View {
    @Environment(\.streamRepository) private var repository
    @Environment(Session.self) private var session
    @State private var model = HomeViewModel()
    @State private var tab: HomeTab = .following
    /// Меняется при обновлении — вкладки «В эфире» и «Клипы» загружаются заново.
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
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .following:
            LoadStateView(state: model.state, retry: { await model.load(from: repository) }) { feed in
                FollowingTabView(feed: feed)
            }
        case .live:
            LiveTabView().id(refreshID)
        case .clips:
            ClipsTabView().id(refreshID)
        }
    }
}

/// «Отслеживаемое»: каналы в эфире во всю ширину (или «Эфиров сейчас нет»), «Продолжить просмотр»,
/// «Скоро в эфире» и живые моменты.
private struct FollowingTabView: View {
    let feed: HomeFeed

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxl) {
            let live = feed.following.compactMap(\.stream)
            if live.isEmpty {
                QuietCard()
            } else {
                LazyVGrid(columns: AdaptiveLayout.cardColumns, spacing: Spacing.l) {
                    ForEach(live) { stream in
                        NavigationLink(value: stream.channel) { StreamCardView(stream: stream) }
                            .buttonStyle(.plain)
                    }
                }
            }
            if !feed.continueWatching.isEmpty {
                ContinueWatchingStrip(items: feed.continueWatching)
            }
            if !feed.upcoming.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionHeader(title: "Скоро в эфире", subtitle: "Нажмите «Напомнить» — пришлём уведомление")
                    ScheduleStripView(items: feed.upcoming)
                }
            }
            if !feed.moments.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionHeader(title: "Живые моменты", subtitle: "Подключайтесь в самый разгар")
                    ScrollView(.horizontal) {
                        HStack(spacing: Spacing.s) {
                            ForEach(feed.moments) { moment in
                                NavigationLink(value: moment.channel) { MomentCardView(moment: moment) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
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
