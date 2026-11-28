import SwiftUI

/// Экран по ссылке, уведомлению или Live Activity — открывается поверх вкладок.
struct DeepLinkView: View {
    let link: DeepLink
    let onClose: () -> Void

    var body: some View {
        switch link {
        case .channel(let slug):
            ChannelLinkView(slug: slug, onClose: onClose)
        case .clip(let id):
            ClipLinkView(id: id, onClose: onClose)
        case .recording(let channel, let id):
            RecordingLinkView(channel: channel, id: id, onClose: onClose)
        }
    }
}

/// Канал по адресу: имя и обложка подтянутся с сервера.
private struct ChannelLinkView: View {
    let slug: String
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            WatchView(channel: .placeholder(slug))
                .appDestinations()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть", action: onClose)
                    }
                }
        }
    }
}

/// Клип по ссылке: сначала загружаем, потом показываем обычный экран клипа.
private struct ClipLinkView: View {
    let id: String
    let onClose: () -> Void

    @Environment(\.streamRepository) private var repository
    @State private var state: LoadState<Clip> = .idle

    var body: some View {
        if let clip = state.value {
            ClipPlayerView(clip: clip)
        } else {
            NavigationStack {
                LoadStateView(state: state, retry: load, skeleton: nil) { _ in EmptyView() }
                    .background(Palette.background)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Закрыть", action: onClose)
                        }
                    }
            }
            .task { await load() }
        }
    }

    private func load() async {
        state = .loading
        if let result = await LoadState<Clip>.result(of: { try await repository.clip(id) }) {
            state = result
        }
    }
}

/// Запись эфира по ссылке. Записи хранятся 3 дня: если её уже нет — открываем канал.
private struct RecordingLinkView: View {
    let channel: String
    let id: String
    let onClose: () -> Void

    @Environment(\.streamRepository) private var repository
    @State private var state: LoadState<Recording?> = .idle

    var body: some View {
        switch state {
        case .loaded(let recording?):
            RecordingPlayerView(recording: recording, channel: channel)
        case .loaded(.none):
            ChannelLinkView(slug: channel, onClose: onClose)
        default:
            NavigationStack {
                LoadStateView(state: state, retry: load, skeleton: .watch) { _ in EmptyView() }
                    .background(Palette.background)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Закрыть", action: onClose)
                        }
                    }
            }
            .task { await load() }
        }
    }

    private func load() async {
        state = .loading
        let id = id
        if let result = await LoadState<Recording?>.result(of: {
            try await repository.watch(channel: channel).recordings.first { $0.id == id }
        }) {
            state = result
        }
    }
}

extension Channel {
    /// Канал, о котором пока известен только адрес (из ссылки или уведомления).
    static func placeholder(_ slug: String) -> Channel {
        Channel(id: slug, name: slug, initials: "", tone: .lavender, followers: 0)
    }
}
