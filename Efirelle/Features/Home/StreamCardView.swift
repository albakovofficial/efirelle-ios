import SwiftUI

/// Карточка эфира во всю ширину: крупное превью (настоящий кадр, а в ленте — живое видео без звука)
/// с «В ЭФИРЕ» и числом зрителей, под ним аватар в красном кольце эфира, название и «канал · категория».
struct StreamCardView: View {
    let stream: LiveStream
    @Environment(\.feedAutoplay) private var autoplay

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            StreamPreview(stream: stream)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        BadgeView.live()
                        BadgeView(text: Formatters.count(stream.viewers, .viewers))
                    }
                    .padding(Spacing.s)
                }
                .overlay {
                    if stream.paused {
                        Label("Автор скоро вернётся", systemImage: "pause.circle.fill")
                            .font(.brandCaption)
                            .foregroundStyle(.white)
                            .padding(.horizontal, Spacing.s)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.55), in: .capsule)
                    }
                }

            HStack(alignment: .center, spacing: Spacing.s) {
                AvatarView(channel: stream.channel, size: .medium, ring: .live)
                VStack(alignment: .leading, spacing: 2) {
                    Text(stream.title)
                        .font(.brandHeadline)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("\(stream.channel.name) · \(stream.category)")
                        .font(.brandCaption)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 2)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Открыть эфир")
        .accessibilityActions {
            if let autoplay, autoplay.activeID == stream.id {
                Button(autoplay.isMuted ? "Включить звук превью" : "Выключить звук превью") { autoplay.toggleMute() }
            }
        }
    }
}

#Preview {
    StreamCardView(stream: MockData.streams[1])
        .padding()
        .background(Palette.background)
}
