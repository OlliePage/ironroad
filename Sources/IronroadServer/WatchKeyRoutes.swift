import Foundation
import Hummingbird
import IronroadCore
import Logging

/// Where a player's iPhone gets a key for their Watch, and ends it
/// (`docs/superpowers/specs/2026-12-26-watch-key-design.md`).
///
/// Only the key that can change anything opens these. They are shut to a Watch,
/// which could otherwise keep itself in after the player had put it out.
public struct WatchKeyRoutes: Sendable {
    private struct Made: Encodable {
        let schemaVersion = 1
        let watchKey: String
    }

    private let store: (any WatchKeyStore)?
    private let now: @Sendable () -> Date
    private let logger: Logger

    /// Makes no keys.
    public init() {
        self.init(store: nil, now: Date.init, logger: Logger(label: "ironroad.watch-key"))
    }

    /// - Parameter store: Nil while Watch keys are switched off. The iPhone is
    ///   then answered as by a server that never had them: it has no key yet, and
    ///   tries again another day.
    init(store: (any WatchKeyStore)?, now: @escaping @Sendable () -> Date, logger: Logger) {
        (self.store, self.now, self.logger) = (store, now, logger)
    }

    func mount(on players: PlayerRoutes) {
        players.post("/watch/key", .appWrite) { request, _, caller in
            await answer(caller) { store in
                // The key that asked, which the caller has just been known by. The
                // Watch's lasts no longer than it does.
                guard let header = request.headers[.authorization], let key = try await store.makeWatchKey(
                    for: caller, madeBy: PersonalKey.fingerprint(of: header), at: now()) else {
                    return apiError(.unauthorized, code: "unauthorized",
                        message: "The supplied credential is not authorised for this route.")
                }
                logger.info("Made a key for a Watch", metadata: ["account": .string(caller.user.rawValue)])
                return try apiJSONResponse(.ok, Made(watchKey: key.text))
            }
        }
        players.delete("/watch/key", .appWrite) { _, _, caller in
            await answer(caller) { store in
                try await store.endWatchKey(for: caller.user, at: now())
                logger.info("Ended the key of a Watch, if there was one", metadata: ["account": .string(caller.user.rawValue)])
                return Response(status: .noContent)
            }
        }
    }

    private func answer(_ caller: Caller, _ work: (any WatchKeyStore) async throws -> Response) async -> Response {
        guard let store else {
            return apiError(.notFound, code: "watch_keys_unavailable", message: "This server does not give Watches a key.")
        }
        do {
            return try await work(store)
        } catch {
            logger.error("Could not make or end a Watch's key", metadata: ["error": .string(String(describing: error))])
            return apiError(.serviceUnavailable, code: "service_unavailable", message: "The service is temporarily unavailable.")
        }
    }
}
