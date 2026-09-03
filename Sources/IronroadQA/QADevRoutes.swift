import Foundation
import Hummingbird
import IronroadServer
import Logging

/// Mounts every `/dev` route onto a router that already exists — never a
/// production one, since nothing under `ironroad-server` or `IronroadServer`
/// depends on `IronroadQA`. `ProductionRouterDevRoutesTests` is the
/// structural guarantee that these routes cannot reach a production binary;
/// this type is what makes them reachable at all, and only where a QA
/// server's own composition calls `mount`.
///
/// This task mounts the three clock routes. Task 15 mounts the fixture-stash
/// and ingest-status routes inside the same `mount` call, which is why the
/// signature already carries `stash` and `ingestLedger` even though this
/// task's three routes do not read them.
public enum QADevRoutes {

    /// Every constant these routes use, so a caller can retune paths, batch
    /// limits and body-size caps without editing this type. Named `static`
    /// properties with a `.default`, per the QA rig's own rule against
    /// inlining a constant a second time somewhere it can drift.
    public struct Constants: Sendable, Equatable {
        public var pathPrefix: String
        public var maximumClockBodyBytes: Int
        public var maximumWorkoutBodyBytes: Int
        public var maximumTemplatesBodyBytes: Int
        /// A boot-time sanity ceiling on `sweepBatchLimit` — not a promise
        /// about what any given `WorkoutEnergyXPTimeoutStore` will accept.
        /// `WorkoutEnergyXPTimeoutStore` itself declares no range at all;
        /// the one production conformance, `SQLiteRecoveryEnergyXPStore`,
        /// guards `1...constants.maximumLimit`, and `WorkoutEnergyXPConstants`'s
        /// own precondition only requires `maximumLimit <= 100`, not that it
        /// equal 100 — a deployment configured with a lower `maximumLimit`
        /// still passes this check and can still `502` on every clock move.
        /// This only catches a `sweepBatchLimit` no conforming store's
        /// configuration could ever have accepted.
        public var sweepBatchLimitCeiling: Int

        public init(
            pathPrefix: String = "/dev",
            maximumClockBodyBytes: Int = 1_024,
            maximumWorkoutBodyBytes: Int = 1_024 * 1_024,
            maximumTemplatesBodyBytes: Int = 16 * 1_024 * 1_024,
            sweepBatchLimitCeiling: Int = 100
        ) {
            self.pathPrefix = pathPrefix
            self.maximumClockBodyBytes = maximumClockBodyBytes
            self.maximumWorkoutBodyBytes = maximumWorkoutBodyBytes
            self.maximumTemplatesBodyBytes = maximumTemplatesBodyBytes
            self.sweepBatchLimitCeiling = sweepBatchLimitCeiling
        }

        public static let `default` = Constants()
    }

    /// Mounts the `/dev` routes; every one requires the webhook secret
    /// verbatim in `Authorization`, and anything else is 401 before the body
    /// is read.
    public static func mount(
        on router: Router<BasicRequestContext>,
        clock: QAClock,
        stash: FixtureStash,
        ingestLedger: any IngestLedger,
        energyXPTimeouts: any WorkoutEnergyXPTimeoutStore,
        sweepBatchLimit: Int,
        authenticator: WebhookAuthenticator,
        constants: Constants = .default,
        logger: Logger = Logger(label: "ironroad.qa.dev")
    ) {
        // Catches an obviously-wrong sweepBatchLimit (non-positive, or above
        // the widest range any known store could accept) at boot rather
        // than as a 502 on the first clock move. See
        // `Constants.sweepBatchLimitCeiling`'s doc for exactly what this
        // does and does not guarantee — it is a sanity ceiling, not proof
        // that the store this is wired to will accept `sweepBatchLimit`.
        precondition(
            (1...constants.sweepBatchLimitCeiling).contains(sweepBatchLimit),
            "sweepBatchLimit must be between 1 and \(constants.sweepBatchLimitCeiling)."
        )

        // `JSONEncoder`/`JSONDecoder` are built fresh at each use rather than
        // captured once here, so nothing about their (unspecified) Sendable
        // status has to be reasoned about across the `@Sendable` route
        // closures below — the same choice `WebhookRouter` already makes.

        // Every nested helper below is called from inside the `@Sendable`
        // route closures `router.get`/`router.post` require, so each must be
        // `@Sendable` itself even though every value it captures already is.

        @Sendable func isAuthenticated(_ request: Request) -> Bool {
            authenticator.verify(header: request.headers[.authorization]) == .authenticated
        }

        @Sendable func clockPayload() -> QAClockPayload {
            QAClockPayload(now: clock.current(), offsetSeconds: clock.offsetSeconds)
        }

        @Sendable func clockResponse(status: HTTPResponse.Status) throws -> Response {
            var buffer = ByteBuffer()
            try buffer.writeJSONEncodable(clockPayload(), encoder: QADevJSON.encoder())
            return Response(
                status: status,
                headers: [.contentType: "application/json"],
                body: .init(byteBuffer: buffer)
            )
        }

        /// Runs the sweep at `instant` — the instant *after* the clock has
        /// already moved, never the pre-move one. On failure, answers `502`
        /// carrying the moved clock's own `QAClockPayload`, deliberately
        /// distinct from every bodyless `503` these two routes can answer
        /// for "nothing moved" (`respond(toClockError:)`'s non-backwards
        /// branch, and the two generic `catch` blocks around
        /// `advance(by:)`/`set(to:)` below): `advance(by:)` is additive, so
        /// a caller that cannot tell a "moved" failure from a "did not
        /// move" one and retries the same `advance` on a `502` would move
        /// the clock a second time, and `QAClock`'s backwards refusal makes
        /// that unrecoverable through this API.
        ///
        /// The clock move itself is never undone to make this response
        /// tidier — and not merely because "self-consistent but undrained"
        /// beats "lied about having drained". `ExpiredOutcomeSweep.drain`
        /// finalises pages as it goes, so a throw on a later page can leave
        /// earlier pages already finalised *at the new instant*; rolling the
        /// offset back at that point would leave simulated time behind
        /// outcomes it already finalised ahead of it, which is strictly
        /// worse, and would in any case require bypassing `QAClock`'s own
        /// backwards refusal to attempt.
        @Sendable func drainSweep(at instant: Date, whileVerb: String) async throws -> Response? {
            do {
                try await ExpiredOutcomeSweep.drain(
                    energyXPTimeouts,
                    at: instant,
                    batchLimit: sweepBatchLimit
                )
                return nil
            } catch {
                logger.error("Expired-outcome sweep failed while \(whileVerb) the QA clock", metadata: [
                    "error": .string(String(describing: error))
                ])
                return try clockResponse(status: .badGateway)
            }
        }

        /// Shared handling for a `ClockError` thrown by `advance(by:)` or
        /// `set(to:)`: `.wouldMoveBackwards` becomes the documented 409. No
        /// `ClockError` other than `.wouldMoveBackwards` can reach here
        /// today — this branch is defensive against a future case, not a
        /// live path with a known cause, and answers a bodyless 503 and a
        /// log line rather than treating an unrecognised case as success.
        /// Bodyless, unlike `drainSweep`'s `502`: nothing moved here, so
        /// there is no new clock state to report.
        @Sendable func respond(toClockError error: QAClock.ClockError, whileVerb: String) throws -> Response {
            guard case .wouldMoveBackwards = error else {
                logger.error("Could not \(whileVerb) the QA clock", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }
            return try clockResponse(status: .conflict)
        }

        router.get("\(constants.pathPrefix)/clock") { request, _ -> Response in
            guard isAuthenticated(request) else {
                return Response(status: .unauthorized)
            }
            return try clockResponse(status: .ok)
        }

        router.post("\(constants.pathPrefix)/clock/advance") { request, _ -> Response in
            guard isAuthenticated(request) else {
                return Response(status: .unauthorized)
            }

            let buffer: ByteBuffer
            do {
                buffer = try await request.body.collect(upTo: constants.maximumClockBodyBytes)
            } catch {
                return Response(status: .contentTooLarge)
            }

            let advanceRequest: QAClockAdvanceRequest
            do {
                advanceRequest = try QADevJSON.decoder().decode(
                    QAClockAdvanceRequest.self,
                    from: Data(buffer.readableBytesView)
                )
            } catch {
                // Covers both an undecodable body and a `seconds` that could
                // not survive JSON's own numeric range: verified directly
                // against this toolchain, `JSONDecoder` throws
                // `dataCorrupted` for a JSON number that would overflow
                // `Double` to a non-finite value (for example `1e400`)
                // rather than silently producing `.infinity` — so decode
                // failure is already the brief's "seconds is not finite"
                // case, with no separate `isFinite` check needed here.
                return Response(status: .badRequest)
            }

            let movedTo: Date
            do {
                movedTo = try clock.advance(by: advanceRequest.seconds)
            } catch let error as QAClock.ClockError {
                return try respond(toClockError: error, whileVerb: "advance")
            } catch {
                logger.error("Could not advance the QA clock", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }

            // `movedTo` is the exact instant `advance(by:)` just persisted,
            // read under its own lock — cheaper than, and immune to a
            // concurrent mover changing the offset between, a second
            // `clock.current()` call here.
            if let failure = try await drainSweep(at: movedTo, whileVerb: "advancing") {
                return failure
            }

            return try clockResponse(status: .ok)
        }

        router.post("\(constants.pathPrefix)/clock/set") { request, _ -> Response in
            guard isAuthenticated(request) else {
                return Response(status: .unauthorized)
            }

            let buffer: ByteBuffer
            do {
                buffer = try await request.body.collect(upTo: constants.maximumClockBodyBytes)
            } catch {
                return Response(status: .contentTooLarge)
            }

            let setRequest: QAClockSetRequest
            do {
                setRequest = try QADevJSON.decoder().decode(
                    QAClockSetRequest.self,
                    from: Data(buffer.readableBytesView)
                )
            } catch {
                return Response(status: .badRequest)
            }

            let movedTo: Date
            do {
                movedTo = try clock.set(to: setRequest.now)
            } catch let error as QAClock.ClockError {
                return try respond(toClockError: error, whileVerb: "set")
            } catch {
                logger.error("Could not set the QA clock", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }

            if let failure = try await drainSweep(at: movedTo, whileVerb: "setting") {
                return failure
            }

            return try clockResponse(status: .ok)
        }
    }
}
