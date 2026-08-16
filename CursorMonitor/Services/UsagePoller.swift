import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class AppState {
    var activePool: UsagePool {
        didSet {
            activePool.save()
        }
    }

    var snapshot: UsageSnapshot?

    var isLoading = false

    var errorMessage: String?

    var previewSnapshot: UsageSnapshot?
    private var hasAttemptedFetch = false

    private let apiClient = UsageAPIClient()
    private var pollTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private var isRunning = false
    private let pollInterval: TimeInterval = 60

    init() {
        activePool = UsagePool.loadSaved()
        previewSnapshot = Self.placeholderSnapshot
    }

    var displaySnapshot: UsageSnapshot? {
        if let snapshot {
            return snapshot
        }
        return hasAttemptedFetch ? nil : previewSnapshot
    }

    var activeMeter: UsageMeter {
        if let snapshot = displaySnapshot {
            return snapshot.meter(for: activePool)
        }
        return UsageMeter.unavailable(for: activePool, reason: errorMessage ?? "Loading…")
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        pollTask = Task { [weak self] in
            guard let self else { return }
            await self.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self.pollInterval))
                guard !Task.isCancelled else { break }
                await self.refresh()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { await self?.refresh() }
        }
    }

    func stop() {
        isRunning = false
        pollTask?.cancel()
        pollTask = nil

        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    func cyclePool() {
        activePool = activePool.next()
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }

        do {
            let fetched = try await apiClient.fetchSnapshot()
            snapshot = fetched
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        hasAttemptedFetch = true
    }

    private static var placeholderSnapshot: UsageSnapshot {
        UsageSnapshot(
            fetchedAt: Date(),
            billingCycleStart: nil,
            billingCycleEnd: nil,
            membershipType: nil,
            cursorModels: UsageMeter(
                pool: .cursorModels,
                displayMode: .percent,
                progress: 0.35,
                primaryLabel: "CM 35%",
                detailLabel: "First-party Cursor models",
                isEnabled: true
            ),
            otherModels: UsageMeter(
                pool: .otherModels,
                displayMode: .percent,
                progress: 0.18,
                primaryLabel: "OM 18%",
                detailLabel: "Third-party API models",
                isEnabled: true
            ),
            onDemand: UsageMeter(
                pool: .onDemand,
                displayMode: .currency,
                progress: 0,
                primaryLabel: "OD $0.00",
                detailLabel: "Pay-as-you-go spend this cycle",
                isEnabled: false
            )
        )
    }
}
