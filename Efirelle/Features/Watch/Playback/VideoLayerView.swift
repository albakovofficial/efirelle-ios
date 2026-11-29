import AVFoundation
import UIKit

/// Слой видео без системных кнопок. С `revealsWhenReady` появляется, только когда в нём уже есть кадр:
/// новый слой у играющего плеера (обновили ленту, открыли эфир, свернули в мини-плеер) первые мгновения
/// чёрный — до этого под ним остаётся кадр-обложка, без чёрной вспышки.
final class VideoLayerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer } // swiftlint:disable:this force_cast

    private var readiness: NSKeyValueObservation?

    init(revealsWhenReady: Bool = false) {
        super.init(frame: .zero)
        guard revealsWhenReady else { return }
        alpha = 0
        readiness = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            let ready = layer.isReadyForDisplay
            guard let view = self else { return }
            Task { @MainActor in view.show(ready) }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) не используется")
    }

    private func show(_ ready: Bool) {
        let target: CGFloat = ready ? 1 : 0
        guard alpha != target else { return }
        if ready {
            UIView.animate(withDuration: 0.2) { self.alpha = target }
        } else {
            alpha = target
        }
    }
}
