import Foundation
import Logging

/// Hands a copy of a scored workout to the dev server, so a second world
/// exists that Ollie is free to break
/// (`docs/superpowers/specs/2026-09-06-dev-server-design.md`).
///
/// **This is the least important thing production does, and it must behave
/// like it.** Hevy allows five seconds to acknowledge a delivery, and the
/// append-only ledger cannot be rewritten if a workout is lost. So a forward
/// happens only after the scoring transaction has committed, is scheduled on
/// the background runner rather than awaited inline, and swallows every
/// failure. A dev server that is slow, unreachable, misconfigured or on
/// fire must be indistinguishable, from production's side, from one that
/// worked.
///
/// The dev server never calls Hevy — it holds no key and the build fails
/// if its code names Hevy's address — so production sends the workout it has
/// already fetched rather than an id the other end could not resolve.
public protocol DevForwarding: Sendable {
    /// Called after a workout has been scored and its ledger row completed.
    /// Never throws: there is no failure here worth telling ingest about.
    func forward(workoutID: String) async
}

/// The forwarder used when no dev server is configured. Production runs
/// with this unless `DEV_SERVER_URL` and its key are both set, so the
/// forwarding path is off by default and costs a function call.
public struct NoDevServer: DevForwarding {
    public init() {}
    public func forward(workoutID: String) async {}
}

/// Where the dev server is and how to talk to it. Both values are
/// required together: a URL without a key would post a workout to an
/// unauthenticated endpoint, and a key without a URL is dead configuration.
public struct DevServerConfiguration: Sendable, Equatable {
    public let baseURL: URL
    public let devKey: String
    /// The prefix the dev server mounts its dev routes under. Matches
    /// `QADevRoutes.Constants.pathPrefix`, which is configurable there, so it
    /// is configurable here rather than assumed.
    public let devPathPrefix: String

    public init(baseURL: URL, devKey: String, devPathPrefix: String = "/dev") {
        self.baseURL = baseURL
        self.devKey = devKey
        self.devPathPrefix = devPathPrefix
    }

    /// Reads the pair from the environment, returning nil unless both are
    /// present and the URL is HTTPS. A dev server reached over plain
    /// HTTP would carry a workout and a credential in clear text.
    public static func fromEnvironment(
        _ environment: [String: String]
    ) -> DevServerConfiguration? {
        guard let rawURL = environment["DEV_SERVER_URL"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !rawURL.isEmpty,
            let key = environment["DEV_SERVER_KEY"]?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !key.isEmpty,
            let url = URL(string: rawURL),
            url.scheme?.lowercased() == "https",
            url.host?.isEmpty == false
        else { return nil }
        let prefix = environment["DEV_SERVER_PREFIX"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return DevServerConfiguration(
            baseURL: url,
            devKey: key,
            devPathPrefix: prefix.map { $0.isEmpty ? "/dev" : $0 } ?? "/dev"
        )
    }
}
