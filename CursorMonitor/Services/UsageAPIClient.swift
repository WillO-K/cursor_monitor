import Foundation

enum UsageAPIError: LocalizedError {
    case invalidResponse
    case unauthorized
    case httpError(Int)
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "Unexpected response from Cursor usage API."
        case .unauthorized:
            "Cursor session expired. Open Cursor and sign in again."
        case .httpError(let code):
            "Cursor usage API returned HTTP \(code)."
        case .decodingFailed:
            "Cursor usage response format changed."
        }
    }
}

struct UsageAPIClient {
    private let apiBaseURL = URL(string: "https://api2.cursor.sh")!
    private let dashboardBaseURL = URL(string: "https://cursor.com")!
    private let tokenStore = TokenStore()

    func fetchSnapshot() async throws -> UsageSnapshot {
        await MainActor.run { UsageDiagnostics.shared.reset() }

        let token = try tokenStore.readAccessToken()
        async let periodResponse = fetchCurrentPeriodUsage(token: token)
        async let summaryResponse = fetchUsageSummary(accessToken: token)
        async let usageResponse = fetchLegacyUsage(accessToken: token)

        let period = try await periodResponse
        let summary = await summaryResponse
        let legacyUsage = await usageResponse

        return mapSnapshot(period: period, summary: summary, legacyUsage: legacyUsage)
    }

    private func fetchCurrentPeriodUsage(token: String) async throws -> PeriodUsagePayload {
        let url = apiBaseURL.appendingPathComponent("aiserver.v1.DashboardService/GetCurrentPeriodUsage")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1

        try validate(response: response)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            await logEndpointFailure("GetCurrentPeriodUsage", error: "decode failed")
            throw UsageAPIError.decodingFailed
        }

        await logEndpoint("GetCurrentPeriodUsage", status: status, json: json)
        return PeriodUsagePayload(json: json)
    }

    private func fetchUsageSummary(accessToken: String) async -> UsageSummaryPayload? {
        guard let headers = CursorSessionAuth.dashboardHeaders(accessToken: accessToken) else {
            await logEndpointFailure("cursor.com/api/usage-summary", error: "cookie build failed")
            return nil
        }

        let url = dashboardBaseURL.appendingPathComponent("api/usage-summary")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1

            guard (200...299).contains(status),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                await logEndpointFailure("cursor.com/api/usage-summary", error: "HTTP \(status)")
                return nil
            }

            await logEndpoint("cursor.com/api/usage-summary", status: status, json: json)
            return UsageSummaryPayload(json: json)
        } catch {
            await logEndpointFailure("cursor.com/api/usage-summary", error: error.localizedDescription)
            return nil
        }
    }

    private func fetchLegacyUsage(accessToken: String) async -> LegacyUsagePayload? {
        guard let headers = CursorSessionAuth.dashboardHeaders(accessToken: accessToken) else {
            await logEndpointFailure("cursor.com/api/usage", error: "cookie build failed")
            return nil
        }

        let url = dashboardBaseURL.appendingPathComponent("api/usage")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1

            guard (200...299).contains(status),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                await logEndpointFailure("cursor.com/api/usage", error: "HTTP \(status)")
                return nil
            }

            await logEndpoint("cursor.com/api/usage", status: status, json: json)
            return LegacyUsagePayload(json: json)
        } catch {
            await logEndpointFailure("cursor.com/api/usage", error: error.localizedDescription)
            return nil
        }
    }

    private func validate(response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw UsageAPIError.invalidResponse
        }

        switch http.statusCode {
        case 200...299:
            return
        case 401, 403:
            throw UsageAPIError.unauthorized
        default:
            throw UsageAPIError.httpError(http.statusCode)
        }
    }

    private func mapSnapshot(
        period: PeriodUsagePayload,
        summary: UsageSummaryPayload?,
        legacyUsage: LegacyUsagePayload?
    ) -> UsageSnapshot {
        let cursorPercent = period.autoPercentUsed ?? 0
        let otherPercent = period.apiPercentUsed ?? 0

        let cursorModels = UsageMeter(
            pool: .cursorModels,
            displayMode: .percent,
            progress: min(max(cursorPercent / 100, 0), 1),
            primaryLabel: "\(UsagePool.cursorModels.shortLabel) \(Int(cursorPercent.rounded()))%",
            detailLabel: period.autoDisplayMessage ?? "First-party Cursor models",
            isEnabled: true
        )

        let otherModels = UsageMeter(
            pool: .otherModels,
            displayMode: .percent,
            progress: min(max(otherPercent / 100, 0), 1),
            primaryLabel: "\(UsagePool.otherModels.shortLabel) \(Int(otherPercent.rounded()))%",
            detailLabel: period.apiDisplayMessage ?? "Third-party API models",
            isEnabled: true
        )

        let onDemand = buildOnDemandMeter(
            period: period,
            summary: summary,
            legacyUsage: legacyUsage
        )

        return UsageSnapshot(
            fetchedAt: Date(),
            billingCycleStart: parseDate(period.billingCycleStart ?? summary?.billingCycleStart),
            billingCycleEnd: parseDate(period.billingCycleEnd ?? summary?.billingCycleEnd),
            membershipType: summary?.membershipType ?? period.membershipType,
            cursorModels: cursorModels,
            otherModels: otherModels,
            onDemand: onDemand
        )
    }

    private func buildOnDemandMeter(
        period: PeriodUsagePayload,
        summary: UsageSummaryPayload?,
        legacyUsage: LegacyUsagePayload?
    ) -> UsageMeter {
        let orderedSources: [(String, OnDemandPayload?)] = [
            ("usage-summary", summary?.onDemand),
            ("api/usage", legacyUsage?.onDemand),
            ("GetCurrentPeriodUsage", period.onDemand),
            ("planUsage-derived", period.derivedOnDemandSpend)
        ]

        if let match = orderedSources.first(where: { _, payload in
            guard let payload else { return false }
            return payload.used > 0
        }) {
            return meter(from: match.1!, source: match.0)
        }

        if let match = orderedSources.first(where: { $0.1 != nil }) {
            return meter(from: match.1!, source: match.0)
        }

        let failureReason = failureReason(summary: summary, legacyUsage: legacyUsage, period: period)
        return UsageMeter.unavailable(for: .onDemand, reason: failureReason)
    }

    private func failureReason(
        summary: UsageSummaryPayload?,
        legacyUsage: LegacyUsagePayload?,
        period: PeriodUsagePayload
    ) -> String {
        if summary == nil && legacyUsage == nil && period.onDemand == nil && period.derivedOnDemandSpend == nil {
            return "No on-demand data (all sources failed)"
        }
        return "No on-demand spend this cycle"
    }

    private func meter(from payload: OnDemandPayload, source sourceName: String) -> UsageMeter {
        if let limitCents = payload.limit, limitCents > 0 {
            let used = Double(payload.used)
            let limit = Double(limitCents)
            let progress = min(max(used / limit, 0), 1)
            return UsageMeter(
                pool: .onDemand,
                displayMode: .percent,
                progress: progress,
                primaryLabel: "\(UsagePool.onDemand.shortLabel) \(formatCurrency(cents: payload.used))",
                detailLabel: "\(formatCurrency(cents: payload.used)) / \(formatCurrency(cents: limitCents)) (\(sourceName))",
                isEnabled: payload.enabled,
                usedCents: payload.used,
                limitCents: limitCents
            )
        }

        return UsageMeter(
            pool: .onDemand,
            displayMode: .currency,
            progress: payload.used > 0 ? 1 : 0,
            primaryLabel: "\(UsagePool.onDemand.shortLabel) \(formatCurrency(cents: payload.used))",
            detailLabel: payload.enabled
                ? "Pay-as-you-go spend this cycle (\(sourceName))"
                : "On-demand disabled (\(sourceName))",
            isEnabled: payload.enabled,
            usedCents: payload.used
        )
    }

    private func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    private func formatCurrency(cents: Int) -> String {
        let dollars = Double(cents) / 100
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: dollars)) ?? String(format: "$%.2f", dollars)
    }

    private func logEndpoint(_ name: String, status: Int, json: [String: Any]) async {
        await MainActor.run {
            UsageDiagnostics.shared.logEndpoint(name, status: status, topLevelKeys: Array(json.keys))
        }
    }

    private func logEndpointFailure(_ name: String, error: String) async {
        await MainActor.run {
            UsageDiagnostics.shared.logEndpointFailure(name, error: error)
        }
    }
}

private struct PeriodUsagePayload {
    let billingCycleStart: String?
    let billingCycleEnd: String?
    let membershipType: String?
    let autoPercentUsed: Double?
    let apiPercentUsed: Double?
    let autoDisplayMessage: String?
    let apiDisplayMessage: String?
    let onDemand: OnDemandPayload?
    let derivedOnDemandSpend: OnDemandPayload?

    init(json: [String: Any]) {
        billingCycleStart = json["billingCycleStart"] as? String ?? json["billing_cycle_start"] as? String
        billingCycleEnd = json["billingCycleEnd"] as? String ?? json["billing_cycle_end"] as? String
        membershipType = json["membershipType"] as? String

        let planUsage = json["planUsage"] as? [String: Any]
        let individualPlan = (json["individualUsage"] as? [String: Any])?["plan"] as? [String: Any]

        autoPercentUsed = Self.double(from: planUsage?["autoPercentUsed"])
            ?? Self.double(from: individualPlan?["autoPercentUsed"])
        apiPercentUsed = Self.double(from: planUsage?["apiPercentUsed"])
            ?? Self.double(from: individualPlan?["apiPercentUsed"])

        autoDisplayMessage = json["autoModelSelectedDisplayMessage"] as? String
        apiDisplayMessage = json["namedModelSelectedDisplayMessage"] as? String

        if let onDemandJSON = (json["individualUsage"] as? [String: Any])?["onDemand"] as? [String: Any] {
            onDemand = OnDemandPayload(json: onDemandJSON)
        } else if let spendLimit = json["spendLimitUsage"] as? [String: Any] {
            let pooledUsed = Self.int(from: spendLimit["pooledUsed"]) ?? 0
            let pooledLimit = Self.int(from: spendLimit["pooledLimit"]) ?? 0
            if pooledUsed > 0 || pooledLimit > 0 {
                onDemand = OnDemandPayload(
                    enabled: true,
                    used: pooledUsed,
                    limit: pooledLimit > 0 ? pooledLimit : nil,
                    remaining: Self.int(from: spendLimit["pooledRemaining"])
                )
            } else {
                onDemand = nil
            }
        } else {
            onDemand = nil
        }

        if let planUsage {
            let totalSpend = Self.int(from: planUsage["totalSpend"]) ?? 0
            let limit = Self.int(from: planUsage["limit"]) ?? 0
            let derived = max(0, totalSpend - limit)
            if derived > 0 {
                derivedOnDemandSpend = OnDemandPayload(
                    enabled: true,
                    used: derived,
                    limit: nil,
                    remaining: nil
                )
            } else {
                derivedOnDemandSpend = nil
            }
        } else {
            derivedOnDemandSpend = nil
        }
    }

    private static func double(from value: Any?) -> Double? {
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let string = value as? String {
            return Double(string)
        }
        return nil
    }

    private static func int(from value: Any?) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        if let string = value as? String {
            return Int(string)
        }
        return nil
    }
}

private struct UsageSummaryPayload {
    let billingCycleStart: String?
    let billingCycleEnd: String?
    let membershipType: String?
    let onDemand: OnDemandPayload?

    init(json: [String: Any]) {
        billingCycleStart = json["billingCycleStart"] as? String
        billingCycleEnd = json["billingCycleEnd"] as? String
        membershipType = json["membershipType"] as? String

        if let onDemandJSON = (json["individualUsage"] as? [String: Any])?["onDemand"] as? [String: Any] {
            onDemand = OnDemandPayload(json: onDemandJSON)
        } else {
            onDemand = nil
        }
    }
}

private struct LegacyUsagePayload {
    let onDemand: OnDemandPayload?

    init(json: [String: Any]) {
        if let onDemandJSON = (json["individualUsage"] as? [String: Any])?["onDemand"] as? [String: Any] {
            onDemand = OnDemandPayload(json: onDemandJSON)
        } else if let onDemandJSON = json["onDemand"] as? [String: Any] {
            onDemand = OnDemandPayload(json: onDemandJSON)
        } else {
            onDemand = nil
        }
    }
}

private struct OnDemandPayload {
    let enabled: Bool
    let used: Int
    let limit: Int?
    let remaining: Int?

    init(json: [String: Any]) {
        enabled = json["enabled"] as? Bool ?? true
        used = Self.int(from: json["used"]) ?? 0
        limit = Self.int(from: json["limit"])
        remaining = Self.int(from: json["remaining"])
    }

    init(enabled: Bool, used: Int, limit: Int?, remaining: Int?) {
        self.enabled = enabled
        self.used = used
        self.limit = limit
        self.remaining = remaining
    }

    private static func int(from value: Any?) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        if let string = value as? String {
            return Int(string)
        }
        return nil
    }
}
