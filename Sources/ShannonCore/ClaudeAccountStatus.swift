import Foundation

/// What `claude auth status` says about your Claude account.
public struct ClaudeAccountStatus: Equatable, Sendable {
    public var signedIn: Bool
    /// When the sign-in ends by itself (about four weeks after signing in); nil for an API key or a cloud provider.
    public var expires: Date?
    public var email: String?
    /// "max", "pro"…
    public var plan: String?

    public init(signedIn: Bool, expires: Date? = nil, email: String? = nil, plan: String? = nil) {
        self.signedIn = signedIn; self.expires = expires; self.email = email; self.plan = plan
    }

    /// Nil if it isn't that command's answer (an old version, an error).
    public init?(json: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let signedIn = obj["loggedIn"] as? Bool else { return nil }
        self.signedIn = signedIn
        expires = (obj["loginExpiresAt"] as? String).flatMap {
            (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0)) ?? (try? Date.ISO8601FormatStyle().parse($0))
        }
        email = obj["email"] as? String
        plan = obj["subscriptionType"] as? String
    }

    /// Ends within `days`: time to renew, before it stops a chat.
    public func endsSoon(days: Double = 3, now: Date = Date()) -> Bool {
        guard signedIn, let expires else { return false }
        return expires.timeIntervalSince(now) < days * 86_400
    }

    /// A transcript line where Claude couldn't answer because the sign-in had ended.
    static func isSignedOutError(_ line: [String: Any]) -> Bool {
        line["isApiErrorMessage"] as? Bool == true && line["error"] as? String == "authentication_failed"
    }

    static let signedOutText = "Claude was signed out, so this wasn’t answered. Once you’re signed in, it picks up from here."
}
