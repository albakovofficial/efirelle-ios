import SwiftUI

/// Мини-плеер, пока открыт профиль канала: эфир продолжается в углу экрана.
/// Касание — назад к эфиру, крестик — остановить; можно перетащить в левый или правый угол.
struct MiniPlayerView: View {
    let playback: StreamPlayback
    let stream: LiveStream
    var isPaused = false
    let onExpand: () -> Void
    let onClose: () -> Void

    @State private var onLeading = false
    @State private var drag: CGFloat = 0

    private let width: CGFloat = 216

    var body: some View {
        HStack {
            if !onLeading { Spacer(minLength: 0) }
            card
                .offset(x: drag)
                .gesture(
                    // По экрану, а не по карточке, которая едет за пальцем, — без дрожания.
                    DragGesture(coordinateSpace: .global)
                        .onChanged { drag = $0.translation.width }
                        .onEnded { value in
                            withAnimation(.snappy) {
                                if value.predictedEndTranslation.width < -80 { onLeading = true }
                                if value.predictedEndTranslation.width > 80 { onLeading = false }
                                drag = 0
                            }
                        }
                )
            if onLeading { Spacer(minLength: 0) }
        }
        .padding(.horizontal, Spacing.m)
        .padding(.bottom, Spacing.s)
    }

    private var card: some View {
        ZStack {
            Color.black
            VideoSurface(playback: playback, stream: stream, place: .profile)
            if isPaused {
                PausedOverlay(compact: true)
            } else if playback.isAudioOnly {
                Image(systemName: "headphones")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(stream.tone.ink)
            }
        }
        .frame(width: width, height: width * 9 / 16)
        .clipShape(.rect(cornerRadius: Radius.m))
        .overlay(alignment: .topLeading) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(.black.opacity(0.55), in: .circle)
                    .frame(width: TapTarget.minimum, height: TapTarget.minimum)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть мини-плеер")
        }
        .overlay(alignment: .topTrailing) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(.black.opacity(0.55), in: .circle)
                .padding(9)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottomLeading) {
            BadgeView.live(short: true, size: .small).padding(Spacing.xs)
        }
        .overlay(alignment: .bottomTrailing) {
            Button {
                playback.toggleMute()
            } label: {
                Image(systemName: playback.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(.black.opacity(0.55), in: .circle)
                    .frame(width: TapTarget.minimum, height: TapTarget.minimum)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.isMuted ? "Включить звук" : "Выключить звук")
        }
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        .contentShape(.rect)
        .onTapGesture(perform: onExpand)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Эфир \(stream.channel.name)")
        .accessibilityAction(named: "Вернуться к эфиру", onExpand)
    }
}
