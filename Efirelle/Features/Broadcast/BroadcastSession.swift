import AVFoundation
import HaishinKit
import Observation
import RTMPHaishinKit
import UIKit
import VideoToolbox

/// Эфир с камеры iPhone: захват камеры и микрофона, кодирование H.264/AAC и отправка на сервер по RTMP —
/// туда же, куда шлёт OBS, поэтому сервер ничем не отличает такой эфир от обычного.
///
/// Эфир заканчивается только кнопкой «Завершить». Свернули приложение, звонок, пропал интернет — у зрителей
/// замирает последний кадр («Автор скоро вернётся»), чат работает; вернулись в приложение или появилась сеть —
/// эфир продолжается сам. Сервер ждёт автора на паузе до 10 минут.
@MainActor
@Observable
final class BroadcastSession {
    enum State: Equatable {
        /// Камера ещё не включена.
        case preparing
        /// Нет доступа к камере или микрофону.
        case denied
        /// Предпросмотр, эфир не идёт.
        case ready
        case connecting
        case live(since: Date)
        /// Связь пропала — эфир на паузе, переподключаемся. `since` — начало эфира, не обрыва.
        case reconnecting(since: Date)
        case failed(String)
    }

    private(set) var state: State = .preparing
    private(set) var isMuted = false
    private(set) var usesFrontCamera = false

    /// Эфир идёт или на паузе — для кнопки в нижней панели и экрана эфира.
    var isLive: Bool { liveSince != nil }

    var liveSince: Date? {
        switch state {
        case .live(let since), .reconnecting(let since): since
        default: nil
        }
    }

    /// Вертикальное видео 720×1280, 30 кадров, ключевой кадр каждые 2 с — как советуем для OBS.
    private static let videoSettings = VideoCodecSettings(
        videoSize: CGSize(width: 720, height: 1280),
        bitRate: 2_500_000,
        profileLevel: kVTProfileLevel_H264_Main_AutoLevel as String,
        maxKeyFrameIntervalDuration: 2
    )
    /// Столько же сервер ждёт автора на паузе.
    private static let reconnectWindow: Duration = .seconds(600)
    private static let reconnectDelay: Duration = .seconds(3)

    @ObservationIgnored private let mixer = MediaMixer()
    @ObservationIgnored private var preview: MTHKView?
    @ObservationIgnored private var connection: RTMPConnection?
    @ObservationIgnored private var stream: RTMPStream?
    @ObservationIgnored private var target: (server: String, streamKey: String)?
    @ObservationIgnored private var statusTask: Task<Void, Never>?
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var lifecycleTasks: [Task<Void, Never>] = []
    /// Сообщить серверу, что эфир завершили кнопкой (иначе он встанет на паузу, как при обрыве).
    @ObservationIgnored var endOnServer: (@Sendable () async -> Void)?

    /// Спрашивает доступ и включает камеру с микрофоном для предпросмотра.
    func prepare() async {
        guard state == .preparing else { return }
        guard await AVCaptureDevice.requestAccess(for: .video), await AVCaptureDevice.requestAccess(for: .audio) else {
            state = .denied
            return
        }
        try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker])
        try? AVAudioSession.sharedInstance().setActive(true)

        await mixer.setSessionPreset(.hd1280x720)
        await mixer.setVideoOrientation(.portrait)
        try? await mixer.setFrameRate(30)
        do {
            try await attachCamera()
            try await mixer.attachAudio(AVCaptureDevice.default(for: .audio))
        } catch {
            state = .failed("Камера или микрофон не включились. Закройте другие приложения, которые ими пользуются.")
            return
        }
        await mixer.startRunning()
        if let preview { await mixer.addOutput(preview) }
        state = .ready
        observeLifecycle()
    }

    /// Подключает окно предпросмотра; если камера уже работает — сразу показывает картинку.
    func attach(_ view: MTHKView) {
        preview = view
        guard state != .preparing, state != .denied else { return }
        Task { await mixer.addOutput(view) }
    }

    /// Выходит в эфир. `server` и `streamKey` — те же, что в OBS («Сервер» и «Ключ потока»).
    func start(server: String, streamKey: String) async {
        switch state {
        case .ready, .failed: break
        default: return
        }
        state = .connecting
        // &source=app — сервер знает, что эфир из приложения: любой разрыв (звонок, фон, потеря сети) — пауза,
        // конец — только по кнопке «Завершить».
        target = (server, streamKey.contains("source=") ? streamKey : streamKey + "&source=app")
        if await connect() {
            state = .live(since: .now)
            UIApplication.shared.isIdleTimerDisabled = true
            Analytics.track(.broadcastStart, ["source": "camera"])
        } else {
            target = nil
            state = .failed("Не получилось выйти в эфир. Проверьте интернет и попробуйте ещё раз.")
        }
    }

    /// Кнопка «Завершить»: эфир окончен и у зрителей, и на сервере; камера остаётся включённой.
    func end() async {
        let wasLive = isLive
        await stop()
        if wasLive { await endOnServer?() }
    }

    /// Отключается от сервера; камера остаётся включённой.
    func stop() async {
        target = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        await disconnect()
        UIApplication.shared.isIdleTimerDisabled = false
        if isLive || state == .connecting { state = .ready }
    }

    /// Завершает эфир и выключает камеру с микрофоном — при закрытии экрана без эфира.
    func shutdown() async {
        await stop()
        lifecycleTasks.forEach { $0.cancel() }
        lifecycleTasks = []
        await mixer.stopRunning()
        try? await mixer.attachVideo(nil)
        try? await mixer.attachAudio(nil)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        state = .preparing
    }

    func toggleMute() async {
        isMuted.toggle()
        await applyMute(isMuted)
    }

    func flipCamera() async {
        usesFrontCamera.toggle()
        try? await attachCamera()
    }

    // MARK: - Подключение

    /// Одно подключение и публикация; `true` — получилось.
    private func connect() async -> Bool {
        guard let target else { return false }
        let connection = RTMPConnection()
        let stream = RTMPStream(connection: connection)
        do {
            try await stream.setVideoSettings(Self.videoSettings)
            try await stream.setAudioSettings(AudioCodecSettings(bitRate: 128_000))
            await mixer.addOutput(stream)
            _ = try await connection.connect(target.server)
            _ = try await stream.publish(target.streamKey)
        } catch {
            await mixer.removeOutput(stream)
            try? await connection.close()
            return false
        }
        self.connection = connection
        self.stream = stream
        watch(connection)
        return true
    }

    private func disconnect() async {
        statusTask?.cancel()
        statusTask = nil
        if let stream {
            _ = try? await stream.close()
            await mixer.removeOutput(stream)
        }
        try? await connection?.close()
        stream = nil
        connection = nil
    }

    /// Следит за соединением: обрыв — не конец эфира, а переподключение.
    private func watch(_ connection: RTMPConnection) {
        statusTask = Task { [weak self] in
            for await status in await connection.status {
                let closed: Set<String> = [
                    RTMPConnection.Code.connectClosed.rawValue,
                    RTMPConnection.Code.connectFailed.rawValue,
                    RTMPConnection.Code.connectIdleTimeOut.rawValue,
                    RTMPConnection.Code.connectNetworkChange.rawValue,
                ]
                guard closed.contains(status.code) else { continue }
                await self?.connectionLost()
                return
            }
        }
    }

    /// Пробуем вернуться в эфир каждые 3 секунды, пока сервер держит паузу; `immediately` — первая попытка сразу.
    private func connectionLost(immediately: Bool = false) async {
        guard case .live(let since) = state else { return }
        state = .reconnecting(since: since)
        await disconnect()
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            let deadline = ContinuousClock.now + Self.reconnectWindow
            var first = immediately
            while ContinuousClock.now < deadline, !Task.isCancelled {
                if !first { try? await Task.sleep(for: Self.reconnectDelay) }
                first = false
                guard let self, !Task.isCancelled else { return }
                if await self.connect() {
                    self.state = .live(since: since)
                    return
                }
            }
            guard let self, !Task.isCancelled else { return }
            await self.stop()
            self.state = .failed("Связь не вернулась за 10 минут — эфир завершён.")
        }
    }

    /// Вернулись в приложение или закончился звонок: включаем камеру и микрофон снова; если связь умерла,
    /// пока iOS держала приложение на паузе, — сразу переподключаемся, не дожидаясь, пока это заметит соединение.
    /// Если уже переподключаемся — попытки и так идут каждые 3 секунды.
    private func resume() async {
        switch state {
        case .preparing, .denied: return
        default: break
        }
        try? AVAudioSession.sharedInstance().setActive(true)
        await mixer.startRunning()
        guard case .live = state else { return }
        let alive = await connection?.connected ?? false
        if !alive { await connectionLost(immediately: true) }
    }

    // MARK: - Фон и звонки

    /// Свернули приложение — микрофон замолкает (у зрителей замерший кадр и тишина), вернулись — всё как было.
    /// Звонок прерывает камеру и микрофон; закончился — включаем их снова и при необходимости переподключаемся.
    private func observeLifecycle() {
        lifecycleTasks.forEach { $0.cancel() }
        lifecycleTasks = [
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: UIApplication.didEnterBackgroundNotification) {
                    await self?.applyMute(true)
                }
            },
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: UIApplication.willEnterForegroundNotification) {
                    guard let self else { return }
                    await self.applyMute(self.isMuted)
                    await self.resume()
                }
            },
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification) {
                    let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    guard raw.flatMap(AVAudioSession.InterruptionType.init) == .ended else { continue }
                    await self?.resume()
                }
            },
        ]
    }

    private func applyMute(_ muted: Bool) async {
        var settings = await mixer.audioMixerSettings
        settings.isMuted = muted
        await mixer.setAudioMixerSettings(settings)
    }

    private func attachCamera() async throws {
        let front = usesFrontCamera
        let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: front ? .front : .back)
        try await mixer.attachVideo(camera) { unit in
            unit.isVideoMirrored = front
        }
    }
}
