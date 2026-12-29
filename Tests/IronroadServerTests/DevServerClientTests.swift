import Foundation
import HevyKit
import Testing

@testable import IronroadServer

/// What the client puts on the wire, and — the part that actually matters —
/// that nothing it meets out there can escape back into production.
@Suite("Dev server client")
struct DevServerClientTests {

    /// Records every request and answers a scripted status for each, so a
    /// test can say "the stash succeeded and the webhook did not".
    private actor Wire {
        private(set) var requests: [DevServerClient.Request] = []
        private var statuses: [Int]
        private let error: (any Error)?

        init(statuses: [Int] = [200, 200], error: (any Error)? = nil) {
            self.statuses = statuses
            self.error = error
        }

        func perform(_ request: DevServerClient.Request) throws -> Int {
            requests.append(request)
            if let error { throw error }
            return statuses.isEmpty ? 200 : statuses.removeFirst()
        }

        var recorded: [DevServerClient.Request] { requests }
    }

    private struct Boom: Error {}

    private func configuration(
        base: String = "https://dev.example.com",
        prefix: String = "/dev"
    ) -> DevServerConfiguration {
        DevServerConfiguration(
            baseURL: URL(string: base)!,
            devKey: "b41e7c09da625f3810e4b7c2960af53d",
            devPathPrefix: prefix
        )
    }

    private let workout = HevyWorkout(
        id: "4821",
        title: "Push day",
        startTime: "2026-09-06T18:00:00Z",
        endTime: "2026-09-06T19:05:00Z",
        exercises: []
    )

    private func client(
        wire: Wire,
        configuration: DevServerConfiguration? = nil,
        workoutSource: (@Sendable (String) async throws -> HevyWorkout)? = nil
    ) -> DevServerClient {
        let workout = workout
        return DevServerClient(
            configuration: configuration ?? self.configuration(),
            webhookPath: "/webhooks/hevy",
            transport: { try await wire.perform($0) },
            workoutSource: workoutSource ?? { _ in workout }
        )
    }

    @Test("It stashes the workout, then fires the same webhook route Hevy fires")
    func theTwoCalls() async throws {
        let wire = Wire()
        await client(wire: wire).forward(workoutID: "4821")

        let sent = await wire.recorded
        #expect(sent.count == 2)

        let stash = try #require(sent.first)
        #expect(stash.method == .post)
        #expect(stash.url.absoluteString == "https://dev.example.com/dev/hevy/workouts")
        #expect(stash.authorization == "b41e7c09da625f3810e4b7c2960af53d")
        // The stashed body is the workout itself, in the shape the dev
        // server's plain JSONDecoder reads.
        let decoded = try JSONDecoder().decode(HevyWorkout.self, from: stash.body)
        #expect(decoded == workout)

        let fired = try #require(sent.last)
        #expect(fired.method == .post)
        #expect(fired.url.absoluteString == "https://dev.example.com/webhooks/hevy")
        #expect(String(data: fired.body, encoding: .utf8) == #"{"workoutId":"4821"}"#)
    }

    @Test("The webhook is never fired for a workout the stash refused")
    func stashRefusedStopsThere() async throws {
        // Firing anyway would make the dev server look up a workout
        // that is not there and record an ingest failure of its own.
        let wire = Wire(statuses: [500, 200])
        await client(wire: wire).forward(workoutID: "4821")

        let sent = await wire.recorded
        #expect(sent.count == 1)
        #expect(sent.first?.url.path == "/dev/hevy/workouts")
    }

    @Test("A dev server that throws is indistinguishable from one that worked")
    func aThrowingServerIsSwallowed() async {
        // The whole contract in one test: forward returns, and returns
        // nothing, however badly the other end behaves.
        let wire = Wire(error: Boom())
        await client(wire: wire).forward(workoutID: "4821")

        let statuses = Wire(statuses: [503, 401])
        await client(wire: statuses).forward(workoutID: "4821")
    }

    @Test("The limit is for both calls together")
    func oneLimitForBoth() async {
        let wire = Wire(), workout = workout
        let slow = DevServerClient(
            configuration: configuration(), webhookPath: "/webhooks/hevy",
            transport: { request in
                let status = try await wire.perform(request)
                try await Task.sleep(for: request.url.path == "/webhooks/hevy" ? .seconds(600) : .milliseconds(1))
                return status
            },
            workoutSource: { _ in workout }, timeLimit: .milliseconds(300))
        let began = ContinuousClock.now
        await slow.forward(workoutID: "4821")
        #expect(ContinuousClock.now - began < .seconds(60))
    }

    @Test("A workout source that throws never reaches the network")
    func aFailedSourceSendsNothing() async {
        let wire = Wire()
        await client(wire: wire, workoutSource: { _ in throw Boom() })
            .forward(workoutID: "4821")

        let sent = await wire.recorded
        #expect(sent.isEmpty)
    }

    @Test("A base URL with a trailing slash does not produce a doubled one")
    func pathJoining() throws {
        let wire = Wire()
        let joined = client(
            wire: wire,
            configuration: configuration(base: "https://dev.example.com/", prefix: "dev/")
        )
        #expect(
            try joined.stashRequest(for: workout).url.absoluteString
                == "https://dev.example.com/dev/hevy/workouts"
        )
        #expect(
            try joined.webhookRequest(for: "4821").url.absoluteString
                == "https://dev.example.com/webhooks/hevy"
        )
    }

    @Test("A custom dev prefix is honoured, not assumed")
    func customPrefix() throws {
        let wire = Wire()
        let custom = client(
            wire: wire,
            configuration: configuration(prefix: "/internal/dev")
        )
        #expect(
            try custom.stashRequest(for: workout).url.absoluteString
                == "https://dev.example.com/internal/dev/hevy/workouts"
        )
    }

    @Test("Only a 2xx counts as delivered")
    func successRange() {
        #expect(DevServerClient.isSuccess(200))
        #expect(DevServerClient.isSuccess(204))
        #expect(!DevServerClient.isSuccess(199))
        #expect(!DevServerClient.isSuccess(302))
        #expect(!DevServerClient.isSuccess(401))
        #expect(!DevServerClient.isSuccess(500))
    }
}
