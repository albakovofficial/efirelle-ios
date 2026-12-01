import SwiftUI
import UIKit

/// Эфир поверх всех вкладок, как на Twitch. Касание карточки — эфир плавно вырастает из неё на весь экран;
/// смахнули вниз — сжимается в мини-плеер над нижней панелью, по приложению можно ходить дальше;
/// касание мини-плеера — снова на весь экран, крестик — эфир закрыт. Плеер один на всё это время.
@MainActor
@Observable
final class StreamPresenter {
    enum Mode { case expanded, mini }

    /// Открытый канал; nil — эфира поверх вкладок нет.
    private(set) var channel: Channel?
    /// Каждое открытие — новый слой эфира: открыли снова, пока прежний ещё уезжал, — новый всё равно вырастет из карточки.
    private(set) var session = UUID()
    /// Плеер открытого эфира: общий для экрана эфира и мини-плеера.
    private(set) var playback = StreamPlayback()
    private(set) var mode: Mode = .expanded
    /// Рамка карточки, из которой эфир вырастает (координаты экрана); nil — выезжает снизу.
    private(set) var source: CGRect?
    /// 0 — эфир ещё в карточке, 1 — на весь экран.
    private(set) var appearance: CGFloat = 0
    /// Насколько эфир свёрнут: 0 — на весь экран, 1 — в мини-плеере.
    private(set) var collapse: CGFloat = 0
    /// Насколько экран эфира стянут пальцем вниз, точек: весь экран — видео, автор и чат — едет за пальцем целиком.
    private(set) var dragOffset: CGFloat = 0
    /// Сколько пройти пальцем от полного экрана до мини-плеера (знает слой эфира по размеру экрана).
    @ObservationIgnored var collapseTravel: CGFloat = 520
    /// Эфир канала (для мини-плеера): сразу из карточки, потом — свежий с экрана эфира.
    var stream: LiveStream?
    /// Эфир из карточки, с которой открыли: экран эфира показывает видео сразу, без заглушки.
    private(set) var preview: LiveStream?
    /// Верх нижней панели (координаты экрана): над ней мини-плеер, в него и сжимается эфир.
    var dockTop: CGFloat?
    /// Автор на паузе — в мини-плеере «Автор скоро вернётся».
    var isPaused = false

    /// Эфир свёрнут в мини-плеер.
    var isMini: Bool { channel != nil && mode == .mini }
    static let spring = Animation.spring(duration: 0.48, bounce: 0.12)

    /// Открыть канал поверх вкладок; тот же канал уже открыт (в мини-плеере) — просто развернуть.
    func open(_ channel: Channel, stream: LiveStream? = nil, from source: CGRect? = nil) {
        if self.channel?.id == channel.id {
            expand()
            return
        }
        // Открыли другой эфир — прежний (например, из мини-плеера) замолкает.
        if self.channel != nil { playback.stopIfNotInPictureInPicture() }
        playback = StreamPlayback()
        // Эфир играл в ленте — забираем тот же плеер и его текущий кадр до первого кадра анимации:
        // видео продолжается с той же секунды, без старой обложки между ними.
        if let stream, let handoff = PreviewHandoff.shared.take(streamID: stream.id) {
            playback.adopt(handoff.player, url: handoff.url, view: handoff.view, poster: handoff.frame)
        }
        preview = stream
        self.stream = stream
        isPaused = stream?.paused ?? false
        mode = .expanded
        collapse = 0
        dragOffset = 0
        appearance = 0
        self.source = source.flatMap { $0.width > 1 ? $0 : nil }
        session = UUID()
        self.channel = channel
    }

    /// Экран эфира появился — вырастает из карточки.
    func animateIn() {
        withAnimation(Self.spring) { appearance = 1 }
    }

    /// Свернуть в мини-плеер; канал не в эфире — сворачивать нечего, закрываем.
    func minimize() {
        guard stream != nil else {
            close()
            return
        }
        // Мини-плеер покажет этот кадр, пока его слой видео не получит свой; карточка в ленте — тоже.
        rememberFrame()
        withAnimation(Self.spring) {
            mode = .mini
            collapse = 1
            dragOffset = 0
        }
    }

    func expand() {
        withAnimation(Self.spring) {
            mode = .expanded
            collapse = 0
            dragOffset = 0
            appearance = 1
        }
    }

    /// Закрыть эфир: экран эфира уходит — плеер останавливается сам (если не в картинке в картинке).
    func close() {
        rememberFrame()
        playback.stopIfNotInPictureInPicture()
        withAnimation(.snappy(duration: 0.3)) {
            channel = nil
            stream = nil
        }
    }

    /// Текущий кадр эфира — карточке этого эфира в ленте, вместо старой обложки с сервера.
    private func rememberFrame() {
        guard let id = stream?.id, let frame = playback.capturePoster() else { return }
        LiveFrames.shared.store(frame, for: id)
    }

    /// Экран тянут вниз пальцем: он целиком едет за пальцем — настоящий плеер с автором и чатом, без обрезки.
    func drag(by translation: CGFloat) {
        dragOffset = max(translation, 0)
    }

    /// Палец отпустили: прошли четверть пути или смахнули быстро — в мини-плеер, иначе экран возвращается на место.
    func endDrag(translation: CGFloat, predicted: CGFloat) {
        let travel = max(collapseTravel, 1)
        if translation / travel > 0.25 || predicted / travel > 0.6 {
            minimize()
        } else {
            withAnimation(Self.spring) { dragOffset = 0 }
        }
    }
}

/// Ссылка на канал: открывает эфир поверх вкладок, вырастая из этой карточки.
struct ChannelLink<Label: View>: View {
    let channel: Channel
    /// Эфир этой карточки, если идёт: экран эфира покажет видео сразу.
    var stream: LiveStream?
    @ViewBuilder let label: () -> Label

    @Environment(StreamPresenter.self) private var presenter: StreamPresenter?
    /// Карточка в ленте: её играющее превью сразу переходит экрану эфира.
    @Environment(\.feedAutoplay) private var autoplay
    /// Рамка карточки нужна только в момент касания: храним её вне состояния вида, чтобы прокрутка ленты
    /// не перерисовывала каждую карточку на каждом кадре.
    @State private var frame = FrameBox()

    var body: some View {
        Button {
            autoplay?.park()
            presenter?.open(channel, stream: stream, from: frame.rect)
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame.rect = $0 }
    }
}

/// Последняя рамка карточки на экране. Обычный класс, не наблюдаемый: её смена ничего не перерисовывает.
private final class FrameBox {
    var rect: CGRect = .zero
}

/// Слой эфира поверх вкладок: экран эфира на весь экран, вырастает из карточки, сворачивается в мини-плеер.
struct StreamOverlay: View {
    let presenter: StreamPresenter
    let channel: Channel

    var body: some View {
        GeometryReader { proxy in
            // Весь экран — в тех же координатах, что и рамка карточки.
            let insets = proxy.safeAreaInsets
            let size = CGSize(width: proxy.size.width + insets.leading + insets.trailing, height: proxy.size.height + insets.top + insets.bottom)
            let mini = miniPlayerFrame(width: size.width, height: size.height, dockTop: presenter.dockTop)
            // Видео на экране эфира — сразу под строкой состояния окна, во всю ширину, 16:9.
            // Отступ самого слоя сверху не подходит: внутри вкладок он больше строки состояния.
            let video = CGRect(x: 0, y: windowSafeTop, width: size.width, height: size.width * 9 / 16)
            OverlayFrame(
                appearance: presenter.appearance,
                collapse: presenter.collapse,
                dragOffset: presenter.dragOffset,
                size: size,
                videoTop: video.minY,
                videoHeight: video.height,
                source: presenter.source,
                mini: mini
            ) {
                StreamScreen(presenter: presenter, channel: channel)
            }
            // Свернулся до конца — уступает место мини-плееру, когда тот уже под ним; разворачиваясь — сразу виден.
            .animation(.easeOut(duration: 0.1).delay(presenter.mode == .mini ? 0.42 : 0)) { content in
                content.opacity(presenter.mode == .mini ? 0 : 1)
            }
            .allowsHitTesting(presenter.mode == .expanded)
            .onAppear { presenter.collapseTravel = mini.minY - video.minY }
            .onChange(of: mini.minY - video.minY) { _, travel in presenter.collapseTravel = travel }
        }
        .onAppear { presenter.animateIn() }
    }

    /// Высота строки состояния у окна (отступ слоя внутри вкладок бывает больше).
    private var windowSafeTop: CGFloat {
        let scene = UIApplication.shared.connectedScenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
        return scene?.keyWindow?.safeAreaInsets.top ?? 0
    }
}

/// Экран эфира в слое. Отдельный вид: пока экран тянут пальцем, меняется только положение слоя,
/// а сам экран с плеером и чатом не пересоздаётся на каждом кадре.
private struct StreamScreen: View {
    let presenter: StreamPresenter
    let channel: Channel

    var body: some View {
        NavigationStack {
            WatchView(channel: channel, preview: presenter.preview, playback: presenter.playback, presenter: presenter)
                .appDestinations()
        }
    }
}

/// Геометрия слоя эфира на каждом кадре — и за пальцем, и в анимации.
///
/// - Открытие (`appearance`): из карточки вырастает только видео; автор и чат появляются, когда видео уже на месте, —
///   экран не «раскрывается» заранее.
/// - Палец (`dragOffset`): весь экран эфира целиком едет вниз за пальцем и чуть уменьшается — это настоящий плеер,
///   а не обрезанный кусок.
/// - Сворачивание (`collapse`): автор и чат гаснут, видео уменьшается и едет в мини-плеер.
private struct OverlayFrame<Content: View>: View, Animatable {
    var appearance: CGFloat
    var collapse: CGFloat
    var dragOffset: CGFloat
    let size: CGSize
    /// Где видео на экране эфира: сверху до него строка состояния, снизу — автор и чат.
    let videoTop: CGFloat
    let videoHeight: CGFloat
    let source: CGRect?
    let mini: CGRect
    @ViewBuilder let content: () -> Content

    /// Только числа — их можно читать и вне главного потока (анимации SwiftUI так и делают).
    nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(appearance, collapse), dragOffset) }
        set {
            appearance = newValue.first.first
            collapse = newValue.first.second
            dragOffset = newValue.second
        }
    }

    var body: some View {
        let width = max(size.width, 1)
        let a = min(max(appearance, 0), 1)
        let c = min(max(collapse, 0), 1)
        let travel: CGFloat = max(mini.minY - videoTop, 1)
        let pull: CGFloat = min(max(dragOffset / travel, 0), 1)
        // Откуда растём: карточка, а если её нет — полоса видео внизу экрана.
        let from = source ?? CGRect(x: 0, y: size.height, width: width, height: width * 9 / 16)
        let fromScale = from.width / width
        let miniScale = mini.width / width
        // Полный экран (или рост видео из карточки)…
        let shrink: CGFloat = 1 - 0.1 * pull
        let fullScale: CGFloat = lerp(fromScale, 1, a) * shrink
        let fullX: CGFloat = lerp(from.minX, 0, a) + width * 0.05 * pull
        let fromY: CGFloat = from.minY - videoTop * fromScale
        let fullY: CGFloat = lerp(fromY, 0, a) + dragOffset
        // …и путь к мини-плееру.
        let scale = lerp(fullScale, miniScale, c)
        // Автор и чат: появляются в самом конце открытия, гаснут в начале сворачивания.
        let arrived: CGFloat = min(1, max(0, (a - 0.8) / 0.2))
        let leaving: CGFloat = 1 - min(1, c * 3)
        let chrome = Double(arrived * leaving)
        let screenCorner: CGFloat = lerp(0, Radius.xl, pull) / max(scale, 0.01)
        let cardCorner: CGFloat = lerp(Radius.m / fromScale, 0, a)
        let videoCorner: CGFloat = lerp(cardCorner, Radius.l / miniScale, c)
        let stay: CGFloat = 1 - c
        let backdrop = Double(a * stay * stay * (1 - pull) * 0.35)
        let offsetX: CGFloat = lerp(fullX, mini.minX, c)
        let offsetY: CGFloat = lerp(fullY, mini.minY - videoTop * miniScale, c)

        ZStack(alignment: .topLeading) {
            // Затемнение под эфиром: вкладки уходят в тень, пока эфир на весь экран, и выходят из неё, пока он уезжает.
            Color.black
                .opacity(backdrop)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            content()
                .mask {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: screenCorner, style: .continuous)
                            .opacity(chrome)
                        RoundedRectangle(cornerRadius: max(videoCorner, screenCorner), style: .continuous)
                            .frame(width: width, height: videoHeight)
                            .offset(y: videoTop)
                    }
                }
                .scaleEffect(scale, anchor: .topLeading)
                .offset(x: offsetX, y: offsetY)
                .ignoresSafeArea(.container)
        }
    }
}

/// Где мини-плеер: во всю ширину с отступами, над нижней панелью (`FloatingMiniPlayer`).
private func miniPlayerFrame(width: CGFloat, height: CGFloat, dockTop: CGFloat?) -> CGRect {
    let miniWidth = width - Spacing.s * 2
    let miniHeight = miniWidth * 9 / 16
    let bottom = (dockTop ?? height - 96) - Spacing.xs
    return CGRect(x: Spacing.s, y: bottom - miniHeight, width: miniWidth, height: miniHeight)
}

private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
    a + (b - a) * t
}

/// Мини-плеер над нижней панелью: эфир продолжается, пока ходите по приложению.
/// Касание или смахивание вверх — на весь экран; крестик или смахивание вниз — закрыть.
struct FloatingMiniPlayer: View {
    let presenter: StreamPresenter
    let stream: LiveStream

    @State private var drag: CGSize = .zero
    /// Закрывается: уезжает вниз и растворяется, и только потом эфир закрыт.
    @State private var isClosing = false

    var body: some View {
        let playback = presenter.playback
        ZStack {
            Color.black
            VideoSurface(playback: playback, stream: stream, place: .mini)
            if presenter.isPaused {
                PausedOverlay(compact: true)
            } else if playback.isAudioOnly {
                Image(systemName: "headphones")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(stream.tone.ink)
            }
            LinearGradient(colors: [.black.opacity(0.45), .clear, .clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            controls
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(.rect(cornerRadius: Radius.l, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
        .contentShape(.rect)
        .onTapGesture { presenter.expand() }
        .offset(x: drag.width * 0.3, y: drag.height)
        .opacity(isClosing ? 0 : Double(1 - min(max(drag.height, 0), 160) / 260))
        .gesture(
            // По экрану, а не по мини-плееру, который едет за пальцем, — без дрожания.
            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onChanged { drag = $0.translation }
                .onEnded { value in
                    if value.translation.height < -50 || value.predictedEndTranslation.height < -160 {
                        drag = .zero
                        presenter.expand()
                    } else if value.translation.height > 70 || value.predictedEndTranslation.height > 200 {
                        dismiss()
                    } else {
                        withAnimation(.snappy) { drag = .zero }
                    }
                }
        )
        .padding(.horizontal, Spacing.s)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Эфир \(stream.channel.name)")
        .accessibilityAction(named: "Развернуть эфир") { presenter.expand() }
    }

    private var controls: some View {
        let playback = presenter.playback
        return ZStack {
            VStack {
                HStack {
                    MiniButton(systemImage: "xmark", label: "Закрыть эфир") { dismiss() }
                    Spacer()
                    MiniButton(systemImage: "arrow.up.left.and.arrow.down.right", label: "Развернуть эфир") { presenter.expand() }
                }
                Spacer()
                HStack(spacing: Spacing.xs) {
                    BadgeView.live(size: .small)
                    Text(stream.channel.name)
                        .font(.brandCaption)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    MiniButton(
                        systemImage: playback.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        label: playback.isMuted ? "Включить звук" : "Выключить звук"
                    ) { playback.toggleMute() }
                }
                .padding(.leading, Spacing.s)
            }
            .padding(Spacing.xxs)
            if !presenter.isPaused {
                MiniButton(
                    systemImage: playback.isPlaying ? "pause.fill" : "play.fill",
                    label: playback.isPlaying ? "Пауза" : "Смотреть",
                    size: 26
                ) { playback.togglePlay() }
            }
        }
    }
}

extension FloatingMiniPlayer {
    /// Крестик или смахивание вниз: мини-плеер плавно уезжает вниз и растворяется, затем эфир закрывается.
    private func dismiss() {
        guard !isClosing else { return }
        withAnimation(.easeIn(duration: 0.2)) {
            drag = CGSize(width: drag.width, height: max(drag.height, 0) + 120)
            isClosing = true
        }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            presenter.close()
        }
    }
}

private struct MiniButton: View {
    let systemImage: String
    let label: String
    var size: CGFloat = 15
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 3)
                .frame(width: TapTarget.minimum, height: TapTarget.minimum)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
