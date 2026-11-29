import AVFoundation
import Observation
import SwiftUI
import UIKit

/// Автовоспроизведение в ленте: без звука играет одна карточка — та, что ближе всего к центру экрана
/// и видна хотя бы на 60%. Прокрутили — она останавливается, начинает следующая.
/// Поток — самое лёгкое качество. Открыли эфир этой карточки — плеер переходит экрану эфира: видео продолжается
/// с той же секунды, без новой загрузки (`PreviewHandoff`).
@MainActor
@Observable
final class FeedAutoplay {
    /// Какая карточка сейчас играет.
    private(set) var activeID: LiveStream.ID?
    /// Плеер играющей карточки.
    private(set) var player: AVPlayer?
    /// Окно видео играющей карточки: при открытии эфира переезжает на его экран целиком — без ожидания кадра.
    private(set) var videoView: VideoLayerView?
    /// Первый кадр уже показан — видео можно проявлять поверх превью (без чёрной вспышки).
    private(set) var isReady = false
    /// Звук превью: по умолчанию выключен; включается кнопкой на карточке.
    private(set) var isMuted = true
    /// Можно ли играть: настройка, сеть, батарея, «Уменьшение движения». Обновляет экран ленты.
    var conditions = AutoplayConditions() {
        didSet { if oldValue != conditions { reevaluate() } }
    }
    /// Лента на экране (не скрыта другой вкладкой, не свёрнута).
    var isVisible = false {
        didSet { if oldValue != isVisible { reevaluate() } }
    }
    /// Настройка из профиля: всегда, только по Wi-Fi, никогда.
    var mode: AutoplayMode = AutoplayMode.current {
        didSet { if oldValue != mode { reevaluate() } }
    }

    /// Пространство координат ленты — в нём карточки сообщают своё положение.
    nonisolated static let coordinateSpace = "feed"

    @ObservationIgnored private var cards: [LiveStream.ID: FeedCardInfo] = [:]
    @ObservationIgnored private var viewportHeight: CGFloat = 0
    @ObservationIgnored private var timeObserver: Any?
    /// Снимок кадра играющего превью — экран эфира покажет его, пока не придёт свой кадр.
    @ObservationIgnored private var grabber: FrameGrabber?

    var isAllowed: Bool { isVisible && mode.allows(conditions) }

    /// Где сейчас карточки в ленте и какая высота у видимой области.
    func update(cards: [LiveStream.ID: FeedCardInfo], viewportHeight: CGFloat) {
        self.cards = cards
        self.viewportHeight = viewportHeight
        reevaluate()
    }

    func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
        Self.configureAudio(muted: isMuted)
    }

    /// Лента уходит с экрана (открыли эфир, другую вкладку): играющий плеер не останавливаем, а оставляем
    /// экрану эфира. Если его эфир не открыли — `PreviewHandoff` сам остановит плеер через пару секунд.
    func park() {
        if let id = activeID, let player, let url = (player.currentItem?.asset as? AVURLAsset)?.url {
            PreviewHandoff.shared.put(streamID: id, player: player, url: url, view: videoView, frame: isReady ? grabber?.snapshot() : nil)
        } else {
            player?.pause()
        }
        detachPlayer()
        activeID = nil
    }

    /// Пересчитать, что играть (например, поменялась сеть или вернулись на ленту).
    func refresh() {
        reevaluate()
    }

    /// Остановить и забыть плеер (ушли с ленты, свернули приложение).
    func stop() {
        player?.pause()
        detachPlayer()
        activeID = nil
    }

    private func reevaluate() {
        let next = isAllowed ? Self.pick(cards, viewportHeight: viewportHeight) : nil
        guard next != activeID else { return }
        player?.pause()
        detachPlayer()
        activeID = next
        guard let next, let url = cards[next]?.url else { return }
        start(url)
    }

    private func start(_ url: URL) {
        Self.configureAudio(muted: isMuted)
        let item = AVPlayerItem(url: url)
        grabber = FrameGrabber(item: item)
        let player = AVPlayer(playerItem: item)
        let view = VideoLayerView(revealsWhenReady: true)
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        videoView = view
        player.isMuted = isMuted
        player.preventsDisplaySleepDuringVideoPlayback = false
        // Готовность — по первым долям секунды воспроизведения: тогда кадр уже есть на слое.
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isReady, time.seconds > 0.15 else { return }
                withAnimation(.easeOut(duration: 0.35)) { self.isReady = true }
            }
        }
        self.player = player
        player.play()
    }

    private func detachPlayer() {
        if let timeObserver, let player { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        grabber = nil
        videoView = nil
        player = nil
        isReady = false
    }

    /// Без звука превью не прерывает музыку в других приложениях; со звуком — обычный режим просмотра.
    private static func configureAudio(muted: Bool) {
        let session = AVAudioSession.sharedInstance()
        if muted {
            try? session.setCategory(.ambient, options: [.mixWithOthers])
        } else {
            try? session.setCategory(.playback, mode: .moviePlayback)
        }
    }

    /// Какую карточку играть: видна хотя бы на 60%, из таких — ближе всего к центру экрана.
    nonisolated static func pick(_ cards: [LiveStream.ID: FeedCardInfo], viewportHeight: CGFloat) -> LiveStream.ID? {
        guard viewportHeight > 0 else { return nil }
        let center = viewportHeight / 2
        return cards
            .filter { $0.value.url != nil && visibleShare($0.value.frame, viewportHeight: viewportHeight) >= 0.6 }
            .min { abs($0.value.frame.midY - center) < abs($1.value.frame.midY - center) || (abs($0.value.frame.midY - center) == abs($1.value.frame.midY - center) && $0.key < $1.key) }?
            .key
    }

    nonisolated static func visibleShare(_ frame: CGRect, viewportHeight: CGFloat) -> CGFloat {
        guard frame.height > 0 else { return 0 }
        let visible = min(frame.maxY, viewportHeight) - max(frame.minY, 0)
        return max(0, visible) / frame.height
    }
}

/// Положение карточки в ленте (в координатах видимой области) и поток для превью.
struct FeedCardInfo: Equatable, Sendable {
    let frame: CGRect
    let url: URL?
}

/// Карточки сообщают ленте, где они сейчас.
struct FeedCardsKey: PreferenceKey {
    static let defaultValue: [LiveStream.ID: FeedCardInfo] = [:]

    static func reduce(value: inout [LiveStream.ID: FeedCardInfo], nextValue: () -> [LiveStream.ID: FeedCardInfo]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Плеер превью, переданный экрану эфира: тот продолжает с той же секунды.
@MainActor
final class PreviewHandoff {
    static let shared = PreviewHandoff()

    /// Сколько ждём, что экран эфира заберёт плеер; потом он останавливается.
    static let timeout: Duration = .seconds(3)

    private var pending: Handoff?

    /// Плеер превью, его окно видео и последний кадр.
    struct Handoff {
        let streamID: LiveStream.ID
        let player: AVPlayer
        let url: URL
        let view: VideoLayerView?
        let frame: UIImage?
    }

    func put(streamID: LiveStream.ID, player: AVPlayer, url: URL, view: VideoLayerView?, frame: UIImage?) {
        pending?.player.pause()
        pending = Handoff(streamID: streamID, player: player, url: url, view: view, frame: frame)
        Task { [weak self] in
            try? await Task.sleep(for: Self.timeout)
            guard let self, let pending = self.pending, pending.player === player else { return }
            pending.player.pause()
            self.pending = nil
        }
    }

    /// Плеер для этого эфира, если его только что оставила лента; второй раз не отдаётся.
    /// Чужой плеер (открыли другой эфир) сразу останавливается.
    func take(streamID: LiveStream.ID) -> Handoff? {
        guard let pending else { return nil }
        self.pending = nil
        guard pending.streamID == streamID else {
            pending.player.pause()
            return nil
        }
        return pending
    }
}

extension EnvironmentValues {
    /// Автовоспроизведение ленты; `nil` — карточка вне ленты (поиск, категория), превью не играет.
    @Entry var feedAutoplay: FeedAutoplay? = nil
}
