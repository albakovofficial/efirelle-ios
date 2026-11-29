import Combine
import SwiftUI

/// Главная: шапка и вкладки. «Отслеживаемые» — ваши эфиры, «Продолжить просмотр» и «Популярные клипы»;
/// «Рекомендации» — только идущие эфиры.
struct HomeView: View {
    @Environment(\.streamRepository) private var repository
    @Environment(Session.self) private var session
    @State private var model = HomeViewModel()
    @State private var tab: HomeTab = .following
    /// «Рекомендации» — живут вместе с главной: переключение вкладок не загружает их заново.
    @State private var recommended = RecommendedFeed()
    /// Автовоспроизведение карточки в центре экрана (без звука).
    @State private var autoplay = FeedAutoplay()
    @State private var network = NetworkStatus.shared
    @AppStorage(AutoplayMode.storageKey) private var autoplayMode: AutoplayMode = .default
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// Эфир поверх вкладок: пока он открыт (или в мини-плеере), превью в ленте не играют.
    @Environment(StreamPresenter.self) private var streams: StreamPresenter?

    /// Лента видна: приложение открыто и эфир не открыт поверх.
    private var feedOnScreen: Bool {
        scenePhase == .active && streams?.channel == nil
    }

    var body: some View {
        NavigationStack {
            GeometryReader { viewport in
                let height = viewport.size.height
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Spacing.l) {
                        HomeHeader(sparks: session.viewer?.sparks)
                        HomeTabPills(selection: $tab)
                        content
                    }
                    .padding(.horizontal, Spacing.m)
                    .padding(.vertical, Spacing.s)
                    .centered(maxWidth: AdaptiveLayout.contentWidth)
                    // Только карточки ленты играют превью: экраны, открытые отсюда, его не получают.
                    .environment(\.feedAutoplay, autoplay)
                }
                .coordinateSpace(.named(FeedAutoplay.coordinateSpace))
                .onPreferenceChange(FeedCardsKey.self) { cards in
                    MainActor.assumeIsolated { autoplay.update(cards: cards, viewportHeight: height) }
                }
            }
            .background(Palette.background)
            .onAppear { autoplay.isVisible = feedOnScreen }
            // Открыли эфир или другую вкладку: играющий плеер оставляем экрану эфира.
            .onDisappear {
                autoplay.park()
                autoplay.isVisible = false
            }
            .refreshable {
                // Обновляем только видимую вкладку; карточки остаются на месте, пока не придёт новый список.
                switch tab {
                case .following: await model.load(from: repository)
                case .recommended: await recommended.refresh(from: repository)
                }
            }
            // Своя шапка с логотипом вместо панели навигации; на следующих экранах панель обычная.
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
        }
        .task { await model.load(from: repository) }
        // Нажали «Отслеживать» на канале — вкладка «Отслеживаемые» сразу с ним.
        .onReceive(NotificationCenter.default.publisher(for: .followingChanged)) { _ in
            Task { await model.load(from: repository) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { autoplay.stop() }
            autoplay.isVisible = feedOnScreen
        }
        // Открыли эфир из ленты — играющее превью переходит экрану эфира (тот продолжает с той же секунды);
        // закрыли эфир — превью снова играют.
        .onChange(of: streams?.channel?.id) { _, opened in
            if opened != nil { autoplay.park() }
            autoplay.isVisible = feedOnScreen
        }
        .task(id: AutoplayInputs(mode: autoplayMode, conditions: conditions)) {
            autoplay.mode = autoplayMode
            autoplay.conditions = conditions
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            autoplay.conditions = conditions
        }
        // Гостю отслеживать некого — сразу показываем рекомендации.
        .task(id: session.state) {
            if session.state == .guest { tab = .recommended }
        }
    }

    /// Сеть, батарея и «Уменьшение движения» — от них зависит, играть ли превью.
    private var conditions: AutoplayConditions {
        AutoplayConditions(
            isExpensiveNetwork: network.isExpensive,
            isLowData: network.isConstrained,
            isLowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            reduceMotion: reduceMotion
        )
    }

    /// «Отслеживаемые» — ваши эфиры, «Продолжить просмотр» и «Популярные клипы»; «Рекомендации» — только эфиры.
    @ViewBuilder
    private var content: some View {
        // Вкладки сменяются плавно: новая въезжает с той стороны, куда переехала синяя подложка.
        Group {
            switch tab {
            case .following:
                LoadStateView(state: model.state, retry: { await model.load(from: repository) }) { feed in
                    FollowingTabView(feed: feed)
                }
            case .recommended:
                LiveTabView(feed: recommended)
            }
        }
        .id(tab)
        .transition(
            .asymmetric(
                insertion: .opacity.combined(with: .offset(x: tab == .recommended ? 36 : -36)),
                removal: .opacity
            )
        )
    }
}

/// «Отслеживаемые»: все ваши каналы в эфире — крупными карточками (или «Эфиров сейчас нет»),
/// затем «Продолжить просмотр», «Популярные клипы» и анонсы, если они есть.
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
                        ChannelLink(channel: stream.channel, stream: stream) { StreamCardView(stream: stream) }
                    }
                }
            }
            if !feed.continueWatching.isEmpty {
                ContinueWatchingStrip(items: feed.continueWatching)
            }
            if !feed.clips.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionHeader(title: "Популярные клипы")
                    ClipsStripView(clips: feed.clips, style: .tall)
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

/// Всё, от чего зависит автовоспроизведение, — одним значением для `.task(id:)`.
private struct AutoplayInputs: Equatable {
    let mode: AutoplayMode
    let conditions: AutoplayConditions
}
