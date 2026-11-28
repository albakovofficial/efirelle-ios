import Foundation
import SwiftUI
import UIKit

/// Плеер прямого эфира: видео с метками поверх и кнопки управления.
/// Полный экран — кнопкой или поворотом iPhone; картинка в картинке — в меню «Ещё» и сама при сворачивании.
struct PlayerView: View {
    let stream: LiveStream
    /// Зрители из чата в реальном времени.
    let viewers: Int
    /// Автор временно пропал — поверх замершего кадра «Автор скоро вернётся».
    var isPaused = false
    /// Чат канала — выдвигается сбоку в полном экране.
    var chat: ChatViewModel?

    @State private var playback = StreamPlayback()
    @State private var showsFullscreen = false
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

    init(stream: LiveStream, viewers: Int, isPaused: Bool = false, chat: ChatViewModel? = nil) {
        self.stream = stream
        self.viewers = viewers
        self.isPaused = isPaused
        self.chat = chat
        _startedAt = State(initialValue: Date.now.addingTimeInterval(-Double(stream.duration.components.seconds)))
    }

    var body: some View {
        VStack(spacing: Spacing.s) {
            VideoSurface(playback: playback, tone: stream.tone, hasVideo: stream.playbackURL != nil && !playback.isAudioOnly, isActive: !showsFullscreen)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if isPaused {
                    PausedOverlay()
                } else if playback.isAudioOnly {
                    AudioOnlyOverlay(tone: stream.tone) { playback.setAudioOnly(false) }
                }
            }
            .clipShape(.rect(cornerRadius: Radius.l))
            .overlay(alignment: .topLeading) {
                HStack(spacing: 6) {
                    BadgeView.live()
                    BadgeView(text: Formatters.count(viewers, .viewers, compact: false))
                }
                .padding(Spacing.s)
            }

            PlayerControls(
                playback: playback,
                startedAt: startedAt,
                onFullscreen: { showsFullscreen = true },
                onClip: {
                    if session.viewer == nil {
                        showsSignIn = true
                    } else {
                        showsClipPrompt = true
                    }
                }
            )
            .padding(.horizontal, Spacing.xxs)
        }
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
        .onDisappear {
            if !showsFullscreen { playback.stopIfNotInPictureInPicture() }
        }
        // Повернули iPhone горизонтально — сразу полный экран.
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            if UIDevice.current.userInterfaceIdiom == .phone, UIDevice.current.orientation.isLandscape { showsFullscreen = true }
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
        .padding(Spacing.xs)
        .background(Palette.surface, in: .rect(cornerRadius: Radius.xl))
        .shadow(color: Palette.accent.opacity(0.12), radius: 30, y: 16)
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

/// Поверх замершего кадра, пока автор на паузе: чат при этом работает.
struct PausedOverlay: View {
    var body: some View {
        VStack(spacing: Spacing.xxs) {
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 30, weight: .semibold))
            Text("Автор скоро вернётся")
                .font(.brandHeadline)
            Text("Эфир на паузе — чат продолжается")
                .font(.brandCaption)
                .opacity(0.8)
        }
        .foregroundStyle(.white)
        .padding(Spacing.m)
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
