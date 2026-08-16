import Foundation

enum UsagePool: String, CaseIterable, Codable, Identifiable {
    case cursorModels
    case otherModels
    case onDemand

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .cursorModels: "CM"
        case .otherModels: "OM"
        case .onDemand: "OD"
        }
    }

    var ringCenterLabel: String {
        switch self {
        case .cursorModels: "C"
        case .otherModels: "O"
        case .onDemand: "+"
        }
    }

    var displayName: String {
        switch self {
        case .cursorModels: "Cursor Models"
        case .otherModels: "Other Models"
        case .onDemand: "On-Demand Usage"
        }
    }

    func next() -> UsagePool {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .cursorModels }
        return all[(index + 1) % all.count]
    }

    static func loadSaved() -> UsagePool {
        guard
            let raw = UserDefaults.standard.string(forKey: UserDefaultsKeys.activeUsagePool),
            let pool = UsagePool(rawValue: raw)
        else {
            return .cursorModels
        }
        return pool
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: UserDefaultsKeys.activeUsagePool)
    }
}

enum UserDefaultsKeys {
    static let activeUsagePool = "activeUsagePool"
}
