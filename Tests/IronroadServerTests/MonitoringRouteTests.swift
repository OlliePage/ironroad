import Foundation
import IronroadCore
import Hummingbird
import HummingbirdTesting
import Logging
import Testing

@testable import IronroadServer

@Suite("Monitoring report route")
struct MonitoringRouteTests {
    private static let readKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
    private static let webhookSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
    private static let instant = Date(timeIntervalSince1970: 2_000_000_000)

    private struct NoProcessor: WorkoutProcessor {
        func process(workoutID: String) async throws {}
    }

    /// Reports whatever `measurements` says, or throws `failure` when set —
    /// Decision 2's store-error path. Records every resolved user it was
    /// asked about.
    private actor RecordingMonitoringStore: MonitoringStore {
        var measurements: MonitoringMeasurements
        var failure: (any Error)?
        private(set) var users: [UserID] = []

        init(measurements: MonitoringMeasurements, failure: (any Error)? = nil) {
            self.measurements = measurements
            self.failure = failure
        }

        func measure(at now: Date, for user: UserID) async throws -> MonitoringMeasurements {
            users.append(user)
            if let failure { throw failure }
            return measurements
        }
    }

    private struct StoreFailure: Error {}

    /// A mutable "now" the test can advance between calls, safe to capture
    /// in the router's `@Sendable` clock closure.
    private final class MutableClock: @unchecked Sendable {
        private let lock = NSLock()
        private var _now: Date

        init(_ now: Date) { self._now = now }

        var now: Date {
            lock.lock()
            defer { lock.unlock() }
            return _now
        }

        func advance(by seconds: TimeInterval) {
            lock.lock()
            defer { lock.unlock() }
            _now = _now.addingTimeInterval(seconds)
        }
    }

    /// The `LogRecorder`/`CapturingLogHandler` pattern
    /// `WorkoutReconciliationTests` uses: a `LogHandler` a test can inspect
    /// afterwards, so the log cadence (Decision 4) can be pinned without a
    /// real logging backend.
    private final class LogRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var _entries: [(level: Logger.Level, message: String)] = []

        func record(level: Logger.Level, message: String) {
            lock.lock()
            defer { lock.unlock() }
            _entries.append((level, message))
        }

        var entries: [(level: Logger.Level, message: String)] {
            lock.lock()
            defer { lock.unlock() }
            return _entries
        }
    }

    private struct CapturingLogHandler: LogHandler {
        let recorder: LogRecorder
        var metadata: Logger.Metadata = [:]
        var logLevel: Logger.Level = .trace

        subscript(metadataKey key: String) -> Logger.Metadata.Value? {
            get { metadata[key] }
            set { metadata[key] = newValue }
        }

        func log(
            level: Logger.Level,
            message: Logger.Message,
            metadata: Logger.Metadata?,
            source: String,
            file: String,
            function: String,
            line: UInt
        ) {
            let signals = metadata?["signals"].map { ": \($0)" } ?? ""
            recorder.record(level: level, message: message.description + signals)
        }
    }

    private func makeCapturingLogger(_ recorder: LogRecorder) -> Logger {
        Logger(label: "test.monitoring.capturing") { _ in CapturingLogHandler(recorder: recorder) }
    }

    /// Every measurement at its most innocuous — the same base
    /// `MonitoringEvaluatorTests` uses, so a route test that does not care
    /// about one particular signal need not restate every field.
    private static let allOK = MonitoringMeasurements(
        lastIngestClaimAt: instant,
        failedIngests: 0,
        staleInFlight: 0,
        overdueEnergy: 0,
        reconciliationLastPassAt: instant,
        reconciliationIntervalSeconds: 21_600,
        unscoredWorkouts: 0,
        deadLetterPushes: 0,
        filesystemUsePercent: 10,
        archiveCount: 0
    )

    private func makeApplication(
        monitoring: (any MonitoringStore)?,
        monitoringThresholds: MonitoringThresholds = .default,
        now: @escaping @Sendable () -> Date = { instant },
        logger: Logger = Logger(label: "test.monitoring")
    ) -> some ApplicationProtocol {
        let ingest = WebhookIngestService(
            authenticator: WebhookAuthenticator(expectedHeader: Self.webhookSecret),
            ledger: InMemoryIngestLedger(),
            processor: NoProcessor(),
            archive: InMemoryRawBodyArchive(),
            runner: ImmediateBackgroundRunner()
        )
        return Application(router: WebhookRouter.build(
            ingest: ingest,
            webhookPath: "/webhooks/hevy",
            xpStore: InMemorySkillXPStore(),
            readAPIKey: Self.readKey,
            monitoring: monitoring.map {
                MonitoringReportBuilder(store: $0, thresholds: monitoringThresholds, logger: logger)
            },
            now: now,
            logger: logger
        ))
    }

    @Test("An ok report is served to the read key, decodes, is read for the resolved account, and answers 200")
    func servesOKReport() async throws {
        let store = RecordingMonitoringStore(measurements: Self.allOK)
        try await makeApplication(monitoring: store).test(.router) { client in
            let response = try await client.execute(
                uri: "/health/report",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .ok)
            #expect(response.headers[.contentType] == "application/json")
            #expect(response.headers[.cacheControl] == "no-store")
            let payload = try APIJSONCoding.decode(
                MonitoringReportPayload.self, from: Data(buffer: response.body)
            )
            #expect(payload.status == .ok)
            #expect(payload.checkedAt == Self.instant)
            #expect(payload.signals.count == MonitoringSignalID.allCases.count)
        }
        #expect(await store.users == [.owner])
    }

    @Test("Without the read key, the report is refused with 401 and never cached")
    func requiresTheReadKey() async throws {
        let store = RecordingMonitoringStore(measurements: Self.allOK)
        try await makeApplication(monitoring: store).test(.router) { client in
            let missing = try await client.execute(uri: "/health/report", method: .get)
            #expect(missing.status == .unauthorized)
            #expect(missing.headers[.cacheControl] == "no-store")

            let wrong = try await client.execute(
                uri: "/health/report",
                method: .get,
                headers: [.authorization: "read-key-0000000000000000000000000000000"]
            )
            #expect(wrong.status == .unauthorized)
        }
        #expect(await store.users.isEmpty)
    }

    @Test("Energy warning and critical signals survive the HTTP report with the correct status")
    func energySignalsReachMonitor() async throws {
        // Five provisional scores a few days from the iPhone warn; the same
        // five with no reading for a fortnight are critical.
        for (days, count): (Double, Int) in [(3, 1), (5, 5), (14, 5)] {
            var measurements = Self.allOK
            measurements.energyRecentScoredWorkouts = 1
            measurements.energySnapshotAsOf = Self.instant.addingTimeInterval(-days * 86_400)
            measurements.energyProvisionalScores = count
            let store = RecordingMonitoringStore(measurements: measurements)
            try await makeApplication(monitoring: store).test(.router) { client in
                let response = try await client.execute(uri: "/health/report", method: .get,
                    headers: [.authorization: Self.readKey])
                #expect(response.status == (days == 14 ? .serviceUnavailable : .ok))
                let payload = try APIJSONCoding.decode(MonitoringReportPayload.self, from: Data(buffer: response.body))
                #expect(payload.status == (days == 14 ? .critical : .warn))
                #expect(payload.signals.first { $0.id == .energySnapshotStale }?.status == (days == 14 ? .critical : .warn))
                #expect(payload.signals.first { $0.id == .energyProvisionalScores }?.status == (days == 14 ? .critical : .warn))
                #expect(payload.signals.first { $0.id == .energyProvisionalScores }?.value == Double(count))
                #expect(response.headers[.cacheControl] == "no-store")
            }
        }
        var missing = Self.allOK
        missing.energyRecentScoredWorkouts = 1
        let store = RecordingMonitoringStore(measurements: missing)
        try await makeApplication(monitoring: store).test(.router) { client in
            let response = try await client.execute(uri: "/health/report", method: .get,
                headers: [.authorization: Self.readKey])
            #expect(response.status == .serviceUnavailable)
            let payload = try APIJSONCoding.decode(MonitoringReportPayload.self, from: Data(buffer: response.body))
            #expect(payload.signals.first { $0.id == .energySnapshotStale }?.note?.lowercased().contains("missing") == true)
        }
    }

    @Test("A router without the store answers 503 monitoring_unavailable")
    func unavailableWhenNoStore() async throws {
        try await makeApplication(monitoring: nil).test(.router) { client in
            let response = try await client.execute(
                uri: "/health/report",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
            #expect(response.headers[.cacheControl] == "no-store")
            let body = String(decoding: response.body.readableBytesView, as: UTF8.self)
            #expect(body.contains("monitoring_unavailable"))
        }
    }

    @Test("A critical signal answers 503 with the full report body, never a bare error envelope")
    func criticalAnswers503WithFullReport() async throws {
        var measurements = Self.allOK
        measurements.failedIngests = 999
        let store = RecordingMonitoringStore(measurements: measurements)
        try await makeApplication(monitoring: store).test(.router) { client in
            let response = try await client.execute(
                uri: "/health/report",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
            let payload = try APIJSONCoding.decode(
                MonitoringReportPayload.self, from: Data(buffer: response.body)
            )
            #expect(payload.status == .critical)
            #expect(payload.signals.first { $0.id == .failedIngests }?.status == .critical)
        }
    }

    @Test("A store error never crashes the route: it answers 503 with every signal critical and the error's kind noted")
    func storeErrorReportsCriticalNeverCrashes() async throws {
        let store = RecordingMonitoringStore(measurements: Self.allOK, failure: StoreFailure())
        try await makeApplication(monitoring: store).test(.router) { client in
            let response = try await client.execute(
                uri: "/health/report",
                method: .get,
                headers: [.authorization: Self.readKey]
            )
            #expect(response.status == .serviceUnavailable)
            let payload = try APIJSONCoding.decode(
                MonitoringReportPayload.self, from: Data(buffer: response.body)
            )
            #expect(payload.status == .critical)
            #expect(payload.signals.count == MonitoringSignalID.allCases.count)
            for signal in payload.signals {
                #expect(signal.status == .critical)
                #expect(signal.note?.contains("StoreFailure") == true)
            }
        }
    }

    @Test("ok logs nothing")
    func okLogsNothing() async throws {
        let recorder = LogRecorder()
        let store = RecordingMonitoringStore(measurements: Self.allOK)
        try await makeApplication(monitoring: store, logger: makeCapturingLogger(recorder))
            .test(.router) { client in
                _ = try await client.execute(
                    uri: "/health/report", method: .get,
                    headers: [.authorization: Self.readKey]
                )
            }
        #expect(recorder.entries.isEmpty)
    }

    @Test("warn logs once per signal per warnLogIntervalSeconds, at warning level")
    func warnLogsOncePerInterval() async throws {
        var measurements = Self.allOK
        measurements.deadLetterPushes = 1 // warn at the default threshold of 1
        let store = RecordingMonitoringStore(measurements: measurements)
        let recorder = LogRecorder()
        let clock = MutableClock(Self.instant)
        let thresholds = MonitoringThresholds(warnLogIntervalSeconds: 100)
        let application = makeApplication(
            monitoring: store,
            monitoringThresholds: thresholds,
            now: { clock.now },
            logger: makeCapturingLogger(recorder)
        )

        try await application.test(.router) { client in
            func call() async throws {
                _ = try await client.execute(
                    uri: "/health/report", method: .get,
                    headers: [.authorization: Self.readKey]
                )
            }

            try await call() // logs (first time this signal is seen)
            clock.advance(by: 50)
            try await call() // too soon — within the interval, no new log
            clock.advance(by: 50)
            try await call() // exactly at the interval — logs again

            let warnings = recorder.entries.filter { $0.level == .warning }
            #expect(warnings.count == 2)
            #expect(warnings.allSatisfy { $0.message.contains("deadLetterPushes") })
        }
    }

    @Test("critical logs on every call, never throttled, at error level, naming every critical signal")
    func criticalLogsEveryCallUnthrottled() async throws {
        var measurements = Self.allOK
        measurements.failedIngests = 999
        measurements.archiveCount = 6_000
        let store = RecordingMonitoringStore(measurements: measurements)
        let recorder = LogRecorder()
        let application = makeApplication(
            monitoring: store, now: { Self.instant }, logger: makeCapturingLogger(recorder)
        )

        try await application.test(.router) { client in
            func call() async throws {
                _ = try await client.execute(
                    uri: "/health/report", method: .get,
                    headers: [.authorization: Self.readKey]
                )
            }

            try await call()
            try await call()

            let errors = recorder.entries.filter { $0.level == .error }
            #expect(errors.count == 2, "critical logs every call, never throttled")
            for entry in errors {
                #expect(entry.message.contains("archiveCount"))
                #expect(entry.message.contains("failedIngests"))
            }
        }
    }
}
