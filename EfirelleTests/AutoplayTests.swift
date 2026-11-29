import AVFoundation
import Foundation
import Testing
@testable import Efirelle

@Suite("Автовоспроизведение в ленте")
struct AutoplayRulesTests {
    private let url = URL(string: "https://efirelle.test/hls/variants/a/480/index.m3u8")

    private func card(_ y: CGFloat, height: CGFloat = 300, url: URL? = URL(string: "https://efirelle.test/a.m3u8")) -> FeedCardInfo {
        FeedCardInfo(frame: CGRect(x: 0, y: y, width: 360, height: height), url: url)
    }

    @Test("Играет карточка ближе всего к центру экрана")
    func picksCenter() {
        let cards = ["top": card(-100), "middle": card(250), "bottom": card(600)]
        #expect(FeedAutoplay.pick(cards, viewportHeight: 800) == "middle")
    }

    @Test("Карточка, видная меньше чем на 60%, не играет")
    func needsVisibility() {
        #expect(FeedAutoplay.pick(["half": card(650)], viewportHeight: 800) == nil)
        #expect(FeedAutoplay.visibleShare(CGRect(x: 0, y: 650, width: 10, height: 300), viewportHeight: 800) == 0.5)
        #expect(FeedAutoplay.visibleShare(CGRect(x: 0, y: -400, width: 10, height: 300), viewportHeight: 800) == 0)
    }

    @Test("Без адреса потока и без видимой области — ничего не играет")
    func needsURL() {
        #expect(FeedAutoplay.pick(["a": card(200, url: nil)], viewportHeight: 800) == nil)
        #expect(FeedAutoplay.pick(["a": card(200)], viewportHeight: 0) == nil)
    }

    @Test("Настройки: «Только по Wi-Fi» не играет в сотовой сети, экономия всегда выключает")
    func modes() {
        let wifi = AutoplayConditions()
        let cellular = AutoplayConditions(isExpensiveNetwork: true)
        #expect(AutoplayMode.wifi.allows(wifi))
        #expect(!AutoplayMode.wifi.allows(cellular))
        #expect(AutoplayMode.always.allows(cellular))
        #expect(!AutoplayMode.never.allows(wifi))
        #expect(!AutoplayMode.always.allows(AutoplayConditions(isLowPower: true)))
        #expect(!AutoplayMode.always.allows(AutoplayConditions(isLowData: true)))
        #expect(!AutoplayMode.always.allows(AutoplayConditions(reduceMotion: true)))
        #expect(AutoplayMode.default == .wifi)
    }

    @Test("Превью — в самом лёгком качестве, кадр — из ответа сервера")
    func previewAndThumbnail() throws {
        let json = """
        {"id":"7","channel":{"slug":"mira","name":"Мира","initials":"МИ","tone":"mint","followers":3,"verified":false},
         "title":"Рояль","category":"Музыка","categoryId":"music","tags":[],"viewers":12,"durationSeconds":95,
         "status":"Рояль","tone":"lavender","playbackUrl":"https://efirelle.test/hls/live/mira/index.m3u8",
         "qualities":[{"label":"Источник","url":"https://efirelle.test/hls/live/mira/index.m3u8"},
                      {"label":"480p","url":"https://efirelle.test/hls/variants/mira/480/index.m3u8"}],
         "thumbnailUrl":"https://efirelle.test/media/thumbs/mira.jpg?v=1764360000"}
        """
        let stream = try JSONDecoder().decode(LiveStream.self, from: Data(json.utf8))
        #expect(stream.previewURL?.absoluteString.contains("/480/") == true)
        #expect(stream.thumbnailURL?.lastPathComponent == "mira.jpg")

        let old = #"{"id":"7","channel":{"slug":"mira","name":"Мира","initials":"МИ","tone":"mint","followers":3,"verified":false},"title":"Р","category":"М","categoryId":"music","tags":[],"viewers":1,"durationSeconds":1,"status":"Р","tone":"lavender","playbackUrl":"https://efirelle.test/x.m3u8"}"#
        let withoutThumbnail = try JSONDecoder().decode(LiveStream.self, from: Data(old.utf8))
        #expect(withoutThumbnail.thumbnailURL == nil)
        #expect(withoutThumbnail.previewURL?.lastPathComponent == "x.m3u8")
    }
}

@MainActor
@Suite("Автовоспроизведение: лента и переход в эфир")
struct FeedAutoplayTests {
    private let cards: [LiveStream.ID: FeedCardInfo] = [
        "a": FeedCardInfo(frame: CGRect(x: 0, y: 100, width: 360, height: 300), url: URL(string: "https://efirelle.test/a.m3u8")),
        "b": FeedCardInfo(frame: CGRect(x: 0, y: 700, width: 360, height: 300), url: URL(string: "https://efirelle.test/b.m3u8")),
    ]

    @Test("Пока лента не на экране или настройка «Никогда» — ничего не играет")
    func respectsVisibilityAndMode() {
        let autoplay = FeedAutoplay()
        autoplay.mode = .always
        autoplay.update(cards: cards, viewportHeight: 800)
        #expect(autoplay.activeID == nil)
        autoplay.isVisible = true
        #expect(autoplay.activeID == "a")
        #expect(autoplay.player != nil)
        autoplay.mode = .never
        #expect(autoplay.activeID == nil)
        #expect(autoplay.player == nil)
    }

    @Test("Прокрутили — играет следующая карточка, превью без звука")
    func followsScroll() {
        let autoplay = FeedAutoplay()
        autoplay.mode = .always
        autoplay.isVisible = true
        autoplay.update(cards: cards, viewportHeight: 800)
        #expect(autoplay.player?.isMuted == true)
        var scrolled = cards
        scrolled["a"] = FeedCardInfo(frame: CGRect(x: 0, y: -500, width: 360, height: 300), url: cards["a"]?.url)
        scrolled["b"] = FeedCardInfo(frame: CGRect(x: 0, y: 200, width: 360, height: 300), url: cards["b"]?.url)
        autoplay.update(cards: scrolled, viewportHeight: 800)
        #expect(autoplay.activeID == "b")
        autoplay.toggleMute()
        #expect(autoplay.player?.isMuted == false)
        autoplay.toggleMute()
    }

    @Test("Открыли играющий эфир — экран эфира получает тот же плеер")
    func handsOffPlayer() throws {
        let autoplay = FeedAutoplay()
        autoplay.mode = .always
        autoplay.isVisible = true
        autoplay.update(cards: cards, viewportHeight: 800)
        let player = try #require(autoplay.player)
        autoplay.park()
        #expect(autoplay.activeID == nil)

        let taken = try #require(PreviewHandoff.shared.take(streamID: "a"))
        #expect(taken.player === player)
        #expect(taken.url.lastPathComponent == "a.m3u8")
        #expect(PreviewHandoff.shared.take(streamID: "a") == nil)
    }

    @Test("Открыли другой эфир — оставленный плеер не отдаётся")
    func otherStream() {
        let autoplay = FeedAutoplay()
        autoplay.mode = .always
        autoplay.isVisible = true
        autoplay.update(cards: cards, viewportHeight: 800)
        autoplay.park()
        #expect(PreviewHandoff.shared.take(streamID: "b") == nil)
        #expect(PreviewHandoff.shared.take(streamID: "a") == nil)
    }

    @Test("Экран эфира продолжает плеер превью без перезагрузки и с тем же качеством")
    func playbackAdopts() throws {
        let source = LiveStream.Quality(label: "Источник", url: URL(string: "https://efirelle.test/hls/live/a/index.m3u8")!)
        let sd = LiveStream.Quality(label: "480p", url: URL(string: "https://efirelle.test/hls/variants/a/480/index.m3u8")!)
        let player = AVPlayer(url: sd.url)
        let playback = StreamPlayback()
        playback.adopt(player, url: sd.url, view: nil, poster: nil)
        playback.configure(qualities: [source, sd], fallback: source.url, title: "Эфир", artist: "Канал")
        #expect(playback.player === player)
        #expect(playback.selection == .auto)
        #expect(playback.currentQuality == sd)
        #expect(player.isMuted == false)
        playback.setPlaying(false)
    }
}
