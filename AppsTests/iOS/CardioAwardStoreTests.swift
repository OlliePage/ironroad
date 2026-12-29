import Foundation
import HealthKit
import IronroadCore
import Testing
import SwiftUI
import XCTest
@testable import Ironroad

private let workoutID = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

/// Scripted Health: hands the store whatever workouts a test queues, and
/// counts what the store asked for.
@MainActor
private final class FakeCardioHealth: CardioHealthReading {
    var isHealthDataAvailable = true
    var changeHandler: (() async -> Void)?
    var authorizationRequests = 0
    var changeReads = 0
    var queued: [RecordedCardioWorkout] = []
    var reread: [RecordedCardioWorkout] = []
    var maximum: Double? = 190
    var age: Double? = 35
    /// Health's fortnight median resting rate. Fifty, a fit adult's, so
    /// that 136 bpm against 190 sits in band two on reserve (61 per cent)
    /// rather than on the 60 per cent boundary a resting rate of 55 gives.
    var resting: Double? = 50
    var restingReads = 0
    var restingReadError: (any Error)?

    func requestReadAuthorization() async throws { authorizationRequests += 1 }
    func startObserving() async {}
    func stopObserving() async {}

    func workoutChanges(after anchorData: Data?, since activationAt: Date) async throws
        -> HealthKitWorkoutChanges
    {
        changeReads += 1
        let delivered = queued
        queued = []
        return HealthKitWorkoutChanges(
            addedWorkouts: delivered,
            deletedWorkoutIDs: [],
            anchorData: Data([UInt8(truncatingIfNeeded: changeReads)])
        )
    }

    func workouts(ids: Set<String>) async throws -> [RecordedCardioWorkout] {
        reread.filter { ids.contains($0.id) }
    }

    func maximumHeartRate(inYearEnding end: Date) async throws -> Double? { maximum }
    func ageInYears(at date: Date) throws -> Double? { age }
    func restingHeartRate(inDaysEnding end: Date, days: Int) async throws -> Double? {
        restingReads += 1
        if let restingReadError { throw restingReadError }
        return resting
    }
}

/// Records every body the store posts, and can fail the next post.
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

/// Stage 3's counterpart to `SubmissionLog`, for `/activities/health`.
private final class ActivitySubmissionLog: @unchecked Sendable {
    private let lock = NSLock()
    private var linkState: ActivityLinkState
    private var storedBodies: [Data] = []
    private var storedFailure: SkillsAPIError?

    init(linkState: ActivityLinkState = .founding) { self.linkState = linkState }

    /// "Same activity?" has been answered.
    func settle(as state: ActivityLinkState) {
        lock.lock(); defer { lock.unlock() }
        linkState = state
    }

    var bodies: [Data] {
        lock.lock(); defer { lock.unlock() }
        return storedBodies
    }

    func fail(with error: SkillsAPIError?) {
        lock.lock(); defer { lock.unlock() }
        storedFailure = error
    }

    func submit(_ body: Data) throws -> HealthActivityReceiptPayload {
        lock.lock(); defer { lock.unlock() }
        storedBodies.append(body)
        if let failure = storedFailure { throw failure }
        let request = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
        return HealthActivityReceiptPayload(
            submissionID: request.submissionID, activityID: "activity-" + request.submissionID,
            linkState: linkState, method: request.method,
            explanation: ActivityScoreCopy.scoredFromDistance.message,
            baseXP: [WorkoutXPAttributionPayload(skill: .endurance, xp: 900)], duplicate: false
        )
    }
}

/// A wall clock the test moves.
private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant: Date
    init(_ instant: Date) { self.instant = instant }
    var now: Date {
        lock.lock(); defer { lock.unlock() }
        return instant
    }
    func advance(hours: Double) {
        lock.lock(); defer { lock.unlock() }
        instant = instant.addingTimeInterval(hours * 3_600)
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

private func ride(
    id: String = workoutID,
    endingAt end: Date,
    minutes: Double = 30,
    beatsPerMinute: Double? = 120,
    kilocalories: Double? = 250
) -> RecordedCardioWorkout {
    let start = end.addingTimeInterval(-minutes * 60)
    let samples = beatsPerMinute.map { bpm in
        stride(from: 0.0, to: minutes * 60, by: 5).map {
            HeartRateSample(at: start.addingTimeInterval($0), beatsPerMinute: bpm)
        }
    } ?? []
    return RecordedCardioWorkout(
        id: id, activity: .cycling, start: start, end: end,
        heartRateSamples: samples, activeEnergyKilocalories: kilocalories
    )
}

/// A running workout, with the D6 fields the activity path reads.
private func run(
    id: String = workoutID,
    endingAt end: Date,
    minutes: Double = 20,
    distanceMetres: Double? = 4_000,
    beatsPerMinute: Double? = nil,
    // The legacy path scores from heart rate or kilocalories, never
    // distance; kept non-nil by default so `run()` still has legacy
    // evidence when the activity path is off (`currentVersionNever
    // UsesTheActivityRoute`), exactly as `ride()`'s own default does.
    kilocalories: Double? = 150
) -> RecordedCardioWorkout {
    let start = end.addingTimeInterval(-minutes * 60)
    let samples = beatsPerMinute.map { bpm in
        stride(from: 0.0, to: minutes * 60, by: 5).map {
            HeartRateSample(at: start.addingTimeInterval($0), beatsPerMinute: bpm)
        }
    } ?? []
    return RecordedCardioWorkout(
        id: id, activity: .running, start: start, end: end,
        heartRateSamples: samples, activeEnergyKilocalories: kilocalories,
        distanceMetres: distanceMetres, activityType: .running, activeSeconds: minutes * 60
    )
}

/// A tennis workout: heart rate only, no distance — the legacy
/// `CardioActivity` table already folds it into `.mixedCardio`, but the D6
/// `activityType` keeps it as its own `ActivityType.tennis`.
private func tennisMatch(
    id: String = workoutID,
    endingAt end: Date,
    minutes: Double = 60,
    beatsPerMinute: Double? = 150,
    isFromWatch: Bool = false
) -> RecordedCardioWorkout {
    let start = end.addingTimeInterval(-minutes * 60)
    let samples = beatsPerMinute.map { bpm in
        stride(from: 0.0, to: minutes * 60, by: 5).map {
            HeartRateSample(at: start.addingTimeInterval($0), beatsPerMinute: bpm)
        }
    } ?? []
    return RecordedCardioWorkout(
        id: id, activity: .mixedCardio, start: start, end: end,
        heartRateSamples: samples, activeEnergyKilocalories: nil,
        distanceMetres: nil, activityType: .tennis, activeSeconds: minutes * 60,
        isFromWatch: isFromWatch
    )
}

@MainActor
private struct Harness {
    let directory: URL
    let health: FakeCardioHealth
    let submissions: SubmissionLog
    let activitySubmissions: ActivitySubmissionLog
    let settings = configuredSettings()
    let clock: Clock
    let store: CardioAwardStore

    // Task 6 (stage 5 plan): `.current` now means `.v6`, which every one of
    // this suite's un-parameterized `Harness()` calls predates and did not
    // intend to exercise — they were written when `.current` meant the
    // legacy, no-activity route. Pinned to `.v5` explicitly so those call
    // sites keep testing exactly what they always tested; a case that wants
    // the activity route already passes `version: .v6` (or, for
    // `currentVersionNowUsesTheActivityRoute` below, `.current` itself).
    init(
        constants: CardioAwardStore.Constants = .default, version: ScoringVersion = .v5,
        linkState: ActivityLinkState = .founding, directory: URL? = nil
    ) {
        let directory = directory ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let health = FakeCardioHealth()
        let submissions = SubmissionLog()
        let activitySubmissions = ActivitySubmissionLog(linkState: linkState)
        let clock = Clock(Date(timeIntervalSince1970: 1_789_403_760)) // 2026-09-14T16:36:00Z
        self.directory = directory
        self.health = health
        self.submissions = submissions
        self.activitySubmissions = activitySubmissions
        self.clock = clock
        store = CardioAwardStore(
            settings: settings,
            persistence: CardioAwardPersistence(rootOverride: directory),
            healthKit: health,
            readBodyMass: { _, _ in 80 },
            submitAward: { _, _, _, body in try submissions.submit(body) },
            submitHealthActivity: { _, _, _, body in try activitySubmissions.submit(body) },
            now: { clock.now },
            constants: constants,
            version: version
        )
    }

    func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }
}

@Suite("Cardio award store")
@MainActor
struct CardioAwardStoreTests {

    @Test("A store that is off never reads Health")
    func disabledStoreNeverReadsHealth() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [ride(endingAt: harness.clock.now)]
        await harness.store.start()
        await harness.store.refresh()
        #expect(harness.health.changeReads == 0)
        #expect(harness.submissions.bodies.isEmpty)
        #expect(harness.store.state == .notEnabled)
    }

    @Test("An app that was put back asks what Apple Health may count, once, and sends what it reads again under the names it had")
    func putBack() async throws {
        let first = Harness(version: .v6)
        defer { first.tearDown() }
        await first.store.start()
        #expect(first.store.asksAboutHealth)
        #expect(await first.store.healthWasAsked())
        await first.store.setEnabled(true)
        first.health.queued = [run(endingAt: first.clock.now.addingTimeInterval(-600))]
        await first.store.refresh()

        // Opened again it does not ask.
        let again = Harness(version: .v6, directory: first.directory)
        await again.store.start()
        #expect(!again.store.asksAboutHealth && again.store.enabled)

        // Put back, or on another iPhone, the switch is off, and that is no longer kept from the player.
        first.tearDown()
        let back = Harness(version: .v6, directory: first.directory)
        await back.store.start()
        #expect(back.store.asksAboutHealth && !back.store.enabled)
        // Whoever has not answered is asked again at the next opening.
        let later = Harness(version: .v6, directory: first.directory)
        await later.store.start()
        #expect(later.store.asksAboutHealth)
        later.health.queued = [run(endingAt: first.clock.now.addingTimeInterval(-600))]
        await later.store.setEnabled(true)
        #expect(await later.store.healthWasAsked())
        #expect(!later.store.asksAboutHealth)
        let names = try [first, later].map {
            try $0.activitySubmissions.bodies.map { try APIJSONCoding.decode(HealthActivitySubmission.self, from: $0).submissionID }
        }
        #expect(names == [["health-" + workoutID], ["health-" + workoutID]])
    }

    @Test("Nobody is asked before they are signed in, or by an update, and a damaged file asks again")
    func whoIsAsked() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.settings.readKey = ""
        await harness.store.start()
        #expect(!harness.store.asksAboutHealth)

        // As the build before this one left it.
        let persistence = CardioAwardPersistence(rootOverride: harness.directory)
        harness.settings.readKey = "read-key"
        let scope = ReadRequestIdentity.current(harness.settings).scope
        try await persistence.save(CardioAwardLocalDocument(activationAt: harness.clock.now), scope: scope)
        await harness.store.refresh()
        #expect(!harness.store.asksAboutHealth)

        let files = FileManager.default.enumerator(at: harness.directory, includingPropertiesForKeys: nil)?.allObjects as? [URL]
        for file in files ?? [] where file.pathExtension == "json" { try Data("{".utf8).write(to: file) }
        let next = Harness(directory: harness.directory)
        await next.store.start()
        #expect(next.store.asksAboutHealth)
    }

    @Test("Health is not on for a player who has just signed in, until their own choice has been read")
    func anotherPlayersSwitch() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.store.isOnForThisPlayer)

        harness.settings.readKey = "another-player"
        #expect(!harness.store.isOnForThisPlayer)
        await harness.store.refresh()
        #expect(!harness.store.isOnForThisPlayer)
        harness.settings.readKey = "read-key"
        await harness.store.refresh()
        #expect(harness.store.isOnForThisPlayer)
    }

    @Test("Enabling asks Health once, scores each recorded workout and submits one award apiece")
    func enablingScoresAndSubmitsOneAwardPerWorkout() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-600))]
        await harness.store.start()
        await harness.store.setEnabled(true)

        #expect(harness.health.authorizationRequests == 1)
        #expect(harness.store.enabled)
        let bodies = harness.submissions.bodies
        #expect(bodies.count == 1)
        let request = try APIJSONCoding.decode(DerivedAwardRequest.self, from: try #require(bodies.first))
        #expect(request.awardID == "derived-" + workoutID)
        #expect(request.source == "healthkit.workout.endurance")
        #expect(request.skill == .endurance)
        #expect(request.xp == 2_100)
        #expect(request.formulaVersion == ScoringVersion.v5.id)
        #expect(harness.store.recordedAwardCount == 1)
        #expect(harness.store.awardRevision == 1)
        #expect(harness.store.lastRecordedAward?.skill == .endurance)
        #expect(harness.store.pendingWorkoutCount == 0)
        #expect(harness.store.state == .active)

        // Nothing new in Health: nothing new is sent.
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 1)
        #expect(harness.store.recordedAwardCount == 1)
    }

    @Test("A transport failure keeps the exact body and retries it byte for byte")
    func transportFailureKeepsTheExactBody() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-600))]
        harness.submissions.fail(with: .transport)
        await harness.store.start()
        await harness.store.setEnabled(true)

        #expect(harness.submissions.bodies.count == 1)
        #expect(harness.store.recordedAwardCount == 0)
        #expect(harness.store.pendingWorkoutCount == 1)
        #expect(harness.store.errorMessage?.hasPrefix("Cardio XP") == true)

        harness.submissions.fail(with: nil)
        await harness.store.refresh()
        let bodies = harness.submissions.bodies
        #expect(bodies.count == 2)
        #expect(bodies[0] == bodies[1])
        #expect(harness.store.recordedAwardCount == 1)
        #expect(harness.store.errorMessage == nil)
    }

    @Test("A conflict means the server already holds the id: history wins and nothing is resent")
    func conflictIsHistoryAuthoritative() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-600))]
        harness.submissions.fail(with: .conflict)
        await harness.store.start()
        await harness.store.setEnabled(true)

        #expect(harness.submissions.bodies.count == 1)
        #expect(harness.store.pendingWorkoutCount == 0)
        harness.submissions.fail(with: nil)
        await harness.store.refresh()
        #expect(harness.submissions.bodies.count == 1)
    }

    @Test("A workout with no evidence waits for it, then is let go after the deadline")
    func workoutWithoutEvidenceWaitsThenSkips() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        let bare = ride(endingAt: harness.clock.now.addingTimeInterval(-600), beatsPerMinute: nil, kilocalories: nil)
        harness.health.queued = [bare]
        harness.health.reread = [bare]
        await harness.store.start()
        await harness.store.setEnabled(true)

        #expect(harness.submissions.bodies.isEmpty)
        #expect(harness.store.pendingWorkoutCount == 1)

        harness.clock.advance(hours: 25)
        await harness.store.refresh()
        #expect(harness.submissions.bodies.isEmpty)
        #expect(harness.store.pendingWorkoutCount == 0)
        #expect(harness.store.recordedAwardCount == 0)
    }

    @Test("Without a heart-rate history or a date of birth nothing is scored, and the store says so")
    func noMaximumHeartRateWaits() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.maximum = nil
        harness.health.age = nil
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-600))]
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.submissions.bodies.isEmpty)
        #expect(harness.store.pendingWorkoutCount == 1)
        #expect(harness.store.errorMessage?.contains("heart-rate history") == true)
    }

    @Test("A maximum set by hand takes precedence over Health's, and the award carries its working")
    func manualMaximumTakesPrecedence() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        // Health's figure, 205, with a resting rate of 50, puts 136 bpm at
        // 55 per cent of reserve: band one, two points a minute, 60 points
        // over thirty minutes, 2,100 base XP at 35 a point, endurance.
        harness.health.maximum = 205
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-600), beatsPerMinute: 136)]
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.store.maximumHeartRate == 205)
        #expect(harness.store.maximumHeartRateSource == .recordedWorkouts)
        let first = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.last)
        )
        #expect(first.skill == .endurance)
        #expect(first.xp == 2_100)

        // Set by hand to 190: the same effort is 61 per cent of reserve,
        // band two, three points a minute, 90 points, 3,150 base XP,
        // conditioning, and the working is shown with the scale it was
        // measured on.
        await harness.store.setMaximumHeartRateOverride(190)
        #expect(harness.store.maximumHeartRate == 190)
        #expect(harness.store.maximumHeartRateSource == .manual)
        harness.health.queued = [ride(
            id: "1c9e3b60-2a7f-4d3e-9b8c-5f2a1e7d4c30",
            endingAt: harness.clock.now.addingTimeInterval(-300), beatsPerMinute: 136
        )]
        await harness.store.refresh()
        let second = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.last)
        )
        #expect(second.skill == .conditioning)
        #expect(second.xp == 3_150)
        let last = try #require(harness.store.lastRecordedAward)
        #expect(last.points.map { abs($0 - 90) < 0.001 } == true)
        #expect(last.maximumHeartRate == 190)
        #expect(last.scoredMinutes.map { abs($0 - 30) < 0.001 } == true)
        #expect(last.bandMinutes.map { abs($0.band2 - 30) < 0.001 } == true)
        #expect(last.intensityBasis == .reserve)
        #expect(last.restingHeartRate == 50)

        // Out of range is refused and changes nothing.
        await harness.store.setMaximumHeartRateOverride(50)
        #expect(harness.store.maximumHeartRate == 190)
        #expect(harness.store.errorMessage?.contains("between 100 and 230") == true)

        // Lifting the override returns to Health's figure at once.
        await harness.store.setMaximumHeartRateOverride(nil)
        #expect(harness.store.maximumHeartRate == 205)
        #expect(harness.store.maximumHeartRateSource == .recordedWorkouts)
    }

    @Test("The resting rate comes from Health, can be set by hand, and is assumed when Health has none")
    func restingHeartRateFromHealthByHandAndAssumed() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-600), beatsPerMinute: 136)]
        await harness.store.start()
        await harness.store.setEnabled(true)
        // Health's fortnight median, 50, against a 190 maximum: 136 bpm is
        // 61 per cent of reserve, band two, three points a minute, 90 points,
        // 3,150 base XP to conditioning (the server applies `P`), and the
        // award carries the figure it used.
        #expect(harness.store.restingHeartRate == 50)
        #expect(harness.store.restingHeartRateSource == .health)
        #expect(harness.health.restingReads == 1)
        let first = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.last)
        )
        #expect(first.skill == .conditioning)
        #expect(first.xp == 3_150)
        let recorded = try #require(harness.store.lastRecordedAward)
        #expect(recorded.restingHeartRate == 50)
        #expect(recorded.intensityBasis == .reserve)

        // Set by hand to 70: the same effort is 55 per cent of reserve,
        // band one, two points a minute, 2,100 base XP to endurance.
        await harness.store.setRestingHeartRateOverride(70)
        #expect(harness.store.restingHeartRate == 70)
        #expect(harness.store.restingHeartRateSource == .manual)
        harness.health.queued = [ride(
            id: "1c9e3b60-2a7f-4d3e-9b8c-5f2a1e7d4c30",
            endingAt: harness.clock.now.addingTimeInterval(-300), beatsPerMinute: 136
        )]
        await harness.store.refresh()
        let second = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.last)
        )
        #expect(second.skill == .endurance)
        #expect(second.xp == 2_100)
        #expect(harness.store.lastRecordedAward?.restingHeartRate == 70)

        // Out of range is refused and changes nothing.
        await harness.store.setRestingHeartRateOverride(20)
        #expect(harness.store.restingHeartRate == 70)
        #expect(harness.store.errorMessage?.contains("between 30 and 100") == true)

        // Lifting the override returns to Health's figure at once.
        await harness.store.setRestingHeartRateOverride(nil)
        #expect(harness.store.restingHeartRate == 50)
        #expect(harness.store.restingHeartRateSource == .health)

        // With nothing in Health the version's assumed 60 is used, and the
        // page says it is assumed rather than showing a figure as Health's.
        let bare = Harness()
        defer { bare.tearDown() }
        bare.health.resting = nil
        bare.health.queued = [ride(endingAt: bare.clock.now.addingTimeInterval(-600), beatsPerMinute: 136)]
        await bare.store.start()
        await bare.store.setEnabled(true)
        #expect(bare.store.restingHeartRate == ScoringVersion.v5.cardio.assumedRestingHeartRate)
        #expect(bare.store.restingHeartRateSource == .assumed)
        #expect(bare.store.lastRecordedAward?.restingHeartRate == 60)
    }

    @Test("Removing a manual resting rate cannot reuse it when Health is temporarily unreadable")
    func removingRestingOverrideDuringHealthFailure() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.store.start()
        await harness.store.setEnabled(true)
        await harness.store.setRestingHeartRateOverride(70)
        harness.health.restingReadError = NSError(domain: "HealthKitTest", code: 1)

        await harness.store.setRestingHeartRateOverride(nil)
        #expect(harness.store.restingHeartRate == 60)
        #expect(harness.store.restingHeartRateSource == .assumed)
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-300), beatsPerMinute: 140)]
        await harness.store.refresh()
        let request = try APIJSONCoding.decode(
            DerivedAwardRequest.self, from: try #require(harness.submissions.bodies.last)
        )
        // Rest 60 places 140 bpm in band two; the removed 70 would put it
        // in band one and silently credit a different skill and amount.
        #expect(request.skill == .conditioning)
        #expect(request.xp == 3_150)
        #expect(harness.store.lastRecordedAward?.restingHeartRate == 60)
    }

    @Test("A temporarily unreadable Health resting rate retains the last observed value")
    func healthRestingCacheSurvivesReadFailure() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-600), beatsPerMinute: 136)]
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.store.restingHeartRate == 50)
        harness.clock.advance(hours: 25)
        harness.health.restingReadError = NSError(domain: "HealthKitTest", code: 1)
        harness.health.queued = [ride(
            id: "1c9e3b60-2a7f-4d3e-9b8c-5f2a1e7d4c30",
            endingAt: harness.clock.now.addingTimeInterval(-300), beatsPerMinute: 136
        )]
        await harness.store.refresh()
        #expect(harness.health.restingReads == 2)
        #expect(harness.store.restingHeartRate == 50)
        #expect(harness.store.restingHeartRateSource == .health)
        #expect(harness.store.lastRecordedAward?.restingHeartRate == 50)
        #expect(harness.store.lastRecordedAward?.skill == .conditioning)
    }

    @Test("Turning the connection off forgets waiting workouts and keeps recorded ones")
    func disablingKeepsRecordedHistory() async throws {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-600))]
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.store.recordedAwardCount == 1)
        await harness.store.setEnabled(false)
        #expect(!harness.store.enabled)
        #expect(harness.store.state == .notEnabled)
        #expect(harness.store.recordedAwardCount == 1)
        #expect(harness.store.lastRecordedAward != nil)
    }

    // MARK: - Stage 3: the D6 activity path

    // Task 6 (stage 5 plan): `.current` moved to `.v6` with the switch-on,
    // so a run under the current version now queues the D6 activity summary,
    // not a legacy derived award — the opposite of what this test pinned
    // before. Renamed from `currentVersionNeverUsesTheActivityRoute`.
    @Test("With the current version, a new run queues only the D6 activity summary")
    func currentVersionNowUsesTheActivityRoute() async throws {
        #expect(ScoringVersion.current.activity != nil)
        let harness = Harness(version: .current)
        defer { harness.tearDown() }
        harness.health.queued = [run(endingAt: harness.clock.now.addingTimeInterval(-600))]
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.submissions.bodies.isEmpty)
        #expect(harness.activitySubmissions.bodies.count == 1)
        let submission = try APIJSONCoding.decode(
            HealthActivitySubmission.self, from: try #require(harness.activitySubmissions.bodies.first))
        #expect(submission.submissionID == "health-" + workoutID)
    }

    @Test("With an activity-capable version, a run with distance queues only the D6 summary")
    func activityVersionQueuesTheD6SummaryOnly() async throws {
        let harness = Harness(version: .v6)
        defer { harness.tearDown() }
        harness.health.queued = [run(endingAt: harness.clock.now.addingTimeInterval(-600))]
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.submissions.bodies.isEmpty)
        #expect(harness.activitySubmissions.bodies.count == 1)
        let body = try #require(harness.activitySubmissions.bodies.first)
        let object = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(Set(object.keys).isSubset(of: Set(HealthActivities.keys)))
        let submission = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
        #expect(submission.method == .performanceDistance)
        #expect(submission.heartRateBaseXP == nil)
        #expect(submission.submissionID == "health-" + workoutID)
        #expect(harness.store.recordedAwardCount == 0)
        #expect(harness.store.awardRevision == 1)
    }

    @Test("A heart-rate figure travels only for the heart-rate method")
    func heartRateFigureTravelsOnlyForHeartRateMethod() async throws {
        let harness = Harness(version: .v6)
        defer { harness.tearDown() }
        harness.health.queued = [tennisMatch(endingAt: harness.clock.now.addingTimeInterval(-600))]
        await harness.store.start()
        await harness.store.setEnabled(true)
        let body = try #require(harness.activitySubmissions.bodies.first)
        let submission = try APIJSONCoding.decode(HealthActivitySubmission.self, from: body)
        #expect(submission.method == .heartRateFallback)
        #expect(submission.heartRateBaseXP != nil)
        let text = String(decoding: body, as: UTF8.self).lowercased()
        #expect(!text.contains("sample") && !text.contains("segment"))
    }

    @Test("With no maximum heart rate a measured outing is still sent, and only one heart rate would measure waits")
    func measuredOutingNeedsNoMaximum() async throws {
        let harness = Harness(version: .current)
        defer { harness.tearDown() }
        harness.health.maximum = nil
        harness.health.age = nil
        let end = harness.clock.now.addingTimeInterval(-600)
        harness.health.queued = [
            run(endingAt: end, beatsPerMinute: 150),
            tennisMatch(id: "1c9e3b60-2a7f-4d3e-9b8c-5f2a1e7d4c30", endingAt: end),
        ]
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.activitySubmissions.bodies.count == 1)
        let sent = try APIJSONCoding.decode(
            HealthActivitySubmission.self, from: try #require(harness.activitySubmissions.bodies.first))
        #expect(sent.workoutUUID == workoutID && sent.method == .performanceDistance)
        #expect(harness.store.pendingWorkoutCount == 1)
        #expect(harness.store.errorMessage?.contains("heart-rate history") == true)

        harness.health.maximum = 190
        await harness.store.refresh()
        #expect(harness.activitySubmissions.bodies.count == 2)
        #expect(harness.store.pendingWorkoutCount == 0)
        #expect(harness.store.errorMessage == nil)
    }

    @Test("A Watch workout read before its heart rate waits for it, and an hour later is sent on time alone")
    func watchWorkoutWaitsForItsHeartRate() async throws {
        for arrives in [true, false] {
            let harness = Harness(version: .current)
            defer { harness.tearDown() }
            let end = harness.clock.now.addingTimeInterval(-60)
            let early = tennisMatch(endingAt: end, beatsPerMinute: nil, isFromWatch: true)
            harness.health.queued = [early]
            harness.health.reread = [early]
            await harness.store.start()
            await harness.store.setEnabled(true)
            #expect(harness.activitySubmissions.bodies.isEmpty)
            #expect(harness.store.pendingWorkoutCount == 1)

            if arrives {
                harness.health.reread = [tennisMatch(endingAt: end, isFromWatch: true)]
            } else {
                await harness.store.refresh()
                #expect(harness.activitySubmissions.bodies.isEmpty)
                harness.clock.advance(hours: 1)
            }
            await harness.store.refresh()
            let sent = try APIJSONCoding.decode(
                HealthActivitySubmission.self, from: try #require(harness.activitySubmissions.bodies.first))
            #expect(sent.method == (arrives ? .heartRateFallback : .durationEstimate))
            #expect(harness.store.pendingWorkoutCount == 0)
        }
    }

    @Test("An iPad waits half a day from first seeing a workout for its heart rate, across a relaunch")
    func anIPadWaitsForHealthToCatchUp() async throws {
        let harness = Harness(constants: .init(readsHealthOverSync: true), version: .current)
        defer { harness.tearDown() }
        // A match two days old, and iCloud has brought only the workout.
        let end = harness.clock.now.addingTimeInterval(-2 * 86_400)
        let early = tennisMatch(endingAt: end, beatsPerMinute: nil)
        harness.health.queued = [early]
        harness.health.reread = [early]
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.activitySubmissions.bodies.isEmpty && harness.store.pendingWorkoutCount == 1)
        harness.store.suspend()

        let relaunched = CardioAwardStore(
            settings: harness.settings, persistence: CardioAwardPersistence(rootOverride: harness.directory),
            healthKit: harness.health, readBodyMass: { _, _ in 80 },
            submitAward: { _, _, _, body in try harness.submissions.submit(body) },
            submitHealthActivity: { _, _, _, body in try harness.activitySubmissions.submit(body) },
            now: { harness.clock.now }, constants: .init(readsHealthOverSync: true), version: .current)
        harness.clock.advance(hours: 11)
        // Health hands the same workout over again: the wait is not started afresh.
        harness.health.queued = [early]
        await relaunched.start()
        await relaunched.refresh()
        #expect(harness.activitySubmissions.bodies.isEmpty)
        harness.clock.advance(hours: 1)
        await relaunched.refresh()
        let sent = try APIJSONCoding.decode(
            HealthActivitySubmission.self, from: try #require(harness.activitySubmissions.bodies.first))
        #expect(sent.method == .durationEstimate)
    }

    @Test("Older workouts still arriving on an iPad have the rates read again; on an iPhone they wait a day")
    func ratesAreReadAgainWhileHistoryArrives() async throws {
        for overSync in [true, false] {
            let harness = Harness(constants: .init(readsHealthOverSync: overSync), version: .current)
            defer { harness.tearDown() }
            harness.health.queued = [tennisMatch(endingAt: harness.clock.now.addingTimeInterval(-600))]
            harness.health.resting = 70
            await harness.store.start()
            await harness.store.setEnabled(true)
            #expect(harness.store.restingHeartRate == 70)
            harness.health.resting = 50
            harness.clock.advance(hours: 1)
            harness.health.queued = [tennisMatch(
                id: "1c9e3b60-2a7f-4d3e-9b8c-5f2a1e7d4c30", endingAt: harness.clock.now.addingTimeInterval(-3 * 86_400))]
            await harness.store.refresh()
            #expect(harness.store.restingHeartRate == (overSync ? 50 : 70))
        }
    }

    @Test("A match that waited for its heart rate is scored with the rates that came with it")
    func ratesComeWithTheHeartRate() async throws {
        for byHand in [false, true] {
            let harness = Harness(constants: .init(readsHealthOverSync: true), version: .current)
            defer { harness.tearDown() }
            let end = harness.clock.now.addingTimeInterval(-2 * 86_400)
            harness.health.maximum = nil
            harness.health.resting = nil
            harness.health.queued = [tennisMatch(endingAt: end, beatsPerMinute: nil)]
            harness.health.reread = harness.health.queued
            await harness.store.start()
            await harness.store.setEnabled(true)
            if byHand { await harness.store.setRestingHeartRateOverride(70) }
            #expect(harness.store.pendingWorkoutCount == 1 && harness.store.maximumHeartRate == 185)
            harness.clock.advance(hours: 3)
            harness.health.maximum = 178
            harness.health.resting = 50
            harness.health.reread = [tennisMatch(endingAt: end, beatsPerMinute: 140)]
            await harness.store.refresh()
            #expect(harness.activitySubmissions.bodies.count == 1 && harness.store.pendingWorkoutCount == 0)
            #expect(harness.store.maximumHeartRate == 178)
            #expect(harness.store.restingHeartRate == (byHand ? 70 : 50))
        }
    }

    @Test("An outing the server refused over a rounding is sent again once, and no other refusal is")
    func refusedOutingIsSentAgainOnce() async throws {
        // Unpaused. With times finer than the wire's milliseconds, the window
        // the server is sent falls short of the active time.
        for (fraction, secondAnswer) in [
            (0.0004, nil), (0.0004, .invalidRequest), (0, nil),
        ] as [(TimeInterval, SkillsAPIError?)] {
            let harness = Harness(version: .current)
            defer { harness.tearDown() }
            let end = harness.clock.now.addingTimeInterval(-600 + fraction)
            let start = harness.clock.now.addingTimeInterval(-3_600)
            let outing = RecordedCardioWorkout(
                id: workoutID, activity: .walking, start: start, end: end,
                heartRateSamples: [], activeEnergyKilocalories: nil, distanceMetres: 4_000,
                activityType: .walking, activeSeconds: end.timeIntervalSince(start))
            harness.health.queued = [outing]
            harness.health.reread = [outing]
            harness.activitySubmissions.fail(with: .invalidRequest)
            await harness.store.start()
            await harness.store.setEnabled(true)
            #expect(harness.activitySubmissions.bodies.count == 1)
            #expect(harness.store.pendingWorkoutCount == 0)

            harness.activitySubmissions.fail(with: secondAnswer)
            for _ in 0..<3 { await harness.store.refresh() }
            let bodies = harness.activitySubmissions.bodies
            #expect(bodies.count == (fraction > 0 ? 2 : 1))
            #expect(Set(bodies).count == 1)
            #expect(harness.store.pendingWorkoutCount == 0)
            #expect(harness.store.acceptedRandomEventAwardIDs
                == (fraction > 0 && secondAnswer == nil ? ["derived-" + workoutID] : []))
        }
    }

    @Test("A refused outing Health cannot show for a while keeps its second try")
    func refusedOutingKeepsItsSecondTryWhileHealthShowsNothing() async throws {
        let harness = Harness(version: .current)
        defer { harness.tearDown() }
        let start = harness.clock.now.addingTimeInterval(-3_600)
        let end = harness.clock.now.addingTimeInterval(-600 + 0.0004)
        let outing = RecordedCardioWorkout(
            id: workoutID, activity: .walking, start: start, end: end,
            heartRateSamples: [], activeEnergyKilocalories: nil, distanceMetres: 4_000,
            activityType: .walking, activeSeconds: end.timeIntervalSince(start))
        harness.health.queued = [outing]
        harness.activitySubmissions.fail(with: .invalidRequest)
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.activitySubmissions.bodies.count == 1)

        // Health answers with nothing, and no error, while its permission is off.
        harness.activitySubmissions.fail(with: nil)
        harness.clock.advance(hours: 48)
        for _ in 0..<2 { await harness.store.refresh() }
        #expect(harness.activitySubmissions.bodies.count == 1)

        harness.health.reread = [outing]
        await harness.store.refresh()
        #expect(harness.activitySubmissions.bodies.count == 2)
        #expect(harness.store.acceptedRandomEventAwardIDs == ["derived-" + workoutID])
    }

    @Test("An outing the server asks about is asked about again, byte for byte, until it is answered")
    func pendingOutingIsAskedAboutUntilItIsAnswered() async throws {
        let harness = Harness(version: .current, linkState: .pending)
        defer { harness.tearDown() }
        let outing = run(endingAt: harness.clock.now.addingTimeInterval(-600), minutes: 45, distanceMetres: 8_000)
        harness.health.queued = [outing]
        harness.health.reread = [outing]
        await harness.store.start()
        await harness.store.setEnabled(true)
        await harness.store.refresh()
        #expect(harness.activitySubmissions.bodies.count == 2)
        // It is recorded, and hearing the same question again changes nothing.
        #expect(harness.store.pendingWorkoutCount == 0)
        #expect(harness.store.awardRevision == 1)
        #expect(harness.store.acceptedRandomEventAwardIDs.isEmpty)

        // Nothing waits to be sent, so a try that fails says nothing and changes nothing.
        for failure in [SkillsAPIError.transport, .unauthorised, .invalidRequest] {
            harness.activitySubmissions.fail(with: failure)
            await harness.store.refresh()
            #expect(harness.store.errorMessage == nil, "\(failure)")
            #expect(harness.store.pendingWorkoutCount == 0 && harness.store.awardRevision == 1)
        }
        harness.settings.appWriteKey = ""
        await harness.store.refresh()
        #expect(harness.store.errorMessage == nil)
        harness.settings.appWriteKey = "write-key"

        harness.activitySubmissions.fail(with: nil)
        harness.activitySubmissions.settle(as: .linked)
        for _ in 0..<2 { await harness.store.refresh() }
        let bodies = harness.activitySubmissions.bodies
        #expect(bodies.count == 6)
        #expect(Set(bodies).count == 1)
        #expect(harness.store.awardRevision == 2)
        #expect(harness.store.acceptedRandomEventAwardIDs == ["derived-" + workoutID])
    }

    @Test("Open questions cost one try while the server is out of reach, and a final no ends the asking")
    func openQuestionsStopAtTheFirstFailureAndAtAFinalNo() async throws {
        let harness = Harness(version: .current, linkState: .pending)
        defer { harness.tearDown() }
        let newer = "11111111-1111-1111-1111-111111111111"
        harness.health.queued = [
            run(endingAt: harness.clock.now.addingTimeInterval(-7_200)),
            run(id: newer, endingAt: harness.clock.now.addingTimeInterval(-600)),
        ]
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.activitySubmissions.bodies.count == 2)

        harness.activitySubmissions.fail(with: .transport)
        await harness.store.refresh()
        #expect(harness.activitySubmissions.bodies.count == 3)

        // Held with a different figure: neither is asked about again.
        harness.activitySubmissions.fail(with: .conflict)
        for _ in 0..<2 { await harness.store.refresh() }
        #expect(harness.activitySubmissions.bodies.count == 5)
        #expect(harness.store.errorMessage == nil && harness.store.pendingWorkoutCount == 0)
        #expect([workoutID, newer].allSatisfy { harness.store.isRandomEventAwardUnpaid("derived-" + $0) })
    }

    @Test("An open question never takes the place of an outing still to be sent")
    func openQuestionGivesWayToANewOuting() async throws {
        let harness = Harness(constants: .init(maximumSubmissionsPerPass: 1), version: .current, linkState: .pending)
        defer { harness.tearDown() }
        let newer = "11111111-1111-1111-1111-111111111111"
        harness.health.queued = [run(endingAt: harness.clock.now.addingTimeInterval(-7_200))]
        await harness.store.start()
        await harness.store.setEnabled(true)
        harness.health.queued = [run(id: newer, endingAt: harness.clock.now.addingTimeInterval(-600))]
        await harness.store.refresh()
        let sent = try harness.activitySubmissions.bodies.map {
            try APIJSONCoding.decode(HealthActivitySubmission.self, from: $0).workoutUUID
        }
        #expect(sent == [workoutID, newer])
    }

    @Test("An indoor ride is submitted without the bike's own distance")
    func indoorRideSubmitsNoDistance() async throws {
        let harness = Harness(version: .current)
        defer { harness.tearDown() }
        let recorded = ride(endingAt: harness.clock.now.addingTimeInterval(-600), minutes: 15, beatsPerMinute: 145)
        harness.health.queued = [RecordedCardioWorkout(
            id: recorded.id, activity: .cycling, start: recorded.start, end: recorded.end,
            heartRateSamples: recorded.heartRateSamples, activeEnergyKilocalories: nil,
            distanceMetres: 15_300, activityType: .cycling, activeSeconds: 900, isIndoor: true)]
        harness.health.reread = harness.health.queued
        await harness.store.start()
        await harness.store.setEnabled(true)
        let submission = try APIJSONCoding.decode(
            HealthActivitySubmission.self, from: try #require(harness.activitySubmissions.bodies.first))
        #expect(submission.distanceMetres == nil)
        #expect(submission.method == .heartRateFallback)
        // What Health recorded still reaches a visitor's distance errand.
        let evidence = try await harness.store.randomEventEvidence(since: recorded.start)
        #expect(evidence.first?.workout.distanceMetres == 15_300)
    }

    @Test("A route that answers 404 then 503 keeps the submission queued, byte for byte")
    func unavailableRouteKeepsTheSubmissionQueued() async throws {
        let harness = Harness(version: .v6)
        defer { harness.tearDown() }
        harness.health.queued = [run(endingAt: harness.clock.now.addingTimeInterval(-600))]
        harness.activitySubmissions.fail(with: .server(status: 404))
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.activitySubmissions.bodies.count == 1)
        #expect(harness.store.pendingWorkoutCount == 1)

        harness.activitySubmissions.fail(with: .server(status: 503))
        await harness.store.refresh()
        let bodies = harness.activitySubmissions.bodies
        #expect(bodies.count == 2)
        #expect(bodies[0] == bodies[1])
        #expect(harness.store.pendingWorkoutCount == 1)

        harness.activitySubmissions.fail(with: nil)
        await harness.store.refresh()
        #expect(harness.activitySubmissions.bodies.count == 3)
        #expect(harness.store.pendingWorkoutCount == 0)
    }

    @Test("An award waiting when the app is updated is still there, and is sent as it was")
    func awardWaitingThroughAnUpdate() async throws {
        let harness = Harness(version: .v6)
        defer { harness.tearDown() }
        harness.health.queued = [run(endingAt: harness.clock.now.addingTimeInterval(-600))]
        harness.activitySubmissions.fail(with: .server(status: 503))
        await harness.store.start()
        await harness.store.setEnabled(true)
        #expect(harness.store.pendingWorkoutCount == 1)

        // The file as the app before this one left it: the same outbox beside
        // a record that has never heard of the visitors who ask for minutes.
        let folder = harness.directory.appendingPathComponent("Ironroad/CardioAwards", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let file = try #require(files.first)
        var saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let written = try #require((saved["workoutsByID"] as? [String: [String: Any]])?[workoutID])
        #expect(written["visitorSkill"] != nil, "the new app no longer writes what this test takes away")
        var older: [String: Any] = ["state": "queued", "activity": "running", "awardID": "health-" + workoutID, "skill": "endurance"]
        for key in ["xp", "start", "end", "updatedAt", "firstSeenAt"] { older[key] = written[key] }
        saved["workoutsByID"] = [workoutID: older]
        try JSONSerialization.data(withJSONObject: saved).write(to: file)

        harness.activitySubmissions.fail(with: nil)
        harness.health.queued = []
        let updated = CardioAwardStore(
            settings: harness.settings, persistence: CardioAwardPersistence(rootOverride: harness.directory),
            healthKit: harness.health, readBodyMass: { _, _ in 80 },
            submitAward: { _, _, _, body in try harness.submissions.submit(body) },
            submitHealthActivity: { _, _, _, body in try harness.activitySubmissions.submit(body) },
            now: { harness.clock.now }, version: .v6
        )
        await updated.start()
        let bodies = harness.activitySubmissions.bodies
        #expect(bodies.count >= 2)
        #expect(Set(bodies).count == 1)
        #expect(updated.pendingWorkoutCount == 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1, "a file was set aside")
    }

    @Test("A queued legacy award still sends identical bytes after the phone upgrades to an activity-capable version")
    func queuedLegacyAwardStillSendsIdenticalBytesAfterUpgrade() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let settings = configuredSettings()
        let scope = RecoveryEnergyScopeIdentity.make(baseURL: settings.cacheBaseURL, readKey: settings.readKey)
        let legacyAward = try CardioWorkoutScoring.award(
            for: ride(endingAt: Date(timeIntervalSince1970: 1_789_403_760).addingTimeInterval(-600)),
            bodyMassKilograms: 80, maximumHeartRate: 190
        )
        var document = CardioAwardLocalDocument(activationAt: Date(timeIntervalSince1970: 1_789_000_000))
        document.enabled = true
        document.outboxByAwardID[legacyAward.awardID] = try CardioAwardOutboxRequest(request: legacyAward)
        document.workoutsByID[workoutID] = CardioAwardWorkoutRecord(
            state: .queued, activity: .cycling, start: legacyAward.occurredAt.addingTimeInterval(-1_800),
            end: legacyAward.occurredAt, awardID: legacyAward.awardID, skill: legacyAward.skill,
            xp: legacyAward.xp, note: nil, updatedAt: legacyAward.occurredAt
        )
        // Written before this stage: no `activityOutboxBySubmissionID` key at all.
        let encoded = try JSONEncoder().encode(document)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "activityOutboxBySubmissionID")
        let withoutActivityOutbox = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(CardioAwardLocalDocument.self, from: withoutActivityOutbox)
        #expect(decoded.activityOutboxBySubmissionID.isEmpty)
        try await CardioAwardPersistence(rootOverride: directory).save(decoded, scope: scope)

        let harness = Harness(version: .v6)
        defer { harness.tearDown() }
        let store = CardioAwardStore(
            settings: settings, persistence: CardioAwardPersistence(rootOverride: directory),
            healthKit: harness.health, readBodyMass: { _, _ in 80 },
            submitAward: { _, _, _, body in try harness.submissions.submit(body) },
            submitHealthActivity: { _, _, _, body in try harness.activitySubmissions.submit(body) },
            now: { harness.clock.now }, version: .v6
        )
        await store.start()
        #expect(harness.submissions.bodies.count == 1)
        #expect(harness.submissions.bodies.first == document.outboxByAwardID[legacyAward.awardID]?.body)
    }
}

@Suite("HealthKit workout client")
struct HealthKitWorkoutClientTests {

    @Test("The activity table maps what Ironroad scores and nothing else")
    func activityTableCoversTheNamedCases() {
        #expect(HealthKitWorkoutClient.activity(for: .cycling) == .cycling)
        #expect(HealthKitWorkoutClient.activity(for: .handCycling) == .cycling)
        #expect(HealthKitWorkoutClient.activity(for: .running) == .running)
        #expect(HealthKitWorkoutClient.activity(for: .walking) == .walking)
        #expect(HealthKitWorkoutClient.activity(for: .hiking) == .hiking)
        #expect(HealthKitWorkoutClient.activity(for: .swimming) == .swimming)
        #expect(HealthKitWorkoutClient.activity(for: .rowing) == .rowing)
        #expect(HealthKitWorkoutClient.activity(for: .elliptical) == .elliptical)
        #expect(HealthKitWorkoutClient.activity(for: .stairClimbing) == .stairClimbing)
        #expect(HealthKitWorkoutClient.activity(for: .highIntensityIntervalTraining) == .intervalTraining)
        #expect(HealthKitWorkoutClient.activity(for: .jumpRope) == .jumpRope)
        // Lifting is Hevy's; mobility and mindfulness are pr-flex-prayer's.
        #expect(HealthKitWorkoutClient.activity(for: .traditionalStrengthTraining) == nil)
        #expect(HealthKitWorkoutClient.activity(for: .functionalStrengthTraining) == nil)
        #expect(HealthKitWorkoutClient.activity(for: .coreTraining) == nil)
        #expect(HealthKitWorkoutClient.activity(for: .yoga) == nil)
        #expect(HealthKitWorkoutClient.activity(for: .flexibility) == nil)
        #expect(HealthKitWorkoutClient.activity(for: .cooldown) == nil)
        #expect(HealthKitWorkoutClient.activity(for: .mindAndBody) == nil)
    }

    @Test("The D6 activity-type table covers every ActivityType, and maps four unscored HK types to nil")
    func activityTypeTableCoversTheRegistry() {
        let mapped: [HKWorkoutActivityType: ActivityType] = [
            .walking: .walking, .hiking: .hiking, .running: .running, .trackAndField: .running,
            .cycling: .cycling, .handCycling: .cycling, .swimming: .swimming, .waterFitness: .swimming,
            .rowing: .rowing, .elliptical: .elliptical, .stairClimbing: .stairClimbing,
            .highIntensityIntervalTraining: .intervals, .crossTraining: .crossTraining,
            .mixedCardio: .mixedCardio, .jumpRope: .jumpRope, .tennis: .tennis, .badminton: .badminton,
            .golf: .golf, .yoga: .yoga, .pilates: .pilates,
        ]
        for (hkType, expected) in mapped {
            #expect(HealthKitWorkoutClient.activityType(for: hkType) == expected, "\(hkType)")
        }
        // Stretching is only ever recorded here, and never read from Health.
        #expect(Set(mapped.values).union([.stretching]) == Set(ActivityType.allCases))
        // Yoga and Pilates are scored (above); these four remain unscored.
        #expect(HealthKitWorkoutClient.activityType(for: .flexibility) == nil)
        #expect(HealthKitWorkoutClient.activityType(for: .mindAndBody) == nil)
        #expect(HealthKitWorkoutClient.activityType(for: .cooldown) == nil)
        #expect(HealthKitWorkoutClient.activityType(for: .traditionalStrengthTraining) == nil)
    }
}

extension CardioAwardStoreTests {
    @Test("Only a matching accepted receipt authorises a visitor proof", arguments: [ScoringVersion.v5, .current])
    func visitorProofRejectsConflictAndPreservesLocalWorkoutProvenance(version: ScoringVersion) async throws {
        let accepted = Harness(version: version)
        defer { accepted.tearDown() }
        let original = ride(endingAt: accepted.clock.now, beatsPerMinute: 100)
        let outing = RecordedCardioWorkout(id: original.id, activity: .walking,
            start: original.start, end: original.end, heartRateSamples: original.heartRateSamples,
            activeEnergyKilocalories: original.activeEnergyKilocalories, distanceMetres: 5_400,
            activityType: .walking, activeSeconds: original.duration)
        accepted.health.queued = [outing]
        accepted.health.reread = [outing]
        await accepted.store.start()
        await accepted.store.setEnabled(true)
        // Whichever route paid it, the claim is the older award's id.
        #expect(accepted.activitySubmissions.bodies.count == (version.activity == nil ? 0 : 1))
        let awardID = CardioWorkoutScoring.awardID(for: outing)
        #expect(accepted.store.acceptedRandomEventAwardIDs == [awardID])
        let evidence = try await accepted.store.randomEventEvidence(since: outing.start)
        #expect(evidence.first?.workout.distanceMetres == 5_400)
        #expect(evidence.first?.awardID == awardID)

        let conflicted = Harness(version: version)
        defer { conflicted.tearDown() }
        conflicted.health.queued = [outing]
        conflicted.health.reread = [outing]
        conflicted.submissions.fail(with: .conflict)
        conflicted.activitySubmissions.fail(with: .conflict)
        await conflicted.store.start()
        await conflicted.store.setEnabled(true)
        #expect(conflicted.store.acceptedRandomEventAwardIDs.isEmpty)
        #expect(try await conflicted.store.randomEventEvidence(since: outing.start).isEmpty)

        // The server has asked "Same activity?" and paid nothing yet, so a
        // visitor may keep the outing in hand and may not claim for it.
        guard version.activity != nil else { return }
        let pending = Harness(version: version, linkState: .pending)
        defer { pending.tearDown() }
        pending.health.queued = [outing]
        pending.health.reread = [outing]
        await pending.store.start()
        await pending.store.setEnabled(true)
        #expect(pending.activitySubmissions.bodies.count == 1)
        #expect(pending.store.acceptedRandomEventAwardIDs.isEmpty)
        #expect(try await pending.store.randomEventEvidence(since: outing.start).map(\.awardID) == [awardID])
    }
}


@Suite("Cardio persistence median compatibility")
struct CardioAwardMedianCompatibilityTests {
    private let legacyRecord = Data(#"{"state":"recorded","activity":"cycling","start":0,"end":60,"updatedAt":60,"medianPercentOfMaximum":72,"maximumHeartRate":190}"#.utf8)
    private let legacySummary = Data(#"{"awardID":"derived-old","skill":"endurance","xp":100,"occurredAt":60,"recordedAt":60,"duplicate":false,"medianPercentOfMaximum":72,"maximumHeartRate":190}"#.utf8)

    @Test func historicalMedianSurvivesLoadAndSaveOnMaximumScale() throws {
        let record = try JSONDecoder().decode(CardioAwardWorkoutRecord.self, from: legacyRecord)
        let summary = try JSONDecoder().decode(CardioAwardRecordedSummary.self, from: legacySummary)
        #expect(record.medianIntensityPercent == 72)
        #expect(summary.medianIntensityPercent == 72)
        // Settings treats nil as the historical maximum scale, never reserve.
        #expect(record.intensityBasis == nil)
        #expect(summary.intensityBasis == nil)
        #expect(record.restingHeartRate == nil)
        #expect(summary.restingHeartRate == nil)
        let savedRecord = try JSONEncoder().encode(record)
        let savedSummary = try JSONEncoder().encode(summary)
        #expect(try JSONDecoder().decode(CardioAwardWorkoutRecord.self, from: savedRecord) == record)
        #expect(try JSONDecoder().decode(CardioAwardRecordedSummary.self, from: savedSummary) == summary)
        for data in [savedRecord, savedSummary] {
            let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(object["medianPercentOfMaximum"] as? Double == 72)
        }
    }

    @Test func reserveMedianRoundTripsWithItsExplicitScale() throws {
        var record = try JSONDecoder().decode(CardioAwardWorkoutRecord.self, from: legacyRecord)
        var summary = try JSONDecoder().decode(CardioAwardRecordedSummary.self, from: legacySummary)
        record.medianIntensityPercent = 61
        record.intensityBasis = .reserve
        record.restingHeartRate = 50
        summary.medianIntensityPercent = 61
        summary.intensityBasis = .reserve
        summary.restingHeartRate = 50
        #expect(try JSONDecoder().decode(CardioAwardWorkoutRecord.self, from: JSONEncoder().encode(record)) == record)
        #expect(try JSONDecoder().decode(CardioAwardRecordedSummary.self, from: JSONEncoder().encode(summary)) == summary)
    }

    @Test func documentsBeforeScoringDetailsStillDecode() throws {
        for (index, data) in [legacyRecord, legacySummary].enumerated() {
            var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            object.removeValue(forKey: "medianPercentOfMaximum")
            let withoutMedian = try JSONSerialization.data(withJSONObject: object)
            if index == 0 {
                #expect(try JSONDecoder().decode(CardioAwardWorkoutRecord.self, from: withoutMedian).medianIntensityPercent == nil)
            } else {
                #expect(try JSONDecoder().decode(CardioAwardRecordedSummary.self, from: withoutMedian).medianIntensityPercent == nil)
            }
        }
    }
}

@MainActor
final class CardioSettingsPresentationTests: XCTestCase {
    /// The page must say everything that leaves the phone, and the sentence must
    /// read to its last word on the narrowest ones.
    func testWhatLeavesThePhoneReadsToItsEndOnNarrowPhones() async throws {
        try ReleaseCheck.leavesOut("measures words on a narrower iPhone than the one it is for")
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-600))]
        await harness.store.start()
        await harness.store.setEnabled(true)
        XCTAssertEqual(harness.store.state.detail,
            "Heart-rate readings stay on this iPhone. Ironroad's server gets the type, times, distance, climb and power, plus one XP figure if heart rate is used.")
        for width: CGFloat in [375, 320] {
            let host = try WorkoutViewHost(PhoneSettingsPage(title: "Every workout counts", identifier: "cardio-test") {
                SettingsCardioSection(store: harness.store)
            }.frame(width: width).preferredColorScheme(.dark))
            defer { host.close() }
            _ = try await host.renderedText(test: self, name: "cardio-page-\(Int(width))") {
                $0.contains("maximum heart rate")
            }
            try host.scrollMainContentToBottom()
            let text = try await host.renderedText(test: self, name: "cardio-what-leaves-the-phone-\(Int(width))") {
                $0.contains("climb") && $0.contains("if heart rate is used")
            }
            XCTAssertTrue(text.contains("climb") && text.contains("if heart rate is used"), text)
        }
    }

    func testAHeartRateBeingTypedMovesUpClearOfTheKeyboard() async throws {
        try ReleaseCheck.leavesOut("measures a field above the keyboard")
        let harness = Harness()
        defer { harness.tearDown() }
        await harness.store.start()
        await harness.store.setEnabled(true)
        for entry in ["Set a maximum in bpm", "Set a resting rate in bpm"] {
            let host = try WorkoutViewHost.settingsPanel(
                PhoneSettingsPage(title: "Every workout counts", identifier: "cardio-test") {
                    SettingsCardioSection(store: harness.store)
                })
            defer { host.close() }
            try await Task.sleep(for: .milliseconds(350))
            let (field, keyboard) = try await host.typing(in: entry, clearance: 10)
            XCTAssertLessThan(field.maxY, keyboard.minY - 10, entry)
        }
    }

    func testRestingRateSourcesAndRecordedReserveWorkingRender() async throws {
        try ReleaseCheck.leavesOut("reads the words about a heart rate")
        let harness = Harness()
        defer { harness.tearDown() }
        harness.health.queued = [ride(endingAt: harness.clock.now.addingTimeInterval(-600), beatsPerMinute: 136)]
        await harness.store.start()
        await harness.store.setEnabled(true)
        let host = try WorkoutViewHost(PhoneSettingsPage(title: "Every workout counts", identifier: "cardio-test") {
            SettingsCardioSection(store: harness.store)
        }.preferredColorScheme(.dark))
        defer { host.close() }

        let health = try await host.renderedText(test: self, name: "cardio-health-resting") {
            $0.contains("resting heart rate") && $0.contains("50 bpm")
        }
        XCTAssertTrue(health.contains("50 bpm"), health)
        XCTAssertTrue(health.contains("fortnight"), health)
        XCTAssertTrue(health.contains("base xp"), health)

        await harness.store.setRestingHeartRateOverride(70)
        let manual = try await host.renderedText(test: self, name: "cardio-manual-resting") {
            $0.contains("70 bpm") && $0.contains("set by you")
        }
        XCTAssertTrue(manual.contains("70 bpm") && manual.contains("set by you"), manual)

        harness.health.restingReadError = NSError(domain: "HealthKitTest", code: 1)
        await harness.store.setRestingHeartRateOverride(nil)
        let assumed = try await host.renderedText(test: self, name: "cardio-assumed-resting") {
            $0.contains("60 bpm") && $0.contains("assumed")
        }
        XCTAssertTrue(assumed.contains("60 bpm") && assumed.contains("assumed"), assumed)
        try host.scrollMainContentToBottom()
        let working = try await host.renderedText(test: self, name: "cardio-recorded-reserve-working") {
            $0.contains("61% of reserve")
        }
        XCTAssertTrue(working.contains("61% of reserve"), working)
        XCTAssertTrue(working.contains("rest 50, max 190"), working)
    }
}
