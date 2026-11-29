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
    var appearance: CGFloat = 0
    /// Насколько экран эфира утянули вниз пальцем.
    var drag: CGFloat = 0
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
        drag = 0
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
            drag = 0
        }
    }

    func expand() {
        withAnimation(Self.spring) {
            mode = .expanded
            drag = 0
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
            drag = 0
        }
    }

    /// Текущий кадр эфира — карточке этого эфира в ленте, вместо старой обложки с сервера.
    private func rememberFrame() {
        guard let id = stream?.id, let frame = playback.capturePoster() else { return }
        LiveFrames.shared.store(frame, for: id)
    }

    /// Палец отпустили: далеко или быстро вниз — в мини-плеер, иначе обратно.
    func endDrag(translation: CGFloat, predicted: CGFloat) {
        if translation > 120 || predicted > 320 {
            minimize()
        } else {
            withAnimation(Self.spring) { drag = 0 }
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

/// Слой эфира поверх вкладок: экран эфира на весь экран (или вырастает из карточки, или уезжает вниз).
struct StreamOverlay: View {
    let presenter: StreamPresenter
    let channel: Channel

    var body: some View {
        GeometryReader { proxy in
            // Весь экран — в тех же координатах, что и рамка карточки.
            let insets = proxy.safeAreaInsets
            let size = CGSize(width: proxy.size.width + insets.leading + insets.trailing, height: proxy.size.height + insets.top + insets.bottom)
            let layout = OverlayLayout(presenter: presenter, size: size, safeTop: insets.top)
            ZStack(alignment: .topLeading) {
                // Затемнение под эфиром: вкладки уходят в тень, пока эфир вырастает.
                Color.black
                    .opacity(layout.backdrop)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    // Сворачиваясь, тень гаснет сразу, а не вместе с пружиной экрана: иначе на миг почти чёрный экран.
                    .animation(.easeOut(duration: 0.12), value: presenter.mode)
                StreamScreen(presenter: presenter, channel: channel)
                    .clipShape(RevealShape(top: layout.visibleTop, height: layout.visibleHeight, corner: layout.corner))
                    // Сворачиваясь, экран сразу обрезается до видео — автор и чат под ним не мелькают, пока он летит вниз.
                    .animation(presenter.mode == .mini ? .easeOut(duration: 0.18) : StreamPresenter.spring, value: presenter.mode)
                    .scaleEffect(layout.scale, anchor: .topLeading)
                .offset(x: layout.x, y: layout.y)
                .ignoresSafeArea(.container)
                // Сворачиваясь, экран сжимается прямо в мини-плеер и уступает ему место, когда тот уже под ним;
                // разворачиваясь — сразу виден.
                .animation(.easeOut(duration: 0.1).delay(presenter.mode == .mini ? 0.42 : 0)) { content in
                    content.opacity(presenter.mode == .mini ? 0 : 1)
                }
                .allowsHitTesting(presenter.mode == .expanded)
            }
        }
        .onAppear { presenter.animateIn() }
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

/// Геометрия слоя эфира: из рамки карточки на весь экран, вниз за пальцем, вниз целиком в мини-плеер.
@MainActor
private struct OverlayLayout {
    let scale: CGFloat
    let x: CGFloat
    let y: CGFloat
    let visibleTop: CGFloat
    let visibleHeight: CGFloat
    let corner: CGFloat
    let backdrop: Double

    init(presenter: StreamPresenter, size: CGSize, safeTop: CGFloat) {
        let width = max(size.width, 1)
        let drag = max(0, presenter.drag)
        if presenter.mode == .mini {
            // Свёрнут: видео ровно на месте мини-плеера над нижней панелью.
            let target = Self.miniFrame(width: width, height: size.height, dockTop: presenter.dockTop)
            let miniScale = target.width / width
            scale = miniScale
            x = target.minX
            y = target.minY - safeTop * miniScale
            visibleTop = safeTop
            visibleHeight = target.height / miniScale
            corner = Radius.l / miniScale
            backdrop = 0
            return
        }
        let p = presenter.appearance
        // Откуда растём: карточка, а если её нет — полоса видео внизу экрана.
        let source = presenter.source ?? CGRect(x: 0, y: size.height, width: width, height: width * 9 / 16)
        let startScale = source.width / width
        // Вниз за пальцем экран только сдвигается, не меняя размера: чат и видео внутри не вздрагивают.
        scale = lerp(startScale, 1, p)
        x = lerp(source.minX, 0, p)
        y = lerp(source.minY - safeTop * startScale, 0, p) + drag
        // Полоса под строкой состояния над видео обрезается, как только экран потянули вниз.
        visibleTop = max(lerp(safeTop, 0, p), min(drag, safeTop))
        visibleHeight = lerp(source.height / startScale, size.height, p)
        // Углы скругляются плавно, вместе с пальцем.
        corner = lerp(Radius.m / startScale, 0, p) + min(drag, 120) / 120 * 28
        let fade = 1 - min(drag, 600) / 600
        backdrop = Double(p * fade * 0.9)
    }

    /// Где мини-плеер: во всю ширину с отступами, над нижней панелью (`FloatingMiniPlayer`).
    static func miniFrame(width: CGFloat, height: CGFloat, dockTop: CGFloat?) -> CGRect {
        let miniWidth = width - Spacing.s * 2
        let miniHeight = miniWidth * 9 / 16
        let bottom = (dockTop ?? height - 96) - Spacing.xs
        return CGRect(x: Spacing.s, y: bottom - miniHeight, width: miniWidth, height: miniHeight)
    }
}

/// Видимая часть экрана эфира, пока он растёт из карточки или сжимается в мини-плеер: только видео,
/// без автора и чата под ним. Фигура (а не маска-вью) — дешевле для анимации.
private struct RevealShape: Shape {
    var top: CGFloat
    var height: CGFloat
    var corner: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(top, AnimatablePair(height, corner)) }
        set {
            top = newValue.first
            height = newValue.second.first
            corner = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        Path(roundedRect: CGRect(x: rect.minX, y: rect.minY + top, width: rect.width, height: height), cornerRadius: corner, style: .continuous)
    }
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
        .opacity(Double(1 - min(max(drag.height, 0), 160) / 260))
        .gesture(
            // По экрану, а не по мини-плееру, который едет за пальцем, — без дрожания.
            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onChanged { drag = $0.translation }
                .onEnded { value in
                    if value.translation.height < -50 || value.predictedEndTranslation.height < -160 {
                        drag = .zero
                        presenter.expand()
                    } else if value.translation.height > 70 || value.predictedEndTranslation.height > 200 {
                        presenter.close()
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
                    MiniButton(systemImage: "xmark", label: "Закрыть эфир") { presenter.close() }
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
