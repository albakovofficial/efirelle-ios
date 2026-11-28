import SwiftUI

/// Канал под плеером: автор, название эфира, теги и кнопка «Отслеживать» (или «Студия» для автора).
struct ChannelHeaderView: View {
    let model: WatchViewModel
    let watch: ChannelWatch

    @Environment(\.streamRepository) private var repository
    @Environment(Session.self) private var session
    @Environment(PushNotifications.self) private var push
    @State private var showsSignIn = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .top, spacing: Spacing.s) {
                AvatarView(channel: watch.channel, size: .large, ring: watch.stream == nil ? nil : .live)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    HStack(spacing: 6) {
                        Text(watch.channel.name)
                            .font(.brandHeadline)
                        if watch.channel.isVerified {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Palette.accent)
                                .accessibilityLabel("Подтверждённый канал")
                        }
                    }
                    Text(Formatters.count(model.followers, .followers))
                        .font(.brandCaption)
                        .foregroundStyle(Palette.muted)
                }
            }

            if let stream = watch.stream {
                Text(stream.title)
                    .font(.brandTitle)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                TagsView(tags: [stream.category] + stream.tags, leadingTone: stream.tone)
            }

            action
        }
        .padding(Spacing.m)
        .background(Palette.surface, in: .rect(cornerRadius: Radius.l))
        .signInSheet(isPresented: $showsSignIn)
    }

    /// Главная кнопка и «Поделиться» рядом: авторам — чтобы звать зрителей, зрителям — чтобы звать друзей.
    private var action: some View {
        HStack(spacing: Spacing.xs) {
            mainAction
            ShareLink(
                item: watch.channel.shareURL,
                subject: Text(watch.channel.name),
                message: Text(shareMessage)
            ) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(Palette.inkSoft)
            .accessibilityLabel("Поделиться каналом")
            .simultaneousGesture(TapGesture().onEnded {
                Analytics.track(.share, ["what": "channel", "live": .bool(watch.stream != nil)])
            })
        }
    }

    private var shareMessage: String {
        if let stream = watch.stream {
            "\(watch.channel.name) сейчас в эфире: «\(stream.title)» — смотрите в Efirelle"
        } else {
            "Канал \(watch.channel.name) в Efirelle"
        }
    }

    @ViewBuilder
    private var mainAction: some View {
        if watch.isOwner {
            NavigationLink { StudioView() } label: {
                Label("Студия", systemImage: "dot.radiowaves.left.and.right")
                    .font(.brandCallout)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Palette.inkSurface)
        } else {
            Button {
                if session.viewer == nil {
                    showsSignIn = true
                } else {
                    Task {
                        await model.toggleFollow(using: repository)
                        // Подходящий момент спросить про уведомления: человек только что подписался.
                        if model.isFollowing, push.authorization == .notDetermined {
                            await push.requestAuthorization(using: repository)
                        }
                    }
                }
            } label: {
                Label(model.isFollowing ? "Отслеживаете" : "Отслеживать", systemImage: model.isFollowing ? "heart.fill" : "heart")
                    .font(.brandCallout)
                    .frame(maxWidth: .infinity)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(model.isFollowing ? Palette.inkSurface : Palette.accent)
            .disabled(model.isUpdatingFollow)
            .accessibilityHint(model.isFollowing ? "Перестать отслеживать канал" : "Канал появится в «Отслеживаемых», придёт уведомление о начале эфира")
            .followFeedback(isFollowing: model.isFollowing)
        }
    }
}
