import SwiftUI

/// Профиль канала, как на Twitch: обложка, аватар, имя, «В эфире» с категорией и зрителями, описание,
/// «Отслеживать», ниже вкладки «Главная», «О канале», «Клипы», «Записи».
/// Открывается касанием аватара или имени под эфиром — эфир при этом продолжается в мини-плеере;
/// канал не в эфире — сразу этот экран.
struct ChannelProfileView: View {
    let model: WatchViewModel
    let watch: ChannelWatch
    /// Плеер эфира, если профиль открыли из эфира: тогда внизу мини-плеер.
    var playback: StreamPlayback?
    /// Вернуться к эфиру (мини-плеер, карточка «В эфире»).
    var onReturnToStream: (() -> Void)?

    @State private var tab: ProfileTab = .home
    @State private var showsMiniPlayer = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                ProfileTabBar(selection: $tab)
                    .padding(.top, Spacing.m)
                content
                    .padding(Spacing.m)
                    .centered()
            }
        }
        .background(Palette.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let playback, let stream = watch.stream, showsMiniPlayer {
                MiniPlayerView(
                    playback: playback,
                    stream: stream,
                    isPaused: model.isPaused,
                    onExpand: { onReturnToStream?() },
                    onClose: {
                        playback.stopIfNotInPictureInPicture()
                        withAnimation(.snappy) { showsMiniPlayer = false }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.3), value: tab)
    }

    // MARK: - Шапка

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            banner
            VStack(alignment: .leading, spacing: Spacing.s) {
                AvatarView(channel: watch.channel, size: .extraLarge, ring: watch.stream == nil ? nil : .live)
                    .padding(3)
                    .background(Palette.background, in: .circle)
                    .padding(.top, -48)
                ChannelNameLabel(channel: watch.channel, font: .brandTitle)
                if let stream = watch.stream {
                    HStack(spacing: Spacing.xs) {
                        BadgeView.live(size: .small)
                        Text("\(stream.category) · \(Formatters.count(model.viewers, .viewers))")
                            .font(.brandCaption)
                            .foregroundStyle(Palette.inkSoft)
                            .lineLimit(1)
                    }
                }
                if !watch.about.description.isEmpty {
                    Text(watch.about.description)
                        .font(.brandCallout)
                        .foregroundStyle(Palette.inkSoft)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(Formatters.count(model.followers, .followers, compact: false))
                    .font(.brandCaption)
                    .foregroundStyle(Palette.muted)
                HStack(spacing: Spacing.xs) {
                    FollowChannelButton(model: model, watch: watch)
                    ShareChannelButton(watch: watch)
                }
                .padding(.top, Spacing.xxs)
            }
            .padding(.horizontal, Spacing.m)
        }
    }

    /// Обложка канала; нет своей — цвет тона канала.
    private var banner: some View {
        ZStack {
            LinearGradient(colors: [watch.channel.tone.surface, watch.channel.tone.ink.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let url = watch.about.bannerUrl {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            }
        }
        .frame(height: 132)
        .frame(maxWidth: .infinity)
        .clipped()
    }

    // MARK: - Вкладки

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .home: homeTab
        case .about: aboutTab
        case .clips: clipsTab
        case .recordings: recordingsTab
        }
    }

    private var homeTab: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            if let stream = watch.stream {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionHeader(title: "В эфире")
                    LiveNowCard(stream: stream, viewers: model.viewers) { onReturnToStream?() }
                }
                if !model.markers.isEmpty {
                    StreamMomentsView(markers: model.markers)
                }
            }
            if !watch.schedule.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionHeader(title: "Расписание", subtitle: "Нажмите «Напомнить» — пришлём уведомление")
                    ScheduleStripView(items: watch.schedule, showsChannel: false)
                }
            }
            if !watch.clips.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    SectionHeader(title: "Клипы", subtitle: "Лучшие моменты, которые сохранили зрители")
                    ClipsStripView(clips: watch.clips)
                }
            }
            if !watch.recordings.isEmpty {
                RecordingsListView(recordings: Array(watch.recordings.prefix(3)), channel: watch.channel.id, canDelete: watch.isOwner)
            }
            if watch.stream == nil, watch.schedule.isEmpty, watch.clips.isEmpty, watch.recordings.isEmpty {
                ProfileEmpty(
                    systemImage: "dot.radiowaves.left.and.right",
                    title: "\(watch.channel.name) сейчас не в эфире",
                    message: "Экран обновится сам, когда эфир начнётся"
                )
            }
        }
    }

    @ViewBuilder
    private var aboutTab: some View {
        if watch.about.isEmpty, watch.schedule.isEmpty {
            ProfileEmpty(systemImage: "text.alignleft", title: "Автор пока ничего не рассказал о канале", message: nil)
        } else {
            ChannelAboutView(channel: watch.channel, about: watch.about, schedule: watch.schedule)
        }
    }

    @ViewBuilder
    private var clipsTab: some View {
        if watch.clips.isEmpty {
            ProfileEmpty(systemImage: "scissors", title: "Клипов пока нет", message: "Зрители сохраняют лучшие моменты кнопкой «Клип» в эфире")
        } else {
            ClipsStripView(clips: watch.clips)
        }
    }

    @ViewBuilder
    private var recordingsTab: some View {
        if watch.recordings.isEmpty {
            ProfileEmpty(systemImage: "film.stack", title: "Записей пока нет", message: "Записи эфиров хранятся 3 дня")
        } else {
            RecordingsListView(recordings: watch.recordings, channel: watch.channel.id, canDelete: watch.isOwner)
        }
    }
}

enum ProfileTab: String, CaseIterable, Identifiable {
    case home, about, clips, recordings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Главная"
        case .about: "О канале"
        case .clips: "Клипы"
        case .recordings: "Записи"
        }
    }
}

/// Вкладки профиля: подчёркивание переезжает под выбранную.
private struct ProfileTabBar: View {
    @Binding var selection: ProfileTab
    @Namespace private var underline

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.l) {
                    ForEach(ProfileTab.allCases) { tab in
                        Button {
                            selection = tab
                        } label: {
                            VStack(spacing: 6) {
                                Text(tab.title)
                                    .font(.brandCallout)
                                    .foregroundStyle(selection == tab ? Palette.ink : Palette.muted)
                                ZStack {
                                    Capsule().fill(.clear).frame(height: 3)
                                    if selection == tab {
                                        Capsule()
                                            .fill(Palette.accent)
                                            .frame(height: 3)
                                            .matchedGeometryEffect(id: "underline", in: underline)
                                    }
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minHeight: TapTarget.minimum)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection == tab ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Spacing.m)
            }
            .animation(.smooth(duration: 0.3), value: selection)
            Divider()
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Карточка идущего эфира в профиле: кадр, «В ЭФИРЕ», зрители и название; касание — назад к эфиру.
private struct LiveNowCard: View {
    let stream: LiveStream
    let viewers: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                ZStack {
                    ThumbnailView(tone: stream.tone, cornerRadius: 0)
                    if let url = stream.thumbnailURL {
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.clear
                        }
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(.rect(cornerRadius: Radius.m))
                .overlay(alignment: .topLeading) {
                    BadgeView.live().padding(Spacing.xs)
                }
                .overlay(alignment: .bottomLeading) {
                    BadgeView(text: Formatters.count(viewers, .viewers), style: .dark).padding(Spacing.xs)
                }
                Text(stream.title)
                    .font(.brandHeadline)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(stream.category)
                    .font(.brandCaption)
                    .foregroundStyle(Palette.accent)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Вернуться к эфиру")
    }
}

/// Пустая вкладка профиля.
private struct ProfileEmpty: View {
    let systemImage: String
    let title: String
    let message: String?

    var body: some View {
        VStack(spacing: Spacing.xs) {
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Palette.muted)
            Text(title)
                .font(.brandHeadline)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(.brandCaption)
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.xxl)
    }
}
