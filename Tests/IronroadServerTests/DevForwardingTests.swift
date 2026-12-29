import Foundation
import HevyKit
import Logging
import Testing

@testable import IronroadServer

/// The dev server is the least important thing production does, and the
/// tests that matter are the ones proving it cannot become important:
/// a forward happens only after a workout is safely scored, and a dev
/// server that throws or hangs is indistinguishable from one that worked.
@Suite("Dev forwarding")
struct DevForwardingTests {

    // MARK: Configuration

    @Test("Both values are required; either alone is dead configuration")
    func requiresBoth() {
        #expect(DevServerConfiguration.fromEnvironment([:]) == nil)
        #expect(DevServerConfiguration.fromEnvironment([
            "DEV_SERVER_URL": "https://dev.example.com"
        ]) == nil)
        #expect(DevServerConfiguration.fromEnvironment([
            "DEV_SERVER_KEY": "k"
        ]) == nil)
    }

    @Test("Plain HTTP is refused: it would carry a workout and a key in clear")
    func refusesPlainHTTP() {
        #expect(DevServerConfiguration.fromEnvironment([
            "DEV_SERVER_URL": "http://dev.example.com",
            "DEV_SERVER_KEY": "k"
        ]) == nil)
    }

    @Test("A configured pair is read, with the dev prefix defaulted")
    func readsThePair() throws {
        let config = try #require(DevServerConfiguration.fromEnvironment([
            "DEV_SERVER_URL": "https://dev.example.com",
            "DEV_SERVER_KEY": "k"
        ]))
        #expect(config.baseURL.host == "dev.example.com")
        #expect(config.devKey == "k")
        #expect(config.devPathPrefix == "/dev")
    }

    @Test("An empty prefix falls back rather than producing //hevy/workouts")
    func emptyPrefixFallsBack() throws {
        let config = try #require(DevServerConfiguration.fromEnvironment([
            "DEV_SERVER_URL": "https://dev.example.com",
            "DEV_SERVER_KEY": "k",
            "DEV_SERVER_PREFIX": "   "
        ]))
        #expect(config.devPathPrefix == "/dev")
    }

    @Test("Nothing set is off, and nothing is said", arguments: [[:], ["DEV_SERVER_URL": " ", "DEV_SERVER_KEY": "\n"]] as [[String: String]])
    func offByDefault(environment: [String: String]) {
        let logs = LogCapture()
        #expect(DevServerConfiguration.atBoot(environment, logger: logs.logger) == nil)
        #expect(logs.lines.isEmpty)
    }

    @Test("Half a pair, or a mangled one, is off with one warning that repeats neither value", arguments: [
        ["DEV_SERVER_URL": "https://dev.example.com"], ["DEV_SERVER_KEY": "made-up-key"],
        ["DEV_SERVER_URL": "http://dev.example.com", "DEV_SERVER_KEY": "made-up-key"],
        ["DEV_SERVER_URL": "dev.example.com", "DEV_SERVER_KEY": "made-up-key"],
        ["DEV_SERVER_URL": "https://made-up-key@dev.example.com", "DEV_SERVER_KEY": "made-up-key"],
        ["DEV_SERVER_URL": "https://dev.example.com/?key=made-up-key", "DEV_SERVER_KEY": "made-up-key"],
        ["DEV_SERVER_URL": "https://dev.example.com:99999", "DEV_SERVER_KEY": "made-up-key"],
        ["DEV_SERVER_URL": "https://dev.example.com", "DEV_SERVER_KEY": "made-up\r\nkey"]
    ] as [[String: String]])
    func mangledIsOffAndSaysSo(environment: [String: String]) throws {
        let logs = LogCapture()
        #expect(DevServerConfiguration.atBoot(environment, logger: logs.logger) == nil)
        #expect(logs.lines.count == 1)
        let line = try #require(logs.lines.first)
        #expect(line.hasPrefix("warning") && line.contains("DEV_SERVER_URL") && line.contains("DEV_SERVER_KEY"))
        #expect(!line.contains("made-up") && !line.contains("example.com"))
    }

    // MARK: The hand-off

    private static func workout(_ id: String, title: String = "Push day") -> HevyWorkout {
        HevyWorkout(id: id, title: title, startTime: "2026-09-06T18:00:00Z", exercises: [])
    }

    @Test("Only a workout that is being scored is held, and it is given away once")
    func heldOnce() async throws {
        let handOff = WorkoutHandOff()
        let fetch = handOff.keeping { Self.workout($0) }
        // A changed workout is scored again through this fetch, and never forwarded.
        _ = try await fetch("changed")
        #expect(await handOff.count == 0)

        await handOff.begin("4821")
        _ = try await fetch("4821")
        await handOff.end("4821")
        #expect(try await handOff.take("4821").id == "4821")
        await #expect(throws: WorkoutHandOff.NotHeld.self) { try await handOff.take("4821") }
    }

    @Test("Past the limit the oldest is let go")
    func bounded() async throws {
        let handOff = WorkoutHandOff(), last = WorkoutHandOff.limit
        let fetch = handOff.keeping { Self.workout($0) }
        for index in 0...last {
            await handOff.begin("\(index)")
            _ = try await fetch("\(index)")
            await handOff.end("\(index)")
        }
        #expect(await handOff.count == last)
        await #expect(throws: WorkoutHandOff.NotHeld.self) { try await handOff.take("0") }
        #expect(try await handOff.take("\(last)").id == "\(last)")
    }

    // MARK: The invariant that matters

    private struct Boom: Error {}

    /// Counts the calls to Hevy, and fails on the workout called "broken".
    private actor Hevy {
        private(set) var calls: [String] = []
        func workout(_ id: String) -> HevyWorkout {
            calls.append(id)
            return DevForwardingTests.workout(id)
        }
    }

    private struct Scorer: WorkoutProcessor {
        let fetch: WorkoutHandOff.Fetch
        func process(workoutID: String) async throws {
            _ = try await fetch(workoutID)
            if workoutID == "broken" { throw Boom() }
        }
    }

    /// The dev server's end. `rows` is what the ledger said at each call.
    private actor DevEnd {
        private(set) var paths: [String] = []
        private(set) var rows: [IngestStatus?] = []
        func called(_ request: DevServerClient.Request, row: IngestStatus?) {
            paths.append(request.url.path)
            rows.append(row)
        }
    }

    private let secret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"

    private func ingest(
        hevy: Hevy, ledger: InMemoryIngestLedger, runner: any BackgroundRunner, timeLimit: Duration = .seconds(5),
        logger: Logger = Logger(label: "test.dev"), transport: @escaping DevServerClient.Transport
    ) -> WebhookIngestService {
        let handOff = WorkoutHandOff()
        let configuration = DevServerConfiguration(baseURL: URL(string: "https://dev.example.com")!, devKey: "made-up-key")
        return WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: secret), ledger: ledger,
            processor: HandingOffProcessor(processor: Scorer(fetch: handOff.keeping { await hevy.workout($0) }), handOff: handOff),
            archive: InMemoryRawBodyArchive(), runner: runner,
            dev: DevServerClient(configuration: configuration, webhookPath: "/webhooks/hevy", transport: transport,
                                 workoutSource: { try await handOff.take($0) }, timeLimit: timeLimit, logger: logger),
            logger: logger)
    }

    private func deliver(_ id: String, to service: WebhookIngestService) async -> WebhookIngestService.Outcome {
        await service.receive(authorizationHeader: secret, body: Data(#"{"workoutId":"\#(id)"}"#.utf8))
    }

    @Test("A scored workout is copied after its ledger row is complete, from the one body that Hevy sent")
    func afterTheLedger() async throws {
        let hevy = Hevy(), ledger = InMemoryIngestLedger(), dev = DevEnd()
        let service = ingest(hevy: hevy, ledger: ledger, runner: ImmediateBackgroundRunner()) { request in
            await dev.called(request, row: try await ledger.status(workoutID: "4821"))
            return 200
        }
        #expect(await deliver("4821", to: service) == .accepted(workoutID: "4821"))
        #expect(await dev.paths == ["/dev/hevy/workouts", "/webhooks/hevy"])
        #expect(await dev.rows.allSatisfy { if case .completed = $0 { true } else { false } })
        #expect(await hevy.calls == ["4821"])
        // Hevy sends some twice.
        #expect(await deliver("4821", to: service) == .duplicate(workoutID: "4821"))
        #expect(await dev.paths.count == 2)
    }

    @Test("A workout that could not be scored is not copied")
    func notWhenItFailed() async throws {
        let hevy = Hevy(), ledger = InMemoryIngestLedger(), dev = DevEnd()
        let service = ingest(hevy: hevy, ledger: ledger, runner: ImmediateBackgroundRunner()) { request in
            await dev.called(request, row: nil)
            return 200
        }
        _ = await deliver("broken", to: service)
        guard case .failed = try await ledger.status(workoutID: "broken") else {
            Issue.record("the row should say that it failed")
            return
        }
        #expect(await dev.paths.isEmpty)
    }

    enum Fault: CaseIterable { case hangs, refuses, throwsItsKey }

    @Test("A dev server that hangs, refuses or fails changes nothing here, and cannot hold up a shutdown past its limit", arguments: Fault.allCases)
    func noFaultReachesProduction(fault: Fault) async throws {
        let hevy = Hevy(), ledger = InMemoryIngestLedger(), runner = DetachedBackgroundRunner(), logs = LogCapture()
        let service = ingest(hevy: hevy, ledger: ledger, runner: runner, timeLimit: .milliseconds(200), logger: logs.logger) { request in
            switch fault {
            case .hangs: try await Task.sleep(for: .seconds(600))
            case .refuses: return 401
            // As an HTTP client does with a header it will not send.
            case .throwsItsKey: throw InvalidHeader(value: request.authorization)
            }
            return 200
        }
        #expect(await deliver("4821", to: service) == .accepted(workoutID: "4821"))
        // What `ironroad-server` waits for when it is told to stop.
        #expect(await runner.drain(timeout: .seconds(60)))
        guard case .completed = try await ledger.status(workoutID: "4821") else {
            Issue.record("the row should say that it is complete")
            return
        }
        #expect(logs.lines.filter { $0.hasPrefix("warning") }.count == 1)
        #expect(!logs.lines.contains { $0.contains("made-up-key") || $0.contains("Push day") })
    }

    private struct InvalidHeader: Error { let value: String }
}
