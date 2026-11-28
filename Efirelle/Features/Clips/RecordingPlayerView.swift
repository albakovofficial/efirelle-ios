import AVFoundation
import AVKit
import SwiftUI

/// Запись эфира во весь экран: продолжается с места, где зритель остановился,
/// и запоминает новое место раз в 15 секунд и при закрытии — для «Продолжить просмотр».
struct RecordingPlayerView: View {
    let recording: Recording
    /// Адрес канала — для «Поделиться»; без него кнопки нет.
    var channel: String?

    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.streamRepository) private var repository
    @Environment(Session.self) private var session

    private static let saveInterval = CMTime(seconds: 15, preferredTimescale: 1)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player).ignoresSafeArea()
            }
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: TapTarget.minimum, height: TapTarget.minimum)
                        .background(.black.opacity(0.5), in: .circle)
                }
                .accessibilityLabel("Закрыть")
                Spacer()
                if let channel {
                    ShareLink(item: DeepLink.recording(channel: channel, id: recording.id).url, message: Text("Запись эфира «\(recording.title)» в Efirelle")) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: TapTarget.minimum, height: TapTarget.minimum)
                            .background(.black.opacity(0.5), in: .circle)
                    }
                    .accessibilityLabel("Поделиться записью")
                    .simultaneousGesture(TapGesture().onEnded { Analytics.track(.share, ["what": "recording"]) })
                }
            }
            .padding(Spacing.m)
        }
        .task { start() }
        .onDisappear(perform: finish)
    }

    private func start() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        let player = AVPlayer(url: recording.url)
        if recording.progressSeconds > 0, recording.progress < 0.98 {
            player.seek(to: CMTime(seconds: Double(recording.progressSeconds), preferredTimescale: 1))
        }
        if session.viewer != nil {
            let repository = repository
            let id = recording.id
            timeObserver = player.addPeriodicTimeObserver(forInterval: Self.saveInterval, queue: .main) { time in
                guard time.isNumeric else { return }
                let seconds = Int(time.seconds)
                Task { try? await repository.saveProgress(recording: id, seconds: seconds) }
            }
        }
        self.player = player
        player.play()
    }

    private func finish() {
        guard let player else { return }
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if session.viewer != nil { save(player.currentTime()) }
    }

    private func save(_ time: CMTime) {
        guard time.isNumeric else { return }
        let seconds = Int(time.seconds)
        Task { try? await repository.saveProgress(recording: recording.id, seconds: seconds) }
    }
}
