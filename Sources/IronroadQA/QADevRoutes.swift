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

        public init(
            pathPrefix: String = "/dev",
            maximumClockBodyBytes: Int = 1_024,
            maximumWorkoutBodyBytes: Int = 1_024 * 1_024,
            maximumTemplatesBodyBytes: Int = 16 * 1_024 * 1_024
        ) {
            self.pathPrefix = pathPrefix
            self.maximumClockBodyBytes = maximumClockBodyBytes
            self.maximumWorkoutBodyBytes = maximumWorkoutBodyBytes
            self.maximumTemplatesBodyBytes = maximumTemplatesBodyBytes
        }

        public static let `default` = Constants()
    }

    /// Mounts every /dev route. All six require the webhook secret verbatim
    /// in `Authorization`; anything else is 401 before the body is read.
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
        /// already moved, never the pre-move one — and reports failure as a
        /// 503 rather than letting the caller answer success over a sweep
        /// that never ran. The clock move itself is not undone: a
        /// self-consistent clock that failed to drain outcomes is a better
        /// state than a route that silently lied about having drained them.
        @Sendable func drainSweep(at instant: Date, whileVerb: String) async -> Response? {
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
                return Response(status: .serviceUnavailable)
            }
        }

        /// Shared handling for a `ClockError` thrown by `advance(by:)` or
        /// `set(to:)`: `.wouldMoveBackwards` becomes the documented 409;
        /// anything else (a non-finite value already screened out by the
        /// caller, or an unreadable state file) is a server-side problem
        /// worth a 503 and a log line, not a client error.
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
                return Response(status: .badRequest)
            }
            // A huge-enough JSON number literal decodes to `Double` without
            // a decoding error, landing on `.infinity` — screen it out here
            // rather than let it reach `advance(by:)`, whose own
            // `.invalidSeconds` for the same input is a 503, not the 400 an
            // unusable request body deserves.
            guard advanceRequest.seconds.isFinite else {
                return Response(status: .badRequest)
            }

            do {
                try clock.advance(by: advanceRequest.seconds)
            } catch let error as QAClock.ClockError {
                return try respond(toClockError: error, whileVerb: "advance")
            } catch {
                logger.error("Could not advance the QA clock", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }

            if let failure = await drainSweep(at: clock.current(), whileVerb: "advancing") {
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

            do {
                try clock.set(to: setRequest.now)
            } catch let error as QAClock.ClockError {
                return try respond(toClockError: error, whileVerb: "set")
            } catch {
                logger.error("Could not set the QA clock", metadata: [
                    "error": .string(String(describing: error))
                ])
                return Response(status: .serviceUnavailable)
            }

            if let failure = await drainSweep(at: clock.current(), whileVerb: "setting") {
                return failure
            }

            return try clockResponse(status: .ok)
        }
    }
}
