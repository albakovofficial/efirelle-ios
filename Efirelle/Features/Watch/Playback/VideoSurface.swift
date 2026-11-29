import SwiftUI
import UIKit

/// Область видео. Если у эфира есть HLS-адрес — играет поток, иначе показывает обложку.
/// Пока в слое нет кадра (только открыли, сменился слой), виден последний кадр эфира на чёрном,
/// а не цветная заглушка; поля вокруг видео — чёрные.
/// `isActive` — этот слой сейчас на экране: к нему привязывается картинка в картинке.
struct VideoSurface: View {
    let playback: StreamPlayback
    let stream: LiveStream
    var isActive = true

    var body: some View {
        ZStack {
            if stream.playbackURL != nil, !playback.isAudioOnly {
                Color.black
                // Пока слой без кадра: последний кадр этого видео (из превью или перед сворачиванием),
                // а если его нет — свежая обложка с сервера.
                if let poster = playback.poster {
                    Image(uiImage: poster).resizable().aspectRatio(contentMode: .fit)
                } else {
                    CachedImage(url: stream.thumbnailURL, key: stream.id, contentMode: .fit)
                }
                PlayerLayerView(playback: playback, isActive: isActive)
                    .accessibilityElement()
                    .accessibilityLabel("Видео эфира")
                    .accessibilityAddTraits(.startsMediaSession)
                // Автор пропал — замерший последний кадр, под ним плеер тихо переподключается.
                if let frame = playback.frozenFrame {
                    Image(uiImage: frame)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            } else {
                ThumbnailView(tone: stream.tone, cornerRadius: 0)
            }
        }
        .animation(.smooth(duration: 0.35), value: playback.frozenFrame != nil)
    }
}

/// Слой AVPlayerLayer без системных кнопок — управление своё.
private struct PlayerLayerView: UIViewRepresentable {
    let playback: StreamPlayback
    let isActive: Bool

    func makeUIView(context: Context) -> VideoLayerView {
        let view = VideoLayerView(revealsWhenReady: true)
        view.playerLayer.player = playback.player
        if isActive { playback.attach(view.playerLayer) }
        return view
    }

    func updateUIView(_ view: VideoLayerView, context: Context) {
        // Плеер мог смениться: экран эфира забрал плеер превью из ленты.
        if view.playerLayer.player !== playback.player { view.playerLayer.player = playback.player }
        if isActive { playback.attach(view.playerLayer) }
    }
}
