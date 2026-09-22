import Foundation
import IronroadCore
import Testing
@testable import Ironroad

/// Scripted Health: hands the store whatever mindful sessions a test queues,
/// and counts what the store asked for. Mirrors `FakeCardioHealth` in
/// `CardioAwardStoreTests.swift`.
@MainActor
private final class FakeMindfulHealth: MindfulHealthReading {
    var isHealthDataAvailable = true
    var changeHandler: (() async -> Void)?
    var authorizationRequests = 0
    var changeReads = 0
    var queued: [PrayerCredit.Session] = []

    func requestReadAuthorization() async throws { authorizationRequests += 1 }
    func startObserving() async {}
    func stopObserving() async {}

    func changes(after anchorData: Data?, since activationAt: Date) async throws
        -> HealthKitMindfulChanges
    {
        changeReads += 1
        let delivered = queued
        queued = []
        return HealthKitMindfulChanges(
            added: delivered,
            deletedSampleIDs: [],
            anchorData: Data([UInt8(truncatingIfNeeded: changeReads)])
        )
    }
}

/// Scripts the sleep-overlap answer `PrayerAwardStore` asks for, standing in
/// for `HealthKitSleepClient.shared.asleepIntervals(overlapping:)` gated on
/// `HealthKitSleepClient.isRecoveryEnabledInPreferences` (Assumption A3).
/// `recoveryEnabled` mirrors that preference; while it is false, no overlap
/// is ever reported, exactly as the store's real default closure behaves.
/// `@unchecked Sendable` with a lock, like `SubmissionLog` and `Clock`
/// below: `PrayerAwardStore.SleepIntervalReader` is a `@Sendable` closure
/// type, so whatever it captures must be too.
private final class SleepScript: @unchecked Sendable {
    private let lock = NSLock()
    private var storedRecoveryEnabled = false
    private var storedAsleep: [DateInterval] = []
    private var storedReads = 0

    var recoveryEnabled: Bool {
        get { lock.lock(); defer { lock.unlock() }; return storedRecoveryEnabled }
        set { lock.lock(); defer { lock.unlock() }; storedRecoveryEnabled = newValue }
    }
    var asleep: [DateInterval] {
        get { lock.lock(); defer { lock.unlock() }; return storedAsleep }
        set { lock.lock(); defer { lock.unlock() }; storedAsleep = newValue }
    }
    var reads: Int {
        lock.lock(); defer { lock.unlock() }
        return storedReads
    }

    func read(_ interval: DateInterval) -> [DateInterval] {
        lock.lock()
        storedReads += 1
        let enabled = storedRecoveryEnabled
        let samples = storedAsleep
        lock.unlock()
        guard enabled else { return [] }
        return samples.compactMap { candidate in
            let start = max(candidate.start, interval.start)
            let end = min(candidate.end, interval.end)
            guard end > start else { return nil }
            return DateInterval(start: start, end: end)
        }
    }
}

/// Records every body the store posts, and can fail the next post. Mirrors
/// `SubmissionLog` in `CardioAwardStoreTests.swift`.
private final class SubmissionLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storedBodies: [Data] = []
    private var storedFailure: SkillsAPIError?

    var bodies: [Data] {
        lock.lock(); defer { lock.unlock() }
        return storedBodies
    }

    func fail(with error: SkillsAPIError?) {
        lock.lock(); defer { lock.unlock() }
        storedFailure = error
    }

    func submit(_ body: Data) throws -> DerivedAwardReceiptPayload {
        lock.lock(); defer { lock.unlock() }
        storedBodies.append(body)
        if let failure = storedFailure { throw failure }
        let request = try APIJSONCoding.decode(DerivedAwardRequest.self, from: body)
        return DerivedAwardReceiptPayload(
            awardID: request.awardID, source: request.source, skill: request.skill,
            xp: request.xp, occurredAt: request.occurredAt,
            formulaVersion: request.formulaVersion, duplicate: false,
            skillAfter: SkillPayload(
                skill: request.skill.rawValue, displayName: request.skill.displayName,
                level: 2, earnedXP: request.xp, grantedXP: 0, totalXP: request.xp,
                xpToNextLevel: 100, progress: 0.5
            )
        )
    }
}

/// A wall clock the test moves, at second granularity so a session's end can
/// be placed just after `activationAt` without waiting a whole hour.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant: Date
    init(_ instant: Date) { self.instant = instant }
    var now: Date {
        lock.lock(); defer { lock.unlock() }
        return instant
    }
    func advance(seconds: Double) {
        lock.lock(); defer { lock.unlock() }
        instant = instant.addingTimeInterval(seconds)
    }
}

@MainActor
private func configuredSettings() -> ConnectionSettings {
    let settings = ConnectionSettings.preview()
    settings.serverURLString = "https://example.test"
    settings.readKey = "read-key"
    settings.appWriteKey = "write-key"
    return settings
}

private func mindfulSession(
    id: String = UUID().uuidString.lowercased(),
    endingAt end: Date,
    minutes: Double
) -> PrayerCredit.Session {
    PrayerCredit.Session(id: id, start: end.addingTimeInterval(-minutes * 60), end: end)
}

@MainActor
private struct Harness {
    let directory: URL
    let health: FakeMindfulHealth
    let sleep: SleepScript
    let submissions: SubmissionLog
    let clock: Clock
    let store: PrayerAwardStore

    init() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let health = FakeMindfulHealth()
        let sleep = SleepScript()
        let submissions = SubmissionLog()
        let clock = Clock(Date(timeIntervalSince1970: 1_789_403_760)) // 2026-09-14T16:36:00Z
        self.directory = directory
        self.health = health
        self.sleep = sleep
        self.submissions = submissions
        self.clock = clock
        store = PrayerAwardStore(
            settings: configuredSettings(),
            persistence: PrayerAwardPersistence(rootOverride: directory),
            healthKit: health,
            readSleepIntervals: { interval in sleep.read(interval) },
            submitAward: { _, _, _, body in try submissions.submit(body) },
            now: { clock.now }
        )
    }

    func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Starts and enables the store (activationAt becomes the clock's
    /// current instant), then moves the clock forward a little so a session
    /// queued afterwards ends strictly after activationAt.
    func enable() async {
        await store.start()
        await store.enable()
        clock.advance(seconds: 1)
    }
}

@Suite("Prayer award store")
@MainActor
struct PrayerAwardStoreTests {

    @Test("A store that is off never reads Health")
    func disabledStoreNeverReadsHealth() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [mindfulSession(endingAt: harness.clock.now, minutes: 10)]
        await harness.store.start()
        await harness.store.refresh()
        #expect(harness.health.changeReads == 0)
        #expect(harness.submissions.bodies.isEmpty)
        #expect(!harness.store.isEnabled)
    }

    @Test("A 10-minute session pays 1,360 base XP")
    func tenMinuteSessionPays1360() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        harness.health.queued = [mindfulSession(endingAt: harness.clock.now, minutes: 10)]
        await harness.store.refresh()

        #expect(harness.health.authorizationRequests == 1)
        #expect(harness.store.isEnabled)
        let bodies = harness.submissions.bodies
        #expect(bodies.count == 1)
        let request = try APIJSONCoding.decode(DerivedAwardRequest.self, from: try #require(bodies.first))
        #expect(DerivedAwards.isDerivedAwardID(request.awardID))
        #expect(request.source == "healthkit.mindful-minutes")
        #expect(request.skill == .prayer)
        #expect(request.xp == 1_360)
        #expect(request.formulaVersion == ScoringVersion.current.id)
        #expect(harness.store.lastAward?.xp == 1_360)
        #expect(harness.store.lastAward?.sessionMinutes == 10)
        #expect(harness.store.lastAward?.creditedMinutes == 10)
        #expect(harness.store.awardRevision == 1)
    }

    @Test("Two sessions crossing 60 pay 8,160 then 680")
    func twoSessionsCrossing60() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()

        harness.health.queued = [mindfulSession(id: "s1", endingAt: harness.clock.now, minutes: 60)]
        await harness.store.refresh()
        let first = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.first)
        )
        #expect(first.xp == 8_160)

        harness.clock.advance(seconds: 600)
        harness.health.queued = [mindfulSession(id: "s2", endingAt: harness.clock.now, minutes: 10)]
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 2)
        let second = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.last)
        )
        #expect(second.xp == 680)
    }

    @Test("A session that starts past the day's 90-minute ceiling earns no award, but is recorded as credited")
    func sessionPastCeilingCreatesNoAward() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()

        // Ninety minutes already logged today, at the ceiling (75 credited).
        harness.health.queued = [mindfulSession(id: "s1", endingAt: harness.clock.now, minutes: 90)]
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 1)
        #expect(abs(harness.store.todayCreditedMinutes - 75) < 0.001)

        harness.clock.advance(seconds: 600)
        harness.health.queued = [mindfulSession(id: "s2", endingAt: harness.clock.now, minutes: 20)]
        await harness.store.refresh()

        // No new award, no new outbox submission.
        #expect(harness.submissions.bodies.count == 1)
        #expect(abs(harness.store.todayCreditedMinutes - 75) < 0.001)

        // Recorded as credited: redelivering the same session id changes
        // nothing further.
        harness.health.queued = [mindfulSession(id: "s2", endingAt: harness.clock.now, minutes: 20)]
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 1)
        #expect(abs(harness.store.todayCreditedMinutes - 75) < 0.001)
    }

    @Test("Sleep overlap reduces the award")
    func sleepOverlapReducesTheAward() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()

        let end = harness.clock.now
        let start = end.addingTimeInterval(-20 * 60)
        harness.sleep.recoveryEnabled = true
        // The last 8 of the session's 20 minutes were asleep.
        harness.sleep.asleep = [DateInterval(start: end.addingTimeInterval(-8 * 60), end: end)]
        harness.health.queued = [PrayerCredit.Session(id: "s1", start: start, end: end)]
        await harness.store.refresh()

        #expect(harness.sleep.reads == 1)
        let request = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.first)
        )
        // 12 creditable minutes, not 20: 12 × 136 = 1,632.
        #expect(request.xp == 1_632)
        #expect(harness.store.lastAward?.sessionMinutes == 20)
        #expect(harness.store.lastAward?.creditedMinutes == 12)
    }

    @Test("With sleep recovery off there is no exclusion")
    func noExclusionWhenSleepRecoveryIsOff() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()

        let end = harness.clock.now
        let start = end.addingTimeInterval(-20 * 60)
        harness.sleep.recoveryEnabled = false
        // Sleep data exists, but recovery is off: the script reports none.
        harness.sleep.asleep = [DateInterval(start: end.addingTimeInterval(-8 * 60), end: end)]
        harness.health.queued = [PrayerCredit.Session(id: "s1", start: start, end: end)]
        await harness.store.refresh()

        let request = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.first)
        )
        // The full 20 minutes are creditable: 20 × 136 = 2,720.
        #expect(request.xp == 2_720)
        #expect(harness.store.lastAward?.creditedMinutes == 20)
    }

    @Test("A session ending before activationAt is ignored")
    func sessionBeforeActivationIsIgnored() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.store.start()
        await harness.store.enable()
        // Ends a minute before activationAt (Assumption A6: enabling never
        // pays out history), so it is never credited.
        harness.health.queued = [
            mindfulSession(id: "s1", endingAt: harness.clock.now.addingTimeInterval(-60), minutes: 10)
        ]
        await harness.store.refresh()
        #expect(harness.submissions.bodies.isEmpty)
        #expect(harness.store.todayCreditedMinutes == 0)
    }

    @Test("Re-running refresh never re-credits a session")
    func refreshNeverReCreditsASession() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        let end = harness.clock.now
        let session = mindfulSession(id: "s1", endingAt: end, minutes: 10)
        harness.health.queued = [session]
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 1)

        // The same session, redelivered (an anchor reset, a Health re-sync).
        harness.health.queued = [session]
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 1)
        #expect(harness.store.awardRevision == 1)
    }

    @Test("Disabling stops observing, and enabling again keeps the day's credited minutes")
    func disablingKeepsDayMinutes() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        harness.health.queued = [mindfulSession(id: "s1", endingAt: harness.clock.now, minutes: 50)]
        await harness.store.refresh()
        #expect(abs(harness.store.todayCreditedMinutes - 50) < 0.001)

        await harness.store.disable()
        #expect(!harness.store.isEnabled)

        await harness.store.enable()
        // Re-enabling resets activationAt, but the day's running total (part
        // of the same document) survives.
        #expect(abs(harness.store.todayCreditedMinutes - 50) < 0.001)

        harness.clock.advance(seconds: 60)
        harness.health.queued = [mindfulSession(id: "s2", endingAt: harness.clock.now, minutes: 20)]
        await harness.store.refresh()
        // 50 before, 20 more crosses 60 at minute 10 of this session: the
        // first 10 minutes pay full rate, the next 10 at half.
        let request = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.last)
        )
        let expectedXP: Double = (10.0 + 0.5 * 10.0) * 136.0
        #expect(request.xp == expectedXP)
    }
}
