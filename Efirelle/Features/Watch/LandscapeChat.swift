import SwiftUI

/// Чат лёжа, как на Twitch: сбоку (видео уже), поверх видео (полупрозрачный) или выключен.
/// Двойное касание видео переключает по кругу.
enum LandscapeChat: Equatable {
    case side, overlay, off

    var next: LandscapeChat {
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
struct LandscapeChatHint: View {
    let mode: LandscapeChat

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
