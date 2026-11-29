import SwiftUI

/// Экран канала, как на Twitch. Идёт эфир — на iPhone видео во всю ширину сверху, под ним автор и «Отслеживать»,
/// всё остальное место — чат; на iPad чат справа. Касание аватара или имени открывает профиль канала,
/// эфир при этом продолжается в мини-плеере. Канал не в эфире — сразу профиль.
struct WatchView: View {
    @Environment(\.streamRepository) private var repository
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dismiss) private var dismiss
    @State private var model: WatchViewModel
    /// Один плеер на эфир, мини-плеер в профиле и полный экран.
    @State private var playback = StreamPlayback()
    @State private var showsProfile = false

    private let sideChatWidth: CGFloat = 380

    init(channel: Channel) {
        _model = State(initialValue: WatchViewModel(channel: channel))
    }

    var body: some View {
        LoadStateView(state: model.state, retry: { await model.load(from: repository) }, skeleton: .watch) { watch in
            if let stream = watch.stream {
                live(watch, stream)
            } else {
                ChannelProfileView(model: model, watch: watch)
            }
        }
        .background(Palette.background)
        .navigationTitle(model.state.value?.channel.name ?? model.channel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isImmersive ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(isImmersive)
        .navigationDestination(isPresented: $showsProfile) {
            if let watch = model.state.value {
                ChannelProfileView(model: model, watch: watch, playback: playback) { showsProfile = false }
                    .navigationTitle(watch.channel.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.visible, for: .navigationBar)
                    .statusBarHidden(false)
            }
        }
        .task { await model.load(from: repository) }
        .task { await model.listen(to: repository) }
        // Снизу чат с полем ввода — нижняя панель ему мешает.
        .hidesTabBar()
    }

    /// iPhone и идёт эфир: видео до самого верха, без панели навигации и строки состояния — как на Twitch.
    private var isImmersive: Bool {
        horizontalSizeClass != .regular && model.stream != nil
    }

    @ViewBuilder
    private func live(_ watch: ChannelWatch, _ stream: LiveStream) -> some View {
        if horizontalSizeClass == .regular {
            HStack(alignment: .top, spacing: Spacing.l) {
                ScrollView {
                    VStack(spacing: Spacing.m) {
                        player(stream, cornerRadius: Radius.l)
                        StreamInfoBar(model: model, watch: watch, stream: stream) { showsProfile = true }
                            .clipShape(.rect(cornerRadius: Radius.l))
                        if !model.markers.isEmpty {
                            StreamMomentsView(markers: model.markers)
                        }
                    }
                }
                ChatView(model: model.chat)
                    .frame(width: sideChatWidth)
            }
            .padding(Spacing.l)
        } else {
            VStack(spacing: 0) {
                player(stream, cornerRadius: 0)
                    // Чёрный фон уходит под вырез экрана, видео — сразу под ним.
                    .background(Color.black.ignoresSafeArea(edges: .top))
                StreamInfoBar(model: model, watch: watch, stream: stream) { showsProfile = true }
                Divider()
                ChatView(model: model.chat, isEmbedded: true)
            }
            .background(Palette.surface)
        }
    }

    private func player(_ stream: LiveStream, cornerRadius: CGFloat) -> some View {
        PlayerView(
            stream: stream,
            viewers: model.viewers,
            isPaused: model.isPaused,
            chat: model.chat,
            playback: playback,
            keepsPlaying: showsProfile,
            cornerRadius: cornerRadius,
            onCollapse: horizontalSizeClass == .regular ? nil : { dismiss() }
        )
    }
}

#Preview {
    NavigationStack {
        WatchView(channel: MockData.Channels.timur)
    }
    .environment(Session())
    .environment(PushNotifications())
}
