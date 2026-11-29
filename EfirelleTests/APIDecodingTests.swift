import Foundation
import Testing
@testable import Efirelle

/// Ответы API в том виде, в каком их отдаёт сервер (api/src/modules), должны читаться без ошибок.
@Suite("Разбор ответов API")
struct APIDecodingTests {
    private let channel = #"{"slug":"mira","name":"Мира","initials":"МИ","tone":"mint","followers":3,"verified":false}"#

    @Test("Эфир с каналом и адресом видео")
    func stream() throws {
        let json = """
        {"id":"7","channel":\(channel),"title":"Рояль","category":"Музыка","categoryId":"music","tags":["Живое"],
         "viewers":12,"durationSeconds":95,"quality":"Источник","latencySeconds":3,"status":"Рояль","tone":"lavender",
         "playbackUrl":"https://efirelle.ru/hls/live/mira/index.m3u8"}
        """
        let stream = try JSONDecoder().decode(LiveStream.self, from: Data(json.utf8))
        #expect(stream.channel.id == "mira")
        #expect(stream.duration == .seconds(95))
        #expect(stream.playbackURL?.lastPathComponent == "index.m3u8")
    }

    @Test("События чата")
    func events() throws {
        let message = """
        {"type":"message","message":{"kind":"message","id":"1","author":"Мира","authorSlug":"mira","authorId":"u1",
         "initials":"МИ","avatarUrl":"https://efirelle.ru/uploads/mira.jpg",
         "tone":"mint","badge":{"type":"broadcaster"},"text":"привет","createdAt":"2026-11-28T10:00:00.000Z"}}
        """
        let decoded = try JSONDecoder().decode(ChatServerEvent.self, from: Data(message.utf8))
        guard case .message(let chat) = decoded else {
            Issue.record("Ожидалось сообщение")
            return
        }
        #expect(chat.badge == .broadcaster)
        #expect(chat.avatarInitials == "МИ")
        #expect(chat.avatarURL?.lastPathComponent == "mira.jpg")
        #expect(chat.sentAt == Date(timeIntervalSince1970: 1_795_860_000))

        let pinned = """
        {"type":"pinned","pin":{"message":{"kind":"message","id":"1","author":"Мира","authorSlug":"mira","authorId":"u1",
         "initials":"МИ","avatarUrl":null,"tone":"mint","text":"привет","createdAt":"2026-11-28T10:00:00.000Z"},
         "pinnedBy":{"name":"Мира","slug":"mira","role":"broadcaster"},"pinnedAt":"2026-11-28T10:00:00.000Z","until":null}}
        """
        guard case .pinned(let pin) = try JSONDecoder().decode(ChatServerEvent.self, from: Data(pinned.utf8)) else {
            Issue.record("Ожидался закреп")
            return
        }
        #expect(pin.pinnedBy.role == .broadcaster)
        #expect(pin.until == nil)
        #expect(pin.message.avatarURL == nil)

        let viewers = try JSONDecoder().decode(ChatServerEvent.self, from: Data(#"{"type":"viewers","count":4}"#.utf8))
        #expect(viewers == .viewers(4))
    }

    @Test("Неизвестный тон не ломает разбор")
    func unknownTone() throws {
        let tone = try JSONDecoder().decode([Tone].self, from: Data(#"["mint","neon"]"#.utf8))
        #expect(tone == [.mint, .lavender])
    }

    @Test("Анонс эфира с датой в формате API")
    func scheduled() throws {
        let json = """
        {"id":"5","channel":\(channel),"title":"Ночной рояль","category":"Музыка","categoryId":"music",
         "startsAt":"2026-11-29T17:00:00.000Z","reminders":3,"isReminded":true}
        """
        let item = try JSONDecoder().decode(ScheduledStream.self, from: Data(json.utf8))
        #expect(item.startsAt == Date(timeIntervalSince1970: 1_795_971_600))
        #expect(item.isReminded)
    }

    @Test("Ответ в чате и фото канала")
    func replyAndAvatar() throws {
        let json = """
        {"id":"2","author":"Аня","authorSlug":"anya","authorId":"u2","tone":"rose","text":"@mira да",
         "replyTo":{"id":"1","author":"Мира","text":"привет"},"createdAt":"2026-11-28T10:00:00.000Z"}
        """
        let message = try JSONDecoder().decode(ChatMessage.self, from: Data(json.utf8))
        #expect(message.replyTo?.author == "Мира")
        let mentioned = ChatText.mentions(message.text, username: "mira")
        #expect(mentioned)

        let avatar = #"{"slug":"mira","name":"Мира","initials":"МИ","tone":"mint","followers":3,"avatarUrl":"https://efirelle.ru/media/a.png"}"#
        let channel = try JSONDecoder().decode(Channel.self, from: Data(avatar.utf8))
        #expect(channel.avatarURL?.lastPathComponent == "a.png")
    }
}

@Suite("Свой эфир")
struct MyLiveDecodingTests {
    @Test("Эфир из OBS: идёт, с какого времени, на паузе ли")
    func decodes() throws {
        let live = try JSONDecoder().decode(MyLiveStatus.self, from: Data(#"{"live":true,"since":"2026-11-28T21:00:00.000Z","paused":false}"#.utf8))
        #expect(live.live)
        #expect(live.since != nil)
        let offline = try JSONDecoder().decode(MyLiveStatus.self, from: Data(#"{"live":false,"since":null,"paused":false}"#.utf8))
        #expect(offline == .offline)
    }
}
