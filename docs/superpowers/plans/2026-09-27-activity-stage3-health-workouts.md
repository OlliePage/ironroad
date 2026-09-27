# Activity scoring, stage 3 — Health workouts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let an Apple Health workout reach the server as the D6 summary, be scored there by the shared scorer, and found an activity award (its one-off rewards follow at stage 4's settlement), so that a Health row and a Hevy row with the same evidence earn the same; the whole path stays switched off until stage 5.

**Architecture:** The phone sends a summary (type, start, end, active time, distance, average power, its own method, and, only for heart-rate scoring, the heart-rate figure it computed on-device) to a new route, `POST /activities/health`. The server validates it, turns it into an `ActivityRecord`, scores it with `ActivityScoring.score` (the heart-rate path accepts the phone's attested figure, bounded), and founds the activity through stage 2's `writeFoundingActivity`. It rolls no loot: stage 4 settles each activity once from order-free inputs, calling the reward sequence this stage extracts from the legacy Health path. Two independent switches keep it off: the phone uses the new route only when `ScoringVersion.current.activity != nil` (still v5), and the server answers 503 unless `ACTIVITY_SCORING_ENABLED` is true (default false). Legacy `POST /awards/derived` and every queued legacy request are untouched.

**Tech Stack:** Swift 6.2, Swift Testing, SwiftPM, GRDB, Hummingbird, SwiftUI/HealthKit (iPhone target), XcodeGen via `scripts/regenerate-project.sh`.

**Spec:** `docs/superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md` (D1, D2, D6, Phase 2's Health bullet, Phase 3's Health row), stage-1 plan `docs/superpowers/plans/2026-09-22-activity-scoring-stage1-shared-scorer.md`, stage-2 plan `docs/superpowers/plans/2026-09-27-activity-stage2-hevy-rows.md` (its *Contract shared by stages 2–5* applies, as amended by `docs/superpowers/plans/2026-09-27-activity-owner-decisions-addendum.md`).

## Owner decisions (27 September 2026, 17:45 UTC)

Ollie answered the nine questions listed in the stage-2 plan. For this stage:

- **Loot (decision 2):** must be the same whichever app's record arrives first. This stage therefore rolls nothing when a Health activity is founded (Task 3); stage 4 settles each activity once with seeded draws.
- **Energy (decision 1):** Health-founded activities stay at Energy 1.
- **Unchanged here:** ties to Health (5), one activity per Hevy entry (7), Health duplicates pay twice (8), Flexibility day at midnight Europe/London (9). General cardio (3) is Hevy-only; the Health mapping in Task 6 is unchanged. The timing grace (4) and Adventure Log placement (6) are stages 4 and 5.

## Global Constraints

- **Entry gate:** stage 2 and `docs/superpowers/plans/2026-09-27-activity-owner-decisions-addendum.md` are merged to master. Branch off master at build time; claim `pr-health-activity`.
- **Switched off, twice.** `ScoringVersion.current` stays `.v5` (pins: `ScoringWorkoutProcessorTests.swift:155`, `ScoringVersionV6Tests.v6IsRegisteredButNotCurrent`, `CardioWorkoutScoringTests` "The default version is the current one"). `ACTIVITY_SCORING_ENABLED` defaults to false and the route answers 503 while it is false. Stage 4 must exist before stage 5 turns either on; before linking, a row logged in both apps would pay twice.
- **D6, what leaves the phone:** activity type, start, end, active duration, distance, average power, the phone's method, the Health workout UUID and a source revision, and one number derived from heart rate (`heartRateBaseXP`) only when the method is heart-rate fallback. Never a heart-rate series, segment list, GPS route, energy or any other raw sample (decision 16). `HealthKitWorkoutClientTests.noUnscopedHeartRateQueryExists` must keep passing.
- **Legacy stays byte-for-byte.** `DerivedAwardRequest`, `/awards/derived`, `CardioAwardOutboxRequest` and every queued legacy body keep their exact bytes and keys (`CardioAwardStoreTests` "A transport failure keeps the exact body and retries it byte for byte" stays green).
- The server's score is authoritative; the phone's method is recorded for audit only. The server never trusts a phone figure except the bounded heart-rate one, which it cannot recompute because the samples stay on the phone.
- Scorer change is additive: `ActivityScoringMatchesSignOffTests` and `ActivityScoringTests` must pass unchanged.
- One-off rewards (drops, pets, clue scrolls, Kinetics, the equipment pilot roll, the Roadwarden's arrival, the outcome and its pushes) are never rolled when a Health activity is founded. Stage 4 settles every activity once, with seeded draws, so the loot is the same whichever app's record arrives first (owner decision 2, 27 September 2026). The legacy `/awards/derived` path keeps rolling at record time, unchanged.
- A Health-founded activity is credited at Energy 1 (owner decision 1; the addendum's Task A3 leaves its `energy_workout_id` NULL).
- Migrations: this stage needs none (stage 2's tables carry `heart_rate_base_xp`). If one becomes necessary, append after master's last at build time.
- Storage: `SPM=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/activity-stage3-$(date +%m%d)/spm`; Xcode `-derivedDataPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/activity-stage3-$(date +%m%d)/dd -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages`.
- UK English; every new string registered and passing `DisplayCopyPolicy`.

## Review Focus

1. **A phone on this build while the server is older, or has the flag off:** the new route answers 404 or 503; the submission must stay queued with identical bytes and retry later, never be dropped as invalid. Pinned by `unavailableRouteKeepsTheSubmissionQueued` (Task 6).
2. **A heart-rate figure larger than any real effort could produce** (a buggy or hostile client): refused as `heartRateUnscoreable`, not paid. Pinned by `attestedHeartRateAboveTheBandCeilingIsRefused` (Task 1).
3. **A Health endurance workout under v6 and the Roadwarden:** a visit must be completable by a Health endurance activity, using the phone's existing `derived-<uuid>` proof id. Pinned by `roadwardenCompletesFromAHealthActivity` (Task 4); arrival from an activity is pinned at settlement in stage 4.
4. **The same Health workout submitted twice, or with a changed body:** one activity; the changed body is a 409, and the phone marks it recorded with a note rather than retrying for ever. Pinned by `sameSubmissionTwiceIsDuplicate` and `changedBodyIsConflict` (Task 3).
5. **An upgraded phone with a legacy award already queued:** it sends the legacy bytes to `/awards/derived` exactly as before. Pinned by `queuedLegacyAwardStillSendsIdenticalBytesAfterUpgrade` (Task 6).

## File structure

- Modify `Sources/IronroadCore/ActivityScoring.swift` — `ActivityEvidence.attestedHeartRateBaseXP` and its branch.
- Modify `Sources/IronroadCore/ActivityAwards.swift` — `ActivityRecord.heartRateBaseXP`.
- Create `Sources/IronroadCore/HealthActivities.swift` — wire request, validation, receipt.
- Create `Sources/IronroadPersistence/SQLiteHealthActivityStore.swift`; modify `Sources/IronroadPersistence/SQLiteDerivedAwardStore.swift` (extract the shared reward sequence), `Sources/IronroadPersistence/SQLiteActivityAwards.swift`, `Sources/IronroadPersistence/SQLiteRandomEventStore.swift` (Roadwarden proof and generalised arrival).
- Modify `Sources/IronroadServer/Stores.swift` (protocol), `ServerConfiguration.swift`, `ServerStores.swift`, `ServerComposition.swift`, `WebhookRouter.swift`.
- Modify `Apps/iOS/HealthKitWorkoutClient.swift`, `Sources/IronroadCore/CardioWorkoutScoring.swift` (`RecordedCardioWorkout` fields), `Apps/iOS/CardioAwardStore.swift`, `Apps/iOS/CardioAwardPersistence.swift`, `Apps/Shared/SkillsAPIClient.swift`.
- Tests: `Tests/IronroadCoreTests/ActivityScoringTests.swift`, `Tests/IronroadCoreTests/HealthActivitiesTests.swift`, `Tests/IronroadPersistenceTests/SQLiteHealthActivityStoreTests.swift`, `Tests/IronroadServerTests/HealthActivityRouteTests.swift`, `Tests/IronroadServerTests/ServerConfigurationTests.swift`, `AppsTests/iOS/CardioAwardStoreTests.swift`.

---

### Task 1: The scorer accepts an attested heart-rate figure

**Files:**
- Modify: `Sources/IronroadCore/ActivityScoring.swift` (`ActivityEvidence`, the heart-rate branch of `score`, `invalidityReason`)
- Modify: `Sources/IronroadCore/ActivityAwards.swift` (`ActivityRecord` gains `heartRateBaseXP: Double? = nil` as its last init parameter; `evidence(…)` passes it)
- Modify: `Sources/IronroadPersistence/SQLiteActivityAwards.swift` (`writeFoundingActivity` passes `heartRateBaseXP: record.heartRateBaseXP` to `insertActivityRecord`)
- Test: `Tests/IronroadCoreTests/ActivityScoringTests.swift`

**Interfaces:**
- Produces: `ActivityEvidence.attestedHeartRateBaseXP: Double?` (init label `attestedHeartRateBaseXP:`, default nil, after `heartRateReference`). Order of methods becomes: validate, flexibility, distance, power, heart-rate segments, **attested heart rate**, duration estimate. Attested figure bound: `0 ≤ x ≤ max(pointsPerMinuteByBand) × mepScale × (activeSeconds ?? elapsedSeconds) / 60`; outside it, or with no duration, the result is `.invalid` / `.heartRateUnscoreable`.

- [x] **Step 1: Write the failing tests** — append inside `ActivityScoringTests`:

```swift
    @Test func attestedHeartRateScoresLikeTheSegmentsItCameFrom() throws {
        let reference = CardioXP.HeartRateReference(maximumHeartRate: 190, restingHeartRate: 60)
        let onPhone = try score(ActivityEvidence(
            activity: .tennis, source: .health, activeSeconds: 3600,
            heartRateSegments: [CardioXP.HeartRateSegment(beatsPerMinute: 150, duration: 3600)],
            heartRateReference: reference))
        let onServer = try score(ActivityEvidence(
            activity: .tennis, source: .health, activeSeconds: 3600, attestedHeartRateBaseXP: onPhone.baseXP))
        #expect(onServer == onPhone)
    }

    @Test func attestedHeartRateNeverOutranksPerformance() throws {
        let row = try score(ActivityEvidence(activity: .rowing, source: .health, activeSeconds: 300,
                                             distanceMetres: 1000, attestedHeartRateBaseXP: 5000))
        #expect(row.method == .performanceDistance && abs(row.baseXP - 700) < 1e-9)
    }

    @Test func attestedHeartRateAboveTheBandCeilingIsRefused() throws {
        let cardio = ScoringVersion.v6.cardio
        let ceiling = (cardio.pointsPerMinuteByBand.max() ?? 0) * cardio.mepScale * 60
        let over = try score(ActivityEvidence(activity: .tennis, source: .health, activeSeconds: 3600,
                                              attestedHeartRateBaseXP: ceiling + 1))
        #expect(over.method == .invalid && over.explanation == .heartRateUnscoreable)
        let noTime = try score(ActivityEvidence(activity: .tennis, source: .health, attestedHeartRateBaseXP: 10))
        #expect(noTime.method == .invalid)
        let negative = try score(ActivityEvidence(activity: .tennis, source: .health, activeSeconds: 60,
                                                  attestedHeartRateBaseXP: -1))
        #expect(negative.method == .invalid && negative.explanation == .invalidMeasurement)
    }
```

- [x] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter ActivityScoringTests`
Expected: compile failure, `extra argument 'attestedHeartRateBaseXP' in call`.

- [x] **Step 3: Implement** — add the stored property and init parameter; add `evidence.attestedHeartRateBaseXP` to the `measurements` array in `invalidityReason` (so negative or NaN is `invalidMeasurement`); then, directly after the heart-rate-segments branch and before the duration estimate:

```swift
        // Heart-rate samples stay on the phone (decision 16), so a Health
        // summary carries the heart-rate path's figure, never the series.
        // It is bounded by the top band held for the whole session.
        if let attested = evidence.attestedHeartRateBaseXP {
            guard let seconds = evidence.activeSeconds ?? evidence.elapsedSeconds, seconds > 0,
                  attested <= (cardio.pointsPerMinuteByBand.max() ?? 0) * cardio.mepScale * seconds / 60 else {
                return .unscored(.invalid, .heartRateUnscoreable)
            }
            return ActivityScore(
                method: .heartRateFallback, baseXP: attested,
                skillShares: shares(attested, entry: entry, activeSeconds: seconds, rules: rules),
                explanation: .scoredFromHeartRate, speedFactor: nil
            )
        }
```

  In `ActivityRecord`, add `public let heartRateBaseXP: Double?` and pass `attestedHeartRateBaseXP: heartRateBaseXP` in `evidence(…)`.

- [x] **Step 4: Run the Core and calibration suites**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "ActivityScoringTests|ActivityScoringMatchesSignOffTests|ActivityAwardsTests|SQLiteActivityAwardTests"`
Expected: PASS; the sign-off cross-check is unchanged.

- [x] **Step 5: Commit**

```bash
git add Sources/IronroadCore/ActivityScoring.swift Sources/IronroadCore/ActivityAwards.swift Sources/IronroadPersistence/SQLiteActivityAwards.swift Tests/IronroadCoreTests/ActivityScoringTests.swift
git commit -m "core: score a bounded, attested heart-rate figure when samples stay on the phone"
```

---

### Task 2: The Health activity wire contract

**Files:**
- Create: `Sources/IronroadCore/HealthActivities.swift`
- Test: `Tests/IronroadCoreTests/HealthActivitiesTests.swift`

**Interfaces:**
- Produces:

```swift
public struct HealthActivitySubmission: Codable, Sendable, Equatable {
    public let submissionID: String        // "health-<lowercase uuid>", equal to the record id
    public let workoutUUID: String         // lowercase HK UUID
    public let sourceRevision: Int         // 1; HK workouts are immutable (D6 names a revision)
    public let activity: ActivityType
    public let startedAt: Date
    public let endedAt: Date
    public let activeSeconds: Double?
    public let distanceMetres: Double?
    public let averageWatts: Double?
    public let method: ActivityScoreMethod // the phone's, for audit
    public let heartRateBaseXP: Double?    // present iff method == .heartRateFallback
    public let formulaVersion: Int
}
public enum HealthActivityValidationError: Error, Equatable {
    case malformedID, invalidInterval, occurredInTheFuture, invalidMeasurement,
         heartRateFigureWithoutHeartRateMethod, missingHeartRateFigure, unsupportedFormulaVersion, unsupportedRevision
}
public enum HealthActivities {
    public static let keys: [String]       // the exact JSON keys, for decodeExactJSON
    public static let maximumBodyBytes = 4_096
    public static func validate(_: HealthActivitySubmission, now: Date,
                                maximumFutureSkewSeconds: Double = 300) throws(HealthActivityValidationError) -> ActivityRecord
}
public struct HealthActivityReceiptPayload: Codable, Sendable, Equatable {
    public let submissionID: String
    public let activityID: String
    public let linkState: ActivityLinkState
    public let method: ActivityScoreMethod
    public let explanation: String         // ActivityScoreCopy message
    public let baseXP: [WorkoutXPAttributionPayload]
    public let duplicate: Bool
}
```

- [x] **Step 1: Write the failing tests** — create `Tests/IronroadCoreTests/HealthActivitiesTests.swift`:

```swift
import Foundation
import Testing
@testable import IronroadCore

private let now = Date(timeIntervalSince1970: 1_758_300_000)
private let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

private func submission(
    id: String = "health-\(uuid)", start: Date = now.addingTimeInterval(-1800), end: Date = now.addingTimeInterval(-600),
    active: Double? = 1200, distance: Double? = 4000, method: ActivityScoreMethod = .performanceDistance,
    heartRate: Double? = nil, version: Int = 6, revision: Int = 1
) -> HealthActivitySubmission {
    HealthActivitySubmission(submissionID: id, workoutUUID: uuid, sourceRevision: revision, activity: .running,
                             startedAt: start, endedAt: end, activeSeconds: active, distanceMetres: distance,
                             averageWatts: nil, method: method, heartRateBaseXP: heartRate, formulaVersion: version)
}

@Suite("Health activity wire contract")
struct HealthActivitiesTests {

    @Test func aValidSummaryBecomesAnExactWindowRecord() throws {
        let record = try HealthActivities.validate(submission(), now: now)
        #expect(record.recordID == "health-\(uuid)" && record.source == .health)
        #expect(record.windowIsExact && record.occurredAt == now.addingTimeInterval(-600))
        #expect(record.elapsedSeconds == 1200 && record.activeSeconds == 1200 && record.distanceMetres == 4000)
    }

    @Test func refusals() {
        let cases: [(HealthActivitySubmission, HealthActivityValidationError)] = [
            (submission(id: "derived-\(uuid)"), .malformedID),
            (submission(id: "health-\(uuid.uppercased())"), .malformedID),
            (submission(start: now, end: now.addingTimeInterval(-1)), .invalidInterval),
            (submission(active: 5000), .invalidInterval),
            (submission(start: now, end: now.addingTimeInterval(301)), .occurredInTheFuture),
            (submission(distance: -1), .invalidMeasurement),
            (submission(heartRate: 100), .heartRateFigureWithoutHeartRateMethod),
            (submission(method: .heartRateFallback), .missingHeartRateFigure),
            (submission(version: 5), .unsupportedFormulaVersion),
            (submission(revision: 0), .unsupportedRevision),
        ]
        for (value, expected) in cases {
            #expect(throws: expected) { try HealthActivities.validate(value, now: now) }
        }
    }

    @Test func wireKeysAreExactlyTheD6Summary() throws {
        let object = try JSONSerialization.jsonObject(with: APIJSONCoding.encode(submission())) as! [String: Any]
        #expect(Set(object.keys) == Set(HealthActivities.keys))
        #expect(!HealthActivities.keys.contains { $0.lowercased().contains("sample") || $0.lowercased().contains("segment") })
    }
}
```

  Check `APIJSONCoding.encode`'s exact name in `Sources/IronroadCore/APIJSONCoding.swift` before running; it is the encoder the phone uses for queued bodies. Optional keys encode as absent when nil; `HealthActivities.keys` lists all twelve and the route's exact-key decoder must accept a subset (see Task 5).

- [x] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter HealthActivitiesTests`
Expected: compile failure, `cannot find 'HealthActivitySubmission' in scope`.

- [x] **Step 3: Implement `Sources/IronroadCore/HealthActivities.swift`** with the types above and:

```swift
    public static func validate(_ s: HealthActivitySubmission, now: Date,
                                maximumFutureSkewSeconds: Double = 300) throws(HealthActivityValidationError) -> ActivityRecord {
        let uuidPattern = #"\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z"#
        guard s.workoutUUID.range(of: uuidPattern, options: .regularExpression) != nil,
              s.submissionID == ActivityAwards.healthRecordID(workoutUUID: s.workoutUUID),
              s.submissionID == "health-" + s.workoutUUID else { throw .malformedID }
        guard s.sourceRevision >= 1 else { throw .unsupportedRevision }
        guard s.startedAt.timeIntervalSince1970.isFinite, s.endedAt.timeIntervalSince1970.isFinite,
              s.endedAt > s.startedAt else { throw .invalidInterval }
        guard s.endedAt.timeIntervalSince(now) <= maximumFutureSkewSeconds else { throw .occurredInTheFuture }
        for value in [s.activeSeconds, s.distanceMetres, s.averageWatts, s.heartRateBaseXP].compactMap({ $0 }) {
            guard value.isFinite, value >= 0 else { throw .invalidMeasurement }
        }
        let elapsed = s.endedAt.timeIntervalSince(s.startedAt)
        if let active = s.activeSeconds, active > elapsed { throw .invalidInterval }
        if s.method == .heartRateFallback, s.heartRateBaseXP == nil { throw .missingHeartRateFigure }
        if s.method != .heartRateFallback, s.heartRateBaseXP != nil { throw .heartRateFigureWithoutHeartRateMethod }
        guard ScoringVersion.supported(id: s.formulaVersion)?.activity != nil else { throw .unsupportedFormulaVersion }
        return ActivityRecord(
            recordID: s.submissionID, source: .health, sourceWorkoutID: s.workoutUUID, activity: s.activity,
            windowStart: s.startedAt, windowEnd: s.endedAt, windowIsExact: true, occurredAt: s.endedAt,
            activeSeconds: s.activeSeconds, elapsedSeconds: elapsed, distanceMetres: s.distanceMetres,
            averageWatts: s.averageWatts, heartRateBaseXP: s.heartRateBaseXP)
    }
```

- [x] **Step 4: Run** — `./scripts/test.sh --scratch-path "$SPM" --filter HealthActivitiesTests` → PASS.

- [x] **Step 5: Commit**

```bash
git add Sources/IronroadCore/HealthActivities.swift Tests/IronroadCoreTests/HealthActivitiesTests.swift
git commit -m "core: the Health activity summary contract (D6)"
```

---

### Task 3: Recording a Health activity: XP now, one-off rewards at settlement

Owner decision 2 (27 September 2026) requires loot to be the same whichever app's record arrives first. A Health record therefore founds its activity and is credited XP in this transaction, but rolls nothing. Drops, pets, clue scrolls, Kinetics, the equipment pilot roll, the Roadwarden's arrival and the outcome all happen once, when stage 4 *settles* the activity from order-free inputs. This task extracts the reward sequence so that settlement can call it with seeded draws; the legacy `/awards/derived` path keeps calling it with random draws, byte-for-byte as today. Everything stays switched off, so no player ever sees an activity without its rewards: stage 4 lands before stage 5 turns anything on.

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteDerivedAwardStore.swift` — extract the post-claim reward sequence into a file-level function without changing behaviour.
- Create: `Sources/IronroadPersistence/SQLiteHealthActivityStore.swift`
- Modify: `Sources/IronroadServer/Stores.swift` (protocol)
- Test: `Tests/IronroadPersistenceTests/SQLiteHealthActivityStoreTests.swift`

**Interfaces:**
- Consumes: Tasks 1–2; stage 2's `writeFoundingActivity`; the addendum's Energy rule (a Health-founded activity's `energy_workout_id` is NULL).
- Produces:
  - `struct SessionRewardContext { let awardID: String; let title: String; let occurredAt: Date; let receivedAt: Date; let beforeTotals: [SkillTotals]; let baseXPBySkill: [Skill: Double]; let draws: SessionRewardDraws; let roadwarden: (proofID: String, enduranceBaseXP: Double)?; let opensOutcome: Bool; let eventID: String }`.
  - `func recordSessionRewards(_ context: SessionRewardContext, rules: HealthSessionRewardRules, finalizer: SQLiteWorkoutOutcomeFinalizer, replay: () throws -> Void, in db: Database, for user: UserID) throws` — the block of `SQLiteDerivedAwardStore.record` from the unit-roll validation through `openAndFinishHealthOutcome`, in the same order, calling `replay()` exactly where the legacy store replays today. `HealthSessionRewardRules` bundles `clueScrollRules`, `randomEventsEnabled`, `randomEventRules`. The Roadwarden call inside it is Task 4's `issueRoadwardenAfterHealthSession`, made only when `context.roadwarden != nil`; the outcome is opened only when `context.opensOutcome`.
  - `public protocol HealthActivityStore: Sendable { func record(_ submission: HealthActivitySubmission, record: ActivityRecord, receivedAt: Date, for user: UserID) async throws -> HealthActivityRecordResult }` with `public enum HealthActivityRecordResult: Sendable, Equatable { case recorded(HealthActivityReceiptPayload), duplicate(HealthActivityReceiptPayload), conflict }` in `Stores.swift`.
  - `public struct SQLiteHealthActivityStore: HealthActivityStore` with the same initialiser parameters as `SQLiteDerivedAwardStore` (its roll closures are unused until stage 4 replaces them with seeded ones; keep the parameters so construction sites do not change twice).

- [x] **Step 1: Write the failing tests** — create `Tests/IronroadPersistenceTests/SQLiteHealthActivityStoreTests.swift`:

```swift
import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private let now = Date(timeIntervalSince1970: 86_400 * 20_350 + 12 * 3600)
private let uuid = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

private func run(active: Double = 1800, distance: Double? = 5000, id: String = uuid) -> (HealthActivitySubmission, ActivityRecord) {
    let submission = HealthActivitySubmission(
        submissionID: "health-\(id)", workoutUUID: id, sourceRevision: 1, activity: .running,
        startedAt: now.addingTimeInterval(-active - 60), endedAt: now.addingTimeInterval(-60),
        activeSeconds: active, distanceMetres: distance, averageWatts: nil,
        method: distance == nil ? .durationEstimate : .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
    return (submission, try! HealthActivities.validate(submission, now: now))
}

@Suite("SQLite Health activity store")
struct SQLiteHealthActivityStoreTests {

    private func store(_ database: IronroadDatabase, roll: Double = 0.999) -> SQLiteHealthActivityStore {
        SQLiteHealthActivityStore(database: database, dropRoll: { roll }, pilotDropRoll: { 0.999 })
    }

    @Test func equalEvidenceAcrossSourcesScoresEqually() async throws {
        let database = try IronroadDatabase.inMemory()
        let (submission, record) = run()
        guard case .recorded(let receipt) = try await store(database).record(submission, record: record, receivedAt: now, for: .owner)
        else { Issue.record("not recorded"); return }
        let hevyScore = try ActivityScoring.score(ActivityEvidence(activity: .running, source: .hevy,
                                                                   activeSeconds: 1800, distanceMetres: 5000), version: .v6)
        let paid = Dictionary(uniqueKeysWithValues: receipt.baseXP.map { ($0.skill, $0.xp) })
        #expect(paid == Dictionary(uniqueKeysWithValues: hevyScore.skillShares.map { ($0.key.rawValue, $0.value) }))
        #expect(receipt.method == .performanceDistance && receipt.linkState == .founding)
        #expect(receipt.activityID == "activity-health-\(uuid)")
    }

    @Test func sameSubmissionTwiceIsDuplicate() async throws {
        let database = try IronroadDatabase.inMemory()
        let (submission, record) = run()
        _ = try await store(database).record(submission, record: record, receivedAt: now, for: .owner)
        guard case .duplicate = try await store(database).record(submission, record: record, receivedAt: now, for: .owner)
        else { Issue.record("expected duplicate"); return }
        let counts = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_event WHERE workout_id = 'activity-health-\(uuid)'")!)
        }
        #expect(counts.0 == 1 && counts.1 > 0)
    }

    @Test func changedBodyIsConflict() async throws {
        let database = try IronroadDatabase.inMemory()
        let (first, firstRecord) = run()
        _ = try await store(database).record(first, record: firstRecord, receivedAt: now, for: .owner)
        let (changed, changedRecord) = run(distance: 5100)
        #expect(try await store(database).record(changed, record: changedRecord, receivedAt: now, for: .owner) == .conflict)
    }

    /// Owner decision 2: nothing one-off is rolled at founding, so the
    /// arrival order of the two apps cannot decide the loot.
    @Test func healthActivityRollsNothingBeforeSettlement() async throws {
        let database = try IronroadDatabase.inMemory()
        let (submission, record) = run()
        _ = try await store(database, roll: 0).record(submission, record: record, receivedAt: now, for: .owner)
        let id = "activity-health-\(uuid)"
        let counts = try await database.writer.read { db in
            [try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop_roll WHERE workout_id = ?", arguments: [id])!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop WHERE workout_id = ?", arguments: [id])!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM kinetics_forge WHERE workout_id = ?", arguments: [id])!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skill_pet")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM random_event")!]
        }
        #expect(counts == [0, 0, 0, 0, 0])
    }
}
```

  Confirm each table name against `Database.swift` before running (`session_drop`, `skill_pet`, `random_event`, `kinetics_forge`); correct the test, not the schema.

- [x] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter SQLiteHealthActivityStoreTests`
Expected: compile failure, `cannot find 'SQLiteHealthActivityStore' in scope`.

- [x] **Step 3: Extract the shared reward sequence** — in `SQLiteDerivedAwardStore.record`, compute `draws` exactly as today, then call `recordSessionRewards` with `baseXPBySkill: [request.skill: request.xp]`, `roadwarden:` the legacy request's values when its current guard holds (Task 4 generalises the guard), `opensOutcome: true`, and `replay:` the existing `performReplay(anchor: request.occurredAt, reason: .derivedAward, …)` call. Keep `writeEquipmentPilotRolls` and the `derived_award` insert in the legacy store where they are today.

- [x] **Step 4: Run the legacy Health suites before going further**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "SQLiteDerivedAward|SQLiteRandomEventStore"`
Expected: PASS with no test edits. A failure here means the extraction changed behaviour; fix the extraction.

- [x] **Step 5: Implement `SQLiteHealthActivityStore.record`** in one `database.writer.write`:
  1. If `activity_record` holds `record.recordID`: compare `activity_type`, `window_start`, `window_end`, `active_seconds`, `distance_metres`, `average_watts`, `heart_rate_base_xp` and `rules_version` with the new record; equal → `.duplicate(receipt)` built from stored rows; different → `.conflict`.
  2. `let score = try writeFoundingActivity(ActivityAwardRequest(record: record, rulesVersion: submission.formulaVersion), causeKey: "health-import:\(record.recordID)", recordedAt: receivedAt, in: db, for: user)`.
  3. `performReplay(anchor: record.occurredAt, reason: .derivedAward, now: receivedAt, in: db, for: user, bodyMassResolver: bodyMassResolver)`.
  4. Log (not throw) when `submission.method != score.method`, naming both.
  5. Return `.recorded(receipt)`. No reward call: stage 4's settlement is the only caller of `recordSessionRewards` for activities.

- [x] **Step 6: Run** — `./scripts/test.sh --scratch-path "$SPM" --filter "SQLiteHealthActivityStoreTests|SQLiteDerivedAward|SQLiteActivityAwardTests"` → PASS.

- [x] **Step 7: Commit**

```bash
git add Sources/IronroadPersistence/SQLiteDerivedAwardStore.swift Sources/IronroadPersistence/SQLiteHealthActivityStore.swift Sources/IronroadServer/Stores.swift Tests/IronroadPersistenceTests/SQLiteHealthActivityStoreTests.swift
git commit -m "persistence: Health activities found awards now and defer one-off rewards to settlement"
```

---

### Task 4: The Roadwarden can be completed from, and later triggered by, a Health activity

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteRandomEventStore.swift:95-130` (completion proof) and `:188` (arrival)
- Test: `Tests/IronroadPersistenceTests/SQLiteHealthActivityStoreTests.swift`

**Interfaces:**
- Produces: `func issueRoadwardenAfterHealthSession(proofID: String, enduranceBaseXP: Double, occurredAt: Date, receivedAt: Date, rules: RandomEventRules, in db: Database, for user: UserID) throws`, holding today's body of `issueRoadwardenAfterDerivedAward` with the request's fields replaced by these parameters (guard `enduranceBaseXP > 0`). The legacy function becomes a wrapper that calls it with `proofID: request.awardID` when `request.skill == .endurance && request.source == "healthkit.workout.endurance"`. Stage 4's settlement calls it for an activity holding a Health record with Endurance XP, with `proofID: "derived-" + <that record's sourceWorkoutID>` (the id the phone's `RandomEventHealthProof` already sends, so the phone needs no change).
- Completion: when no `derived_award` row matches `request.awardID`, accept an `activity_record` with `record_id = 'health-' + <uuid after the derived- prefix>`, `link_state IN ('founding', 'linked')`, whose activity has `activity_award_skill` Endurance `> 0` and whose `occurred_at` is within 0.001 s of `request.endedAt`.

- [ ] **Step 1: Write the failing test** — append to `SQLiteHealthActivityStoreTests`. The visit arrives from a legacy award (arrival from an activity is tested at settlement in stage 4); completion comes from a Health activity:

```swift
    @Test func roadwardenCompletesFromAHealthActivity() async throws {
        let database = try IronroadDatabase.inMemory()
        let start = Date(timeIntervalSince1970: 1_788_270_000)
        let rules = RandomEventRules(arrivalChancePercent: 100, cosmeticChancePercent: 100)
        let events = SQLiteRandomEventStore(database: database, enabled: true)
        try await events.setCapability(.init(roadwardenHealth: true), at: start, for: .owner)
        let source = DerivedAwardSources.source(id: "healthkit.workout.endurance")!
        _ = try await SQLiteDerivedAwardStore(database: database, randomEventsEnabled: true, randomEventRules: rules,
                                              dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
            .record(DerivedAwardRequest(awardID: "derived-00000000-0000-4000-8000-000000000001", source: source.id,
                                        skill: .endurance, xp: 1_000, occurredAt: start, formulaVersion: 1),
                    source: source, receivedAt: start, for: .owner)
        let event = try #require(try await events.events(at: start, for: .owner).active)

        let second = "00000000-0000-4000-8000-000000000002"
        let finish = start.addingTimeInterval(3 * 3600)
        let submission = HealthActivitySubmission(
            submissionID: "health-\(second)", workoutUUID: second, sourceRevision: 1, activity: .running,
            startedAt: finish.addingTimeInterval(-3600), endedAt: finish, activeSeconds: 3600, distanceMetres: 10_000,
            averageWatts: nil, method: .performanceDistance, heartRateBaseXP: nil, formulaVersion: 6)
        _ = try await SQLiteHealthActivityStore(database: database, dropRoll: { 0.999 }, pilotDropRoll: { 0.999 })
            .record(submission, record: try HealthActivities.validate(submission, now: finish), receivedAt: finish, for: .owner)
        // The phone's RandomEventHealthProof still sends the derived- id.
        let proof = RandomEventCompletionRequest(awardID: "derived-\(second)", startedAt: finish.addingTimeInterval(-3600),
                                                 endedAt: finish, formulaVersion: 1, satisfied: true)
        let receipt = try await events.complete(eventID: event.id, request: proof, at: finish, for: .owner)
        #expect(receipt.duplicate == false)
        #expect(try await events.complete(eventID: event.id, request: proof, at: finish, for: .owner).duplicate)
    }
```

- [ ] **Step 2: Run to confirm failure** — `--filter SQLiteHealthActivityStoreTests` → `invalidEvidence` thrown by `complete`.

- [ ] **Step 3: Implement** the generalised arrival function (legacy wrapper included) and the completion fallback as specified above.

- [ ] **Step 4: Run** — `./scripts/test.sh --scratch-path "$SPM" --filter "SQLiteHealthActivityStoreTests|SQLiteRandomEventStore|RandomEvent|SQLiteDerivedAward"` → PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadPersistence/SQLiteRandomEventStore.swift Tests/IronroadPersistenceTests/SQLiteHealthActivityStoreTests.swift
git commit -m "persistence: the Roadwarden accepts a Health activity as proof; arrival is generalised for settlement"
```

---

### Task 5: `POST /activities/health`, behind `ACTIVITY_SCORING_ENABLED`

**Files:**
- Modify: `Sources/IronroadServer/ServerConfiguration.swift` (parse the flag like `DECAY_DIGEST_ENABLED`, lines 414-420), `ServerStores.swift`, `ServerComposition.swift`, `WebhookRouter.swift` (new route beside `/awards/derived`, line ~2113)
- Modify: `Sources/IronroadPersistence/SQLiteStoreSet.swift` (construct `SQLiteHealthActivityStore` next to the derived award store, same arguments)
- Test: `Tests/IronroadServerTests/HealthActivityRouteTests.swift`, `Tests/IronroadServerTests/ServerConfigurationTests.swift`

**Interfaces:**
- Produces: `ServerConfiguration.activityScoringEnabled: Bool` (env `ACTIVITY_SCORING_ENABLED`, `true|false|1|0`, default false, anything else is a configuration error); `WebhookRouter` parameters `healthActivities: (any HealthActivityStore)? = nil`, `activityScoringEnabled: Bool = false`.
- Route behaviour, in order: 503 `service_unavailable` when `!activityScoringEnabled || healthActivities == nil || appWriteAPIKey == nil`; 401 unless `appWrite`; 413 over 4,096 bytes; 400 `invalid_request` when the body is not the contract (`decodeExactJSON` must accept any subset of `HealthActivities.keys` that decodes; unknown keys refuse); 400 `health_activity_invalid` with `reason` for each `HealthActivityValidationError`; 200 `HealthActivityReceiptPayload` (`duplicate` true or false); 409 `health_activity_conflict`.

- [ ] **Step 1: Write the failing tests** — `ServerConfigurationTests`: `activityScoringFlagDefaultsOffAndRejectsJunk` (unset → false; `"1"` → true; `"yes"` → `ConfigurationError.invalid(variable: "ACTIVITY_SCORING_ENABLED", …)`). `HealthActivityRouteTests`, built like `DerivedAwardRouteTests` (copy its router and credential helpers): `routeIsUnavailableWhileTheFlagIsOff` (503 with a valid body and key), `validSubmissionIsRecorded` (200, `duplicate == false`, `activityID == "activity-health-<uuid>"`), `retryIsDuplicate`, `changedBodyIsConflict` (409), `unknownKeyIsRefused` (400 `invalid_request`), `heartRateFigureWithoutHeartRateMethodIsRefused` (400 `health_activity_invalid`, `reason == "heart_rate_figure_without_heart_rate_method"`), `legacyDerivedRouteIsUnchanged` (a legacy v5 `DerivedAwardRequest` still answers 200 with the flag on or off).

  The shape of each route test, shown for the switch-off guarantee (copy `makeApplication`, the keys and `ErrorEnvelope` from `DerivedAwardRouteTests`, adding `healthActivities:` and `activityScoringEnabled:` to the `WebhookRouter.build` call):

```swift
    private actor RecordingHealthActivityStore: HealthActivityStore {
        private(set) var calls = 0
        func record(_ submission: HealthActivitySubmission, record: ActivityRecord, receivedAt: Date,
                    for user: UserID) async throws -> HealthActivityRecordResult {
            calls += 1
            return .recorded(HealthActivityReceiptPayload(
                submissionID: submission.submissionID, activityID: "activity-" + submission.submissionID,
                linkState: .founding, method: .performanceDistance,
                explanation: ActivityScoreCopy.scoredFromDistance.message, baseXP: [], duplicate: false))
        }
    }

    @Test("The route is unavailable while ACTIVITY_SCORING_ENABLED is off, and the store is never reached")
    func routeIsUnavailableWhileTheFlagIsOff() async throws {
        let store = RecordingHealthActivityStore()
        let app = makeApplication(healthActivities: store, activityScoringEnabled: false)
        try await app.test(.router) { client in
            try await client.execute(uri: "/activities/health", method: .post,
                                     headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                                     body: ByteBuffer(data: try APIJSONCoding.encode(Self.validSubmission))) { response in
                #expect(response.status == .serviceUnavailable)
                #expect(try Self.decode(response.body, as: ErrorEnvelope.self).error.code == "service_unavailable")
            }
        }
        #expect(await store.calls == 0)
    }
```

  where `validSubmission` is a `HealthActivitySubmission` ending at `instant - 600` with `formulaVersion: 6`. Match the envelope's field names to `DerivedAwardRouteTests.ErrorEnvelope` exactly.

- [ ] **Step 2: Run to confirm failure** — `--filter "HealthActivityRouteTests|ServerConfigurationTests"` → compile failure.

- [ ] **Step 3: Implement** the flag, the store wiring and the route. Stamp the activity with `submission.formulaVersion` (validated to carry activity rules), not `ScoringVersion.current`: the phone scored under that version, and D5 revisions re-price under the stamped rules.

- [ ] **Step 4: Run** — `./scripts/test.sh --scratch-path "$SPM" --filter "HealthActivityRouteTests|ServerConfigurationTests|DerivedAwardRouteTests|UnconfiguredWriteRouteTests"` → PASS.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadServer Sources/IronroadPersistence/SQLiteStoreSet.swift Tests/IronroadServerTests/HealthActivityRouteTests.swift Tests/IronroadServerTests/ServerConfigurationTests.swift
git commit -m "server: POST /activities/health, off unless ACTIVITY_SCORING_ENABLED"
```

---

### Task 6: The phone reads the summary and sends it, only under a version with activity rules

**Files:**
- Modify: `Sources/IronroadCore/CardioWorkoutScoring.swift:48-85` (`RecordedCardioWorkout` gains `activityType: ActivityType? = nil`, `activeSeconds: Double? = nil`, `averageWatts: Double? = nil`)
- Modify: `Apps/iOS/HealthKitWorkoutClient.swift` (`activityType(for:)`, `stub(_:includingUnscoredActivities:)`, read authorisation at :94-106)
- Modify: `Apps/iOS/CardioAwardPersistence.swift` (`CardioAwardLocalDocument.activityOutboxBySubmissionID`, decoded as empty when absent)
- Modify: `Apps/iOS/CardioAwardStore.swift` (queueing at :514-531, `submitOutbox` at :685-737)
- Modify: `Apps/Shared/SkillsAPIClient.swift` (`submitHealthActivity(body:)` beside `submitDerivedAward`)
- Test: `AppsTests/iOS/CardioAwardStoreTests.swift`

**Interfaces:**
- `static func activityType(for type: HKWorkoutActivityType) -> ActivityType?`: walking; hiking; running, trackAndField → running; cycling, handCycling → cycling; swimming, waterFitness → swimming; rowing; elliptical; stairClimbing, stairs, stepTraining → stairClimbing; highIntensityIntervalTraining → intervals; crossTraining; mixedCardio, cardioDance, swimBikeRun, crossCountrySkiing, paddleSports, skatingSports, soccer, basketball, squash, boxing, kickboxing, martialArts, climbing → mixedCardio (today's folding, kept); jumpRope; tennis; badminton; golf; yoga; pilates. Everything else nil.
- `CardioAwardStore(version: ScoringVersion = .current, …)`; the activity path runs only when `version.activity != nil`. Under it, a new workout is scored locally with `ActivityScoring.score` (heart-rate segments and reference built exactly as the legacy path builds them), and a `HealthActivitySubmission` is queued in `activityOutboxBySubmissionID` with its exact encoded bytes; `heartRateBaseXP` is `score.baseXP` only when `score.method == .heartRateFallback`. Workouts whose legacy `CardioActivity` is nil but `activityType` maps (yoga, Pilates, golf, tennis, badminton) are read only under the activity path.
- `submitOutbox` sends every legacy entry first, unchanged, then activity entries to `submitHealthActivity`. Error handling mirrors the legacy loop: `.conflict` → recorded with a note; `.invalidRequest` → dropped with a note; `.server`, `.transport`, `.stale`, `.malformedResponse` (including 404 and 503) → kept, same bytes.

- [ ] **Step 1: Write the failing tests** in `CardioAwardStoreTests` (use the suite's existing fake reader, transport and document helpers):
  - `currentVersionNeverUsesTheActivityRoute` — with the default version, a new run queues a `DerivedAwardRequest` and nothing in `activityOutboxBySubmissionID`; `#expect(ScoringVersion.current.activity == nil)`.
  - `activityVersionQueuesTheD6SummaryOnly` — with `version: .v6`, a run with distance queues one submission whose decoded JSON keys are a subset of `HealthActivities.keys`, method `performanceDistance`, no `heartRateBaseXP`.
  - `heartRateFigureTravelsOnlyForHeartRateMethod` — a tennis workout with heart-rate samples and no distance queues `method: heartRateFallback` and a `heartRateBaseXP` equal to the local score; no key contains "sample" or "segment".
  - `unavailableRouteKeepsTheSubmissionQueued` — the transport answers 404, then 503: the entry stays with byte-identical `body`.
  - `queuedLegacyAwardStillSendsIdenticalBytesAfterUpgrade` — a document saved with one legacy outbox entry and no `activityOutboxBySubmissionID` key decodes, and the store sends exactly those bytes to the legacy submitter under `version: .v6`.
  - In `HealthKitWorkoutClientTests`: `activityTypeTableCoversTheRegistry` — every `ActivityType` except none is reachable from at least one `HKWorkoutActivityType`, and `.flexibility`, `.mindAndBody`, `.cooldown`, `.traditionalStrengthTraining` map to nil. `noUnscopedHeartRateQueryExists` stays green.

- [ ] **Step 2: Run to confirm failure**

```bash
xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:IronroadTests/CardioAwardStoreTests -derivedDataPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/activity-stage3-$(date +%m%d)/dd -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages | grep -E "error:|Test Suite|Executed|TEST"
```

  (List simulators with `xcrun simctl list devices available` if that name is missing; check the test target name in `project.yml`.) Expected: compile failures for the new API.

- [ ] **Step 3: Implement** the reader fields (`workout.duration` → `activeSeconds`; `workout.statistics(for: HKQuantityType(.cyclingPower))?.averageQuantity()?.doubleValue(for: .watt())` → `averageWatts`, cycling only; add `HKQuantityType(.cyclingPower)` to the read set), the mapping, the document field with a decode default, the store path and the client method (`baseURL/activities/health`, same headers and timeout as `submitDerivedAward`, decoding `HealthActivityReceiptPayload`). Run `scripts/regenerate-project.sh` if a file was added.

- [ ] **Step 4: Run** the same `xcodebuild test` command → the new and existing `CardioAwardStoreTests` pass; then the Watch compile gate: `xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO <dd flags> build | grep -E "error:|BUILD"` → `BUILD SUCCEEDED`.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/CardioWorkoutScoring.swift Apps/iOS Apps/Shared/SkillsAPIClient.swift AppsTests/iOS/CardioAwardStoreTests.swift Ironroad.xcodeproj
git commit -m "ios: queue the D6 Health summary under a version with activity rules"
```

---

### Task 7: Verification, handover and release

- [ ] **Step 1:** `./scripts/test.sh --scratch-path "$SPM"` → green. iOS and Watch compile gates → `BUILD SUCCEEDED`. `scripts/regenerate-project.sh --check` → clean.
- [ ] **Step 2:** Add a dated `HANDOVER.md` paragraph: the route, the flag (default off), the phone gate (`ScoringVersion.current.activity`), the D6 keys, and that stage 4 must land before stage 5 turns anything on.
- [ ] **Step 3:** `python3 tools/roadmap/claim.py pr-health-activity --release branch --evidence Tests/IronroadPersistenceTests/SQLiteHealthActivityStoreTests.swift`
- [ ] **Step 4:** Commit `HANDOVER.md` and `docs/roadmap`: `git commit -m "Roadmap: pr-health-activity on branch: Health summaries scored as activities, switched off"`.

## Acceptance criteria

- A Health run and a Hevy run with equal distance and active time produce equal base XP by skill (`equalEvidenceAcrossSourcesScoresEqually`).
- No heart-rate series leaves the phone; only `heartRateBaseXP`, only for the heart-rate method.
- With the flag off the route is 503; with `ScoringVersion.current` at v5 the phone never calls it; legacy bytes and route are unchanged.
- A Health activity rolls no one-off reward at founding; the legacy route's rewards are byte-for-byte unchanged; the Roadwarden accepts a Health activity as completion proof.

## Self-review record

- Spec coverage: D6 (Tasks 2, 5, 6); D1 source parity (Task 3); Phase 2's Health bullet, legacy byte-for-byte (Task 6); Decision A rewards, now rolled at stage 4's settlement (Tasks 3, 4). Linking is stage 4.
- Type consistency: `HealthActivitySubmission`, `HealthActivities.validate`, `HealthActivityReceiptPayload`, `HealthActivityStore.record(_:record:receivedAt:for:)`, `ActivityRecord.heartRateBaseXP` match the stage 4 and 5 plans.
