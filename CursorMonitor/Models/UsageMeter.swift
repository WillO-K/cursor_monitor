import Foundation
import SwiftUI

struct UsageMeter: Equatable {
    enum DisplayMode: Equatable {
        case percent
        case currency
        case unavailable
    }

    let pool: UsagePool
    let displayMode: DisplayMode
    let progress: Double
    let primaryLabel: String
    let detailLabel: String
    let isEnabled: Bool
    let usedCents: Int
    let limitCents: Int?

    init(
        pool: UsagePool,
        displayMode: DisplayMode,
        progress: Double,
        primaryLabel: String,
        detailLabel: String,
        isEnabled: Bool,
        usedCents: Int = 0,
        limitCents: Int? = nil
    ) {
        self.pool = pool
        self.displayMode = displayMode
        self.progress = progress
        self.primaryLabel = primaryLabel
        self.detailLabel = detailLabel
        self.isEnabled = isEnabled
        self.usedCents = usedCents
        self.limitCents = limitCents
    }

    static func unavailable(for pool: UsagePool, reason: String) -> UsageMeter {
        UsageMeter(
            pool: pool,
            displayMode: .unavailable,
            progress: 0,
            primaryLabel: pool.shortLabel,
            detailLabel: reason,
            isEnabled: false
        )
    }

    var thresholdColor: Color {
        guard displayMode == .percent else {
            return Color(red: 0.49, green: 0.90, blue: 0.82)
        }

        let percent = progress * 100
        if percent >= 95 {
            return .red
        }
        if percent >= 80 {
            return Color(red: 1.0, green: 0.78, blue: 0.2)
        }
        return Color(red: 0.49, green: 0.90, blue: 0.82)
    }

    var menuBarTooltip: String {
        if displayMode == .unavailable {
            return "\(pool.displayName): \(detailLabel)"
        }
        return "\(pool.displayName) — \(primaryLabel)"
    }
}
