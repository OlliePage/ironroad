import Foundation
import IronroadCore
import Logging
import Testing

@testable import IronroadServer

/// Made up, and still never to be repeated by anything under test.
private let address = "https://ping.example.com/made-up-check"

/// Everything a test logged, metadata and errors included, so a secret has
/// nowhere to hide. Not private: `ServerCompositionTests` uses it too.
final class LogCapture: LogHandler, @unchecked Sendable {
    private let lock = NSLock()
    private var captured: [String] = []
    var metadata: Logger.Metadata = [:]
    var logLevel: Logger.Level = .trace

    var logger: Logger { Logger(label: "test.log-capture") { _ in self } }
    var lines: [String] { lock.withLock { captured } }

    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }

    func log(event: LogEvent) {
        let error = event.error.map { " \($0)" } ?? ""
        lock.withLock { captured.append("\(event.level): \(event.message) \(event.metadata ?? [:])\(error)") }
    }
}

@Suite("Health heartbeat")
struct HealthHeartbeatServiceTests {
    /// Stands in for the clock, the store and the outside service. Each sleep
    /// moves the clock on by what was asked for; the one after the last
    /// permitted ends the run.
    private final class Probe: MonitoringStore, @unchecked Sendable {
        enum Event: Equatable { case slept(Duration), measured(at: Date), sent }
        struct Finished: Error {}
        struct StoreFailure: Error {}

        static let start = Date(timeIntervalSince1970: 2_000_000_000)

        private let lock = NSLock()
        private let permittedSleeps: Int
        private let measurements: MonitoringMeasurements?
        private var clock = Probe.start
        private var recorded: [Event] = []

        /// Nil measurements are a store that cannot answer.
        init(permittedSleeps: Int, measurements: MonitoringMeasurements? = MonitoringMeasurements()) {
            self.permittedSleeps = permittedSleeps
            self.measurements = measurements
        }

        var now: Date { lock.withLock { clock } }
        var events: [Event] { lock.withLock { recorded } }
        var sends: Int { events.count { $0 == .sent } }

        func sleep(for duration: Duration) throws {
            try lock.withLock {
                recorded.append(.slept(duration))
                clock.addTimeInterval(TimeInterval(duration.components.seconds))
                let sleeps = recorded.count { if case .slept = $0 { true } else { false } }
                if sleeps > permittedSleeps { throw Finished() }
            }
        }

        func measure(at now: Date, for user: UserID) async throws -> MonitoringMeasurements {
            lock.withLock { recorded.append(.measured(at: now)) }
            guard let measurements else { throw StoreFailure() }
            return measurements
        }

        func send() { lock.withLock { recorded.append(.sent) } }
    }

    /// What a real client's error looks like: it can describe where it was going.
    private struct ConnectionFailure: LocalizedError, CustomStringConvertible {
        var description: String { "could not connect to \(address)" }
        var errorDescription: String? { description }
    }

    private func makeService(
        _ probe: Probe,
        thresholds: MonitoringThresholds = .default,
        logger: Logger = Logger(label: "test.heartbeat"),
        answer: @escaping @Sendable () async throws -> Int = { 200 }
    ) -> HealthHeartbeatService {
        HealthHeartbeatService(
            monitoring: MonitoringReportBuilder(store: probe, thresholds: thresholds, logger: logger),
            user: .owner,
            send: {
                let status = try await answer()
                probe.send()
                return status
            },
            now: { probe.now },
            sleep: { try probe.sleep(for: $0) },
            logger: logger
        )
    }

    @Test("It sends while the report is ok or a warning, and says nothing while it is critical",
          arguments: [(0, 1), (1, 1), (5, 0)])
    func sendsUnlessCritical(deadLetterPushes: Int, sends: Int) async {
        let probe = Probe(
            permittedSleeps: 1, measurements: MonitoringMeasurements(deadLetterPushes: deadLetterPushes)
        )
        await #expect(throws: Probe.Finished.self) { try await makeService(probe).run() }
        #expect(probe.sends == sends)
    }

    @Test("Nothing is measured or sent in the first five minutes, then once every five")
    func waitsBeforeTheFirst() async {
        let restarting = Probe(permittedSleeps: 0)
        await #expect(throws: Probe.Finished.self) { try await makeService(restarting).run() }
        #expect(restarting.events == [.slept(.seconds(300))])

        let steady = Probe(permittedSleeps: 2)
        await #expect(throws: Probe.Finished.self) { try await makeService(steady).run() }
        #expect(steady.events == [
            .slept(.seconds(300)), .measured(at: Probe.start.addingTimeInterval(300)), .sent,
            .slept(.seconds(300)), .measured(at: Probe.start.addingTimeInterval(600)), .sent,
            .slept(.seconds(300))
        ])
    }

    @Test("A store that cannot answer sends nothing, and is asked again next time")
    func storeFaultSendsNothing() async {
        let probe = Probe(permittedSleeps: 2, measurements: nil)
        await #expect(throws: Probe.Finished.self) { try await makeService(probe).run() }
        #expect(probe.sends == 0)
        #expect(probe.events.count == 5)
    }

    private enum Trouble: CaseIterable { case refused, unreachable, strayCancellation, slow }

    @Test("A send that fails or takes its time never ends the loop", arguments: Trouble.allCases)
    private func troubleNeverEndsTheLoop(trouble: Trouble) async {
        let probe = Probe(permittedSleeps: 3)
        let service = makeService(probe) {
            switch trouble {
            case .refused: return 500
            case .unreachable: throw ConnectionFailure()
            case .strayCancellation: throw CancellationError()
            case .slow:
                try await Task.sleep(for: .milliseconds(20))
                return 200
            }
        }
        await #expect(throws: Probe.Finished.self) { try await service.run() }
        let looks = probe.events.count { if case .measured = $0 { true } else { false } }
        #expect(looks == 3)
    }

    @Test("A send that keeps failing is logged once per warnLogIntervalSeconds", arguments: [(1, 1), (3, 1), (4, 2)])
    func failureIsLoggedOncePerInterval(sends: Int, expected: Int) async {
        let logs = LogCapture()
        let probe = Probe(permittedSleeps: sends)
        // Failures at 300, 600, 900 and 1,200 seconds: the fourth is due again.
        let service = makeService(
            probe, thresholds: MonitoringThresholds(warnLogIntervalSeconds: 900), logger: logs.logger
        ) { throw ConnectionFailure() }
        await #expect(throws: Probe.Finished.self) { try await service.run() }
        #expect(logs.lines.count == expected)
        #expect(logs.lines.allSatisfy { $0.hasPrefix("warning") })
    }

    @Test("The log says what kind of failure it was and never where the address points")
    func theAddressIsNeverLogged() async {
        let answers: [(answer: @Sendable () async throws -> Int, reason: String)] = [
            ({ throw ConnectionFailure() }, "ConnectionFailure"), ({ 404 }, "404")
        ]
        for (answer, reason) in answers {
            let logs = LogCapture()
            let probe = Probe(permittedSleeps: 1)
            let service = makeService(probe, logger: logs.logger, answer: answer)
            await #expect(throws: Probe.Finished.self) { try await service.run() }
            #expect(logs.lines.count == 1)
            #expect(logs.lines.allSatisfy { $0.contains(reason) })
            #expect(!logs.lines.contains { $0.contains("example.com") || $0.contains("made-up-check") })
        }
    }

    @Test("A shutdown while waiting, or halfway through a send, ends the service cleanly and logs nothing",
          arguments: [true, false])
    func shutdownEndsItCleanly(whileSending: Bool) async throws {
        let logs = LogCapture()
        let (reached, signal) = AsyncStream.makeStream(of: Void.self)
        @Sendable func hold() async throws {
            signal.yield()
            try await Task.sleep(for: .seconds(3_600))
        }
        let service = HealthHeartbeatService(
            monitoring: MonitoringReportBuilder(store: Probe(permittedSleeps: 0), logger: logs.logger),
            user: .owner,
            // The real client reports a cancelled call as an error of its own.
            send: {
                do { try await hold() } catch { throw ConnectionFailure() }
                return 200
            },
            now: { Probe.start },
            sleep: { _ in
                try Task.checkCancellation()
                if !whileSending { try await hold() }
            },
            logger: logs.logger
        )
        let run = Task { try await service.run() }
        for await _ in reached { break }
        run.cancel()
        try await run.value
        #expect(logs.lines.isEmpty)
    }
}

@Suite("Health heartbeat address")
struct HealthHeartbeatAddressTests {
    @Test("No address, or a blank one, is off and nothing is said", arguments: [nil, "", " \n"] as [String?])
    func unsetIsOff(value: String?) {
        let logs = LogCapture()
        #expect(ServerConfiguration.healthHeartbeatURL(["HEALTH_HEARTBEAT_URL": value].compactMapValues { $0 },
                                                       logger: logs.logger) == nil)
        #expect(logs.lines.isEmpty)
    }

    @Test("An https address is used as given, without the line break a paste can add",
          arguments: [address, "https://ping.example.com:65535/made-up-check"])
    func goodAddress(value: String) {
        let logs = LogCapture()
        let url = ServerConfiguration.healthHeartbeatURL(
            ["HEALTH_HEARTBEAT_URL": " \(value)\n"], logger: logs.logger
        )
        #expect(url?.absoluteString == value)
        #expect(logs.lines.isEmpty)
    }

    @Test("Anything else is off with one error, which names the setting and never repeats it", arguments: [
        "http://ping.example.com/made-up-check", "ping.example.com/made-up-check", "https://",
        "https:///made-up-check", "https://ping.example.com/made up check",
        "\"https://ping.example.com/made-up-check\"", "HEALTH_HEARTBEAT_URL=https://ping.example.com/made-up-check",
        // Calling a numeric host with an impossible port, or an empty one, would crash the server.
        "https://127.0.0.1:99999/made-up-check", "https://[::1]:99999/made-up-check", "https://[]/made-up-check",
        "https://ping.example.com:0/made-up-check", "https://%5B/made-up-check", "https://%5B%5D/made-up-check"
    ])
    func malformedIsOffAndSaysSo(value: String) throws {
        let logs = LogCapture()
        #expect(ServerConfiguration.healthHeartbeatURL(["HEALTH_HEARTBEAT_URL": value], logger: logs.logger) == nil)
        #expect(logs.lines.count == 1)
        let line = try #require(logs.lines.first)
        #expect(line.hasPrefix("error") && line.contains("HEALTH_HEARTBEAT_URL"))
        #expect(!line.contains(value) && !line.contains("example.com") && !line.contains("made"))
    }

    /// Read off disk because the client is in the executable, which no test
    /// can import.
    @Test("The call never follows a redirect, which would make a wrong address look like a call that got through")
    func redirectsAreNotFollowed() throws {
        let entrypoint = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("game/sources/ironroad-server/Entrypoint.swift")
        let source = try String(contentsOf: entrypoint, encoding: .utf8)
        #expect(source.contains("redirectConfiguration: .disallow"))
    }
}
