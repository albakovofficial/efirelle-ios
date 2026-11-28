import Foundation
import Testing
@testable import Efirelle

@Suite("Аналитика и отчёты о сбоях")
struct TelemetryTests {
    /// Адрес, на котором никто не слушает: отправка не удаётся, события остаются в очереди.
    private let offline = APIClient(baseURL: "http://127.0.0.1:9")

    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "TelemetryTests-\(UUID().uuidString)"))
    }

    @Test("События копятся в очереди и переживают перезапуск")
    func queuePersists() async throws {
        let defaults = try defaults()
        let analytics = Analytics(client: offline, defaults: defaults, isEnabled: true)
        await analytics.track(.appOpen)
        await analytics.track(.follow, ["source": "channel", "live": true, "count": 2])
        let queue = await analytics.queue
        #expect(queue.map(\.name) == ["app_open", "follow"])
        #expect(queue[1].props == ["source": .string("channel"), "live": .bool(true), "count": .int(2)])

        let restarted = Analytics(client: offline, defaults: defaults, isEnabled: true)
        #expect(await restarted.queue == queue)
    }

    @Test("Без сети отправка не теряет события")
    func keepsOnFailure() async throws {
        let analytics = Analytics(client: offline, defaults: try defaults(), isEnabled: true)
        await analytics.track(.signUp)
        await analytics.flush()
        #expect(await analytics.queue.map(\.name) == ["sign_up"])
    }

    @Test("В отладочных сборках ничего не копится и не отправляется")
    func disabled() async throws {
        let analytics = Analytics(client: offline, defaults: try defaults(), isEnabled: false)
        await analytics.track(.appOpen)
        #expect(await analytics.queue.isEmpty)
        #expect(!Analytics.isEnabledByDefault)
    }

    @Test("Значения свойств кодируются как обычный JSON")
    func valueCoding() throws {
        let props: [String: Analytics.Value] = ["a": "x", "b": 3, "c": false]
        let data = try JSONEncoder().encode(props)
        let decoded = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(decoded?["a"] as? String == "x")
        #expect(decoded?["b"] as? Int == 3)
        #expect(decoded?["c"] as? Bool == false)
        #expect(try JSONDecoder().decode([String: Analytics.Value].self, from: data) == props)
    }

    @Test("Отчёт системы пересылается как есть: объекты, числа, логические значения")
    func jsonValue() throws {
        let raw = Data(#"{"callStackTree":{"callStacks":[{"threadAttributed":true,"frames":[{"address":4295000000,"binaryName":"Efirelle"}]}]},"x":null}"#.utf8)
        let value = JSONValue(raw)
        let encoded = try JSONEncoder().encode(value)
        let back = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        let tree = back?["callStackTree"] as? [String: Any]
        let stack = (tree?["callStacks"] as? [[String: Any]])?.first
        #expect(stack?["threadAttributed"] as? Bool == true)
        #expect((stack?["frames"] as? [[String: Any]])?.first?["binaryName"] as? String == "Efirelle")
        #expect(back?.keys.contains("x") == true)
    }

    @Test("Не-JSON от системы — пустой объект, а не падение")
    func jsonValueGarbage() {
        #expect(JSONValue(Data("не json".utf8)) == .object([:]))
    }

    @Test("Названия сигналов падения")
    func signals() {
        #expect(CrashReporter.signalName(SIGSEGV) == "SIGSEGV")
        #expect(CrashReporter.signalName(SIGABRT) == "SIGABRT")
        #expect(CrashReporter.signalName(99) == "сигнал 99")
    }

    @Test("Сведения об установке")
    func installation() {
        #expect(Installation.id == Installation.id)
        #expect(Installation.appVersion.contains("("))
        #expect(!Installation.device.isEmpty)
    }
}
