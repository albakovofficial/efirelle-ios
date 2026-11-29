import AVFoundation
import CoreImage
import UIKit

/// Снимок кадра, который сейчас идёт в видео: превью передаёт его экрану эфира, эфир — мини-плееру
/// и «Автор скоро вернётся». Пока новый слой видео не получил кадр, под ним виден этот снимок —
/// картинка не прыгает на старую обложку и не мигает.
@MainActor
struct FrameGrabber {
    private let item: AVPlayerItem
    private let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    private static let context = CIContext()

    init?(item: AVPlayerItem?) {
        guard let item else { return nil }
        self.item = item
        item.add(output)
    }

    func snapshot() -> UIImage? {
        let now = output.itemTime(forHostTime: CACurrentMediaTime())
        guard let buffer = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil)
            ?? output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) else { return nil }
        let image = CIImage(cvPixelBuffer: buffer)
        guard let cgImage = Self.context.createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
