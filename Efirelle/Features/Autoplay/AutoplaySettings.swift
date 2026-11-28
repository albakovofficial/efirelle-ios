import Foundation
import Network
import Observation

/// Автовоспроизведение эфиров в ленте: всегда, только по Wi-Fi (по умолчанию) или никогда.
enum AutoplayMode: String, CaseIterable, Identifiable, Sendable {
    case always
    case wifi
    case never

    static let storageKey = "efirelle.autoplay"
    static let `default`: AutoplayMode = .wifi

    var id: Self { self }

    var title: String {
        switch self {
        case .always: "Всегда"
        case .wifi: "Только по Wi-Fi"
        case .never: "Никогда"
        }
    }

    static var current: AutoplayMode {
        UserDefaults.standard.string(forKey: storageKey).flatMap(AutoplayMode.init(rawValue:)) ?? .default
    }

    /// Можно ли сейчас играть превью. Экономия батареи и трафика, «Уменьшение движения» — всегда «нет».
    func allows(_ conditions: AutoplayConditions) -> Bool {
        guard !conditions.isLowPower, !conditions.isLowData, !conditions.reduceMotion else { return false }
        switch self {
        case .always: return true
        case .wifi: return !conditions.isExpensiveNetwork
        case .never: return false
        }
    }
}

/// Что сейчас с устройством: от этого зависит, играть ли превью.
struct AutoplayConditions: Equatable, Sendable {
    /// Сотовая сеть или раздача с телефона.
    var isExpensiveNetwork = false
    /// Включён «Экономный режим» трафика.
    var isLowData = false
    /// Включён режим энергосбережения.
    var isLowPower = false
    /// Включено «Уменьшение движения».
    var reduceMotion = false
}

/// Тип сети: дорогая (сотовая) или нет, «Экономный режим». Один объект на приложение.
@MainActor
@Observable
final class NetworkStatus {
    static let shared = NetworkStatus()

    private(set) var isExpensive = false
    private(set) var isConstrained = false
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let expensive = path.isExpensive
            let constrained = path.isConstrained
            Task { @MainActor in
                NetworkStatus.shared.isExpensive = expensive
                NetworkStatus.shared.isConstrained = constrained
            }
        }
        monitor.start(queue: DispatchQueue(label: "efirelle.network"))
    }
}
