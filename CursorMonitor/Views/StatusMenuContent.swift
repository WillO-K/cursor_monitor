import AppKit
import SwiftUI

struct StatusMenuContent: View {
    let appState: AppState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            Button(nextPoolTitle) {
                appState.cyclePool()
                Task { await appState.refresh() }
            }

            Divider()

            if let snapshot = appState.displaySnapshot {
                Section("Usage Pools") {
                    ForEach(UsagePool.allCases) { pool in
                        let meter = snapshot.meter(for: pool)
                        Button {
                            appState.activePool = pool
                        } label: {
                            HStack {
                                Text(menuTitle(for: meter, pool: pool))
                                if pool == appState.activePool {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }

                if let end = snapshot.billingCycleEnd {
                    Text("Resets \(end.formatted(date: .abbreviated, time: .omitted))")
                        .foregroundStyle(.secondary)
                }

                if let membership = snapshot.membershipType {
                    Text("Plan: \(membership.capitalized)")
                        .foregroundStyle(.secondary)
                }

                Divider()
            }

            if let error = appState.errorMessage {
                Text(error)
                    .foregroundStyle(.red)
                Divider()
            }

            Button("Refresh Now") {
                Task { await appState.refresh() }
            }
            .keyboardShortcut("r")

            Button("Open Dashboard") {
                if let url = URL(string: "https://cursor.com/dashboard/spending") {
                    NSWorkspace.shared.open(url)
                }
            }

            Button("Copy Diagnostics") {
                let report = UsageDiagnostics.shared.formattedReport
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(report, forType: .string)
            }

            Button("Settings…") {
                openSettings()
            }
            .keyboardShortcut(",", modifiers: .command)

            Divider()

            Button("Quit Cursor Monitor") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }

    private var nextPoolTitle: String {
        "Cycle to \(appState.activePool.next().displayName)"
    }

    private func menuTitle(for meter: UsageMeter, pool: UsagePool) -> String {
        switch meter.displayMode {
        case .percent:
            return "\(pool.displayName): \(Int((meter.progress * 100).rounded()))%"
        case .currency:
            let value = meter.primaryLabel.replacingOccurrences(of: "\(pool.shortLabel) ", with: "")
            return "\(pool.displayName): \(value)"
        case .unavailable:
            return "\(pool.displayName): \(meter.detailLabel)"
        }
    }
}
