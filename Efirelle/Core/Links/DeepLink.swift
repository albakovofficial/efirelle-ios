import Foundation

/// Куда ведёт ссылка: эфир (канал), запись эфира или клип.
/// Одни и те же адреса у сайта и приложения: https://efirelle.ru/live/<канал> открывает приложение,
/// если оно установлено (Universal Links), а без приложения — сайт. Ими же делятся из приложения.
enum DeepLink: Hashable, Sendable, Identifiable {
    case channel(String)
    case recording(channel: String, id: String)
    case clip(String)

    static let host = "efirelle.ru"

    var id: String {
        switch self {
        case .channel(let slug): "channel/\(slug)"
        case .recording(let channel, let id): "recording/\(channel)/\(id)"
        case .clip(let id): "clip/\(id)"
        }
    }

    /// Адрес на сайте — им делятся.
    var url: URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = Self.host
        switch self {
        case .channel(let slug):
            components.path = "/live/\(slug)"
        case .recording(let channel, let id):
            components.path = "/live/\(channel)"
            components.queryItems = [URLQueryItem(name: "recording", value: id)]
            components.fragment = "recordings"
        case .clip(let id):
            components.path = "/clip/\(id)"
        }
        return components.url!
    }

    /// Ссылка сайта (efirelle.ru/live/…, /clip/…) или приложения (efirelle://channel/<адрес> — из Live Activity).
    /// Чужие сайты и незнакомые адреса — `nil`.
    init?(url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        switch url.scheme?.lowercased() {
        case "efirelle":
            guard url.host()?.lowercased() == "channel", let slug = parts.first, Self.isValid(slug) else { return nil }
            self = .channel(slug.lowercased())
        case "https", "http":
            let host = url.host()?.lowercased()
            guard host == Self.host || host == "www.\(Self.host)", parts.count == 2, Self.isValid(parts[1]) else { return nil }
            switch parts[0] {
            case "live":
                let slug = parts[1].lowercased()
                let recording = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first { $0.name == "recording" }?.value
                if let recording, Self.isValid(recording) {
                    self = .recording(channel: slug, id: recording)
                } else {
                    self = .channel(slug)
                }
            case "clip":
                self = .clip(parts[1])
            default:
                return nil
            }
        default:
            return nil
        }
    }

    /// Адреса каналов и id в API — только латиница, цифры, «_» и «-».
    private static func isValid(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 64 && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }
}

extension Channel {
    /// Ссылка на канал — ею делятся из приложения.
    var shareURL: URL { DeepLink.channel(id).url }
}
