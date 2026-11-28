import Foundation
import MetricKit

/// Отчёты о сбоях и зависаниях через MetricKit — встроенный в iOS сбор диагностики, без сторонних библиотек.
/// Система собирает отчёт сама и отдаёт его приложению при следующем запуске; мы пересылаем его на сервер,
/// а в админке видно, сколько раз и на каких версиях приложение упало, со стеком вызовов.
@MainActor
final class CrashReporter: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashReporter()

    struct Report: Sendable, Encodable, Equatable {
        let kind: String
        let summary: String
        let payload: JSONValue
    }

    private struct Body: Encodable {
        let installId: String
        let platform = "ios"
        let appVersion: String
        let osVersion: String
        let device: String
        let reports: [Report]
    }

    private var isStarted = false

    func start() {
        guard !isStarted, Analytics.isEnabledByDefault else { return }
        isStarted = true
        MXMetricManager.shared.add(self)
    }

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            let reports = Self.reports(from: payload)
            guard !reports.isEmpty else { continue }
            let body = Body(
                installId: Installation.id.uuidString,
                appVersion: Self.appVersion(payload) ?? Installation.appVersion,
                osVersion: Self.osVersion(payload),
                device: Self.device(payload),
                reports: Array(reports.prefix(10))
            )
            Task.detached {
                try? await APIClient.production.perform("POST", "/api/app/diagnostics", body: body)
            }
        }
    }

    /// Отчёты одного дня: падения, зависания, перегрев, запись на диск, долгие запуски.
    nonisolated static func reports(from payload: MXDiagnosticPayload) -> [Report] {
        var reports: [Report] = []
        for crash in payload.crashDiagnostics ?? [] {
            reports.append(Report(kind: "crash", summary: crashSummary(crash), payload: JSONValue(crash.jsonRepresentation())))
        }
        for hang in payload.hangDiagnostics ?? [] {
            let seconds = hang.hangDuration.converted(to: .seconds).value
            reports.append(Report(kind: "hang", summary: "Зависание на \(String(format: "%.1f", seconds)) с", payload: JSONValue(hang.jsonRepresentation())))
        }
        for cpu in payload.cpuExceptionDiagnostics ?? [] {
            reports.append(Report(kind: "cpu", summary: "Долгая нагрузка на процессор", payload: JSONValue(cpu.jsonRepresentation())))
        }
        for disk in payload.diskWriteExceptionDiagnostics ?? [] {
            reports.append(Report(kind: "disk", summary: "Много записи на диск", payload: JSONValue(disk.jsonRepresentation())))
        }
        for launch in payload.appLaunchDiagnostics ?? [] {
            let seconds = launch.launchDuration.converted(to: .seconds).value
            reports.append(Report(kind: "launch", summary: "Запуск \(String(format: "%.1f", seconds)) с", payload: JSONValue(launch.jsonRepresentation())))
        }
        return reports
    }

    /// Короткое описание падения: причина от системы или сигнал и тип исключения.
    nonisolated static func crashSummary(_ crash: MXCrashDiagnostic) -> String {
        if let reason = crash.terminationReason, !reason.isEmpty {
            return String(reason.prefix(300))
        }
        let signal = crash.signal.map { signalName($0.int32Value) } ?? "без сигнала"
        let exception = crash.exceptionType.map { "исключение \($0)" } ?? "без исключения"
        return "Падение: \(signal), \(exception)"
    }

    nonisolated static func signalName(_ signal: Int32) -> String {
        switch signal {
        case SIGSEGV: "SIGSEGV"
        case SIGBUS: "SIGBUS"
        case SIGABRT: "SIGABRT"
        case SIGILL: "SIGILL"
        case SIGTRAP: "SIGTRAP"
        case SIGKILL: "SIGKILL"
        default: "сигнал \(signal)"
        }
    }

    private nonisolated static func firstMetaData(_ payload: MXDiagnosticPayload) -> MXMetaData? {
        payload.crashDiagnostics?.first?.metaData ?? payload.hangDiagnostics?.first?.metaData
            ?? payload.cpuExceptionDiagnostics?.first?.metaData ?? payload.diskWriteExceptionDiagnostics?.first?.metaData
            ?? payload.appLaunchDiagnostics?.first?.metaData
    }

    private nonisolated static func appVersion(_ payload: MXDiagnosticPayload) -> String? {
        guard let build = firstMetaData(payload)?.applicationBuildVersion else { return nil }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    private nonisolated static func osVersion(_ payload: MXDiagnosticPayload) -> String {
        String((firstMetaData(payload)?.osVersion ?? "?").prefix(40))
    }

    private nonisolated static func device(_ payload: MXDiagnosticPayload) -> String {
        String((firstMetaData(payload)?.deviceType ?? Installation.device).prefix(40))
    }
}

/// Произвольный JSON (отчёт MetricKit), который пересылается на сервер как есть.
enum JSONValue: Sendable, Encodable, Equatable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    /// Отчёт системы; если разобрать не удалось — пустой объект.
    init(_ data: Data) {
        let object = (try? JSONSerialization.jsonObject(with: data)) ?? [String: Any]()
        self = JSONValue(any: object)
        if case .object = self {} else { self = .object(["value": self]) }
    }

    init(any value: Any) {
        switch value {
        case let dictionary as [String: Any]:
            self = .object(dictionary.mapValues { JSONValue(any: $0) })
        case let array as [Any]:
            self = .array(array.map { JSONValue(any: $0) })
        case let string as String:
            self = .string(string)
        case let number as NSNumber:
            // В JSONSerialization логические значения — тоже NSNumber.
            self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        default:
            self = .null
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}
