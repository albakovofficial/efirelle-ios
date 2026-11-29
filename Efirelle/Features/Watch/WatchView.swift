import SwiftUI
import UIKit

/// Экран канала, как на Twitch. Идёт эфир — на iPhone видео во всю ширину сверху, под ним автор и «Отслеживать»,
/// всё остальное место — чат; на iPad чат справа. Касание аватара или имени открывает профиль канала,
/// эфир при этом продолжается в мини-плеере. Канал не в эфире — сразу профиль.
struct WatchView: View {
    @Environment(\.streamRepository) private var repository
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Компактная высота — iPhone лёжа: раскладка «во весь экран» следует за настоящим поворотом экрана.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var model: WatchViewModel
    /// Один плеер на эфир, мини-плеер в профиле и полный экран.
    @State private var playback: StreamPlayback
    /// Эфир поверх вкладок (как на Twitch): «свернуть» и смахивание вниз — в мини-плеер над нижней панелью.
    private let presenter: StreamPresenter
    @State private var showsProfile = false
    /// Во весь экран: тот же плеер растягивается, как на Twitch.
    @State private var isFullscreen = false
    /// Чат лёжа: сбоку, поверх видео или выключен (двойное касание).
    @State private var landscapeChat: LandscapeChat = .off
    /// Пишут в чат (открыта клавиатура): автор и «Отслеживать» уходят, чтобы над клавиатурой были видны сообщения.
    @State private var isTyping = false

    private let sideChatWidth: CGFloat = 380

    /// Открыли из карточки (видео уже есть) — данные канала и чат грузим после анимации, чтобы она не дёргалась.
    private let loadsAfterAnimation: Bool

    init(channel: Channel, preview: LiveStream? = nil, playback: StreamPlayback, presenter: StreamPresenter) {
        _model = State(initialValue: WatchViewModel(channel: channel, preview: preview))
        loadsAfterAnimation = preview != nil
        _playback = State(initialValue: playback)
        self.presenter = presenter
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
        .toolbar(hidesNavigationBar ? .hidden : .visible, for: .navigationBar)
        .toolbar {
            // Канал не в эфире — закрыть стрелкой вниз.
            if model.stream == nil {
                ToolbarItem(placement: .topBarLeading) {
                    Button { presenter.close() } label: {
                        Image(systemName: "chevron.down").font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("Закрыть")
                }
            }
        }
        // Время и заряд видны всегда, кроме полного экрана.
        .statusBarHidden(fullscreenLayout && model.stream != nil && !presenter.isMini)
        .persistentSystemOverlays(isFullscreen ? .hidden : .automatic)
        // Повернули iPhone — во весь экран и обратно; эфир свёрнут или открыт профиль — не трогаем.
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            guard UIDevice.current.userInterfaceIdiom == .phone, model.stream != nil, !showsProfile, !presenter.isMini else { return }
            switch UIDevice.current.orientation {
            case .landscapeLeft, .landscapeRight: enterFullscreen()
            case .portrait: exitFullscreen()
            default: break
            }
        }
        // Окно видео — у того, что сейчас на экране: экран эфира, профиль или мини-плеер над вкладками.
        .onChange(of: videoPlace, initial: true) { _, place in playback.place = place }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isTyping = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isTyping = false }
        // Мини-плееру нужны эфир и пауза автора.
        .onChange(of: model.stream?.id, initial: true) { presenter.stream = model.stream }
        .onChange(of: model.isPaused, initial: true) { _, paused in presenter.isPaused = paused }
        .navigationDestination(isPresented: $showsProfile) {
            if let watch = model.state.value {
                ChannelProfileView(model: model, watch: watch, playback: playback) { showsProfile = false }
                    .navigationTitle(watch.channel.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.visible, for: .navigationBar)
            }
        }
        .task {
            if loadsAfterAnimation { try? await Task.sleep(for: .milliseconds(500)) }
            await model.load(from: repository)
        }
        .task {
            if loadsAfterAnimation { try? await Task.sleep(for: .milliseconds(500)) }
            await model.listen(to: repository)
        }
    }

    private var videoPlace: StreamPlayback.Place {
        presenter.isMini ? .mini : showsProfile ? .profile : .stream
    }

    /// iPhone и идёт эфир: видео сразу под строкой состояния, без панели навигации — как на Twitch.
    private var hidesNavigationBar: Bool {
        // Лёжа на больших iPhone ширина «regular» — полный экран всё равно без панелей.
        // В мини-плеере не меняется: иначе при разворачивании панель исчезает и весь экран эфира с чатом вздрагивает.
        (horizontalSizeClass != .regular || verticalSizeClass == .compact || isFullscreen) && model.stream != nil
    }

    @ViewBuilder
    private func live(_ watch: ChannelWatch, _ stream: LiveStream) -> some View {
        if isWide, !isFullscreen {
            HStack(alignment: .top, spacing: Spacing.l) {
                ScrollView {
                    VStack(spacing: Spacing.m) {
                        player(stream, cornerRadius: Radius.l)
                            .aspectRatio(16 / 9, contentMode: .fit)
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
            phoneLayout(watch, stream)
        }
    }

    /// iPad (и не лёжа на iPhone): видео и автор слева, чат справа.
    private var isWide: Bool {
        horizontalSizeClass == .regular && verticalSizeClass == .regular
    }

    /// Раскладка «во весь экран»: iPhone уже лёжа или на iPad нажали «во весь экран».
    private var fullscreenLayout: Bool {
        verticalSizeClass == .compact || (isWide && isFullscreen)
    }

    /// iPhone: видео сверху, под ним автор и чат. Во весь экран это то же видео — оно растягивается вместе
    /// с поворотом экрана, автор и чат уходят; ничего не пересоздаётся, поэтому эфир не прерывается.
    private func phoneLayout(_ watch: ChannelWatch, _ stream: LiveStream) -> some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    player(stream, cornerRadius: 0)
                        .frame(height: fullscreenLayout ? proxy.size.height : proxy.size.width * 9 / 16)
                        // Слой эфира сворачивает экран ровно до этого места — в карточке и мини-плеере только видео.
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(StreamPresenter.screenSpace)) } action: { frame in
                            if !fullscreenLayout { presenter.videoFrame = frame }
                        }
                    if fullscreenLayout, landscapeChat == .side {
                        ChatView(model: model.chat, isEmbedded: true)
                            .frame(width: sideChatWidth - 40)
                            .transition(.move(edge: .trailing))
                    }
                }
                // Только под видео: фон-цвет (`.background(Color.black)`) сам уходит под строку состояния — была чёрная полоса.
                .background { Color.black }
                // Автор и чат плавно растворяются и появляются вместе с поворотом экрана — без чёрного экрана.
                if !fullscreenLayout {
                    VStack(spacing: 0) {
                        if !isTyping {
                            StreamInfoBar(model: model, watch: watch, stream: stream) { showsProfile = true }
                            Divider()
                        }
                        ChatView(model: model.chat, isEmbedded: true)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.spring(duration: 0.42, bounce: 0.1), value: landscapeChat)
            .animation(.smooth(duration: 0.25), value: isTyping)
            .animation(Self.fullscreenAnimation, value: fullscreenLayout)
        }
        .ignoresSafeArea(.container, edges: fullscreenLayout ? .all : [])
        .background(fullscreenLayout ? Color.black : Palette.surface)
        .animation(Self.fullscreenAnimation, value: fullscreenLayout)
    }

    private func player(_ stream: LiveStream, cornerRadius: CGFloat) -> some View {
        // На iPad свернуть и смахнуть нечего — экран и так широкий.
        let isPhoneLayout = !isWide || isFullscreen
        let presenter = presenter
        let collapse: (() -> Void)? = isPhoneLayout ? { presenter.minimize() } : nil
        // Смахнули вниз: экран идёт за пальцем и сворачивается в мини-плеер.
        let drag: ((CGFloat) -> Void)? = isPhoneLayout ? { presenter.drag(by: $0) } : nil
        let dragEnd: ((CGFloat, CGFloat) -> Void)? = isPhoneLayout ? { presenter.endDrag(translation: $0, predicted: $1) } : nil
        return PlayerView(
            stream: stream,
            viewers: model.viewers,
            isPaused: model.isPaused,
            chat: model.chat,
            playback: playback,
            cornerRadius: cornerRadius,
            isFullscreen: fullscreenLayout,
            landscapeChat: $landscapeChat,
            onCollapse: collapse,
            onFullscreen: { enterFullscreen() },
            onExitFullscreen: { exitFullscreen() },
            onDrag: drag,
            onDragEnd: dragEnd
        )
    }

    /// Кнопка поворота или iPhone повернули: экран поворачивается, то же видео растягивается вместе с ним.
    private func enterFullscreen() {
        guard !isFullscreen else { return }
        if isWide {
            withAnimation(Self.fullscreenAnimation) { isFullscreen = true }
        } else {
            isFullscreen = true
            OrientationLock.landscape()
        }
    }

    /// Обратно вертикально: видео сжимается на место, автор и чат появляются вместе с поворотом.
    private func exitFullscreen() {
        guard isFullscreen else { return }
        if isWide {
            withAnimation(Self.fullscreenAnimation) { isFullscreen = false }
        } else {
            OrientationLock.reset()
            isFullscreen = false
        }
    }

    private static let fullscreenAnimation = Animation.spring(duration: 0.45, bounce: 0.08)
}

#Preview {
    NavigationStack {
        WatchView(channel: MockData.Channels.timur, playback: StreamPlayback(), presenter: StreamPresenter())
    }
    .environment(Session())
    .environment(PushNotifications())
}
