import Foundation
import os.log

@MainActor
final class UsageDiagnostics {
    static let shared = UsageDiagnostics()

    private let logger = Logger(subsystem: "app.cursormonitor", category: "usage")
    private(set) var lines: [String] = []

    private init() {}

    func reset() {
        lines.removeAll()
    }

    func log(_ message: String) {
        lines.append(message)
        logger.info("\(message, privacy: .public)")
    }

    func logEndpoint(_ name: String, status: Int, topLevelKeys: [String]) {
        let keys = topLevelKeys.sorted().joined(separator: ", ")
        log("\(name): HTTP \(status), keys=[\(keys)]")
    }

    func logEndpointFailure(_ name: String, error: String) {
        log("\(name): failed (\(error))")
    }

    var formattedReport: String {
        lines.joined(separator: "\n")
    }
}
