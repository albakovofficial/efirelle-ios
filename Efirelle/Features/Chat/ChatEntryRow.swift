import SwiftUI
import UIKit

/// Одна запись чата: сообщение участника (с ответом, эмодзи и упоминаниями) или событие канала (рейд).
/// Долгое нажатие на чужое сообщение — ответ, жалоба, скрытие автора, а для автора эфира — удаление и запрет писать.
struct ChatEntryRow: View {
    /// Что зритель может сделать с сообщением. `nil` — ничего (гость или своё сообщение у обычного зрителя).
    struct Actions {
        /// Своё сообщение: ответить, пожаловаться и скрыть нельзя — только закрепить.
        let isOwn: Bool
        let canDelete: Bool
        let canBan: Bool
        /// Автор эфира или модератор.
        let canPin: Bool
        let reply: () -> Void
        let report: (ReportReason) -> Void
        let hideAuthor: () -> Void
        let delete: () -> Void
        /// Минуты запрета; `nil` — навсегда.
        let ban: (Int?) -> Void
        /// Минуты закрепа; `nil` — до конца эфира.
        let pin: (Int?) -> Void
    }

    let entry: ChatEntry
    var actions: Actions?
    var emoteImages: [String: UIImage] = [:]
    /// Адрес канала зрителя — его упоминания подсвечиваются.
    var username: String?

    var body: some View {
        switch entry {
        case .message(let message):
            let isAuthor = message.badge == .broadcaster
            let isMentioned = ChatText.mentions(message.text, username: username)
            HStack(alignment: .top, spacing: 10) {
                AvatarView(initials: message.avatarInitials, tone: message.tone, size: .small, imageURL: message.avatarURL)
                VStack(alignment: .leading, spacing: 1) {
                    if let reply = message.replyTo {
                        Text("↪ \(reply.author): \(reply.text)")
                            .font(.brandCaption)
                            .foregroundStyle(Palette.muted)
                            .lineLimit(1)
                    }
                    header(message, isAuthor: isAuthor)
                    ChatText.text(message.text, emoteImages: emoteImages)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.inkSoft)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            // Сообщения автора — на красноватом фоне, упоминания вас — на голубом.
            .padding(isAuthor || isMentioned ? Spacing.xs : 0)
            .background(
                isAuthor ? Palette.authorTint : isMentioned ? Palette.accent.opacity(0.1) : .clear,
                in: .rect(cornerRadius: Radius.m)
            )
            .padding(.horizontal, isAuthor || isMentioned ? -Spacing.xs : 0)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
            .contextMenu {
                if let actions {
                    menu(for: message, actions: actions)
                }
            }

        case .event(let event):
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(event.text)
                    .font(.brandCallout)
                    .foregroundStyle(event.tone.ink)
                if let target = event.channel {
                    NavigationLink("Перейти", value: Channel(id: target, name: target, initials: "", tone: event.tone, followers: 0))
                        .font(.brandCallout)
                }
            }
            .padding(Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(event.tone.surface, in: .rect(cornerRadius: Radius.m))
        }
    }

    /// Ник со значком и временем: у автора — красные «волны эфира» и «АВТОР», у модератора — изумрудный щит.
    private func header(_ message: ChatMessage, isAuthor: Bool) -> some View {
        HStack(spacing: 5) {
            switch message.badge {
            case .broadcaster:
                RoleIcon(systemImage: "dot.radiowaves.left.and.right", color: Palette.author)
                    .accessibilityLabel("Автор эфира")
            case .moderator:
                RoleIcon(systemImage: "checkmark.shield.fill", color: Palette.moderator)
                    .accessibilityLabel("Модератор")
            case .newcomer, nil:
                EmptyView()
            }
            Text(verbatim: message.author)
                .font(.system(size: 14, weight: .heavy))
                .foregroundStyle(isAuthor ? Palette.authorInk : message.tone.ink)
                .lineLimit(1)
            if isAuthor {
                Text("АВТОР")
                    .font(.system(size: 10, weight: .black))
                    .tracking(0.6)
                    .foregroundStyle(Palette.authorLabelInk)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Palette.authorLabel, in: .rect(cornerRadius: 6))
                    .accessibilityHidden(true)
            } else if message.badge == .newcomer {
                BadgeView(text: "НОВЫЙ", style: .tone(.sky), size: .small)
            }
            if let sentAt = message.sentAt {
                Text(sentAt, format: .dateTime.hour().minute())
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    @ViewBuilder
    private func menu(for message: ChatMessage, actions: Actions) -> some View {
        if !actions.isOwn {
            Button(action: actions.reply) {
                Label("Ответить", systemImage: "arrowshape.turn.up.left")
            }
        }
        if actions.canPin {
            Menu {
                Button("На 5 минут") { actions.pin(5) }
                Button("На 30 минут") { actions.pin(30) }
                Button("До конца эфира") { actions.pin(nil) }
            } label: {
                Label("Закрепить", systemImage: "pin")
            }
        }
        if !actions.isOwn {
            Menu {
                ForEach(ReportReason.allCases) { reason in
                    Button(reason.title) { actions.report(reason) }
                }
            } label: {
                Label("Пожаловаться", systemImage: "flag")
            }
            Button {
                actions.hideAuthor()
            } label: {
                Label("Скрыть все сообщения \(message.author)", systemImage: "eye.slash")
            }
        }
        if actions.canDelete {
            Button(role: .destructive, action: actions.delete) {
                Label("Удалить сообщение", systemImage: "trash")
            }
        }
        if actions.canBan {
            Button(role: .destructive) { actions.ban(10) } label: {
                Label("Запретить писать на 10 минут", systemImage: "timer")
            }
            Button(role: .destructive) { actions.ban(nil) } label: {
                Label("Запретить писать навсегда", systemImage: "hand.raised")
            }
        }
    }
}

/// Значок роли перед ником: цветной квадратик с белой иконкой.
struct RoleIcon: View {
    let systemImage: String
    let color: Color

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 18, height: 18)
            .background(color, in: .rect(cornerRadius: 5))
    }
}
