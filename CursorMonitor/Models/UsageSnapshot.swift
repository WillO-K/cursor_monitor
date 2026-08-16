import Foundation

struct UsageSnapshot: Equatable {
    let fetchedAt: Date
    let billingCycleStart: Date?
    let billingCycleEnd: Date?
    let membershipType: String?
    let cursorModels: UsageMeter
    let otherModels: UsageMeter
    let onDemand: UsageMeter

    func meter(for pool: UsagePool) -> UsageMeter {
        switch pool {
        case .cursorModels: cursorModels
        case .otherModels: otherModels
        case .onDemand: onDemand
        }
    }

    var allMeters: [UsageMeter] {
        [cursorModels, otherModels, onDemand]
    }
}
