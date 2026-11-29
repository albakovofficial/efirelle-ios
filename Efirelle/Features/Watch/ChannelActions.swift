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
            if !model.isFollowKnown {
                // Пока не знаем — пустая кнопка того же размера, без мигания «Отслеживать» → «Отслеживаете».
                Capsule()
                    .fill(Palette.surfaceMuted)
                    .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40)
                    .accessibilityHidden(true)
            } else if watch.isOwner {
                NavigationLink { StudioView() } label: {
                    Label("Студия", systemImage: "dot.radiowaves.left.and.right")
                        .font(.brandCallout)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(.white)
                        .background(Palette.inkSurface, in: .capsule)
                }
                .buttonStyle(.plain)
            } else {
                Button(action: toggle) {
                    Label(model.isFollowing ? "Отслеживаете" : "Отслеживать", systemImage: model.isFollowing ? "heart.fill" : "heart")
                        .font(.brandCallout)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(model.isFollowing ? Palette.ink : .white)
                        .background(model.isFollowing ? Palette.surfaceMuted : Palette.accent, in: .capsule)
                }
                .buttonStyle(.plain)
                .disabled(model.isUpdatingFollow)
                .accessibilityHint(model.isFollowing ? "Перестать отслеживать канал" : "Канал появится в «Отслеживаемых», придёт уведомление о начале эфира")
                .followFeedback(isFollowing: model.isFollowing)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.isFollowKnown)
        .signInSheet(isPresented: $showsSignIn)
    }

    private func toggle() {
        guard session.viewer != nil else {
            showsSignIn = true
            return
        }
        Task {
            await model.toggleFollow(using: repository)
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
