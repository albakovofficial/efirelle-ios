import SwiftUI
import UIKit

/// Область видео. Если у эфира есть HLS-адрес — играет поток, иначе показывает обложку.
/// Пока в слое нет кадра (только открыли, сменился слой), виден последний кадр эфира на чёрном,
/// а не цветная заглушка; поля вокруг видео — чёрные.
/// `place` — где эта область: окно видео переезжает сюда, только когда эфир показывают именно здесь.
struct VideoSurface: View {
    let playback: StreamPlayback
    let stream: LiveStream
    let place: StreamPlayback.Place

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
                PlayerLayerView(playback: playback, isActive: playback.place == place)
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

/// Место для окна видео эфира: если это место сейчас на экране (`isActive`), окно видео переезжает сюда.
private struct PlayerLayerView: UIViewRepresentable {
    let playback: StreamPlayback
    let isActive: Bool

    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        host.clipsToBounds = true
        if isActive { playback.show(in: host) }
        return host
    }

    func updateUIView(_ host: UIView, context: Context) {
        if isActive { playback.show(in: host) }
    }
}
