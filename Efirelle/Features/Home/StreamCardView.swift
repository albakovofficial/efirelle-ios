import SwiftUI

/// Карточка эфира во всю ширину: крупное превью с «В ЭФИРЕ» и числом зрителей,
/// под ним аватар в красном кольце эфира, название и «канал · категория».
struct StreamCardView: View {
    let stream: LiveStream

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            ThumbnailView(tone: stream.tone, cornerRadius: Radius.xl)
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
    }
}

#Preview {
    StreamCardView(stream: MockData.streams[1])
        .padding()
        .background(Palette.background)
}
