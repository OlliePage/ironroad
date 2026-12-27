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
    var requestedAnchors: [Data?] = []
    var queued: [PrayerCredit.Session] = []

    func requestReadAuthorization() async throws { authorizationRequests += 1 }
    func startObserving() async {}
    func stopObserving() async {}

    func changes(after anchorData: Data?, since activationAt: Date) async throws
        -> HealthKitMindfulChanges
    {
        changeReads += 1
        requestedAnchors.append(anchorData)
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
    private var storedPayment: Double?
    private var predatesSittings = false
    /// Runs as an older server refuses a sitting.
    var whenRefused: (@MainActor @Sendable () -> Void)?

    var bodies: [Data] {
        lock.lock(); defer { lock.unlock() }
        return storedBodies
    }

    func fail(with error: SkillsAPIError?) {
        lock.lock(); defer { lock.unlock() }
        storedFailure = error
    }

    /// The server pays this, whatever is asked: another device sent the rest.
    func pay(_ xp: Double?) {
        lock.lock(); defer { lock.unlock() }
        storedPayment = xp
    }

    /// A server from before a sitting's own times were sent refuses them.
    func refuseSittings() {
        lock.lock(); defer { lock.unlock() }
        predatesSittings = true
    }

    private var storedReadKeys: [String] = []
    var readKeys: [String] {
        lock.lock(); defer { lock.unlock() }
        return storedReadKeys
    }

    func submit(_ body: Data, readKey: String = "read-key") throws -> DerivedAwardReceiptPayload {
        lock.lock(); defer { lock.unlock() }
        storedBodies.append(body)
        storedReadKeys.append(readKey)
        if let failure = storedFailure { throw failure }
        let request = try APIJSONCoding.decode(DerivedAwardRequest.self, from: body)
        if predatesSittings, request.startedAt != nil { throw SkillsAPIError.invalidRequest }
        return DerivedAwardReceiptPayload(
            awardID: request.awardID, source: request.source, skill: request.skill,
            xp: storedPayment ?? request.xp, occurredAt: request.occurredAt,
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
    let settings: ConnectionSettings
    let store: PrayerAwardStore

    init() {
        let settings = configuredSettings()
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
        self.settings = settings
        store = PrayerAwardStore(
            settings: settings,
            persistence: PrayerAwardPersistence(rootOverride: directory),
            healthKit: health,
            readSleepIntervals: { interval in sleep.read(interval) },
            submitAward: { _, readKey, _, body in
                do { return try submissions.submit(body, readKey: readKey) }
                catch SkillsAPIError.invalidRequest {
                    await submissions.whenRefused?()
                    throw SkillsAPIError.invalidRequest
                }
            },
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

    @Test("Different Health IDs cannot earn twice for the same time, including after restart")
    func overlapsSurviveRestart() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        let end = harness.clock.now
        let first = mindfulSession(endingAt: end, minutes: 10)
        harness.health.queued = [first]
        await harness.store.refresh()
        let request = try APIJSONCoding.decode(DerivedAwardRequest.self,
            from: try #require(harness.submissions.bodies.first))
        #expect(request.awardID == "derived-" + first.id)
        harness.store.suspend()
        let restarted = PrayerAwardStore(settings: configuredSettings(),
            persistence: PrayerAwardPersistence(rootOverride: harness.directory),
            healthKit: harness.health, readSleepIntervals: { _ in [] },
            submitAward: { _, _, _, body in try harness.submissions.submit(body) },
            now: { harness.clock.now })
        harness.health.queued = [mindfulSession(endingAt: end, minutes: 10)]
        await restarted.start()
        #expect(harness.submissions.bodies.count == 1)
        harness.clock.advance(seconds: 300)
        harness.health.queued = [mindfulSession(endingAt: harness.clock.now, minutes: 10)]
        await restarted.refresh()
        #expect(harness.submissions.bodies.count == 2)
        let partial = try APIJSONCoding.decode(DerivedAwardRequest.self,
            from: try #require(harness.submissions.bodies.last))
        #expect(partial.xp == 5 * 136)
        #expect(restarted.todayCreditedMinutes == 15)
    }

    @Test("A sitting goes with its own times, and the last award is what the server paid")
    func aSittingIsPaidOnceBetweenTwoDevices() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        let first = mindfulSession(endingAt: harness.clock.now, minutes: 10)
        harness.submissions.pay(4 * 136)
        harness.health.queued = [first]
        await harness.store.refresh()
        let request = try APIJSONCoding.decode(DerivedAwardRequest.self,
            from: try #require(harness.submissions.bodies.first))
        #expect(request.startedAt == first.start && request.creditedMinutes == 10)
        #expect(request.localDay == PrayerCredit.dayKey(for: first.end, calendar: .current))
        #expect(harness.store.lastAward?.xp == 544)
        // The other device had already sent all of the next one.
        harness.clock.advance(seconds: 1_200)
        harness.submissions.pay(0)
        harness.health.queued = [mindfulSession(endingAt: harness.clock.now, minutes: 10)]
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 2)
        #expect(harness.store.lastAward?.awardID == request.awardID)
        #expect(harness.store.lastError == nil)
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 2)
    }

    @Test("A figure the server will not take is never shown as the last award")
    func aConflictIsNotAnAward() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        harness.submissions.fail(with: .conflict)
        harness.health.queued = [mindfulSession(endingAt: harness.clock.now, minutes: 10)]
        await harness.store.refresh()
        harness.submissions.fail(with: nil)
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 1)
        #expect(harness.store.lastAward == nil && harness.store.lastError == nil)
    }

    @Test("A server from before the sitting's own times is asked once more without them")
    func anOlderServerIsAskedPlainly() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        harness.submissions.refuseSittings()
        harness.health.queued = [mindfulSession(endingAt: harness.clock.now, minutes: 10)]
        await harness.store.refresh()
        let requests = try harness.submissions.bodies.map { try APIJSONCoding.decode(DerivedAwardRequest.self, from: $0) }
        #expect(requests.map { $0.startedAt == nil } == [false, true])
        #expect(Set(requests.map(\.awardID)).count == 1 && Set(requests.map(\.xp)).count == 1)
        #expect(harness.store.lastAward?.xp == 1_360)
    }

    @Test("A sitting an older server refuses is never sent with the keys of the next account")
    func aRefusalAsTheAccountChanges() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        harness.submissions.refuseSittings()
        let settings = harness.settings
        harness.submissions.whenRefused = { settings.readKey = "read-key-b"; settings.appWriteKey = "write-key-b" }
        harness.health.queued = [mindfulSession(endingAt: harness.clock.now, minutes: 10)]
        await harness.store.refresh()
        #expect(harness.submissions.readKeys == ["read-key"])
    }

    @Test("A refused sitting whose plainer copy cannot be saved waits for the next refresh")
    func aRefusalThatCannotBeSaved() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        harness.submissions.refuseSittings()
        let folder = harness.directory
        // From here on a file stands where the folder was.
        harness.submissions.whenRefused = {
            try? FileManager.default.removeItem(at: folder)
            try? Data().write(to: folder)
        }
        harness.health.queued = [mindfulSession(endingAt: harness.clock.now, minutes: 10)]
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 1)
        #expect(harness.store.lastError?.hasPrefix("Prayer XP is waiting") == true)
    }

    @Test("Sittings that share time are sent in the order they were credited, and never past one still waiting")
    func overlappingSittingsKeepTheirOrder() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        harness.clock.advance(seconds: 7_200)
        let now = harness.clock.now
        func sitting(_ id: String, endingMinutesAgo ago: Double) -> PrayerCredit.Session {
            mindfulSession(id: id, endingAt: now.addingTimeInterval(-ago * 60), minutes: 30)
        }
        let first = sitting("11111111-1111-4111-8111-111111111111", endingMinutesAgo: 0)
        let late = sitting("22222222-2222-4222-8222-222222222222", endingMinutesAgo: 10)
        let apart = sitting("33333333-3333-4333-8333-333333333333", endingMinutesAgo: 60)
        func sent() throws -> [String] {
            try harness.submissions.bodies.map { try APIJSONCoding.decode(DerivedAwardRequest.self, from: $0).awardID }
        }
        harness.submissions.fail(with: .server(status: 503))
        harness.health.queued = [first]
        await harness.store.refresh()
        // Health brings two older ones. Of these `late` overlaps the one waiting.
        harness.health.queued = [apart, late]
        await harness.store.refresh()
        #expect(try sent() == [first, first, apart].map { "derived-" + $0.id })
        harness.submissions.fail(with: nil)
        await harness.store.refresh()
        #expect(try sent().suffix(3) == ([first, apart, late].map { "derived-" + $0.id })[...])
    }

    @Test("An overlapping batch is ordered deterministically and sleep is excluded only once")
    func overlappingBatchAndSleepUnion() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        let firstEnd = harness.clock.now
        let first = mindfulSession(id: "11111111-1111-4111-8111-111111111111",
            endingAt: firstEnd, minutes: 10)
        harness.clock.advance(seconds: 300)
        let second = mindfulSession(id: "22222222-2222-4222-8222-222222222222",
            endingAt: harness.clock.now, minutes: 10)
        harness.sleep.recoveryEnabled = true
        harness.sleep.asleep = [DateInterval(start: firstEnd.addingTimeInterval(-120),
            end: firstEnd.addingTimeInterval(120))]
        harness.health.queued = [second, first, first]
        await harness.store.refresh()
        let requests = try harness.submissions.bodies.map {
            try APIJSONCoding.decode(DerivedAwardRequest.self, from: $0)
        }
        #expect(requests.map(\.awardID) == ["derived-" + first.id, "derived-" + second.id])
        #expect(requests.map(\.xp) == [8 * 136, 3 * 136])
        #expect(harness.store.todayCreditedMinutes == 11)
    }

    @Test("Malformed sample identities fail closed and retries retain identical bytes")
    func invalidIdentityAndRetry() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.enable()
        harness.health.queued = [mindfulSession(id: "invalid", endingAt: harness.clock.now, minutes: 10)]
        await harness.store.refresh()
        #expect(harness.submissions.bodies.isEmpty)
        let valid = mindfulSession(endingAt: harness.clock.now, minutes: 10)
        harness.submissions.fail(with: .transport)
        harness.health.queued = [valid]
        await harness.store.refresh()
        harness.store.suspend()
        let restarted = PrayerAwardStore(settings: configuredSettings(),
            persistence: PrayerAwardPersistence(rootOverride: harness.directory),
            healthKit: harness.health, readSleepIntervals: { _ in [] },
            submitAward: { _, _, _, body in try harness.submissions.submit(body) },
            now: { harness.clock.now })
        harness.submissions.fail(with: nil)
        harness.health.queued = [valid]
        await restarted.start()
        #expect(harness.submissions.bodies.count == 2)
        #expect(harness.submissions.bodies.first == harness.submissions.bodies.last)
    }

    @Test("Legacy documents preserve totals and recover overlap intervals without replacing award IDs")
    func legacyIntervalsRecovered() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        let end = harness.clock.now
        let original = mindfulSession(endingAt: end, minutes: 10)
        let oldAwardID = "derived-aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
        var legacy = PrayerAwardLocalDocument(activationAt: end.addingTimeInterval(-3600))
        legacy.enabled = true
        legacy.creditedSessions = [original.id: oldAwardID]
        legacy.dayMinutes = [PrayerCredit.dayKey(for: end, calendar: .current): 10]
        legacy.anchorData = Data([99])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        json.removeValue(forKey: "processedIntervals")
        let decoded = try JSONDecoder().decode(PrayerAwardLocalDocument.self,
            from: JSONSerialization.data(withJSONObject: json))
        let persistence = PrayerAwardPersistence(rootOverride: harness.directory)
        let settings = configuredSettings()
        let scope = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
        try await persistence.save(decoded, scope: scope)
        harness.health.queued = [mindfulSession(endingAt: end, minutes: 10), original]
        await harness.store.start()
        #expect(harness.health.requestedAnchors.count == 1)
        #expect(harness.health.requestedAnchors[0] == nil)
        #expect(harness.submissions.bodies.isEmpty)
        #expect(harness.store.todayCreditedMinutes == 10)
        guard case .loaded(let saved) = try await persistence.load(scope: scope) else {
            Issue.record("Missing migrated document"); return
        }
        #expect(saved.creditedSessions[original.id] == oldAwardID)
        harness.clock.advance(seconds: 300)
        harness.health.queued = [mindfulSession(endingAt: harness.clock.now, minutes: 10)]
        await harness.store.refresh()
        let request = try APIJSONCoding.decode(DerivedAwardRequest.self,
            from: try #require(harness.submissions.bodies.first))
        #expect(request.xp == 5 * 136)
    }

    @Test("Missing legacy records hold old time while a later spanning session earns only new time")
    func missingLegacyRecordClipsAtMigration() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        let end = harness.clock.now
        var legacy = PrayerAwardLocalDocument(activationAt: end.addingTimeInterval(-3600))
        legacy.enabled = true
        legacy.creditedSessions = [UUID().uuidString.lowercased(): "derived-aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"]
        legacy.dayMinutes = [PrayerCredit.dayKey(for: end, calendar: .current): 10]
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as? [String: Any])
        json.removeValue(forKey: "processedIntervals")
        let decoded = try JSONDecoder().decode(PrayerAwardLocalDocument.self,
            from: JSONSerialization.data(withJSONObject: json))
        let settings = configuredSettings()
        try await PrayerAwardPersistence(rootOverride: harness.directory).save(decoded,
            scope: RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey))
        harness.health.queued = [mindfulSession(endingAt: end, minutes: 10)]
        await harness.store.start()
        #expect(harness.submissions.bodies.isEmpty)
        #expect(harness.store.lastError != nil)
        harness.clock.advance(seconds: 300)
        harness.health.queued = [mindfulSession(endingAt: harness.clock.now, minutes: 10)]
        await harness.store.refresh()
        let request = try APIJSONCoding.decode(DerivedAwardRequest.self,
            from: try #require(harness.submissions.bodies.first))
        #expect(request.xp == 5 * 136)
    }

    @Test("Inspection does not create missing state or quarantine an unreadable document")
    func inspectionIsReadOnly() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        let persistence = PrayerAwardPersistence(rootOverride: harness.directory)
        #expect(try await persistence.readForInspection(scope: "missing") == nil)
        #expect(!FileManager.default.fileExists(atPath: harness.directory.path))
        try await persistence.save(PrayerAwardLocalDocument(activationAt: harness.clock.now), scope: "test")
        let files = try #require(FileManager.default.enumerator(at: harness.directory,
            includingPropertiesForKeys: nil)?.allObjects as? [URL])
        let file = try #require(files.first { $0.pathExtension == "json" })
        let invalid = Data("invalid document".utf8)
        try invalid.write(to: file)
        do {
            _ = try await persistence.readForInspection(scope: "test")
            Issue.record("Invalid document inspection must fail")
        } catch {}
        #expect(try Data(contentsOf: file) == invalid)
        let after = try #require(FileManager.default.enumerator(at: harness.directory,
            includingPropertiesForKeys: nil)?.allObjects as? [URL])
        #expect(after.count == files.count)
    }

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

        harness.health.queued = [mindfulSession(id: "11111111-1111-4111-8111-111111111111", endingAt: harness.clock.now, minutes: 60)]
        await harness.store.refresh()
        let first = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.first)
        )
        #expect(first.xp == 8_160)

        harness.clock.advance(seconds: 600)
        harness.health.queued = [mindfulSession(id: "22222222-2222-4222-8222-222222222222", endingAt: harness.clock.now, minutes: 10)]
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
        harness.health.queued = [mindfulSession(id: "11111111-1111-4111-8111-111111111111", endingAt: harness.clock.now, minutes: 90)]
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 1)
        #expect(abs(harness.store.todayCreditedMinutes - 75) < 0.001)

        harness.clock.advance(seconds: 600)
        harness.health.queued = [mindfulSession(id: "22222222-2222-4222-8222-222222222222", endingAt: harness.clock.now, minutes: 20)]
        await harness.store.refresh()

        // No new award, no new outbox submission.
        #expect(harness.submissions.bodies.count == 1)
        #expect(abs(harness.store.todayCreditedMinutes - 75) < 0.001)

        // Recorded as credited: redelivering the same session id changes
        // nothing further.
        harness.health.queued = [mindfulSession(id: "22222222-2222-4222-8222-222222222222", endingAt: harness.clock.now, minutes: 20)]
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
        harness.health.queued = [PrayerCredit.Session(id: "11111111-1111-4111-8111-111111111111", start: start, end: end)]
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
        harness.health.queued = [PrayerCredit.Session(id: "11111111-1111-4111-8111-111111111111", start: start, end: end)]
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
            mindfulSession(id: "11111111-1111-4111-8111-111111111111", endingAt: harness.clock.now.addingTimeInterval(-60), minutes: 10)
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
        let session = mindfulSession(id: "11111111-1111-4111-8111-111111111111", endingAt: end, minutes: 10)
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
        harness.health.queued = [mindfulSession(id: "11111111-1111-4111-8111-111111111111", endingAt: harness.clock.now, minutes: 50)]
        await harness.store.refresh()
        #expect(abs(harness.store.todayCreditedMinutes - 50) < 0.001)

        await harness.store.disable()
        #expect(!harness.store.isEnabled)

        await harness.store.enable()
        // Re-enabling resets activationAt, but the day's running total (part
        // of the same document) survives.
        #expect(abs(harness.store.todayCreditedMinutes - 50) < 0.001)

        harness.clock.advance(seconds: 1200)
        harness.health.queued = [mindfulSession(id: "22222222-2222-4222-8222-222222222222", endingAt: harness.clock.now, minutes: 20)]
        await harness.store.refresh()
        // 50 before, 20 more crosses 60 at minute 10 of this session: the
        // first 10 minutes pay full rate, the next 10 at half.
        let request = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.last)
        )
        let expectedXP: Double = (10 + 0.5 * 10) * 136
        #expect(request.xp == expectedXP)
    }
}
