import Foundation
import Testing
@testable import Efirelle

@Suite("Ссылки: поделиться и открыть в приложении")
struct DeepLinkTests {
    @Test("Ссылка на эфир сайта открывает канал")
    func channel() throws {
        let url = try #require(URL(string: "https://efirelle.ru/live/Timur-Sever"))
        #expect(DeepLink(url: url) == .channel("timur-sever"))
    }

    @Test("Запись эфира — по параметру recording")
    func recording() throws {
        let url = try #require(URL(string: "https://efirelle.ru/live/mira?recording=42#recordings"))
        #expect(DeepLink(url: url) == .recording(channel: "mira", id: "42"))
    }

    @Test("Клип и адрес с www")
    func clip() throws {
        let url = try #require(URL(string: "https://www.efirelle.ru/clip/a1b2-c3"))
        #expect(DeepLink(url: url) == .clip("a1b2-c3"))
    }

    @Test("Ссылка из Live Activity efirelle://channel/<адрес>")
    func appScheme() throws {
        let url = try #require(URL(string: "efirelle://channel/mira"))
        #expect(DeepLink(url: url) == .channel("mira"))
    }

    @Test("Чужие сайты и незнакомые адреса не открываются", arguments: [
        "https://evil.example/live/mira",
        "https://efirelle.ru/studio",
        "https://efirelle.ru/live",
        "https://efirelle.ru/live/mira/extra",
        "https://efirelle.ru/live/%3Cscript%3E",
        "ftp://efirelle.ru/live/mira",
        "efirelle://settings/mira",
    ])
    func rejects(_ string: String) throws {
        let url = try #require(URL(string: string))
        #expect(DeepLink(url: url) == nil)
    }

    @Test("Ссылки, которыми делимся, открываются обратно тем же экраном", arguments: [
        DeepLink.channel("mira"),
        DeepLink.recording(channel: "mira", id: "42"),
        DeepLink.clip("abc-1"),
    ])
    func roundTrip(_ link: DeepLink) {
        #expect(link.url.host() == "efirelle.ru")
        #expect(DeepLink(url: link.url) == link)
    }

    @Test("Ссылка на канал для «Поделиться»")
    func channelShareURL() {
        #expect(MockData.Channels.mira.shareURL.absoluteString == "https://efirelle.ru/live/\(MockData.Channels.mira.id)")
    }

    @MainActor
    @Test("Уведомление и ссылка ставят экран в очередь на открытие")
    func pushOpensLink() throws {
        let push = PushNotifications()
        #expect(push.open(url: try #require(URL(string: "https://efirelle.ru/clip/7"))))
        #expect(push.pendingLink == .clip("7"))
        #expect(!push.open(url: try #require(URL(string: "https://example.com/clip/7"))))
        #expect(push.pendingLink == .clip("7"))
    }
}
