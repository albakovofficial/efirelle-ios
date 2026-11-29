import SwiftUI

/// «Отслеживать» (или «Студия» для автора) — под эфиром и в профиле канала.
struct FollowChannelButton: View {
    let model: WatchViewModel
    let watch: ChannelWatch

    @Environment(\.streamRepository) private var repository
    @Environment(Session.self) private var session
    @Environment(PushNotifications.self) private var push
    @State private var showsSignIn = false

    var body: some View {
        Group {
            if let status {
                if status.isOwner {
                    NavigationLink { StudioView() } label: {
                        Label("Студия", systemImage: "dot.radiowaves.left.and.right")
                            .font(.brandCallout)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(.white)
                            .background(Palette.inkSurface, in: .capsule)
                    }
                    .buttonStyle(.plain)
                } else {
                    followButton(isFollowing: status.isFollowing)
                }
            } else {
                // Список отслеживаемых ещё не пришёл (только запустили приложение) — пустая кнопка того же размера.
                Capsule()
                    .fill(Palette.surfaceMuted)
                    .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40)
                    .accessibilityHidden(true)
            }
        }
        // Канал пришёл с сервера — список отслеживаемых узнаёт свежий ответ.
        .onChange(of: model.isFollowKnown ? model.isFollowing : nil) { _, following in
            if let following { session.setFollowing(following, channel: model.channel.id) }
        }
        .signInSheet(isPresented: $showsSignIn)
    }

    /// Отслеживаете ли канал и ваш ли он: ответ сервера, а пока канал грузится — список отслеживаемых,
    /// он уже есть в приложении. Так кнопка сразу верная и не меняется на глазах.
    private var status: (isFollowing: Bool, isOwner: Bool)? {
        if model.isFollowKnown { return (model.isFollowing, watch.isOwner) }
        return session.followStatus(of: model.channel.id)
    }

    private func followButton(isFollowing: Bool) -> some View {
        Button { toggle(from: isFollowing) } label: {
            Label(isFollowing ? "Отслеживаете" : "Отслеживать", systemImage: isFollowing ? "heart.fill" : "heart")
                .font(.brandCallout)
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(isFollowing ? Palette.ink : .white)
                .background(isFollowing ? Palette.surfaceMuted : Palette.accent, in: .capsule)
        }
        .buttonStyle(.plain)
        .disabled(model.isUpdatingFollow)
        .accessibilityHint(isFollowing ? "Перестать отслеживать канал" : "Канал появится в «Отслеживаемых», придёт уведомление о начале эфира")
        .followFeedback(isFollowing: isFollowing)
    }

    private func toggle(from current: Bool) {
        guard session.viewer != nil else {
            showsSignIn = true
            return
        }
        Task {
            await model.toggleFollow(from: current, using: repository)
            // Подходящий момент спросить про уведомления: человек только что подписался.
            if model.isFollowing, push.authorization == .notDetermined {
                await push.requestAuthorization(using: repository)
            }
        }
    }
}

/// «Поделиться» каналом: круглая кнопка рядом с «Отслеживать».
struct ShareChannelButton: View {
    let watch: ChannelWatch

    var body: some View {
        ShareLink(item: watch.channel.shareURL, subject: Text(watch.channel.name), message: Text(message)) {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 40, height: 40)
                .background(Palette.surfaceMuted, in: .circle)
        }
        .accessibilityLabel("Поделиться каналом")
        .simultaneousGesture(TapGesture().onEnded {
            Analytics.track(.share, ["what": "channel", "live": .bool(watch.stream != nil)])
        })
    }

    private var message: String {
        if let stream = watch.stream {
            "\(watch.channel.name) сейчас в эфире: «\(stream.title)» — смотрите в Efirelle"
        } else {
            "Канал \(watch.channel.name) в Efirelle"
        }
    }
}

/// Имя канала с галочкой подтверждения.
struct ChannelNameLabel: View {
    let channel: Channel
    var font: Font = .brandHeadline

    var body: some View {
        HStack(spacing: 5) {
            Text(channel.name)
                .font(font)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            if channel.isVerified {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Palette.accent)
                    .accessibilityLabel("Подтверждённый канал")
            }
        }
    }
}
