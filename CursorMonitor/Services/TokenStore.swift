import Foundation
import SQLite3

enum TokenStoreError: LocalizedError {
    case databaseNotFound
    case databaseOpenFailed(String)
    case queryFailed
    case tokenMissing

    var errorDescription: String? {
        switch self {
        case .databaseNotFound:
            "Cursor sign-in database not found. Open Cursor and sign in once."
        case .databaseOpenFailed(let detail):
            "Could not read Cursor sign-in database (\(detail)). Cursor can stay open — try Refresh Now."
        case .queryFailed:
            "Could not query Cursor credentials."
        case .tokenMissing:
            "Cursor access token not found. Sign in via Cursor → Settings → Account."
        }
    }
}

struct TokenStore {
    private static let accessTokenKey = "cursorAuth/accessToken"

    private static let databaseCandidates: [String] = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/Library/Application Support/Cursor/User/globalStorage/state.vscdb",
            "\(home)/Library/Application Support/Cursor Nightly/User/globalStorage/state.vscdb"
        ]
    }()

    static var defaultDatabasePath: String {
        databaseCandidates.first ?? ""
    }

    func readAccessToken() throws -> String {
        var lastError: Error = TokenStoreError.databaseNotFound
        var foundDatabase = false

        for path in Self.databaseCandidates {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            foundDatabase = true
            do {
                return try readAccessToken(from: path)
            } catch {
                lastError = error
            }
        }

        if let token = try? readAccessTokenUsingSQLiteCLI() {
            return token
        }

        if !foundDatabase {
            throw TokenStoreError.databaseNotFound
        }

        throw lastError
    }

    func readAccessToken(from databasePath: String) throws -> String {
        do {
            return try readWithImmutableURI(databasePath: databasePath)
        } catch TokenStoreError.tokenMissing {
            throw TokenStoreError.tokenMissing
        } catch {
            return try readFromCopiedDatabase(databasePath: databasePath)
        }
    }

    private func readWithImmutableURI(databasePath: String) throws -> String {
        var lastError: Error = TokenStoreError.databaseOpenFailed("unknown")

        for attempt in 0..<5 {
            if attempt > 0 {
                Thread.sleep(forTimeInterval: 0.2 * Double(attempt))
            }

            do {
                return try queryToken(at: databasePath, immutable: true)
            } catch {
                lastError = error
            }
        }

        throw lastError
    }

    private func readFromCopiedDatabase(databasePath: String) throws -> String {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cursor-monitor-state-\(UUID().uuidString).vscdb")

        defer { try? FileManager.default.removeItem(at: tempURL) }

        try FileManager.default.copyItem(at: URL(fileURLWithPath: databasePath), to: tempURL)
        return try queryToken(at: tempURL.path, immutable: false)
    }

    private func queryToken(at path: String, immutable: Bool) throws -> String {
        var database: OpaquePointer?
        let openResult: Int32

        if immutable {
            let uri = "file:\(path)?mode=ro&immutable=1"
            openResult = sqlite3_open_v2(uri, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        } else {
            openResult = sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil)
        }

        guard openResult == SQLITE_OK, let database else {
            let message = String(cString: sqlite3_errstr(openResult))
            throw TokenStoreError.databaseOpenFailed(message)
        }
        defer { sqlite3_close(database) }

        sqlite3_busy_timeout(database, 5_000)

        guard let token = try queryValue(database: database, key: Self.accessTokenKey), !token.isEmpty else {
            throw TokenStoreError.tokenMissing
        }

        return token
    }

    private func queryValue(database: OpaquePointer, key: String) throws -> String? {
        let query = "SELECT value FROM ItemTable WHERE key = ? LIMIT 1;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else {
            throw TokenStoreError.queryFailed
        }
        defer { sqlite3_finalize(statement) }

        let bindResult = key.withCString { cString in
            sqlite3_bind_text(statement, 1, cString, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        guard bindResult == SQLITE_OK else {
            throw TokenStoreError.queryFailed
        }

        guard sqlite3_step(statement) == SQLITE_ROW else {
            return nil
        }

        guard let cString = sqlite3_column_text(statement, 0) else {
            return nil
        }

        return normalizeToken(String(cString: cString))
    }

    private func readAccessTokenUsingSQLiteCLI() throws -> String {
        guard let databasePath = Self.databaseCandidates.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
            throw TokenStoreError.databaseNotFound
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = [
            "file:\(databasePath)?mode=ro&immutable=1",
            "SELECT value FROM ItemTable WHERE key = 'cursorAuth/accessToken' LIMIT 1;"
        ]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw TokenStoreError.databaseOpenFailed("sqlite3 CLI failed")
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else {
            throw TokenStoreError.tokenMissing
        }

        let token = normalizeToken(output)
        guard !token.isEmpty else {
            throw TokenStoreError.tokenMissing
        }

        return token
    }

    private func normalizeToken(_ raw: String) -> String {
        var token = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if token.hasPrefix("\""), token.hasSuffix("\""), token.count >= 2 {
            token = String(token.dropFirst().dropLast())
            token = token.replacingOccurrences(of: "\\\"", with: "\"")
        }

        return token
    }
}
