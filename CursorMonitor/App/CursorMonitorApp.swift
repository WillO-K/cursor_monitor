import AppKit
import SwiftUI

@main
struct CursorMonitorApp: App {
    @State private var appState = AppState()
    @State private var launchAtLogin = LaunchAtLoginController()

    var body: some Scene {
        MenuBarExtra {
            StatusMenuContent(appState: appState)
        } label: {
            StatusRingLabel(
                meter: appState.activeMeter,
                isLoading: appState.isLoading
            )
            .onAppear {
                appState.start()
            }
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(appState: appState, launchAtLogin: launchAtLogin)
        }
    }
}

struct SettingsView: View {
    let appState: AppState
    let launchAtLogin: LaunchAtLoginController

    var body: some View {
        Form {
            Section("Active Pool") {
                Picker("Menu bar meter", selection: Binding(
                    get: { appState.activePool },
                    set: { appState.activePool = $0 }
                )) {
                    ForEach(UsagePool.allCases) { pool in
                        Text(pool.displayName).tag(pool)
                    }
                }
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))

                if launchAtLogin.requiresApproval {
                    Text("Approve Cursor Monitor in System Settings → General → Login Items.")
                        .foregroundStyle(.secondary)
                }

                if let error = launchAtLogin.errorMessage {
                    Text(error)
                        .foregroundStyle(.red)
                }
            }

            Section("Status") {
                if let error = appState.errorMessage {
                    Text(error)
                        .foregroundStyle(.red)
                } else if appState.snapshot != nil {
                    Text("Connected to Cursor usage API")
                        .foregroundStyle(.green)
                } else {
                    Text("Waiting for first refresh…")
                        .foregroundStyle(.secondary)
                }

                Button("Refresh Now") {
                    Task { await appState.refresh() }
                }
            }

            Section("About") {
                Text("Click the menu bar ring to open the menu. Use “Cycle to …” to switch pools.")
                    .foregroundStyle(.secondary)
                Link("Open Spending Dashboard", destination: URL(string: "https://cursor.com/dashboard/spending")!)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 340)
        .onAppear {
            launchAtLogin.refreshStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launchAtLogin.refreshStatus()
        }
    }
}
