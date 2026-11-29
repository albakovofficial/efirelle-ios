import SwiftUI
import UIKit

/// Полный экран лёжа, как на Twitch: касание показывает кнопки (через 3 секунды прячутся), двойное касание
/// переключает чат: сбоку → поверх видео → выключен. Смахнули вниз или повернули вертикально — выход.
struct FullscreenPlayerView: View {
    let stream: LiveStream
    let viewers: Int
    let startedAt: Date
    let playback: StreamPlayback
    let chat: ChatViewModel?
    /// Выход из горизонтали на экране эфира; не задан — закрываем окно поверх (iPad).
    var onExit: (() -> Void)?

    @State private var controlsShown = true
    @State private var chatMode: ChatMode = .off
    /// Подсказка вверху после двойного касания: «Чат сбоку» и т. п.
    @State private var hint: ChatMode?
    /// Меняется при каждом касании — перезапускает таймер скрытия кнопок.
    @State private var activity = 0
    @Environment(\.dismiss) private var dismiss

    private let chatWidth: CGFloat = 340

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                VideoSurface(playback: playback, tone: stream.tone, hasVideo: stream.playbackURL != nil && !playback.isAudioOnly)
                if playback.isAudioOnly {
                    AudioOnlyOverlay(tone: stream.tone) { playback.setAudioOnly(false) }
                }
                // Чат поверх видео: справа, полупрозрачный — видео под ним продолжается.
                if chatMode == .overlay, let chat {
                    HStack {
                        Spacer()
                        ChatView(model: chat, isOverlay: true)
                            .frame(width: chatWidth)
                            .padding(.vertical, Spacing.s)
                            .padding(.trailing, Spacing.s)
                    }
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
                if controlsShown {
                    controls.transition(.opacity)
                }
                if let hint {
                    VStack {
                        ChatModeHint(mode: hint)
                            .padding(.top, Spacing.s)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
            }
            .contentShape(.rect)
            // Двойное касание — следующий режим чата, как на Twitch; одно — кнопки.
            .onTapGesture(count: 2) { nextChatMode() }
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.2)) { controlsShown.toggle() }
                activity += 1
            }
            // Смахнули вниз — обратно вертикально, как на Twitch.
            .simultaneousGesture(
                DragGesture(minimumDistance: 24).onEnded { value in
                    let down = value.translation.height > 90 || value.predictedEndTranslation.height > 220
                    if down, abs(value.translation.height) > abs(value.translation.width) { exit() }
                }
            )

            if chatMode == .side, let chat {
                ChatView(model: chat, isEmbedded: true)
                    .frame(width: chatWidth)
                    .background(Palette.surface)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(.spring(duration: 0.42, bounce: 0.1), value: chatMode)
        .animation(.spring(duration: 0.35, bounce: 0.1), value: hint)
        .sensoryFeedback(.selection, trigger: chatMode)
        .task(id: hint) {
            guard hint != nil else { return }
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            hint = nil
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear(perform: OrientationLock.landscape)
        .onDisappear(perform: OrientationLock.reset)
        .task(id: activity) {
            try? await Task.sleep(for: .seconds(3))
            guard playback.isPlaying, !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { controlsShown = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            if UIDevice.current.userInterfaceIdiom == .phone, UIDevice.current.orientation == .portrait { exit() }
        }
    }

    private var controls: some View {
        VStack {
            HStack(spacing: Spacing.xs) {
                BadgeView.live()
                Text("\(stream.channel.name) · \(stream.title)")
                    .font(.brandCallout)
                    .lineLimit(1)
                Spacer()
                GlassButton(systemImage: "xmark", label: "Выйти из полного экрана", action: exit)
            }
            Spacer()
            HStack(spacing: Spacing.xxs) {
                GlassButton(systemImage: playback.isPlaying ? "pause.fill" : "play.fill", label: playback.isPlaying ? "Пауза" : "Смотреть") {
                    playback.togglePlay()
                    activity += 1
                }
                GlassButton(systemImage: playback.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: playback.isMuted ? "Включить звук" : "Выключить звук") {
                    playback.toggleMute()
                    activity += 1
                }
                status.padding(.leading, Spacing.xxs)
                Spacer()
                PlaybackMenu(playback: playback) {
                    GlassIcon(systemImage: "gearshape.fill")
                }
                if chat != nil {
                    GlassButton(
                        systemImage: chatMode == .off ? "bubble.left.and.bubble.right" : "bubble.left.and.bubble.right.fill",
                        label: "Чат: \(chatMode.next.title.lowercased())"
                    ) {
                        nextChatMode()
                        activity += 1
                    }
                }
                GlassButton(systemImage: "arrow.down.right.and.arrow.up.left", label: "Выйти из полного экрана", action: exit)
            }
            .padding(Spacing.xxs)
            .background(.black.opacity(0.55), in: .rect(cornerRadius: Radius.m))
        }
        .foregroundStyle(.white)
        .padding(Spacing.m)
    }

    private func nextChatMode() {
        guard chat != nil else { return }
        chatMode = chatMode.next
        hint = chatMode
    }

    private func exit() {
        if let onExit {
            onExit()
        } else {
            dismiss()
        }
    }

    @ViewBuilder
    private var status: some View {
        if playback.isBehindLive {
            Button("К эфиру", action: playback.returnToLive)
                .font(.brandCaption)
                .padding(.horizontal, Spacing.s)
                .frame(minHeight: 32)
                .background(Palette.accent, in: .capsule)
                .buttonStyle(.plain)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("\(Formatters.count(viewers, .viewers)) · \(Formatters.clock(.seconds(context.date.timeIntervalSince(startedAt))))")
                    .font(.brandCaption)
                    .monospacedDigit()
            }
        }
    }
}

private struct GlassButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            GlassIcon(systemImage: systemImage)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct GlassIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: TapTarget.minimum, height: TapTarget.minimum)
            .contentShape(.rect)
    }
}

/// Чат в горизонтали: сбоку (видео уже), поверх видео (полупрозрачный) или выключен.
private enum ChatMode: Equatable {
    case side, overlay, off

    var next: ChatMode {
        switch self {
        case .off: .side
        case .side: .overlay
        case .overlay: .off
        }
    }

    var title: String {
        switch self {
        case .side: "Чат сбоку"
        case .overlay: "Чат поверх видео"
        case .off: "Чат выключен"
        }
    }

    var symbol: String {
        switch self {
        case .side: "sidebar.right"
        case .overlay: "text.bubble"
        case .off: "eye.slash"
        }
    }
}

/// Подсказка после двойного касания: какой режим чата включился и что будет дальше.
private struct ChatModeHint: View {
    let mode: ChatMode

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: mode.symbol)
            Text(mode.title)
                .font(.brandCallout)
            Text("· дважды коснитесь — \(mode.next.title.lowercased())")
                .font(.brandCaption)
                .opacity(0.75)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.xs)
        .background(.black.opacity(0.7), in: .capsule)
        .accessibilityElement(children: .combine)
    }
}
