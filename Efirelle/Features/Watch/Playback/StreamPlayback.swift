import AVFoundation
import AVKit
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
    /// Последний известный кадр (из превью ленты или снятый при сворачивании): под слоем видео,
    /// пока тот не получил свой кадр.
    private(set) var poster: UIImage?
    /// Где эфир сейчас на экране. Окно видео одно, и забирает его только это место — уходящий экран
    /// не утащит его обратно (иначе видео замирает на снимке).
    enum Place { case stream, mini, profile }
    var place: Place = .stream

    var isPictureInPictureSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    /// Что играет сейчас — для подписи «Авто · 720p».
    var currentQuality: LiveStream.Quality? {
        guard let url else { return nil }
        return qualities.first { $0.url == url }
    }

    private var url: URL?
    @ObservationIgnored private var fallbackURL: URL?
    @ObservationIgnored private var pictureInPicture: AVPictureInPictureController?
    /// Окно видео этого эфира — одно на все экраны (экран эфира, полный экран, мини-плеер, профиль):
    /// оно переезжает туда, где эфир сейчас виден, поэтому картинка не пропадает и не ждёт нового кадра.
    @ObservationIgnored private var videoView = VideoLayerView(revealsWhenReady: true)
    @ObservationIgnored private lazy var pictureInPictureDelegate = PictureInPictureDelegate { [weak self] active in
        self?.isPictureInPictureActive = active
    }
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var lastSwitch = Date.now
    @ObservationIgnored private var lastStalls = 0
    @ObservationIgnored private var failedRetries = 0
    @ObservationIgnored private var nowPlaying = NowPlaying()
    @ObservationIgnored private var title = ""
    @ObservationIgnored private var artist = ""
    @ObservationIgnored private var isConfigured = false
    @ObservationIgnored private var isAuthorAway = false
    /// Снимок последнего кадра; у каждого потока свой.
    @ObservationIgnored private var grabber: FrameGrabber?
    @ObservationIgnored private var unfreezeTask: Task<Void, Never>?
    /// Новое качество, которое готовится в фоне (бесшовная смена), и срок, после которого меняем обычным способом.
    @ObservationIgnored private var incoming: AVPlayer?
    @ObservationIgnored private var incomingTimeout: Task<Void, Never>?

    /// Плеер превью из ленты: эфир продолжается с той же секунды, только со звуком.
    func adopt(_ player: AVPlayer, url: URL, view: VideoLayerView?, poster: UIImage? = nil) {
        guard !isConfigured else { return }
        self.poster = poster
        // Окно видео карточки переезжает на экран эфира целиком — без ожидания нового кадра.
        if let view {
            // Без анимации: иначе слой сам плавно «приближает» кадр из обрезки карточки во весь кадр.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            view.playerLayer.videoGravity = .resizeAspect
            CATransaction.commit()
            videoView = view
        }
        self.player.pause()
        self.player = player
        self.url = url
        lastSwitch = .now
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        player.isMuted = isMuted
        player.preventsDisplaySleepDuringVideoPlayback = true
        grabber = FrameGrabber(item: player.currentItem)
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
        if let target = resolvedURL { switchSmoothly(to: target) }
        startMonitor()
    }

    /// «Только звук»: картинку убираем, поток — самый лёгкий, на экране блокировки — название эфира и пауза.
    func setAudioOnly(_ enabled: Bool) {
        guard enabled != isAudioOnly else { return }
        isAudioOnly = enabled
        if enabled {
            // Без слоя видео система не останавливает звук при сворачивании, а картинка в картинке не нужна.
            if isPictureInPictureActive { pictureInPicture?.stopPictureInPicture() }
            cancelSwitch()
            videoView.playerLayer.player = nil
            pictureInPicture = nil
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
        cancelSwitch()
        self.url = url
        lastSwitch = .now
        lastStalls = 0
        // Звук эфира слышен и при выключенном беззвучном режиме, и в картинке в картинке, и в фоне.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        // Смена качества или переподключение: пока новый поток не дал кадр, под видео — текущий кадр,
        // а не устаревший снимок с момента открытия.
        if let frame = lastFrame() { poster = frame }
        let item = url.map { AVPlayerItem(url: $0) }
        grabber = FrameGrabber(item: item)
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

    /// Смена качества без остановки: новый поток играет в фоне без звука, пока не даст картинку, —
    /// тогда занимает место текущего в один кадр. Видео скрыто, на паузе или в картинке в картинке — обычная замена.
    private func switchSmoothly(to target: URL) {
        guard target != url else { return }
        guard !isAudioOnly, !isAuthorAway, isPlaying, !isPictureInPictureActive, videoView.window != nil,
              player.currentItem?.status == .readyToPlay else {
            load(target)
            return
        }
        cancelSwitch()
        let next = AVPlayer(playerItem: AVPlayerItem(url: target))
        next.isMuted = true
        next.preventsDisplaySleepDuringVideoPlayback = true
        incoming = next
        url = target
        lastSwitch = .now
        lastStalls = 0
        videoView.crossfade(to: next) { [weak self] in
            self?.finishSwitch()
        }
        next.play()
        incomingTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard let self, !Task.isCancelled, self.incoming != nil else { return }
            // Новый поток так и не дал картинку — меняем обычным способом.
            self.url = nil
            self.load(target)
        }
    }

    /// Новый поток уже на экране: он становится основным, старый останавливается.
    private func finishSwitch() {
        guard let next = incoming else { return }
        incomingTimeout?.cancel()
        incomingTimeout = nil
        incoming = nil
        let old = player
        player = next
        next.isMuted = isMuted
        grabber = FrameGrabber(item: next.currentItem)
        old.pause()
        old.replaceCurrentItem(with: nil)
        // Картинка в картинке привязана к слою — у нового слоя свой контроллер.
        pictureInPicture = nil
        setUpPictureInPicture()
    }

    /// Отменить смену в фоне (пауза, другое качество, ушли с экрана).
    private func cancelSwitch() {
        incomingTimeout?.cancel()
        incomingTimeout = nil
        incoming?.pause()
        incoming?.replaceCurrentItem(with: nil)
        incoming = nil
        videoView.cancelCrossfade()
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
        // Автор пропал — потока нет, и это не ошибка: ждём его, не дёргая сервер. Новое качество ещё готовится — ждём его.
        guard !isAuthorAway, incoming == nil, let item = player.currentItem else { return }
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
        if let target = resolvedURL { switchSmoothly(to: target) }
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
            cancelSwitch()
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

    /// Кадр, который сейчас на экране; нет — значит, и показывать нечего (слой и так держит последний кадр на паузе).
    private func lastFrame() -> UIImage? {
        grabber?.snapshot()
    }

    /// Запомнить текущий кадр: новый слой видео (мини-плеер) до первого своего кадра покажет его.
    @discardableResult
    func capturePoster() -> UIImage? {
        if let frame = lastFrame() { poster = frame }
        return poster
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
            cancelSwitch()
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

    /// Показать видео в этом месте экрана: окно видео переезжает сюда из прежнего места.
    func show(in host: UIView) {
        guard !isAudioOnly else { return }
        if videoView.playerLayer.player !== player { videoView.playerLayer.player = player }
        if videoView.superview !== host {
            // Переезд без анимаций слоя — видео сразу на новом месте и в новом размере.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            videoView.frame = host.bounds
            videoView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(videoView)
            CATransaction.commit()
        }
        setUpPictureInPicture()
    }

    private func setUpPictureInPicture() {
        guard isPictureInPictureSupported, pictureInPicture == nil, !isAudioOnly else { return }
        let controller = AVPictureInPictureController(playerLayer: videoView.playerLayer)
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        controller?.delegate = pictureInPictureDelegate
        pictureInPicture = controller
    }

    /// Ушли с экрана канала: без картинки в картинке звук не должен продолжаться.
    func stopIfNotInPictureInPicture() {
        guard !isPictureInPictureActive else { return }
        cancelSwitch()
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

    init(onChange: @escaping @MainActor (Bool) -> Void) {
        self.onChange = onChange
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { onChange(true) }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { onChange(false) }
    }
}

