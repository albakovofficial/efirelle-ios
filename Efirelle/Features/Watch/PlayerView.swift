import Foundation
import SwiftUI
import UIKit

/// Плеер прямого эфира, как на Twitch: видео во всю ширину, кнопки поверх него.
/// Касание показывает кнопки, через 3 секунды они прячутся. Сверху — свернуть, клип и настройки,
/// по центру — пауза, снизу — время эфира, зрители, звук и поворот в горизонталь.
/// Полный экран — кнопкой поворота или поворотом iPhone; картинка в картинке — в настройках и сама при сворачивании.
struct PlayerView: View {
    let stream: LiveStream
    /// Зрители из чата в реальном времени.
    let viewers: Int
    /// Автор временно пропал — поверх замершего кадра «Автор скоро вернётся».
    var isPaused = false
    /// Чат канала — выдвигается сбоку в горизонтали.
    var chat: ChatViewModel?
    /// Один плеер на экран эфира и мини-плеер в профиле канала.
    let playback: StreamPlayback
    /// Ушли в профиль канала — эфир продолжается в мини-плеере, а не останавливается.
    var keepsPlaying = false
    /// Скругление углов: на iPhone видео во всю ширину без скругления, на iPad — карточкой.
    var cornerRadius: CGFloat = 0
    /// «Свернуть» (стрелка вниз слева сверху) — назад к списку.
    var onCollapse: (() -> Void)?
    /// Поворот: экран эфира сам перестраивается в горизонталь (как на Twitch), без отдельного окна.
    /// Не задан (iPad) — полный экран открывается поверх.
    var onFullscreen: (() -> Void)?
    /// Смахнули видео вниз — эфир уходит в картинку в картинке, экран закрывается.
    var onSwipeDown: (() -> Void)?
    /// Эфир поверх вкладок: весь экран идёт за пальцем вниз (`onDrag`), отпустили — `onDragEnd(сдвиг, по инерции)`.
    var onDrag: ((CGFloat) -> Void)?
    var onDragEnd: ((CGFloat, CGFloat) -> Void)?

    @State private var showsFullscreen = false
    /// Насколько видео утянули вниз пальцем.
    @State private var dragDown: CGFloat = 0
    @State private var controlsShown = true
    /// Меняется при каждом касании — перезапускает таймер скрытия кнопок.
    @State private var activity = 0
    /// Когда начался эфир — для тикающей длительности.
    @State private var startedAt: Date
    @State private var showsClipPrompt = false
    @State private var clipTitle = ""
    @State private var createdClip: Clip?
    @State private var clipError: String?
    @State private var showsClipError = false
    @State private var showsSignIn = false
    @Environment(\.streamRepository) private var repository
    @Environment(Session.self) private var session

    init(
        stream: LiveStream,
        viewers: Int,
        isPaused: Bool = false,
        chat: ChatViewModel? = nil,
        playback: StreamPlayback,
        keepsPlaying: Bool = false,
        cornerRadius: CGFloat = 0,
        onCollapse: (() -> Void)? = nil,
        onFullscreen: (() -> Void)? = nil,
        onSwipeDown: (() -> Void)? = nil,
        onDrag: ((CGFloat) -> Void)? = nil,
        onDragEnd: ((CGFloat, CGFloat) -> Void)? = nil
    ) {
        self.stream = stream
        self.viewers = viewers
        self.isPaused = isPaused
        self.chat = chat
        self.playback = playback
        self.keepsPlaying = keepsPlaying
        self.cornerRadius = cornerRadius
        self.onCollapse = onCollapse
        self.onFullscreen = onFullscreen
        self.onSwipeDown = onSwipeDown
        self.onDrag = onDrag
        self.onDragEnd = onDragEnd
        _startedAt = State(initialValue: Date.now.addingTimeInterval(-Double(stream.duration.components.seconds)))
    }

    var body: some View {
        ZStack {
            Color.black
            // Картинка в картинке привязывается к видимому видео: свёрнутый экран уступает мини-плееру.
            VideoSurface(playback: playback, tone: stream.tone, hasVideo: stream.playbackURL != nil && !playback.isAudioOnly, isActive: !showsFullscreen && !keepsPlaying)
            if isPaused {
                PausedOverlay()
            } else if playback.isAudioOnly {
                AudioOnlyOverlay(tone: stream.tone) { playback.setAudioOnly(false) }
            }
            if controlsShown {
                controls.transition(.opacity)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(.rect(cornerRadius: dragDown > 0 ? Radius.l : cornerRadius))
        .contentShape(.rect)
        .onTapGesture {
            withAnimation(.easeOut(duration: 0.2)) { controlsShown.toggle() }
            activity += 1
        }
        // Видео идёт за пальцем вниз и чуть уменьшается — как на Twitch.
        .scaleEffect(1 - min(dragDown, 240) / 1200, anchor: .top)
        .offset(y: dragDown)
        .simultaneousGesture(swipeDown, including: onSwipeDown == nil && onDrag == nil ? .none : .all)
        .task(id: activity) {
            try? await Task.sleep(for: .seconds(3))
            guard playback.isPlaying, !isPaused, !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { controlsShown = false }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: playback.isPlaying)
        .task(id: stream.qualities) {
            // Открыли эфир, который играл в ленте, — забираем тот же плеер.
            if let preview = PreviewHandoff.shared.take(streamID: stream.id) {
                playback.adopt(preview.player, url: preview.url)
            }
            playback.configure(qualities: stream.qualities, fallback: stream.playbackURL, title: stream.title, artist: stream.channel.name)
        }
        .task(id: stream.id) { Analytics.track(.watchStart, ["category": .string(stream.categoryID)]) }
        // Автор пропал — замерший кадр; вернулся — медиасервер начал поток заново, подхватываем его без чёрного экрана.
        .onChange(of: isPaused, initial: true) { _, paused in
            playback.setAuthorAway(paused)
        }
        // Вернулись из профиля, где мини-плеер закрыли крестиком, — эфир продолжается с живого края.
        .onAppear { playback.resume() }
        .onDisappear {
            if !showsFullscreen, !keepsPlaying { playback.stopIfNotInPictureInPicture() }
        }
        // Повернули iPhone горизонтально — сразу полный экран.
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            if UIDevice.current.userInterfaceIdiom == .phone, UIDevice.current.orientation.isLandscape, !keepsPlaying { enterFullscreen() }
        }
        .fullScreenCover(isPresented: $showsFullscreen) {
            FullscreenPlayerView(
                stream: stream,
                viewers: viewers,
                startedAt: startedAt,
                playback: playback,
                chat: chat
            )
        }
        .alert("Клип последних 30 секунд", isPresented: $showsClipPrompt) {
            TextField("Название клипа", text: $clipTitle)
            Button("Сделать клип") { Task { await createClip() } }
            Button("Отмена", role: .cancel) {}
        }
        .alert("Клип не получился", isPresented: $showsClipError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(clipError ?? "")
        }
        .sheet(item: $createdClip) { clip in
            ClipPlayerView(clip: clip)
        }
        .signInSheet(isPresented: $showsSignIn)
    }

    private var swipeDown: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                guard abs(value.translation.height) > abs(value.translation.width) else { return }
                let down = max(0, value.translation.height)
                if let onDrag {
                    onDrag(down)
                } else {
                    dragDown = down
                }
            }
            .onEnded { value in
                if let onDragEnd {
                    onDragEnd(value.translation.height, value.predictedEndTranslation.height)
                    return
                }
                let far = value.translation.height > 110 || value.predictedEndTranslation.height > 260
                if far, abs(value.translation.height) > abs(value.translation.width) {
                    onSwipeDown?()
                }
                withAnimation(.snappy) { dragDown = 0 }
            }
    }

    // MARK: - Кнопки поверх видео

    private var controls: some View {
        ZStack {
            // Затемнение сверху и снизу, чтобы кнопки читались на любом кадре.
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 64)
                Spacer(minLength: 0)
                LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 64)
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                bottomBar
            }
            .padding(.horizontal, Spacing.xxs)

            if !isPaused {
                OverlayButton(
                    systemImage: playback.isPlaying ? "pause.fill" : "play.fill",
                    label: playback.isPlaying ? "Пауза" : "Смотреть",
                    size: 34
                ) {
                    playback.togglePlay()
                    activity += 1
                }
            }
        }
        .foregroundStyle(.white)
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            if let onCollapse {
                OverlayButton(systemImage: "chevron.down", label: "Свернуть", action: onCollapse)
            }
            Spacer(minLength: 0)
            Button {
                if session.viewer == nil {
                    showsSignIn = true
                } else {
                    showsClipPrompt = true
                }
            } label: {
                Label("Клип", systemImage: "scissors")
                    .font(.brandCaption)
                    .padding(.horizontal, Spacing.s)
                    .frame(height: 30)
                    .background(.black.opacity(0.35), in: .capsule)
                    .frame(minHeight: TapTarget.minimum)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Сделать клип последних 30 секунд")
            ShareLink(item: stream.channel.shareURL, subject: Text(stream.channel.name), message: Text("\(stream.channel.name) сейчас в эфире: «\(stream.title)» — смотрите в Efirelle")) {
                OverlayIcon(systemImage: "square.and.arrow.up")
            }
            .accessibilityLabel("Поделиться эфиром")
            PlaybackMenu(playback: playback) {
                OverlayIcon(systemImage: "gearshape.fill")
            }
            .accessibilityLabel("Настройки: качество, только звук, картинка в картинке")
        }
    }

    private var bottomBar: some View {
        HStack(spacing: Spacing.s) {
            status
            Label {
                Text(Formatters.compact(viewers))
            } icon: {
                Image(systemName: "person")
            }
            .font(.brandCaption)
            .labelStyle(.titleAndIcon)
            .accessibilityLabel(Formatters.count(viewers, .viewers, compact: false))
            Spacer(minLength: 0)
            OverlayButton(
                systemImage: playback.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                label: playback.isMuted ? "Включить звук" : "Выключить звук"
            ) {
                playback.toggleMute()
                activity += 1
            }
            OverlayButton(systemImage: "rotate.right", label: "Повернуть: во весь экран") {
                enterFullscreen()
            }
        }
        .padding(.leading, Spacing.s)
    }

    @ViewBuilder
    private var status: some View {
        if playback.isBehindLive {
            Button {
                playback.returnToLive()
                activity += 1
            } label: {
                Text("К эфиру")
                    .font(.brandCaption)
                    .padding(.horizontal, Spacing.s)
                    .frame(minHeight: 28)
                    .background(Palette.accent, in: .capsule)
            }
            .buttonStyle(.plain)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 5) {
                    Circle().fill(Palette.live).frame(width: 7, height: 7)
                    Text(Formatters.clock(.seconds(context.date.timeIntervalSince(startedAt))))
                        .monospacedDigit()
                }
                .font(.brandCaption)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Прямой эфир")
            }
        }
    }

    private func enterFullscreen() {
        if let onFullscreen {
            onFullscreen()
        } else {
            showsFullscreen = true
        }
    }

    private func createClip() async {
        let title = clipTitle.trimmingCharacters(in: .whitespaces)
        do {
            createdClip = try await repository.createClip(title: title.isEmpty ? "Момент эфира" : title, channel: stream.channel.id)
            Analytics.track(.clipCreated)
            clipTitle = ""
        } catch {
            clipError = error.localizedDescription
            showsClipError = true
        }
    }
}

/// Кнопка поверх видео: белая иконка с тенью, область нажатия 44 pt.
private struct OverlayButton: View {
    let systemImage: String
    let label: String
    var size: CGFloat = 17
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            OverlayIcon(systemImage: systemImage, size: size)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct OverlayIcon: View {
    let systemImage: String
    var size: CGFloat = 17

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 3)
            .frame(width: max(TapTarget.minimum, size + 26), height: max(TapTarget.minimum, size + 26))
            .contentShape(.rect)
    }
}

/// Поверх замершего кадра, пока автор на паузе: чат при этом работает.
struct PausedOverlay: View {
    var compact = false

    var body: some View {
        VStack(spacing: Spacing.xxs) {
            Image(systemName: "pause.circle.fill")
                .font(.system(size: compact ? 20 : 30, weight: .semibold))
            Text("Автор скоро вернётся")
                .font(compact ? .brandCaption : .brandHeadline)
            if !compact {
                Text("Эфир на паузе — чат продолжается")
                    .font(.brandCaption)
                    .opacity(0.8)
            }
        }
        .foregroundStyle(.white)
        .padding(compact ? Spacing.xs : Spacing.m)
        .background(.black.opacity(0.55), in: .rect(cornerRadius: Radius.m))
        .accessibilityElement(children: .combine)
    }
}

/// «Только звук»: вместо видео — обложка; звук играет и при заблокированном экране.
struct AudioOnlyOverlay: View {
    let tone: Tone
    let onShowVideo: () -> Void

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Image(systemName: "headphones")
                .font(.system(size: 30, weight: .semibold))
                .symbolEffect(.variableColor.iterative, options: .repeating)
            Text("Только звук")
                .font(.brandHeadline)
            Text("Играет и при заблокированном экране")
                .font(.brandCaption)
                .opacity(0.8)
            Button("Вернуть видео", action: onShowVideo)
                .font(.brandCaption)
                .buttonStyle(.bordered)
                .tint(tone.ink)
                .padding(.top, Spacing.xxs)
        }
        .foregroundStyle(tone.ink)
        .multilineTextAlignment(.center)
        .padding(Spacing.m)
    }
}
