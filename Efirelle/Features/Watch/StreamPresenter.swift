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
    /// Плеер открытого эфира: общий для экрана эфира и мини-плеера.
    private(set) var playback = StreamPlayback()
    private(set) var mode: Mode = .expanded
    /// Рамка карточки, из которой эфир вырастает (координаты экрана); nil — выезжает снизу.
    private(set) var source: CGRect?
    /// 0 — эфир ещё в карточке, 1 — на весь экран.
    var appearance: CGFloat = 0
    /// Насколько экран эфира утянули вниз пальцем.
    var drag: CGFloat = 0
    /// Эфир канала (для мини-плеера) — сообщает экран эфира, когда загрузился.
    var stream: LiveStream?
    /// Автор на паузе — в мини-плеере «Автор скоро вернётся».
    var isPaused = false

    /// Эфир свёрнут в мини-плеер.
    var isMini: Bool { channel != nil && mode == .mini }
    /// Эфир закрывает вкладки целиком.
    var coversTabs: Bool { channel != nil && mode == .expanded }

    private static let spring = Animation.spring(duration: 0.48, bounce: 0.12)

    /// Открыть канал поверх вкладок; тот же канал уже открыт (в мини-плеере) — просто развернуть.
    func open(_ channel: Channel, from source: CGRect? = nil) {
        if self.channel?.id == channel.id {
            expand()
            return
        }
        // Открыли другой эфир — прежний (например, из мини-плеера) замолкает.
        if self.channel != nil { playback.stopIfNotInPictureInPicture() }
        playback = StreamPlayback()
        stream = nil
        isPaused = false
        mode = .expanded
        drag = 0
        appearance = 0
        self.source = source.flatMap { $0.width > 1 ? $0 : nil }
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
        playback.stopIfNotInPictureInPicture()
        withAnimation(.snappy(duration: 0.3)) {
            channel = nil
            stream = nil
            drag = 0
        }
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
/// Без `StreamPresenter` в окружении (превью) — обычный переход.
struct ChannelLink<Label: View>: View {
    let channel: Channel
    @ViewBuilder let label: () -> Label

    @Environment(StreamPresenter.self) private var presenter: StreamPresenter?
    @State private var frame: CGRect = .zero

    var body: some View {
        if let presenter {
            Button {
                presenter.open(channel, from: frame)
            } label: {
                label()
            }
            .buttonStyle(.plain)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        } else {
            NavigationLink(value: channel, label: label)
        }
    }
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
                NavigationStack {
                    WatchView(channel: channel, playback: presenter.playback, presenter: presenter)
                        .appDestinations()
                }
                .mask(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: layout.corner, style: .continuous)
                        .frame(width: size.width, height: layout.visibleHeight)
                        .offset(y: layout.visibleTop)
                }
                .scaleEffect(layout.scale, anchor: .topLeading)
                .offset(x: layout.x, y: layout.y)
                .ignoresSafeArea(.container)
                .opacity(presenter.mode == .mini ? 0 : 1)
                .allowsHitTesting(presenter.mode == .expanded)
            }
        }
        .onAppear { presenter.animateIn() }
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
        let p = presenter.appearance
        let width = max(size.width, 1)
        // Откуда растём: карточка, а если её нет — полоса видео внизу экрана.
        let source = presenter.source ?? CGRect(x: 0, y: size.height, width: width, height: width * 9 / 16)
        let startScale = source.width / width
        // Вниз за пальцем: экран чуть уменьшается, как на Twitch.
        let drag = max(0, presenter.drag)
        let dragScale = 1 - min(drag, 500) / 500 * 0.18
        let grownScale = lerp(startScale, 1, p)
        scale = grownScale * dragScale
        x = lerp(source.minX, 0, p) + width * grownScale * (1 - dragScale) / 2
        let miniDrop = presenter.mode == .mini ? size.height : 0
        y = lerp(source.minY - safeTop * startScale, 0, p) + drag + miniDrop
        visibleTop = lerp(safeTop, 0, p)
        visibleHeight = lerp(source.height / startScale, size.height, p)
        corner = lerp(Radius.m / startScale, 0, p) + (drag > 0 ? 28 : 0)
        backdrop = presenter.mode == .mini ? 0 : Double(p) * (1 - min(drag, 600) / 600) * 0.9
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
            VideoSurface(playback: playback, tone: stream.tone, hasVideo: stream.playbackURL != nil && !playback.isAudioOnly)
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
        .opacity(1 - min(max(drag.height, 0), 160) / 260)
        .gesture(
            DragGesture(minimumDistance: 12)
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
