import AVFoundation
import UIKit

/// Слой видео без системных кнопок. С `revealsWhenReady` появляется, только когда в нём уже есть кадр:
/// новый слой у играющего плеера (обновили ленту, открыли эфир) первые мгновения пуст — до этого под ним
/// остаётся кадр-обложка, без чёрной вспышки.
/// Умеет бесшовно сменить поток (`crossfade`): новый слой готовится под текущим и занимает его место,
/// только когда в нём уже есть картинка, — видео не замирает.
final class VideoLayerView: UIView {
    /// Слой, который сейчас показывает видео.
    private(set) var playerLayer = AVPlayerLayer()

    private let revealsWhenReady: Bool
    private var readiness: NSKeyValueObservation?
    private var pendingHide: Task<Void, Never>?
    /// Новый поток, который готовится под текущим.
    private var incoming: AVPlayerLayer?
    private var incomingReadiness: NSKeyValueObservation?

    init(revealsWhenReady: Bool = false) {
        self.revealsWhenReady = revealsWhenReady
        super.init(frame: .zero)
        layer.addSublayer(playerLayer)
        if revealsWhenReady { alpha = 0 }
        observeReadiness()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) не используется")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Слои — точно по размеру окна видео, без анимации: при переезде и повороте видео сразу на месте.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        incoming?.frame = bounds
        CATransaction.commit()
    }

    /// Бесшовная смена потока: `player` уже играет; его слой готовится под текущим и, когда в нём есть кадр,
    /// становится основным — тогда и вызывается `ready`.
    func crossfade(to player: AVPlayer, ready: @escaping @MainActor @Sendable () -> Void) {
        cancelCrossfade()
        let next = AVPlayerLayer(player: player)
        next.videoGravity = playerLayer.videoGravity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        next.frame = bounds
        layer.insertSublayer(next, below: playerLayer)
        CATransaction.commit()
        incoming = next
        incomingReadiness = next.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            Task { @MainActor in self?.promoteIncoming(ready: ready) }
        }
    }

    /// Смену отменили (пауза, другое качество, ушли с экрана): готовящийся слой убираем.
    func cancelCrossfade() {
        incomingReadiness = nil
        incoming?.removeFromSuperlayer()
        incoming = nil
    }

    private func promoteIncoming(ready: @MainActor () -> Void) {
        guard let next = incoming, next.isReadyForDisplay else { return }
        incomingReadiness = nil
        incoming = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.removeFromSuperlayer()
        playerLayer.player = nil
        playerLayer = next
        CATransaction.commit()
        observeReadiness()
        ready()
    }

    private func observeReadiness() {
        guard revealsWhenReady else { return }
        readiness = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            let ready = layer.isReadyForDisplay
            guard let view = self else { return }
            Task { @MainActor in view.show(ready) }
        }
    }

    /// Кадр появился — плавно показываем. Пропал — прячем, только если не вернулся через мгновение:
    /// при переезде окна видео (карточка → эфир → мини-плеер) слой на долю секунды «не готов»,
    /// и прятать его тогда — значит мигнуть обложкой.
    private func show(_ ready: Bool) {
        pendingHide?.cancel()
        pendingHide = nil
        if ready {
            guard alpha != 1 else { return }
            UIView.animate(withDuration: 0.2) { self.alpha = 1 }
        } else if alpha != 0 {
            pendingHide = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard let self, !Task.isCancelled, !self.playerLayer.isReadyForDisplay else { return }
                self.alpha = 0
            }
        }
    }
}
