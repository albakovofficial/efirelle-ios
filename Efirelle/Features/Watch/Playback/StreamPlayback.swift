import AVFoundation
import AVKit
import CoreImage
import MediaPlayer
import Observation
import UIKit

/// Воспроизведение эфира: один плеер на экран канала и полный экран, картинка в картинке,
/// качество («Авто» или выбранное) и режим «Только звук».
/// Картинка в картинке включается кнопкой и сама — когда приложение сворачивают во время просмотра.
/// «Только звук» играет дальше при заблокированном экране и свёрнутом приложении, как подкаст.
@MainActor
@Observable
final class StreamPlayback {
    /// Свой плеер или переданный лентой (`adopt`) — тогда видео продолжается без новой загрузки.
    private(set) var player = AVPlayer()
    private(set) var isPlaying = true
    private(set) var isMuted = false
    /// Зритель ставил на паузу — смотрит с отставанием.
    private(set) var isBehindLive = false
    private(set) var isPictureInPictureActive = false
    /// Качества эфира от лучшего к худшему; первое — исходное.
    private(set) var qualities: [LiveStream.Quality] = []
    private(set) var selection: QualitySelection = .auto
    /// Ступень, которую сейчас выбрало «Авто».
    private(set) var autoIndex = 0
    /// Видео не показываем и не грузим лишнего: самое лёгкое качество, звук продолжается в фоне.
    private(set) var isAudioOnly = false
    /// Автор пропал (свернул приложение, звонок, нет сети): последний кадр поверх видео, пока поток не вернётся, —
    /// у зрителя замершая картинка, а не чёрный экран, и при переподключении она не мигает.
    private(set) var frozenFrame: UIImage?

    var isPictureInPictureSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    /// Что играет сейчас — для подписи «Авто · 720p».
    var currentQuality: LiveStream.Quality? {
        guard let url else { return nil }
        return qualities.first { $0.url == url }
    }

    private var url: URL?
    @ObservationIgnored private var fallbackURL: URL?
    @ObservationIgnored private var pictureInPicture: AVPictureInPictureController?
    @ObservationIgnored private weak var pictureInPictureLayer: AVPlayerLayer?
    @ObservationIgnored private lazy var pictureInPictureDelegate = PictureInPictureDelegate(
        onChange: { [weak self] active in self?.pictureInPictureChanged(active) },
        onRestore: { [weak self] in self?.restoreFromPictureInPicture() }
    )
    /// Эфир смахнули в картинку в картинке: какой это эфир и как вернуться к нему в приложении.
    @ObservationIgnored private var detached: (streamID: LiveStream.ID, restore: @MainActor () -> Void)?
    @ObservationIgnored private var isRestoring = false
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var lastSwitch = Date.now
    @ObservationIgnored private var lastStalls = 0
    @ObservationIgnored private var failedRetries = 0
    @ObservationIgnored private var nowPlaying = NowPlaying()
    @ObservationIgnored private var title = ""
    @ObservationIgnored private var artist = ""
    @ObservationIgnored private var isConfigured = false
    @ObservationIgnored private var isAuthorAway = false
    /// Откуда берём последний кадр; у каждого потока свой.
    @ObservationIgnored private var frameOutput: AVPlayerItemVideoOutput?
    @ObservationIgnored private var unfreezeTask: Task<Void, Never>?

    /// Плеер превью из ленты: эфир продолжается с той же секунды, только со звуком.
    func adopt(_ player: AVPlayer, url: URL) {
        guard !isConfigured else { return }
        self.player.pause()
        self.player = player
        self.url = url
        lastSwitch = .now
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        player.isMuted = isMuted
        player.preventsDisplaySleepDuringVideoPlayback = true
        attachFrameOutput(to: player.currentItem)
        if isPlaying { player.play() }
    }

    /// Качества эфира и подпись для экрана блокировки. Выбранное качество пропало (перекодирование выключили) — снова «Авто».
    func configure(qualities: [LiveStream.Quality], fallback: URL?, title: String, artist: String) {
        let isFirst = !isConfigured
        isConfigured = true
        self.qualities = qualities
        fallbackURL = fallback
        self.title = title
        self.artist = artist
        if case .fixed(let chosen) = selection, !qualities.contains(where: { $0.url == chosen }) {
            selection = .auto
        }
        if isFirst, let url, let index = qualities.firstIndex(where: { $0.url == url }) {
            // Плеер пришёл из ленты: «Авто» начинает с того качества, что уже играет, — без перезагрузки.
            autoIndex = index
        } else if isFirst || autoIndex >= qualities.count {
            autoIndex = AutoQualityPolicy.initialIndex(count: qualities.count)
        }
        apply()
        if isAudioOnly { nowPlaying.show(title: title, artist: artist, playback: self) }
    }

    func select(_ selection: QualitySelection) {
        guard selection != self.selection else { return }
        self.selection = selection
        if selection == .auto { autoIndex = AutoQualityPolicy.initialIndex(count: qualities.count) }
        apply()
    }

    /// «Только звук»: картинку убираем, поток — самый лёгкий, на экране блокировки — название эфира и пауза.
    func setAudioOnly(_ enabled: Bool) {
        guard enabled != isAudioOnly else { return }
        isAudioOnly = enabled
        if enabled {
            // Без слоя видео система не останавливает звук при сворачивании, а картинка в картинке не нужна.
            if isPictureInPictureActive { pictureInPicture?.stopPictureInPicture() }
            pictureInPictureLayer?.player = nil
            pictureInPicture = nil
            pictureInPictureLayer = nil
            nowPlaying.show(title: title, artist: artist, playback: self)
            Analytics.track(.audioOnly)
        } else {
            nowPlaying.clear()
        }
        apply()
    }

    /// Новый адрес (другое качество) — меняем поток, не трогая паузу и звук.
    private func load(_ url: URL?) {
        guard url != self.url else { return }
        self.url = url
        lastSwitch = .now
        lastStalls = 0
        // Звук эфира слышен и при выключенном беззвучном режиме, и в картинке в картинке, и в фоне.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        let item = url.map { AVPlayerItem(url: $0) }
        attachFrameOutput(to: item)
        player.replaceCurrentItem(with: item)
        player.isMuted = isMuted
        if isPlaying, !isAuthorAway { player.play() }
    }

    /// Адрес по выбору: «Только звук» — самый лёгкий; «Авто» — ступень по интернету; иначе выбранный.
    private var resolvedURL: URL? {
        guard !qualities.isEmpty else { return fallbackURL }
        if isAudioOnly { return qualities.last?.url }
        switch selection {
        case .fixed(let url):
            return url
        case .auto:
            return qualities[min(autoIndex, qualities.count - 1)].url
        }
    }

    private func apply() {
        load(resolvedURL)
        startMonitor()
    }

    /// Раз в несколько секунд: поток не загрузился (эфир только начался, сеть мигнула) — пробуем снова;
    /// «Авто» смотрит на задержки и скорость загрузки.
    private func startMonitor() {
        monitor?.cancel()
        monitor = nil
        guard url != nil else { return }
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self, !Task.isCancelled else { return }
                self.evaluate()
            }
        }
    }

    private func evaluate() {
        // Автор пропал — потока нет, и это не ошибка: ждём его, не дёргая сервер.
        guard !isAuthorAway, let item = player.currentItem else { return }
        if item.status == .failed {
            retryFailed()
            return
        }
        if item.status == .readyToPlay { failedRetries = 0 }
        guard selection == .auto, qualities.count > 1, !isAudioOnly, isPlaying else { return }
        let event = item.accessLog()?.events.last
        let stalls = event?.numberOfStalls ?? 0
        let isWaiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate && player.reasonForWaitingToPlay == AVPlayer.WaitingReason.toMinimizeStalls
        let stalled = stalls > lastStalls || isWaiting
        lastStalls = stalls
        let observed = event.flatMap { $0.observedBitrate > 0 ? $0.observedBitrate : nil }
        let next = AutoQualityPolicy.next(
            current: autoIndex,
            bitrates: qualities.map(AutoQualityPolicy.bitrate(of:)),
            observed: observed,
            stalled: stalled,
            stableFor: Date.now.timeIntervalSince(lastSwitch)
        )
        guard next != autoIndex else { return }
        autoIndex = next
        load(resolvedURL)
    }

    /// Плейлиста ещё нет (эфир только начался) или поток оборвался — тот же адрес заново, с паузой до 10 секунд.
    private func retryFailed() {
        failedRetries += 1
        // Проверка идёт раз в 3 секунды: пропускаем часть проверок, чтобы пауза между попытками росла.
        guard failedRetries % min(failedRetries / 3 + 1, 4) == 0 else { return }
        let current = url
        url = nil
        load(current)
    }

    /// Автор пропал или вернулся (событие чата «пауза»). Пропал — замираем на последнем кадре;
    /// вернулся — подключаемся к перезапущенному потоку под этим кадром и убираем его, когда видео пошло.
    func setAuthorAway(_ away: Bool) {
        guard away != isAuthorAway else { return }
        isAuthorAway = away
        unfreezeTask?.cancel()
        if away {
            if !isAudioOnly, frozenFrame == nil { frozenFrame = lastFrame() }
            player.pause()
            return
        }
        failedRetries = 0
        reload()
        unfreezeTask = Task { [weak self] in
            // Не дольше минуты: поток так и не пошёл — дальше обычные повторы и «Подключаемся».
            for _ in 0..<240 {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                if self.player.timeControlStatus == .playing, self.player.currentItem?.status == .readyToPlay { break }
            }
            // Первый кадр нового потока уже на экране.
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            self.frozenFrame = nil
        }
    }

    private func attachFrameOutput(to item: AVPlayerItem?) {
        guard let item else { return }
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        item.add(output)
        frameOutput = output
    }

    /// Кадр, который сейчас на экране; нет — значит, и показывать нечего (слой и так держит последний кадр на паузе).
    private func lastFrame() -> UIImage? {
        guard let item = player.currentItem, let output = frameOutput else { return nil }
        let now = output.itemTime(forHostTime: CACurrentMediaTime())
        guard let buffer = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil)
            ?? output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) else { return nil }
        let image = CIImage(cvPixelBuffer: buffer)
        guard let cgImage = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    /// Тот же адрес заново — когда поток перезапустился (автор вернулся после паузы).
    func reload() {
        let current = url
        url = nil
        load(current)
        isBehindLive = false
    }

    func togglePlay() {
        setPlaying(!isPlaying)
    }

    func setPlaying(_ playing: Bool) {
        isPlaying = playing
        if playing {
            player.play()
        } else {
            player.pause()
            isBehindLive = true
        }
        nowPlaying.update(isPlaying: playing)
    }

    func toggleMute() {
        isMuted.toggle()
        player.isMuted = isMuted
    }

    func returnToLive() {
        if let range = player.currentItem?.seekableTimeRanges.last?.timeRangeValue {
            player.seek(to: range.end)
        }
        isPlaying = true
        isBehindLive = false
        player.play()
        nowPlaying.update(isPlaying: true)
    }

    func togglePictureInPicture() {
        guard let pictureInPicture else { return }
        if pictureInPicture.isPictureInPictureActive {
            pictureInPicture.stopPictureInPicture()
        } else {
            pictureInPicture.startPictureInPicture()
        }
    }

    /// Смахнули эфир вниз: он продолжается в картинке в картинке, а экран эфира закрывается.
    /// Пока окошко на экране, плеер держит `PictureInPictureKeeper`; «Вернуть в приложение» — `restore`.
    /// Возвращает false, если картинка в картинке сейчас невозможна (только звук, не поддерживается).
    func detachToPictureInPicture(streamID: LiveStream.ID, restore: @escaping @MainActor () -> Void) -> Bool {
        guard let pictureInPicture, pictureInPicture.isPictureInPicturePossible, !isAudioOnly else { return false }
        detached = (streamID, restore)
        PictureInPictureKeeper.shared.keep(self)
        if !isPlaying { setPlaying(true) }
        pictureInPicture.startPictureInPicture()
        return true
    }

    private func pictureInPictureChanged(_ active: Bool) {
        isPictureInPictureActive = active
        guard !active, detached != nil else { return }
        // Окошко закрыли крестиком — эфир останавливается; вернулись в приложение — плеер уже передан экрану эфира.
        if isRestoring {
            // Плеером теперь управляет новый экран эфира — этот больше ничего с ним не делает.
            monitor?.cancel()
            monitor = nil
        } else {
            stopIfNotInPictureInPicture()
        }
        detached = nil
        isRestoring = false
        PictureInPictureKeeper.shared.release(self)
    }

    /// «Вернуть в приложение» в окошке: открываем канал, и экран эфира забирает этот же плеер — без перезагрузки.
    private func restoreFromPictureInPicture() {
        guard let detached else { return }
        isRestoring = true
        if let url { PreviewHandoff.shared.put(streamID: detached.streamID, player: player, url: url) }
        detached.restore()
    }

    /// Видимый слой видео (на экране канала или в полном экране) — к нему привязывается картинка в картинке.
    func attach(_ layer: AVPlayerLayer) {
        guard !isAudioOnly else { return }
        layer.player = player
        guard isPictureInPictureSupported, layer !== pictureInPictureLayer, !isPictureInPictureActive else { return }
        let controller = AVPictureInPictureController(playerLayer: layer)
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        controller?.delegate = pictureInPictureDelegate
        pictureInPicture = controller
        pictureInPictureLayer = layer
    }

    /// Ушли с экрана канала: без картинки в картинке звук не должен продолжаться.
    func stopIfNotInPictureInPicture() {
        guard !isPictureInPictureActive else { return }
        player.pause()
        monitor?.cancel()
        monitor = nil
        nowPlaying.clear()
        isStopped = true
    }

    /// Остановлен уходом с экрана или крестиком мини-плеера — при возвращении эфир продолжается с живого края.
    private(set) var isStopped = false

    /// Вернулись к эфиру после остановки: свежий поток с живого края и снова следим за качеством.
    func resume() {
        guard isStopped else { return }
        isStopped = false
        isPlaying = true
        reload()
        startMonitor()
        if isAudioOnly { nowPlaying.show(title: title, artist: artist, playback: self) }
    }
}

/// Экран блокировки и Пункт управления в режиме «Только звук»: название эфира, канал, пауза и продолжение.
@MainActor
private final class NowPlaying {
    private var targets: [Any] = []

    func show(title: String, artist: String, playback: StreamPlayback) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: playback.isPlaying ? 1.0 : 0.0,
        ]
        guard targets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        // Команды приходят от системы; на главный поток переходим сами.
        targets = [
            center.playCommand.addTarget { @Sendable [weak playback] _ in
                let target = playback
                DispatchQueue.main.async { MainActor.assumeIsolated { target?.setPlaying(true) } }
                return .success
            },
            center.pauseCommand.addTarget { @Sendable [weak playback] _ in
                let target = playback
                DispatchQueue.main.async { MainActor.assumeIsolated { target?.setPlaying(false) } }
                return .success
            },
            center.togglePlayPauseCommand.addTarget { @Sendable [weak playback] _ in
                let target = playback
                DispatchQueue.main.async { MainActor.assumeIsolated { target?.togglePlay() } }
                return .success
            },
        ]
    }

    func update(isPlaying: Bool) {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo, !targets.isEmpty else { return }
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        guard !targets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        for target in targets {
            center.playCommand.removeTarget(target)
            center.pauseCommand.removeTarget(target)
            center.togglePlayPauseCommand.removeTarget(target)
        }
        targets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}

/// Сообщает, когда картинка в картинке включилась и выключилась. Система зовёт делегата на главном потоке.
@MainActor
private final class PictureInPictureDelegate: NSObject, AVPictureInPictureControllerDelegate {
    private let onChange: @MainActor (Bool) -> Void
    private let onRestore: @MainActor () -> Void

    init(onChange: @escaping @MainActor (Bool) -> Void, onRestore: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        self.onRestore = onRestore
    }

    /// «Вернуть в приложение»: если эфир смахивали — открываем его канал; иначе экран эфира и так на месте.
    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated { onRestore() }
        completionHandler(true)
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { onChange(true) }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { onChange(false) }
    }
}

/// Держит плеер эфира, смахнутого в картинку в картинке, пока окошко на экране: экран эфира уже закрыт.
@MainActor
final class PictureInPictureKeeper {
    static let shared = PictureInPictureKeeper()
    private var kept: StreamPlayback?

    func keep(_ playback: StreamPlayback) {
        kept = playback
    }

    func release(_ playback: StreamPlayback) {
        if kept === playback { kept = nil }
    }
}
