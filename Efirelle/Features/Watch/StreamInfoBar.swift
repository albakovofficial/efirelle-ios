import SwiftUI

/// Под видео, как на Twitch: аватар и имя (открывают профиль канала), название эфира, категория,
/// ниже — «Отслеживать» и «Поделиться». Чат занимает всё место под этой полосой.
struct StreamInfoBar: View {
    let model: WatchViewModel
    let watch: ChannelWatch
    let stream: LiveStream
    let onOpenProfile: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Button(action: onOpenProfile) {
                HStack(alignment: .top, spacing: Spacing.s) {
                    AvatarView(channel: watch.channel, size: .large, ring: .live)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: Spacing.xxs) {
                            ChannelNameLabel(channel: watch.channel)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Palette.muted)
                        }
                        Text(stream.title)
                            .font(.brandCallout)
                            .foregroundStyle(Palette.inkSoft)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(stream.category)
                            .font(.brandCaption)
                            .foregroundStyle(Palette.accent)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Открыть профиль канала")

            HStack(spacing: Spacing.xs) {
                FollowChannelButton(model: model, watch: watch)
                ShareChannelButton(watch: watch)
            }
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface)
    }
}
