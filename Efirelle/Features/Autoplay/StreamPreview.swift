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
                    // Свежий кадр грузится поверх прошлого кадра этого эфира — без пустой карточки между ними.
                    CachedImage(url: url, key: stream.id)
                }
                // Эфир только что смотрели — его последний кадр свежее обложки с сервера.
                if let frame = LiveFrames.shared.frame(for: stream.id) {
                    Image(uiImage: frame).resizable().aspectRatio(contentMode: .fill)
                }
            }
            .overlay {
                if isPlaying, let autoplay, let view = autoplay.videoView {
                    PreviewVideoLayer(view: view)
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

/// Место для окна видео превью в карточке (окно одно на превью — при обновлении ленты не пересоздаётся).
private struct PreviewVideoLayer: UIViewRepresentable {
    let view: VideoLayerView

    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        host.clipsToBounds = true
        place(in: host)
        return host
    }

    func updateUIView(_ host: UIView, context: Context) {
        place(in: host)
    }

    private func place(in host: UIView) {
        guard view.superview !== host else { return }
        view.frame = host.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(view)
    }
}
