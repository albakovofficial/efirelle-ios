import SwiftUI

/// «Продолжить просмотр»: начатые записи эфиров с полоской «сколько досмотрено».
struct ContinueWatchingStrip: View {
    let items: [ContinueWatching]
    @State private var opened: ContinueWatching?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            SectionHeader(title: "Продолжить просмотр")
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Spacing.s) {
                    ForEach(items) { item in
                        Button { opened = item } label: {
                            ContinueCard(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .fullScreenCover(item: $opened) { RecordingPlayerView(recording: $0.recording, channel: $0.channel.id) }
    }
}

/// Карточка записи: превью с кнопкой ▶, «осталось N мин» и полоской досмотренного по нижнему краю.
private struct ContinueCard: View {
    let item: ContinueWatching

    private var secondsLeft: Int { max(0, item.recording.durationSeconds - item.recording.progressSeconds) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ThumbnailView(tone: item.channel.tone, cornerRadius: Radius.l)
                .frame(width: 210, height: 118)
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.black.opacity(0.5), in: .circle)
                }
                .overlay(alignment: .bottomTrailing) {
                    Text(Self.left(secondsLeft))
                        .font(.brandMicro)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.65), in: .rect(cornerRadius: 6))
                        .padding(.horizontal, Spacing.xs)
                        .padding(.bottom, Spacing.s)
                }
                .overlay(alignment: .bottom) {
                    WatchedBar(progress: item.recording.progress)
                }
                .clipShape(.rect(cornerRadius: Radius.l))
            Text(item.recording.title)
                .font(.brandCallout)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Text(item.channel.name)
                .font(.brandCaption)
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
        }
        .frame(width: 210, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Продолжить с места остановки")
    }

    /// «осталось 24 мин», «осталось 1 ч 5 мин».
    static func left(_ seconds: Int) -> String {
        let minutes = max(1, Int((Double(seconds) / 60).rounded()))
        if minutes < 60 { return "осталось \(minutes) мин" }
        let rest = minutes % 60
        return rest == 0 ? "осталось \(minutes / 60) ч" : "осталось \(minutes / 60) ч \(rest) мин"
    }
}

