import AVFoundation
import SwiftUI
import UIKit

/// Превью эфира в ленте: обложка цвета категории → настоящий кадр (обновляется раз в минуту) →
/// живое видео без звука, если эту карточку сейчас играет автовоспроизведение. Видео проявляется,
/// когда уже есть первый кадр, — без чёрной вспышки.
struct StreamPreview: View {
    let stream: LiveStream
    var cornerRadius: CGFloat = Radius.xl

    @Environment(\.feedAutoplay) private var autoplay

    private var isPlaying: Bool { autoplay?.activeID == stream.id && autoplay?.player != nil }

    var body: some View {
        ThumbnailView(tone: stream.tone, cornerRadius: 0)
            .overlay {
                if let url = stream.thumbnailURL {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        }
                    }
                }
            }
            .overlay {
                if isPlaying, let autoplay, let player = autoplay.player {
                    PreviewVideoLayer(player: player)
                        .opacity(autoplay.isReady ? 1 : 0)
                        .transition(.opacity)
                }
            }
            .clipShape(.rect(cornerRadius: cornerRadius))
            .overlay(alignment: .bottomTrailing) {
                if isPlaying, let autoplay, autoplay.isReady {
                    Image(systemName: autoplay.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(.black.opacity(0.5), in: .circle)
                        .padding(Spacing.s)
                        .contentShape(.circle)
                        // Своё касание — не открывает эфир, только включает или выключает звук.
                        .highPriorityGesture(TapGesture().onEnded { autoplay.toggleMute() })
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .animation(.easeOut(duration: 0.25), value: isPlaying)
            .background {
                if autoplay != nil {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: FeedCardsKey.self,
                            value: [stream.id: FeedCardInfo(frame: proxy.frame(in: .named(FeedAutoplay.coordinateSpace)), url: stream.previewURL)]
                        )
                    }
                }
            }
    }
}

/// Слой видео превью: заполняет карточку, без системных кнопок.
private struct PreviewVideoLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer } // swiftlint:disable:this force_cast
    }
}
