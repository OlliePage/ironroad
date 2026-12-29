import Foundation

/// Verifies the authorization header Hevy sends with each webhook.
///
/// Hevy's webhook config takes a URL and an authorization header ("Bearer
/// myauthtoken" in their example), and sends that header verbatim on every
/// delivery. Checking it is not optional hardening: the receiver is a public
/// HTTPS endpoint, the payload is a bare workout ID, and anything that can
/// POST to it can make the server fetch and score arbitrary workouts.
///
/// XP is append-only, so forged ingest is permanent. There is no recompute to
/// undo it with.
///
/// This is a shared secret, not a signature. Hevy does not sign the body, so
/// the header is the only thing distinguishing a real delivery from a forged
/// one — which makes constant-time comparison worth the small effort. A
/// naive `==` on strings exits at the first differing byte, leaking the shared
/// secret a character at a time to anyone willing to measure.
public struct WebhookAuthenticator: Sendable {

    private let expected: [UInt8]

    /// - Parameter expectedHeader: the exact header value configured in Hevy,
    ///   including any "Bearer " prefix. Belongs in an environment variable or
    ///   a deployment secret, never in the repository.
    public init(expectedHeader: String) {
        self.expected = Array(expectedHeader.utf8)
    }

    public enum Result: Sendable, Equatable {
        case authenticated
        case missing
        case mismatch
    }

    public func verify(header: String?) -> Result {
        guard let header else { return .missing }

        let provided = Array(header.utf8)

        // Compare every byte regardless of where the first difference is, so
        // the time taken does not depend on how much of the secret is right.
        // Length is allowed to leak — it is far less useful than content, and
        // hiding it costs more than it is worth here.
        guard provided.count == expected.count else { return .mismatch }

        var difference: UInt8 = 0
        for index in 0..<expected.count {
            difference |= provided[index] ^ expected[index]
        }

        return difference == 0 ? .authenticated : .mismatch
    }

    /// Whether the configured secret is strong enough to be worth having.
    ///
    /// A short or obvious secret on a public endpoint is a false sense of
    /// security, and this is the sort of thing that gets set to "test" during
    /// setup and never revisited. Checked at boot so it fails loudly then,
    /// rather than never.
    public static func validateSecretStrength(_ secret: String) -> [String] {
        var problems: [String] = []

        let token = secret.hasPrefix("Bearer ")
            ? String(secret.dropFirst("Bearer ".count))
            : secret

        if token.count < 32 {
            problems.append("Shared secret is \(token.count) characters; use at least 32.")
        }
        if Set(token).count < 8 {
            problems.append("Shared secret has very low character variety.")
        }
        let weak = ["test", "secret", "password", "changeme", "myauthtoken", "token"]
        if weak.contains(token.lowercased()) {
            problems.append("Shared secret is a placeholder value.")
        }

        return problems
    }
}
