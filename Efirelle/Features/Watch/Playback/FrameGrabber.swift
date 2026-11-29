import AVFoundation
import CoreImage
import UIKit

/// Снимок кадра, который сейчас идёт в видео: превью передаёт его экрану эфира, эфир — мини-плееру
/// и «Автор скоро вернётся». Пока новый слой видео не получил кадр, под ним виден этот снимок —
/// картинка не прыгает на старую обложку и не мигает.
@MainActor
struct FrameGrabber {
    /// Шире снимок не нужен: он лишь на мгновение под видео. Меньше — быстрее, переход не подтормаживает.
    private static let maxWidth: CGFloat = 1280
    private static let context = CIContext()

    private let item: AVPlayerItem
    private let output: AVPlayerItemVideoOutput

    init?(item: AVPlayerItem?) {
        guard let item else { return nil }
        self.item = item
        // У одного потока — один выход кадров: превью уже добавило свой, экран эфира берёт его же.
        // Формат — родной для видео (без пересчёта цвета на каждом кадре).
        if let existing = item.outputs.lazy.compactMap({ $0 as? AVPlayerItemVideoOutput }).first {
            output = existing
        } else {
            output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            ])
            item.add(output)
        }
    }

    func snapshot() -> UIImage? {
        let now = output.itemTime(forHostTime: CACurrentMediaTime())
        guard let buffer = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil)
            ?? output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) else { return nil }
        var image = CIImage(cvPixelBuffer: buffer)
        let scale = min(1, Self.maxWidth / max(image.extent.width, 1))
        if scale < 1 { image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) }
        guard let cgImage = Self.context.createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
