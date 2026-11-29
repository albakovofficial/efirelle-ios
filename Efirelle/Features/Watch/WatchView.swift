import SwiftUI

/// Экран канала, как на Twitch. Идёт эфир — на iPhone видео во всю ширину сверху, под ним автор и «Отслеживать»,
/// всё остальное место — чат; на iPad чат справа. Касание аватара или имени открывает профиль канала,
/// эфир при этом продолжается в мини-плеере. Канал не в эфире — сразу профиль.
struct WatchView: View {
    @Environment(\.streamRepository) private var repository
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dismiss) private var dismiss
    @Environment(PushNotifications.self) private var push
    @State private var model: WatchViewModel
    /// Один плеер на эфир, мини-плеер в профиле и полный экран.
    @State private var playback = StreamPlayback()
    @State private var showsProfile = false
    /// iPhone лёжа: тот же экран эфира перестраивается во весь экран, как на Twitch.
    @State private var isFullscreen = false

    private let sideChatWidth: CGFloat = 380

    init(channel: Channel) {
        _model = State(initialValue: WatchViewModel(channel: channel))
    }

    var body: some View {
        LoadStateView(state: model.state, retry: { await model.load(from: repository) }, skeleton: .watch) { watch in
            if let stream = watch.stream {
                live(watch, stream)
            } else {
                ChannelProfileView(model: model, watch: watch)
            }
        }
        .background(Palette.background)
        .navigationTitle(model.state.value?.channel.name ?? model.channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isImmersive ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(isImmersive)
        .navigationDestination(isPresented: $showsProfile) {
            if let watch = model.state.value {
                ChannelProfileView(model: model, watch: watch, playback: playback) { showsProfile = false }
                    .navigationTitle(watch.channel.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.visible, for: .navigationBar)
                    .statusBarHidden(false)
            }
        }
        .task { await model.load(from: repository) }
        .task { await model.listen(to: repository) }
        // Снизу чат с полем ввода — нижняя панель ему мешает.
        .hidesTabBar()
    }

    /// iPhone и идёт эфир: видео до самого верха, без панели навигации и строки состояния — как на Twitch.
    private var isImmersive: Bool {
        // Лёжа на больших iPhone ширина «regular» — полный экран всё равно без панелей.
        (horizontalSizeClass != .regular || isFullscreen) && model.stream != nil
    }

    @ViewBuilder
    private func live(_ watch: ChannelWatch, _ stream: LiveStream) -> some View {
        if isFullscreen {
            FullscreenPlayerView(
                stream: stream,
                viewers: model.viewers,
                startedAt: Date.now.addingTimeInterval(-Double(stream.duration.components.seconds)),
                playback: playback,
                chat: model.chat,
                onExit: exitFullscreen
            )
            .ignoresSafeArea()
        } else if horizontalSizeClass == .regular {
            HStack(alignment: .top, spacing: Spacing.l) {
                ScrollView {
                    VStack(spacing: Spacing.m) {
                        player(stream, cornerRadius: Radius.l)
                        StreamInfoBar(model: model, watch: watch, stream: stream) { showsProfile = true }
                            .clipShape(.rect(cornerRadius: Radius.l))
                        if !model.markers.isEmpty {
                            StreamMomentsView(markers: model.markers)
                        }
                    }
                }
                ChatView(model: model.chat)
                    .frame(width: sideChatWidth)
            }
            .padding(Spacing.l)
        } else {
            VStack(spacing: 0) {
                player(stream, cornerRadius: 0)
                    // Чёрный фон уходит под вырез экрана, видео — сразу под ним.
                    .background(Color.black.ignoresSafeArea(edges: .top))
                StreamInfoBar(model: model, watch: watch, stream: stream) { showsProfile = true }
                Divider()
                ChatView(model: model.chat, isEmbedded: true)
            }
            .background(Palette.surface)
        }
    }

    private func player(_ stream: LiveStream, cornerRadius: CGFloat) -> some View {
        // На iPad свернуть, повернуть и смахнуть нечего — экран и так широкий.
        let isPhoneLayout = horizontalSizeClass != .regular
        let collapse: (() -> Void)? = isPhoneLayout ? { dismiss() } : nil
        let fullscreen: (() -> Void)? = isPhoneLayout ? { enterFullscreen() } : nil
        let swipe: (() -> Void)? = isPhoneLayout ? { swipedDown(stream) } : nil
        return PlayerView(
            stream: stream,
            viewers: model.viewers,
            isPaused: model.isPaused,
            chat: model.chat,
            playback: playback,
            keepsPlaying: showsProfile || isFullscreen,
            cornerRadius: cornerRadius,
            onCollapse: collapse,
            onFullscreen: fullscreen,
            onSwipeDown: swipe
        )
    }

    /// Кнопка поворота или iPhone повернули: экран сразу поворачивается, без окна, выезжающего снизу.
    private func enterFullscreen() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isFullscreen = true }
        OrientationLock.landscape()
    }

    private func exitFullscreen() {
        OrientationLock.reset()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isFullscreen = false }
    }

    /// Смахнули эфир вниз: он продолжается в картинке в картинке, экран закрывается.
    /// «Вернуть в приложение» в окошке снова открывает этот канал. Окошко невозможно (только звук) — просто назад.
    private func swipedDown(_ stream: LiveStream) {
        let channel = stream.channel.id
        let push = push
        let detached = playback.detachToPictureInPicture(streamID: stream.id) { push.open(channel: channel) }
        guard detached else {
            dismiss()
            return
        }
        // Закрываем экран, когда окошко уже появилось: иначе система не успеет забрать видео.
        Task {
            for _ in 0..<20 where !playback.isPictureInPictureActive {
                try? await Task.sleep(for: .milliseconds(100))
            }
            dismiss()
        }
    }

}

#Preview {
    NavigationStack {
        WatchView(channel: MockData.Channels.timur)
    }
    .environment(Session())
    .environment(PushNotifications())
}
