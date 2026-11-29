import SwiftUI
import UIKit

/// Закреплённое сообщение над чатом — в цвете того, кто закрепил: от автора эфира красное, от модератора изумрудное.
/// Свёрнуто — одна строка; касание разворачивает: весь текст, когда и до какого времени, «Скрыть» и «Открепить».
struct PinnedMessageCard: View {
    let pin: ChatPin
    /// Автор эфира или модератор — может открепить для всех.
    let canUnpin: Bool
    var emoteImages: [String: UIImage] = [:]
    let onHide: () -> Void
    let onUnpin: () -> Void

    @State private var isExpanded = false

    private var isAuthor: Bool { pin.pinnedBy.role == .broadcaster }
    private var accent: Color { isAuthor ? Palette.author : Palette.moderator }
    private var ink: Color { isAuthor ? Palette.authorInk : Palette.moderatorInk }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    Image(systemName: "pin.fill").font(.system(size: 9, weight: .bold))
                    Text("ЗАКРЕП").font(.system(size: 10, weight: .black)).tracking(0.5)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(accent, in: .rect(cornerRadius: 7))
                RoleIcon(systemImage: isAuthor ? "dot.radiowaves.left.and.right" : "checkmark.shield.fill", color: accent)
                Text(verbatim: pin.pinnedBy.name)
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(ink)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            messageText
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.inkSoft)
                .lineLimit(isExpanded ? nil : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isExpanded {
                HStack(spacing: Spacing.xs) {
                    Text(timeLine)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    PinAction(title: "Скрыть", systemImage: "eye.slash", tint: Palette.inkSoft, action: onHide)
                    if canUnpin {
                        PinAction(title: "Открепить", systemImage: "pin.slash", tint: Palette.authorInk, action: onUnpin)
                    }
                }
                .padding(.top, 2)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, 10)
        .background(isAuthor ? Palette.authorTint : Palette.moderatorTint, in: .rect(cornerRadius: Radius.m))
        .contentShape(.rect)
        .onTapGesture {
            withAnimation(.snappy(duration: 0.28)) { isExpanded.toggle() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Закреплено, \(pin.pinnedBy.name)")
        .accessibilityAction(named: isExpanded ? "Свернуть" : "Развернуть") { isExpanded.toggle() }
    }

    /// Закрепили чужое сообщение — перед текстом ник его автора.
    private var messageText: Text {
        let text = ChatText.text(pin.message.text, emoteImages: emoteImages)
        guard pin.message.authorSlug != pin.pinnedBy.slug else { return text }
        return Text("\(Text(verbatim: pin.message.author).fontWeight(.heavy)): \(text)")
    }

    private var timeLine: String {
        let at = pin.pinnedAt.map { "в \($0.formatted(.dateTime.hour().minute()))" } ?? ""
        let until = pin.until.map { "до \($0.formatted(.dateTime.hour().minute()))" } ?? "до конца эфира"
        return [at, until].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Кнопка в развёрнутом закрепе.
private struct PinAction: View {
    let title: String
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
                .padding(.horizontal, Spacing.s)
                .frame(height: 32)
                .background(Palette.surface, in: .capsule)
        }
        .buttonStyle(.plain)
    }
}
