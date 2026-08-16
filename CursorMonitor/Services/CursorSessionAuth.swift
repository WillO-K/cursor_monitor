import Foundation

enum CursorSessionAuth {
    static func workosSessionCookie(accessToken: String) -> String? {
        guard let payload = decodeJWTPayload(from: accessToken) else { return nil }

        guard let subject = payload["sub"] as? String else { return nil }

        let userID: String
        if subject.hasPrefix("auth0|") {
            userID = String(subject.dropFirst("auth0|".count))
        } else {
            userID = subject
        }

        guard !userID.isEmpty else { return nil }

        return "WorkosCursorSessionToken=\(userID)::\(accessToken)"
    }

    static func dashboardHeaders(accessToken: String) -> [String: String]? {
        guard let cookie = workosSessionCookie(accessToken: accessToken) else { return nil }

        return [
            "Accept": "application/json",
            "Content-Type": "application/json",
            "Cookie": cookie,
            "Origin": "https://cursor.com",
            "Referer": "https://cursor.com/dashboard?tab=usage",
            "User-Agent": "CursorMonitor/1.0"
        ]
    }

    private static func decodeJWTPayload(from token: String) -> [String: Any]? {
        let segments = token.split(separator: ".")
        guard segments.count >= 2 else { return nil }

        var base64 = String(segments[1])
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }

        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        return json
    }
}
