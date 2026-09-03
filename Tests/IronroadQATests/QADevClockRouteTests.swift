import Foundation
import Hummingbird
import HummingbirdTesting
import Testing
import IronroadServer

@testable import IronroadQA

/// End-to-end over the router test client, so the wiring `mount` builds —
/// header extraction, body collection, decoding, the clock, and the sweep —
/// is actually exercised, not merely a unit test of one piece of it in
/// isolation.
@Suite("QA dev clock routes")
struct QADevClockRouteTests {
    private static let secret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    /// Everything one test needs: a mounted router built over a `QAClock`
    /// pinned to `wall` (never itself advanced — only the clock's offset
    /// moves), and the sweep probe that router's routes were handed.
    ///
    /// `@unchecked Sendable` because `Router` itself is not `Sendable` —
    /// every field here is a `let` set once by `makeFixture` and never
    /// mutated afterwards, so sharing one `Fixture` across the `@Sendable`
    /// closures `HummingbirdTesting` requires carries no actual race.
    private struct Fixture: @unchecked Sendable {
        let router: Router<BasicRequestContext>
        let stateFile: URL
        let wall: Date
        let probe: RecordingTimeoutStore
    }

    /// The production sweep's own batch limit — `mount`'s `sweepBatchLimit`
    /// has no default, so every caller (this fixture included) must decide
    /// one explicitly, and a bare `100` here would agree with production's
    /// default only by coincidence, silently drifting apart the moment
    /// `WorkoutEnergyXPDeadlinePolicy.default` is retuned.
    private static let sweepBatchLimit = WorkoutEnergyXPDeadlinePolicy.default.scanBatchLimit

    private static func makeFixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("QADevClockRouteTests-\(UUID().uuidString)", isDirectory: true)
        let stateFile = root.appendingPathComponent("clock.json")
        let wall = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = try QAClock(stateFile: stateFile, wallClock: { wall })
        let probe = RecordingTimeoutStore()
        let stash = FixtureStash(directory: root.appendingPathComponent("stash", isDirectory: true))

        let router = Router<BasicRequestContext>()
        QADevRoutes.mount(
            on: router,
            clock: clock,
            stash: stash,
            ingestLedger: InMemoryIngestLedger(),
            energyXPTimeouts: probe,
            sweepBatchLimit: sweepBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: secret),
            invalidateTemplateCache: {}
        )

        return Fixture(router: router, stateFile: stateFile, wall: wall, probe: probe)
    }

    private static func encodedBody(_ setRequest: QAClockSetRequest) -> ByteBuffer {
        ByteBuffer(data: try! QADevJSON.encoder().encode(setRequest))
    }

    @Test("Clock routes refuse a missing or wrong secret")
    func refusesMissingOrWrongSecret() async throws {
        let fixture = try Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            let routes: [(HTTPRequest.Method, String)] = [
                (.get, "/dev/clock"),
                (.post, "/dev/clock/advance"),
                (.post, "/dev/clock/set")
            ]
            for (method, path) in routes {
                try await client.execute(uri: path, method: method) { response in
                    #expect(response.status == .unauthorized, "\(method) \(path) with no header")
                }
                try await client.execute(
                    uri: path,
                    method: method,
                    headers: [.authorization: "Bearer wrong"]
                ) { response in
                    #expect(response.status == .unauthorized, "\(method) \(path) with a wrong header")
                }
            }
        }

        #expect(await fixture.probe.instants.isEmpty)
    }

    @Test("GET /dev/clock reports the instant and offset")
    func getReportsInstantAndOffset() async throws {
        let fixture = try Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            try await client.execute(
                uri: "/dev/clock",
                method: .get,
                headers: [.authorization: Self.secret]
            ) { response in
                #expect(response.status == .ok)
                let payload = try QADevJSON.decoder().decode(
                    QAClockPayload.self,
                    from: Data(buffer: response.body)
                )
                // ISO 8601 drops fractional seconds, so compare rounded to
                // the second rather than for exact equality.
                #expect(
                    payload.now.timeIntervalSince1970.rounded()
                        == fixture.wall.timeIntervalSince1970.rounded()
                )
                #expect(payload.offsetSeconds == 0)
            }
        }
    }

    @Test("advance moves the clock, persists it and drains the sweep at the new instant")
    func advanceMovesPersistsAndDrainsSweep() async throws {
        let fixture = try Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            try await client.execute(
                uri: "/dev/clock/advance",
                method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"seconds": 172800}"#)
            ) { response in
                #expect(response.status == .ok)
                let payload = try QADevJSON.decoder().decode(
                    QAClockPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(payload.offsetSeconds == 172_800)
            }
        }

        #expect(await fixture.probe.instants == [fixture.wall.addingTimeInterval(172_800)])
        #expect(await fixture.probe.limits == [Self.sweepBatchLimit])

        let wall = fixture.wall
        let reloaded = try QAClock(stateFile: fixture.stateFile, wallClock: { wall })
        #expect(reloaded.offsetSeconds == 172_800)
    }

    @Test("set forwards succeeds; set backwards is 409 with the current instant")
    func setForwardSucceedsSetBackwardConflicts() async throws {
        let fixture = try Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            try await client.execute(
                uri: "/dev/clock/set",
                method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: Self.encodedBody(QAClockSetRequest(now: fixture.wall.addingTimeInterval(3_600)))
            ) { response in
                #expect(response.status == .ok)
            }

            try await client.execute(
                uri: "/dev/clock/set",
                method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: Self.encodedBody(QAClockSetRequest(now: fixture.wall))
            ) { response in
                #expect(response.status == .conflict)
                let payload = try QADevJSON.decoder().decode(
                    QAClockPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(payload.offsetSeconds == 3_600)
            }
        }

        // The refused backwards set must not have run a second sweep.
        #expect(await fixture.probe.instants.count == 1)
    }

    @Test("A negative advance is 409, a non-numeric one is 400")
    func negativeAdvanceConflictsNonNumericBadRequest() async throws {
        let fixture = try Self.makeFixture()
        let application = Application(router: fixture.router)

        try await application.test(.router) { client in
            try await client.execute(
                uri: "/dev/clock/advance",
                method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"seconds": -1}"#)
            ) { response in
                #expect(response.status == .conflict)
            }

            try await client.execute(
                uri: "/dev/clock/advance",
                method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"seconds": "soon"}"#)
            ) { response in
                #expect(response.status == .badRequest)
            }
        }

        #expect(await fixture.probe.instants.isEmpty)
    }

    // Not one of the brief's five required cases, but pins the Task 13
    // review's third requirement directly, and — after Task 14's fix
    // round 1 — its Important 1 too: a route must not report success after
    // a sweep failure; must not undo the clock move it already made in
    // order to make its own failure response tidier; and must not answer
    // that failure with a body-less status indistinguishable from "nothing
    // moved", since `advance(by:)` is additive and a caller that cannot
    // tell the two apart would retry into a second, unrecoverable move.
    @Test("A failing sweep is surfaced as 502 carrying the moved clock's own state, not swallowed or undone")
    func failingSweepSurfacesAs502WithMovedClockState() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("QADevClockRouteTests-\(UUID().uuidString)", isDirectory: true)
        let stateFile = root.appendingPathComponent("clock.json")
        let wall = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = try QAClock(stateFile: stateFile, wallClock: { wall })
        let stash = FixtureStash(directory: root.appendingPathComponent("stash", isDirectory: true))

        let router = Router<BasicRequestContext>()
        QADevRoutes.mount(
            on: router,
            clock: clock,
            stash: stash,
            ingestLedger: InMemoryIngestLedger(),
            energyXPTimeouts: FailingTimeoutStore(),
            sweepBatchLimit: Self.sweepBatchLimit,
            authenticator: WebhookAuthenticator(expectedHeader: Self.secret),
            invalidateTemplateCache: {}
        )
        let application = Application(router: router)

        try await application.test(.router) { client in
            try await client.execute(
                uri: "/dev/clock/advance",
                method: .post,
                headers: [.authorization: Self.secret, .contentType: "application/json"],
                body: ByteBuffer(string: #"{"seconds": 3600}"#)
            ) { response in
                // 502, not one of the bodyless 503s these routes can
                // answer for "nothing moved" — a caller must be able to
                // tell these apart without reading the server's log.
                #expect(response.status == .badGateway)
                let payload = try QADevJSON.decoder().decode(
                    QAClockPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(payload.offsetSeconds == 3_600)
            }

            // A second, independent read confirms the move was actually
            // persisted, not merely echoed back in the 502's own body.
            try await client.execute(
                uri: "/dev/clock",
                method: .get,
                headers: [.authorization: Self.secret]
            ) { response in
                #expect(response.status == .ok)
                let payload = try QADevJSON.decoder().decode(
                    QAClockPayload.self,
                    from: Data(buffer: response.body)
                )
                #expect(payload.offsetSeconds == 3_600)
            }
        }
    }
}

/// Records every call `mount`'s routes make to the sweep, so a test can
/// assert both the exact instant each call ran at and the batch limit it
/// was given. Modelled on `SweepProbe` in `ExpiredOutcomeSweepTests`.
private actor RecordingTimeoutStore: WorkoutEnergyXPTimeoutStore {
    private(set) var instants: [Date] = []
    private(set) var limits: [Int] = []

    func finalizeExpired(at now: Date, limit: Int) async throws -> WorkoutEnergyXPTimeoutBatch {
        instants.append(now)
        limits.append(limit)
        return WorkoutEnergyXPTimeoutBatch(finalizedCount: 0, hasMore: false)
    }
}

/// Always fails, so a test can prove a sweep error reaches the caller as a
/// 502 rather than being swallowed behind a reported success.
private actor FailingTimeoutStore: WorkoutEnergyXPTimeoutStore {
    private struct AlwaysFails: Error {}

    func finalizeExpired(at now: Date, limit: Int) async throws -> WorkoutEnergyXPTimeoutBatch {
        throw AlwaysFails()
    }
}
