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

private struct ContinueCard: View {
    let item: ContinueWatching

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ThumbnailView(tone: item.channel.tone, cornerRadius: Radius.m)
                .frame(width: 200, height: 112)
                .overlay(alignment: .bottomTrailing) {
                    Text(Formatters.clock(.seconds(item.recording.durationSeconds - item.recording.progressSeconds)))
                        .font(.brandMicro)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.65), in: .rect(cornerRadius: 6))
                        .padding(Spacing.xs)
                        .accessibilityLabel("Осталось \(Formatters.clock(.seconds(item.recording.durationSeconds - item.recording.progressSeconds)))")
                }
                .overlay(alignment: .bottom) {
                    WatchedBar(progress: item.recording.progress)
                        .padding(.horizontal, Spacing.xs)
                        .padding(.bottom, 2)
                }
            Text(item.channel.name)
                .font(.brandCallout)
                .foregroundStyle(Palette.ink)
            Text(item.recording.title)
                .font(.brandCaption)
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
        }
        .frame(width: 200, alignment: .leading)
    }
}
