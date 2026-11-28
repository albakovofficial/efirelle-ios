import Foundation

/// Простая аналитика без рекламы и отслеживания: несколько событий пути «открыл → зарегистрировался →
/// подписался → посмотрел → вышел в эфир», чтобы видеть в админке, где люди бросают приложение.
/// Идентификатор установки — случайный (не рекламный), живёт до удаления приложения.
/// В отладочных сборках и тестах ничего не отправляется.
actor Analytics {
    static let shared = Analytics()

    enum Event: String, Sendable {
        case appOpen = "app_open"
        case onboardingCompleted = "onboarding_completed"
        case onboardingSkipped = "onboarding_skipped"
        case signUp = "sign_up"
        case signIn = "sign_in"
        case follow
        case share
        case watchStart = "watch_start"
        case audioOnly = "audio_only"
        case broadcastStart = "broadcast_start"
        case clipCreated = "clip_created"
    }

    /// Значение свойства события: строка, число или да/нет.
    enum Value: Sendable, Codable, Equatable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral {
        case string(String)
        case int(Int)
        case bool(Bool)

        init(stringLiteral value: String) { self = .string(value) }
        init(integerLiteral value: Int) { self = .int(value) }
        init(booleanLiteral value: Bool) { self = .bool(value) }

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(Bool.self) {
                self = .bool(value)
            } else if let value = try? container.decode(Int.self) {
                self = .int(value)
            } else {
                self = .string(try container.decode(String.self))
            }
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .string(let value): try container.encode(value)
            case .int(let value): try container.encode(value)
            case .bool(let value): try container.encode(value)
            }
        }
    }

    struct Pending: Sendable, Codable, Equatable {
        let name: String
        let at: String
        let props: [String: Value]
    }

    private struct Batch: Encodable {
        let installId: String
        let platform = "ios"
        let appVersion: String
        let events: [Pending]
    }

    /// Пачка уходит, когда набралось столько событий или прошло `flushDelay`.
    static let batchSize = 20
    /// Без сети очередь копится, но не бесконечно.
    static let maxQueue = 200
    private static let flushDelay: Duration = .seconds(15)
    private static let queueKey = "efirelle.analytics.queue"

    private let client: APIClient
    private let defaults: UserDefaults
    private let isEnabled: Bool
    private(set) var queue: [Pending]
    private var flushTask: Task<Void, Never>?

    /// `suiteName` — отдельное хранилище очереди (для тестов); `nil` — обычное.
    init(client: APIClient = .production, suiteName: String? = nil, isEnabled: Bool = Analytics.isEnabledByDefault) {
        let defaults = suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        self.client = client
        self.defaults = defaults
        self.isEnabled = isEnabled
        queue = defaults.data(forKey: Self.queueKey).flatMap { try? JSONDecoder().decode([Pending].self, from: $0) } ?? []
    }

    static var isEnabledByDefault: Bool {
        #if DEBUG
        false
        #else
        true
        #endif
    }

    /// Из любого места приложения, без `await`.
    static func track(_ event: Event, _ props: [String: Value] = [:]) {
        let at = Date.now
        Task { await shared.track(event, props, at: at) }
    }

    func track(_ event: Event, _ props: [String: Value] = [:], at date: Date = .now) {
        guard isEnabled else { return }
        queue.append(Pending(name: event.rawValue, at: date.ISO8601Format(), props: props))
        if queue.count > Self.maxQueue { queue.removeFirst(queue.count - Self.maxQueue) }
        save()
        if queue.count >= Self.batchSize {
            Task { await flush() }
        } else if flushTask == nil {
            flushTask = Task {
                try? await Task.sleep(for: Self.flushDelay)
                await flush()
            }
        }
    }

    /// Отправить накопленное (и при сворачивании приложения). Не получилось — попробуем со следующим событием.
    func flush() async {
        flushTask?.cancel()
        flushTask = nil
        guard isEnabled, !queue.isEmpty else { return }
        let batch = Array(queue.prefix(50))
        queue.removeFirst(batch.count)
        save()
        do {
            try await client.perform(
                "POST",
                "/api/app/events",
                body: Batch(installId: Installation.id.uuidString, appVersion: Installation.appVersion, events: batch)
            )
        } catch is APIError where queue.count + batch.count <= Self.maxQueue {
            // Сервер или сеть недоступны — вернём в начало очереди.
            queue.insert(contentsOf: batch, at: 0)
            save()
        } catch {
            // Сервер отказал в принятии (например, неизвестное событие) — повтор не поможет.
        }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(queue), forKey: Self.queueKey)
    }
}

/// Сведения об установке приложения для аналитики и отчётов о сбоях.
enum Installation {
    private static let key = "efirelle.installId"

    /// Случайный идентификатор этой установки — не рекламный, сбрасывается при удалении приложения.
    static var id: UUID {
        if let stored = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: stored) { return id }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return id
    }

    /// «1.0 (42)» — версия и номер сборки.
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// Модель устройства, например iPhone16,2.
    static var device: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
