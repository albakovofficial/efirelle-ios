import SwiftUI

/// Корневая навигация: вкладки и своя нижняя панель с кнопкой эфира.
/// Эфир, запись или клип из уведомления, Live Activity или ссылки efirelle.ru открываются поверх.
struct RootView: View {
    @Environment(PushNotifications.self) private var push
    @Environment(Session.self) private var session
    @Environment(\.streamRepository) private var repository
    @State private var tab: AppTab = .home
    @State private var launcher = BroadcastLauncher()
    /// Эфир поверх вкладок и мини-плеер, как на Twitch.
    @State private var streams = StreamPresenter()
    /// Свой эфир из OBS или с другого устройства — кнопка эфира показывает «в эфире» и время.
    @State private var ownLive = MyLiveStatus.offline
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var push = push
        @Bindable var launcher = launcher
        TabView(selection: $tab) {
            ForEach(AppTab.allCases) { tab in
                screen(tab)
                    .tag(tab)
                    .toolbar(.hidden, for: .tabBar)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Spacing.xs) {
                // Свёрнутый эфир — над нижней панелью; ленты прокручиваются над ним.
                // Появляется сразу целиком, когда экран эфира уже сжался на его место, — и только потом тот исчезает
                // сверху: без полупрозрачного мгновения, когда оба просвечивают. Исчезает сразу — эфир растёт из него.
                if streams.isMini, let stream = streams.stream {
                    FloatingMiniPlayer(presenter: streams, stream: stream)
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.linear(duration: 0.01).delay(0.38)),
                            removal: .opacity.animation(.easeIn(duration: 0.08))
                        ))
                }
                AppTabBar(selection: $tab, broadcast: launcher.session, ownLive: ownLive, onGoLive: goLive)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { streams.dockTop = $0 }
            }
        }
        .overlay {
            if let channel = streams.channel {
                StreamOverlay(presenter: streams, channel: channel)
                    .id(streams.session)
                    // Появляется, вырастая из карточки (сам слой); закрывается — уезжает вниз.
                    .transition(.asymmetric(insertion: .identity, removal: .move(edge: .bottom).combined(with: .opacity)))
            }
        }
        .environment(streams)
        .environment(launcher)
        .fullScreenCover(isPresented: $launcher.isPresented) {
            if let ingest = launcher.ingest {
                BroadcastView(session: launcher.session, ingest: ingest)
            }
        }
        .signInSheet(isPresented: $launcher.needsSignIn)
        .alert("Эфир не открылся", isPresented: $launcher.showsError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(launcher.error ?? "")
        }
        .sheet(item: Binding(
            get: {
                // Каналы открываются поверх вкладок (ниже), а не отдельным окном.
                guard let link = push.pendingLink else { return nil }
                if case .channel = link { return nil }
                return link
            },
            set: { push.pendingLink = $0 }
        )) { link in
            DeepLinkView(link: link) { push.pendingLink = nil }
        }
        // Канал по ссылке, уведомлению или из картинки в картинке — тоже поверх вкладок, как из ленты.
        .onChange(of: push.pendingLink, initial: true) { _, link in
            guard case .channel(let slug) = link else { return }
            push.pendingLink = nil
            streams.open(.placeholder(slug))
        }
        .onOpenURL { push.open(url: $0) }
        // Раз в 10 секунд, пока приложение открыто: не начался ли свой эфир (например, из OBS).
        .task(id: PollKey(viewer: session.viewer?.id, active: scenePhase == .active)) {
            guard session.viewer != nil, scenePhase == .active else {
                ownLive = .offline
                return
            }
            while !Task.isCancelled {
                if let status = try? await repository.myLive() { ownLive = status }
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    @ViewBuilder
    private func screen(_ tab: AppTab) -> some View {
        switch tab {
        case .home: HomeView()
        case .search: SearchView()
        case .following: FollowingView()
        case .profile: ProfileView()
        }
    }

    private func goLive() {
        // Эфир уже идёт из OBS — открываем свой канал, а не камеру.
        if !launcher.session.isLive, ownLive.live, let viewer = session.viewer {
            push.open(channel: viewer.username)
            return
        }
        Task { await launcher.open(signedIn: session.viewer != nil, repository: repository) }
    }
}

/// Когда перезапускать опрос своего эфира: сменился пользователь или приложение свернули/открыли.
private struct PollKey: Equatable {
    let viewer: String?
    let active: Bool
}

#Preview {
    RootView()
        .environment(Session())
        .environment(PushNotifications())
}
