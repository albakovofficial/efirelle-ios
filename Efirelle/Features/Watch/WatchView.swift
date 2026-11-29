import SwiftUI
import UIKit

/// Экран канала, как на Twitch. Идёт эфир — на iPhone видео во всю ширину сверху, под ним автор и «Отслеживать»,
/// всё остальное место — чат; на iPad чат справа. Касание аватара или имени открывает профиль канала,
/// эфир при этом продолжается в мини-плеере. Канал не в эфире — сразу профиль.
struct WatchView: View {
    @Environment(\.streamRepository) private var repository
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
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

    private let sideChatWidth: CGFloat = 380

    init(channel: Channel, preview: LiveStream? = nil, playback: StreamPlayback, presenter: StreamPresenter) {
        _model = State(initialValue: WatchViewModel(channel: channel, preview: preview))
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
        .toolbar(isImmersive ? .hidden : .visible, for: .navigationBar)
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
        .statusBarHidden(isImmersive)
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
        // Мини-плееру нужны эфир и пауза автора.
        .onChange(of: model.stream?.id, initial: true) { presenter.stream = model.stream }
        .onChange(of: model.isPaused, initial: true) { _, paused in presenter.isPaused = paused }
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
    }

    /// iPhone и идёт эфир: видео до самого верха, без панели навигации и строки состояния — как на Twitch.
    private var isImmersive: Bool {
        // Лёжа на больших iPhone ширина «regular» — полный экран всё равно без панелей.
        // Свёрнут в мини-плеер — строка состояния снова нужна вкладкам.
        (horizontalSizeClass != .regular || isFullscreen) && model.stream != nil && !presenter.isMini
    }

    @ViewBuilder
    private func live(_ watch: ChannelWatch, _ stream: LiveStream) -> some View {
        if horizontalSizeClass == .regular, !isFullscreen {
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

    /// iPhone: видео сверху, под ним автор и чат. Во весь экран это то же видео — оно плавно растягивается,
    /// автор и чат уходят; ничего не пересоздаётся, поэтому эфир не прерывается и не мелькает.
    private func phoneLayout(_ watch: ChannelWatch, _ stream: LiveStream) -> some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    player(stream, cornerRadius: 0)
                        .frame(height: isFullscreen ? proxy.size.height : proxy.size.width * 9 / 16)
                    if isFullscreen, landscapeChat == .side {
                        ChatView(model: model.chat, isEmbedded: true)
                            .frame(width: sideChatWidth - 40)
                            .transition(.move(edge: .trailing))
                    }
                }
                // Чёрный фон уходит под вырез экрана, видео — сразу под ним.
                .background(Color.black.ignoresSafeArea())
                if !isFullscreen {
                    StreamInfoBar(model: model, watch: watch, stream: stream) { showsProfile = true }
                    Divider()
                    ChatView(model: model.chat, isEmbedded: true)
                }
            }
            .animation(.spring(duration: 0.42, bounce: 0.1), value: landscapeChat)
        }
        .ignoresSafeArea(.container, edges: isFullscreen ? .all : [])
        .background(isFullscreen ? Color.black : Palette.surface)
    }

    private func player(_ stream: LiveStream, cornerRadius: CGFloat) -> some View {
        // На iPad свернуть и смахнуть нечего — экран и так широкий.
        let isPhoneLayout = horizontalSizeClass != .regular || isFullscreen
        let presenter = presenter
        let collapse: (() -> Void)? = isPhoneLayout ? { presenter.minimize() } : nil
        // Смахнули вниз: экран идёт за пальцем и сворачивается в мини-плеер.
        let drag: ((CGFloat) -> Void)? = isPhoneLayout ? { presenter.drag = $0 } : nil
        let dragEnd: ((CGFloat, CGFloat) -> Void)? = isPhoneLayout ? { presenter.endDrag(translation: $0, predicted: $1) } : nil
        return PlayerView(
            stream: stream,
            viewers: model.viewers,
            isPaused: model.isPaused,
            chat: model.chat,
            playback: playback,
            isCovered: showsProfile || presenter.isMini,
            cornerRadius: cornerRadius,
            isFullscreen: isFullscreen,
            landscapeChat: $landscapeChat,
            onCollapse: collapse,
            onFullscreen: { enterFullscreen() },
            onExitFullscreen: { exitFullscreen() },
            onDrag: drag,
            onDragEnd: dragEnd
        )
    }

    /// Кнопка поворота или iPhone повернули: то же видео плавно растягивается на весь экран.
    private func enterFullscreen() {
        guard !isFullscreen else { return }
        withAnimation(Self.fullscreenAnimation) { isFullscreen = true }
        OrientationLock.landscape()
    }

    private func exitFullscreen() {
        guard isFullscreen else { return }
        OrientationLock.reset()
        withAnimation(Self.fullscreenAnimation) { isFullscreen = false }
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
