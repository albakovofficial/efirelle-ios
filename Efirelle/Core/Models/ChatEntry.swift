import Foundation

/// Запись в чате: сообщение участника или событие канала (рейд).
enum ChatEntry: Identifiable, Hashable, Sendable {
    case message(ChatMessage)
    case event(ChatEvent)

    var id: String {
        switch self {
        case .message(let message): message.id
        case .event(let event): event.id
        }
    }

    /// «Важное»: события канала, сообщения автора эфира и модераторов.
    var isImportant: Bool {
        switch self {
        case .event: true
        case .message(let message): message.badge?.isPrivileged ?? false
        }
    }
}

struct ChatMessage: Identifiable, Hashable, Sendable {
    let id: String
    let author: String
    /// Адрес канала автора — для блокировки и запрета писать.
    let authorSlug: String
    let authorId: String
    let tone: Tone
    let badge: ChatBadge?
    let text: String
    /// Ответ на сообщение: кому и начало исходного текста.
    var replyTo: Reply?
    /// Аватарка автора: инициалы (пусто — возьмём из имени) и картинка, если загружена.
    var initials = ""
    var avatarURL: URL?
    /// Когда отправлено — время рядом с ником.
    var sentAt: Date?

    struct Reply: Hashable, Sendable, Decodable {
        let id: String
        let author: String
        let text: String
    }

    /// Инициалы для аватарки: с сервера, а если их нет — первые буквы имени.
    var avatarInitials: String {
        if !initials.isEmpty { return initials }
        let words = author.split(separator: " ").prefix(2)
        let letters = words.count > 1 ? words.compactMap(\.first).map(String.init).joined() : String(author.prefix(2))
        return letters.uppercased()
    }
}

extension ChatMessage: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, author, authorSlug, authorId, tone, badge, text, replyTo, initials, avatarUrl, createdAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        author = try container.decode(String.self, forKey: .author)
        authorSlug = try container.decode(String.self, forKey: .authorSlug)
        authorId = try container.decode(String.self, forKey: .authorId)
        tone = try container.decode(Tone.self, forKey: .tone)
        badge = try container.decodeIfPresent(ChatBadge.self, forKey: .badge)
        text = try container.decode(String.self, forKey: .text)
        replyTo = try container.decodeIfPresent(Reply.self, forKey: .replyTo)
        initials = try container.decodeIfPresent(String.self, forKey: .initials) ?? ""
        avatarURL = try? container.decodeIfPresent(URL.self, forKey: .avatarUrl)
        sentAt = (try? container.decodeIfPresent(String.self, forKey: .createdAt)).flatMap(ISODate.parse)
    }
}

/// Закреплённое сообщение: что закреплено, кто закрепил (автор эфира или модератор) и до какого времени.
struct ChatPin: Hashable, Sendable {
    enum Role: String, Hashable, Sendable, Decodable {
        case broadcaster
        case moderator
    }

    struct PinnedBy: Hashable, Sendable, Decodable {
        let name: String
        let slug: String
        let role: Role
    }

    let message: ChatMessage
    let pinnedBy: PinnedBy
    var pinnedAt: Date?
    /// `nil` — до конца эфира.
    var until: Date?
}

extension ChatPin: Decodable {
    private enum CodingKeys: String, CodingKey { case message, pinnedBy, pinnedAt, until }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = try container.decode(ChatMessage.self, forKey: .message)
        pinnedBy = try container.decode(PinnedBy.self, forKey: .pinnedBy)
        pinnedAt = (try? container.decodeIfPresent(String.self, forKey: .pinnedAt)).flatMap(ISODate.parse)
        until = (try? container.decodeIfPresent(String.self, forKey: .until)).flatMap(ISODate.parse)
    }
}

/// Служебное событие — живёт только на экране.
struct ChatEvent: Identifiable, Hashable, Sendable {
    let id: String
    let tone: Tone
    let text: String
    /// Канал, куда ушёл рейд.
    var channel: Channel.ID?
}

enum ChatBadge: String, Hashable, Sendable, Decodable {
    case broadcaster
    case moderator
    case newcomer

    private enum CodingKeys: String, CodingKey { case type }

    init(from decoder: any Decoder) throws {
        let raw = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .type)
        guard let badge = ChatBadge(rawValue: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Неизвестный значок \(raw)"))
        }
        self = badge
    }

    var isPrivileged: Bool { self != .newcomer }
}
