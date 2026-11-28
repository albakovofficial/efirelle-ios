import SwiftUI

/// Меню «Ещё» плеера: качество («Авто» или своё), «Только звук» и картинка в картинке.
/// Одно и то же под видео и в полном экране.
struct PlaybackMenu<Label: View>: View {
    let playback: StreamPlayback
    @ViewBuilder let label: () -> Label

    var body: some View {
        Menu {
            if playback.qualities.count > 1, !playback.isAudioOnly {
                Section("Качество") {
                    Button {
                        playback.select(.auto)
                    } label: {
                        checkable(autoTitle, isSelected: playback.selection == .auto)
                    }
                    ForEach(playback.qualities, id: \.url) { quality in
                        Button {
                            playback.select(.fixed(quality.url))
                        } label: {
                            checkable(quality.label, isSelected: playback.selection == .fixed(quality.url))
                        }
                    }
                }
            }
            Section {
                Button {
                    playback.setAudioOnly(!playback.isAudioOnly)
                } label: {
                    SwiftUI.Label(
                        playback.isAudioOnly ? "Вернуть видео" : "Только звук",
                        systemImage: playback.isAudioOnly ? "play.rectangle" : "headphones"
                    )
                }
                if playback.isPictureInPictureSupported, !playback.isAudioOnly {
                    Button {
                        playback.togglePictureInPicture()
                    } label: {
                        SwiftUI.Label(
                            playback.isPictureInPictureActive ? "Вернуть в приложение" : "Картинка в картинке",
                            systemImage: playback.isPictureInPictureActive ? "pip.exit" : "pip.enter"
                        )
                    }
                }
            } footer: {
                if !playback.isAudioOnly {
                    Text("«Только звук» играет при заблокированном экране и тратит меньше трафика")
                }
            }
        } label: {
            label()
        }
        .accessibilityLabel("Ещё: качество, только звук, картинка в картинке")
    }

    /// «Авто · 720p» — что «Авто» выбрало сейчас.
    private var autoTitle: String {
        if playback.selection == .auto, let current = playback.currentQuality {
            "Авто · \(current.label)"
        } else {
            "Авто"
        }
    }

    @ViewBuilder
    private func checkable(_ title: String, isSelected: Bool) -> some View {
        if isSelected {
            SwiftUI.Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }
}
