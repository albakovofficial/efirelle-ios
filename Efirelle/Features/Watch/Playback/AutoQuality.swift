import Foundation

/// Выбор качества эфира: «Авто» подстраивается под интернет, или зритель выбрал сам.
enum QualitySelection: Hashable, Sendable {
    case auto
    case fixed(URL)
}

/// Правило «Авто»: качества идут от лучшего к худшему (Источник, 720p, 480p).
/// Застряли на загрузке — сразу на ступень ниже; интернет давно стабилен и с запасом тянет ступень выше — поднимаемся.
/// Каждая смена — короткий перезапуск потока, поэтому вверх идём осторожно.
enum AutoQualityPolicy {
    /// Сколько секунд без задержек, прежде чем пробовать качество выше.
    static let stepUpAfter: TimeInterval = 45
    /// Во сколько раз скорость загрузки должна превышать поток ступени выше.
    static let headroom = 1.5
    /// Сразу после смены качества поток заново набирает буфер — это не задержка.
    static let settleTime: TimeInterval = 6

    /// С чего начинать: со второй ступени (720p), если она есть, — она быстро стартует и почти везде тянется.
    static func initialIndex(count: Int) -> Int {
        count > 1 ? 1 : 0
    }

    /// Примерный поток качества, бит/с. Источник от автора — до ~5 Мбит/с.
    static func bitrate(of quality: LiveStream.Quality) -> Double {
        switch quality.label {
        case "720p": 2_800_000
        case "480p": 1_200_000
        default: 5_000_000
        }
    }

    /// Следующая ступень. `observed` — измеренная скорость загрузки, бит/с; `stableFor` — секунд с последней смены.
    static func next(current: Int, bitrates: [Double], observed: Double?, stalled: Bool, stableFor: TimeInterval) -> Int {
        guard !bitrates.isEmpty else { return 0 }
        let current = min(max(current, 0), bitrates.count - 1)
        if stalled, stableFor >= settleTime {
            return min(current + 1, bitrates.count - 1)
        }
        guard current > 0, stableFor >= stepUpAfter, let observed, observed >= bitrates[current - 1] * headroom else {
            return current
        }
        return current - 1
    }
}
