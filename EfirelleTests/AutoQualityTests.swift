import Foundation
import Testing
@testable import Efirelle

@Suite("Качество «Авто»")
struct AutoQualityTests {
    /// Источник, 720p, 480p.
    let bitrates: [Double] = [5_000_000, 2_800_000, 1_200_000]

    @Test("Начинает с 720p, если есть варианты, иначе с источника")
    func initial() {
        #expect(AutoQualityPolicy.initialIndex(count: 3) == 1)
        #expect(AutoQualityPolicy.initialIndex(count: 1) == 0)
    }

    @Test("Задержка — сразу на ступень ниже, но не ниже последней")
    func stepDownOnStall() {
        #expect(AutoQualityPolicy.next(current: 1, bitrates: bitrates, observed: nil, stalled: true, stableFor: 10) == 2)
        #expect(AutoQualityPolicy.next(current: 2, bitrates: bitrates, observed: nil, stalled: true, stableFor: 10) == 2)
    }

    @Test("Задержка сразу после смены — это набор буфера, ступень не меняем")
    func ignoresStallWhileSettling() {
        #expect(AutoQualityPolicy.next(current: 1, bitrates: bitrates, observed: nil, stalled: true, stableFor: 2) == 1)
    }

    @Test("Вверх — только после долгой стабильности и с запасом скорости")
    func stepUp() {
        let fast = 2_800_000 * 1.6
        #expect(AutoQualityPolicy.next(current: 2, bitrates: bitrates, observed: fast, stalled: false, stableFor: 60) == 1)
        #expect(AutoQualityPolicy.next(current: 2, bitrates: bitrates, observed: fast, stalled: false, stableFor: 20) == 2)
        #expect(AutoQualityPolicy.next(current: 2, bitrates: bitrates, observed: 3_000_000, stalled: false, stableFor: 60) == 2)
        #expect(AutoQualityPolicy.next(current: 0, bitrates: bitrates, observed: 50_000_000, stalled: false, stableFor: 600) == 0)
    }

    @Test("Поток качества по подписи")
    func bitrateByLabel() throws {
        let url = try #require(URL(string: "https://efirelle.ru/hls/x.m3u8"))
        #expect(AutoQualityPolicy.bitrate(of: .init(label: "480p", url: url)) == 1_200_000)
        #expect(AutoQualityPolicy.bitrate(of: .init(label: "Источник", url: url)) == 5_000_000)
    }
}

@MainActor
@Suite("Плеер: качество и «Только звук»")
struct StreamPlaybackTests {
    let source = LiveStream.Quality(label: "Источник", url: URL(string: "https://efirelle.test/hls/live/a/index.m3u8")!)
    let hd = LiveStream.Quality(label: "720p", url: URL(string: "https://efirelle.test/hls/variants/a/720/index.m3u8")!)
    let sd = LiveStream.Quality(label: "480p", url: URL(string: "https://efirelle.test/hls/variants/a/480/index.m3u8")!)

    private func makePlayback() -> StreamPlayback {
        let playback = StreamPlayback()
        playback.setPlaying(false)
        playback.configure(qualities: [source, hd, sd], fallback: source.url, title: "Эфир", artist: "Канал")
        return playback
    }

    @Test("По умолчанию «Авто» с 720p")
    func autoByDefault() {
        let playback = makePlayback()
        #expect(playback.selection == .auto)
        #expect(playback.currentQuality == hd)
    }

    @Test("Выбранное вручную качество и возврат к «Авто»")
    func manualSelection() {
        let playback = makePlayback()
        playback.select(.fixed(sd.url))
        #expect(playback.currentQuality == sd)
        playback.select(.auto)
        #expect(playback.currentQuality == hd)
    }

    @Test("«Только звук» — самое лёгкое качество, после выключения — как было")
    func audioOnly() {
        let playback = makePlayback()
        playback.select(.fixed(source.url))
        playback.setAudioOnly(true)
        #expect(playback.isAudioOnly)
        #expect(playback.currentQuality == sd)
        playback.setAudioOnly(false)
        #expect(playback.currentQuality == source)
    }

    @Test("Выбранное качество пропало (перекодирование выключили) — снова «Авто»")
    func qualityDisappears() {
        let playback = makePlayback()
        playback.select(.fixed(sd.url))
        playback.configure(qualities: [source], fallback: source.url, title: "Эфир", artist: "Канал")
        #expect(playback.selection == .auto)
        #expect(playback.currentQuality == source)
    }
}
