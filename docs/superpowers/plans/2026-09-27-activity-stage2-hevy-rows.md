# Activity scoring, stage 2 — Hevy cardio rows Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Score Hevy distance and duration cardio exercises (the 19 September row and its kind) through the shared `ActivityScoring` scorer on the server, recorded as their own activity awards, while live behaviour stays exactly as today because nothing ingests under scoring version 6 until stage 5.

**Architecture:** A new HevyKit adapter turns each mapped Hevy cardio exercise into one `ActivityRecord` (its own sets' distance and time, never the enclosing session's). Inside the existing Hevy score transaction, the SQLite store scores each record with `ActivityScoring.score` under the stamped version and writes a *canonical activity*: an `activity` row with its base XP by skill, an evidence row, an audit row, and the same `workout_log` + `xp_award` shell a Health award already gets. Replay folds each activity as a `DerivedAwardEntry` (graded by `P`, Energy 1), reading the stored base XP and never re-scoring evidence. The switch is the stamped version: only a version whose `activity` rules are non-nil creates activities, and `ScoringVersion.current` stays v5.

**Tech Stack:** Swift 6.2, Swift Testing, SwiftPM, GRDB/SQLite (`IronroadPersistence`), HevyKit, Hummingbird server (`IronroadServer`). No new dependencies.

**Spec:** `docs/superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md` (D1–D6, *Acceptance invariants*, Phase 2), `docs/product/2026-09-22-activity-scoring-amendment.md`, `qa/calibration/activity-scoring/report.md`, and the stage-1 plan `docs/superpowers/plans/2026-09-22-activity-scoring-stage1-shared-scorer.md` (types this stage consumes).

## Global Constraints

- **Switched off.** `ScoringVersion.current` stays `.v5`. The pin at `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift:155` (`#expect(ScoringVersion.current == .v5)`) must keep passing unchanged. Every new behaviour is exercised in tests by passing `scoringVersion: .v6` explicitly. Stage 3 must also stay off; stage 5 is the only stage that moves `current`.
- **No flag in this stage.** The stage-1 table said "behind `ACTIVITY_SCORING_ENABLED`". Deliberately changed: an environment flag that can disagree with a workout's stamp would let a v6-stamped workout carry a different result depending on runtime config, which replay cannot reproduce. The stamped version is the only switch for Hevy rows. The flag arrives in stage 3 and gates only the Health activity routes.
- v1–v6 are frozen; no field of an existing version changes (decision 5). Do not edit `ActivityScoring.swift` or `ActivityScoringRules.swift` in this stage.
- Replay never re-scores activity evidence and never creates an activity. Activities are created only by an ingest commit under a version with activity rules (backpay rule: only the 19 September row is ever corrected, in stage 5).
- Lifting scoring, `WorkoutScoringInput`, `validateScoringInput` and `workout_set_xp` are untouched. A cardio row is not a lifting exercise before or after this stage.
- Every user-facing string is an enumerable copy case registered in `DisplayCopyRegistry` and passes `DisplayCopyPolicy`; UK English. If the policy rejects a string, reword the string, never the policy.
- Migrations: append one migration after master's last at build time. Master ended at `v56-quiet-hours-silent-push` on 27 Sep 2026; other branches may land more first, so run `git fetch origin master && grep -n 'registerMigration("v' Sources/IronroadPersistence/Database.swift | tail -3` on `origin/master` immediately before writing it and take the next free number. This plan writes `v57-activity-awards`; rename if needed and update `MigrationLedgerTests`.
- Storage: build and test only from the external-SSD worktree, with a brand-new scratch path per session: `SPM=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/activity-stage2-$(date +%m%d)/spm`. Every test command below is `./scripts/test.sh --scratch-path "$SPM" …`.
- Roadmap: claim `in-hevy-activity` before editing work files; release to `branch` only when the full suite passes.
- Short, single-purpose shell commands; never chain a deletion.

## Contract shared by stages 2–5 (read once; later plans recap it)

| Concept | Definition |
|---|---|
| Record | One source's recording of one activity. Hevy: one mapped exercise *entry* in a Hevy workout (all its counted sets together). Health: one `HKWorkout`. Id: `hevy-<hevyWorkoutID>-<sourceExerciseIndex>` or `health-<lowercase HK UUID>`. |
| Canonical activity | The thing that is paid, once. Id `activity-<founding record id>`. Holds at most one record per source. |
| Activity award | The activity's current base XP by skill (`activity_award_skill`), priced by `ActivityScoring.score` under `activity.rules_version` and graded by `P` under `activity.scoring_version`. Energy multiplier is always 1 [ASSUMPTION — owner question 1]. |
| Window | Health: exact `[start, end]`. Hevy: the enclosing workout's `[start, end]`; Hevy records no per-set clock time. |
| Occurred at | Hevy: the enclosing workout's `endDate ?? startDate` (the same instant the workout is stamped at). Health: the workout's end. |
| Revision | Any change to an activity's paying record or base XP. Audited in `activity_revision`; revision 1 has cause `initial`. |
| One-off rewards | Drops, pets, clue scrolls, Kinetics, outcome notices. A Hevy-founded activity has none of its own (the enclosing Hevy session already rolled) [ASSUMPTION — owner question 2]. |

### Questions only the owner can answer

Each has a working default, marked `[ASSUMPTION]` where it is used, so building need not wait; stage 5 must not switch on until Ollie has confirmed or changed them.

1. **Energy.** Activity awards take no Energy multiplier (as Health cardio does today), including a row logged inside a Hevy lifting session. Should a Hevy row instead share its session's Energy tier?
2. **One-off rewards.** A Hevy-founded activity rolls no drops, pets, clue scrolls, Kinetics or notice of its own (its session already rolled); a Health-founded one keeps today's Health-session rewards; a linked record and a *Separate* answer pay XP only. For an effort recorded in both apps, arrival order therefore decides whether rewards were rolled. Acceptable?
3. **Hevy templates.** Left unmapped (not scored, with a reason): Air Bike, Ski Erg, Battle Ropes, Aerobics, Boxing, Climbing, Skating, Skiing, Snowboarding, Sled Push, Bear Crawl, Burpee Broad Jumps, Stretching, Warm Up. Assumed: Recumbent Bike and Spinning are cycling, Sprints and Treadmill are running.
4. **Timing grace.** A Health workout counts as "inside" the Hevy workout within 60 seconds either side.
5. **Ties.** When both recordings have equally rich evidence, the Health figures pay.
6. **Adventure Log.** A Hevy row appears as its own entry (for example "Rowing") at the session's end, and its set in the session says it was scored as its own activity.
7. **Granularity.** One activity per Hevy exercise entry (counted sets summed, warm-ups excluded), not one per set.
8. **Health duplicates.** Two apps writing the same workout into Apple Health stay two awards, as today.
9. **Flexibility day.** The yoga and Pilates daily curve resets at midnight Europe/London for every source.

**Owner answers, 27 September 2026 17:45 UTC** (relayed mid-build; applied where stage 2 touches them):

- **Q1 Energy — changed.** A Hevy-founded activity now takes its enclosing Hevy workout's Energy tier multiplier, exactly as that workout's lifting sets do; a Health-founded activity still always credits at multiplier 1. **Not implemented in stage 2 — see the note at the end of Task 5.** The live Energy multiplier is applied at *read* time by a `LEFT JOIN recovery_energy_xp_outcome ON outcome.workout_id = event.workout_id` repeated across at least eight persistence files (`SQLiteStores.readTotals` ×2, `SQLiteDecayDigestStore`, `SQLiteSkillDecayStore`, `SQLiteSkillLedgerStore` ×2, `SQLiteWorkoutHistoryStore` ×2, `SQLiteJourneyStore`, `SQLiteSessionDropStore`), keyed on the literal `workout_id` stored in `xp_event`/`workout_set_xp`. An activity's rows are keyed by its own `activity-…` id, not its founding Hevy workout's id, so giving it that workout's tier correctly means resolving through `activity_record.source_workout_id` at every one of those sites — a cross-cutting change to currently-live scoring reads for every user's real lifting and Health XP, well outside this stage's file list and its "nothing live changes" constraint. Flagged for the strategist rather than guessed at.
- **Q3 Hevy templates — changed.** The 14 previously-unmapped templates (Air Bike, Ski Erg, Battle Ropes, Aerobics, Boxing, Climbing, Skating, Skiing, Snowboarding, Sled Push, Bear Crawl, Burpee Broad Jumps, Stretching, Warm Up) now map to `ActivityType.mixedCardio` ("general cardio", MET 5.0, duration-only — no reference speed, so the scorer always takes the flat duration-estimate path regardless of a template's own `distance_duration` type). Recumbent Bike/Spinning = cycling and Sprints/Treadmill = running are unchanged. Implemented in Task 2.
- **Q6 Adventure Log — changed.** A Hevy row should stay inside its enclosing workout's own Adventure Log entry, not appear as a separate one. **Left as a note, per the owner's own allowance** ("if that is stage-5 display work, leave a note"): stage 2's `writeFoundingActivity` still writes the activity as its own queryable `workout_log`/`xp_event` row (Task 5), because that is the mechanism Tasks 5–6 already use to let replay and the existing readers treat it uniformly as a derived award — undoing that now would contradict Task 6's own acceptance test (`workoutListShowsTheActivityWithItsTitleAndNoExercises`). Whichever stage renders the Adventure Log must group the activity's card under its enclosing Hevy workout instead of listing it top-level; that stage's plan should say so explicitly.
- **Q2 (one-off rewards) and Q4 (timing grace) are stage 3/4 matters** an amended plan will cover; stage 2 builds nothing that makes loot depend on arrival order beyond what this plan already has.
- **Unchanged:** ties go to Health (Q5), one activity per exercise entry (Q7), Health duplicates pay twice (Q8), flexibility day resets at midnight Europe/London (Q9).

## Review Focus

1. **A Hevy workout with a mapped cardio exercise under v5** (every live workout today): must commit byte-for-byte what it does now, with the same "Timed or measured work is not scored as lifting." message. Pinned by `rowStaysUnscoredUnderTheCurrentVersion` in Task 7 and the existing `RowingFixtureTests`.
2. **An activity id reaching a reader that only knows Hevy workouts and `derived-` awards** (workout list, skill ledger, replay's workout loop): must not throw `missingHistoricalAdaptation` or `attributionMismatch`. Pinned in Tasks 5 and 6.
3. **The same Hevy workout processed twice** (webhook retry, restart): exactly one activity per record. Pinned by `providerRetryIsIdempotent` in Task 5.
4. **A cardio exercise whose sets carry a negative, NaN or missing figure next to good ones:** the row is invalid or estimated, never silently shortened; lifting in the same session still scores. Pinned by `anInvalidSetMakesTheRowInvalidNotSmaller` (Task 2) and `invalidCardioDoesNotPoisonLifting` (Task 7).
5. **A later global `rescore`:** must never create activities for old rows and must never re-price an existing activity's base. Pinned by `rescoreNeverBackpaysOrRepricesActivities` in Task 6.

## File structure

- Create `Sources/IronroadCore/ActivityAwards.swift` — ids, `ActivityRecord`, `ActivityAwardRequest`, `ActivityRevisionCause`, `ActivityLinkState`.
- Create `Sources/IronroadCore/ActivityDisplayCopy.swift` — the Adventure Log title of each `ActivityType`.
- Modify `Sources/IronroadCore/IngestCopy.swift` — one new case, `scoredAsSeparateActivity`.
- Modify `Sources/IronroadCore/DisplayCopyRegistry.swift` — register `ActivityDisplayCopy` under a new `activities` context.
- Create `Sources/HevyKit/HevyActivityAdapter.swift` — template mapping and per-exercise aggregation.
- Modify `Sources/HevyKit/WorkoutAdapter.swift` — label mapped exercises that became activity records.
- Modify `Sources/IronroadPersistence/Database.swift` — migration `v57-activity-awards`.
- Create `Sources/IronroadPersistence/SQLiteActivityAwards.swift` — founding writer, flexibility day helper, projection reader.
- Modify `Sources/IronroadPersistence/SQLiteProjectionStore.swift` — fold activities; skip their `workout_log` rows; rescore restamps grading only.
- Modify `Sources/IronroadPersistence/SQLiteWorkoutHistoryStore.swift:250`, `Sources/IronroadPersistence/SQLiteSkillLedgerStore.swift:93` — treat activity ids like derived awards.
- Modify `Sources/IronroadServer/ScoringWorkoutProcessor.swift` — build records, pass them to the store.
- Modify `Sources/IronroadPersistence/SQLiteStores.swift` — the new commit overload.
- Tests: `Tests/IronroadCoreTests/ActivityAwardsTests.swift`, `Tests/HevyKitTests/HevyActivityAdapterTests.swift`, `Tests/HevyKitTests/WorkoutAdapterTests.swift`, `Tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift`, `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift`, `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift`, `Tests/IronroadPersistenceTests/ActivityIngestIntegrationTests.swift`.

---

### Task 1: Activity ids, records and titles in Core

**Files:**
- Create: `Sources/IronroadCore/ActivityAwards.swift`
- Create: `Sources/IronroadCore/ActivityDisplayCopy.swift`
- Modify: `Sources/IronroadCore/IngestCopy.swift` (add one case and its message)
- Modify: `Sources/IronroadCore/DisplayCopyRegistry.swift:170-175`
- Test: `Tests/IronroadCoreTests/ActivityAwardsTests.swift`

**Interfaces:**
- Consumes: `ActivityType`, `ActivitySource`, `ActivityEvidence` (stage 1).
- Produces:
  - `public enum ActivityAwards` with `static let idPrefix = "activity-"`, `static func isActivityAwardID(_:) -> Bool`, `static func hevyRecordID(workoutID: String, exerciseIndex: Int) -> String`, `static func healthRecordID(workoutUUID: String) -> String`, `static func activityID(foundingRecordID: String) -> String`.
  - `public struct ActivityRecord: Sendable, Equatable` — `recordID, source, sourceWorkoutID, activity, windowStart: Date, windowEnd: Date, windowIsExact: Bool, occurredAt: Date, activeSeconds: Double?, elapsedSeconds: Double?, distanceMetres: Double?, averageWatts: Double?`; `func evidence(flexibilityMinutesEarlierToday: Double = 0) -> ActivityEvidence`.
  - `public struct ActivityAwardRequest: Sendable, Equatable` — `record: ActivityRecord`, `rulesVersion: Int`; `var activityID: String`; `var title: String`.
  - `public enum ActivityRevisionCause: String, Sendable, Codable, CaseIterable` — `initial, linked, confirmedSame, separated, correction`.
  - `public enum ActivityLinkState: String, Sendable, Codable, CaseIterable` — `founding, linked, pending, separated`.
  - `public enum ActivityDisplayCopy` with `static func title(for: ActivityType) -> String` and `static var allTitles: [String]`.
  - `IngestCopy.scoredAsSeparateActivity`.

- [x] **Step 1: Write the failing tests** — create `Tests/IronroadCoreTests/ActivityAwardsTests.swift`:

```swift
import Foundation
import Testing
@testable import IronroadCore

@Suite("Activity award identity and titles")
struct ActivityAwardsTests {

    @Test func idsAreStableAndPrefixed() {
        let hevy = ActivityAwards.hevyRecordID(workoutID: "00000000-0000-0000-0000-000000000000", exerciseIndex: 4)
        #expect(hevy == "hevy-00000000-0000-0000-0000-000000000000-4")
        let health = ActivityAwards.healthRecordID(workoutUUID: "8F2B41C0-7E9D-4A65-83BA-1E7C9D05F3A2")
        #expect(health == "health-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2")
        let activity = ActivityAwards.activityID(foundingRecordID: hevy)
        #expect(activity == "activity-hevy-00000000-0000-0000-0000-000000000000-4")
        #expect(ActivityAwards.isActivityAwardID(activity))
        #expect(!ActivityAwards.isActivityAwardID("derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"))
        #expect(!DerivedAwards.isDerivedAwardID(activity))
    }

    /// embeddedCardioUsesItsOwnEvidence: a Hevy record never carries the
    /// enclosing session's length as elapsed time.
    @Test func recordEvidenceCarriesOnlyItsOwnFigures() {
        let record = ActivityRecord(
            recordID: "hevy-w-4", source: .hevy, sourceWorkoutID: "w", activity: .rowing,
            windowStart: Date(timeIntervalSince1970: 0), windowEnd: Date(timeIntervalSince1970: 5400),
            windowIsExact: false, occurredAt: Date(timeIntervalSince1970: 5400),
            activeSeconds: 300, elapsedSeconds: nil, distanceMetres: 1000, averageWatts: nil
        )
        let evidence = record.evidence()
        #expect(evidence.activeSeconds == 300)
        #expect(evidence.elapsedSeconds == nil)
        #expect(evidence.distanceMetres == 1000)
        #expect(evidence.source == .hevy)
        #expect(evidence.flexibilityMinutesEarlierToday == 0)
    }

    @Test func everyActivityHasARegisteredTitle() {
        let registered = Set(DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "activities" }.map(\.text))
        for activity in ActivityType.allCases {
            let title = ActivityDisplayCopy.title(for: activity)
            #expect(!title.isEmpty)
            #expect(registered.contains(title), "\(activity) title is not registered")
        }
    }

    @Test func separateActivityMessageIsIngestCopy() {
        let ingest = Set(DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "ingest" }.map(\.text))
        #expect(ingest.contains(IngestCopy.scoredAsSeparateActivity.message))
    }
}
```

- [x] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter ActivityAwardsTests`
Expected: compile failure, `cannot find 'ActivityAwards' in scope`.

- [x] **Step 3: Create `Sources/IronroadCore/ActivityAwards.swift`**

```swift
import Foundation

/// Identity for recorded activities (stages 2–5 of activity scoring). A
/// record is one source's recording; a canonical activity is what is paid,
/// once, whichever sources recorded it (decision D4).
public enum ActivityAwards {
    /// Distinct from `DerivedAwardConstants.awardIDPrefix`, so an activity's
    /// `workout_log` row can never collide with a Hevy workout id or a
    /// legacy Health award on the shared `(workout_id, kind)` marker.
    public static let idPrefix = "activity-"

    public static func isActivityAwardID(_ id: String) -> Bool { id.hasPrefix(idPrefix) }

    /// Hevy sets carry no stable id. Hevy edits never re-found activities
    /// (D4: edits stay detection-only), so the exercise's position in the
    /// workout at first ingest is a stable key for that record.
    public static func hevyRecordID(workoutID: String, exerciseIndex: Int) -> String {
        "hevy-\(workoutID)-\(exerciseIndex)"
    }

    public static func healthRecordID(workoutUUID: String) -> String {
        "health-\(workoutUUID.lowercased())"
    }

    /// Derived from the founding record, never generated, so a retried
    /// commit reaches the same row instead of minting a second activity.
    public static func activityID(foundingRecordID: String) -> String {
        idPrefix + foundingRecordID
    }
}

/// One source's recording of one activity, in the scorer's units.
public struct ActivityRecord: Sendable, Equatable {
    public let recordID: String
    public let source: ActivitySource
    public let sourceWorkoutID: String
    public let activity: ActivityType
    public let windowStart: Date
    public let windowEnd: Date
    /// False for Hevy: the window is the enclosing workout, not the row.
    public let windowIsExact: Bool
    public let occurredAt: Date
    public let activeSeconds: Double?
    public let elapsedSeconds: Double?
    public let distanceMetres: Double?
    public let averageWatts: Double?

    public init(
        recordID: String, source: ActivitySource, sourceWorkoutID: String, activity: ActivityType,
        windowStart: Date, windowEnd: Date, windowIsExact: Bool, occurredAt: Date,
        activeSeconds: Double?, elapsedSeconds: Double?, distanceMetres: Double?, averageWatts: Double?
    ) {
        self.recordID = recordID
        self.source = source
        self.sourceWorkoutID = sourceWorkoutID
        self.activity = activity
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.windowIsExact = windowIsExact
        self.occurredAt = occurredAt
        self.activeSeconds = activeSeconds
        self.elapsedSeconds = elapsedSeconds
        self.distanceMetres = distanceMetres
        self.averageWatts = averageWatts
    }

    public func evidence(flexibilityMinutesEarlierToday: Double = 0) -> ActivityEvidence {
        ActivityEvidence(
            activity: activity, source: source, activeSeconds: activeSeconds,
            elapsedSeconds: elapsedSeconds, distanceMetres: distanceMetres, averageWatts: averageWatts,
            flexibilityMinutesEarlierToday: flexibilityMinutesEarlierToday
        )
    }
}

/// What an ingest asks the store to record. The store scores it inside its
/// write transaction, so the flexibility day curve reads committed state.
public struct ActivityAwardRequest: Sendable, Equatable {
    public let record: ActivityRecord
    /// The version whose `activity` rules price the base XP.
    public let rulesVersion: Int

    public init(record: ActivityRecord, rulesVersion: Int) {
        self.record = record
        self.rulesVersion = rulesVersion
    }

    public var activityID: String { ActivityAwards.activityID(foundingRecordID: record.recordID) }
    public var title: String { ActivityDisplayCopy.title(for: record.activity) }
}

public enum ActivityRevisionCause: String, Sendable, Codable, CaseIterable {
    case initial, linked, confirmedSame, separated, correction
}

public enum ActivityLinkState: String, Sendable, Codable, CaseIterable {
    /// The record that created the activity.
    case founding
    /// A sure match (D4), attached to another record's activity.
    case linked
    /// A doubtful match awaiting "Same activity?"; contributes nothing.
    case pending
    /// Answered "Separate": it founded its own activity.
    case separated
}
```

- [x] **Step 4: Create `Sources/IronroadCore/ActivityDisplayCopy.swift`**

```swift
import Foundation

/// The Adventure Log title of an activity award. None names a skill or uses
/// the fight's banned words, matching `DerivedAwardSource.title`'s rule.
public enum ActivityDisplayCopy {
    public static func title(for activity: ActivityType) -> String {
        switch activity {
        case .rowing: "Rowing"
        case .running: "Running"
        case .walking: "Walking"
        case .hiking: "Hiking"
        case .swimming: "Swimming"
        case .cycling: "Cycling"
        case .elliptical: "Elliptical trainer"
        case .stairClimbing: "Stair climbing"
        case .intervals: "Interval training"
        case .crossTraining: "Cross-training"
        case .mixedCardio: "Mixed cardio"
        case .jumpRope: "Skipping"
        case .tennis: "Tennis"
        case .badminton: "Badminton"
        case .golf: "Golf"
        case .pilates: "Pilates"
        case .yoga: "Yoga"
        }
    }

    public static var allTitles: [String] { ActivityType.allCases.map(title(for:)) }
}
```

- [x] **Step 5: Add the ingest message** — in `Sources/IronroadCore/IngestCopy.swift` add `case scoredAsSeparateActivity` after `timedOrMeasuredNotScored`, and in `message`:

```swift
        case .scoredAsSeparateActivity:
            "Scored as its own activity; its entry in the Adventure Log shows how."
```

- [x] **Step 6: Register the titles** — in `DisplayCopyRegistry.swift`, after the `derivedAwards` registration:

```swift
        registerLocked(context: "activities") {
            ActivityDisplayCopy.allTitles
        }
```

- [x] **Step 7: Run the tests**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "ActivityAwardsTests|DisplayCopyRegistryTests"`
Expected: PASS, including `everyRegisteredStringPasses`.

- [x] **Step 8: Commit**

```bash
git add Sources/IronroadCore/ActivityAwards.swift Sources/IronroadCore/ActivityDisplayCopy.swift Sources/IronroadCore/IngestCopy.swift Sources/IronroadCore/DisplayCopyRegistry.swift Tests/IronroadCoreTests/ActivityAwardsTests.swift
git commit -m "core: activity record identity, titles and the separate-activity message"
```

---

### Task 2: Hevy cardio templates become activity records

**Files:**
- Create: `Sources/HevyKit/HevyActivityAdapter.swift`
- Test: `Tests/HevyKitTests/HevyActivityAdapterTests.swift`

**Interfaces:**
- Consumes: `HevyWorkout`, `HevyExerciseTemplate`, `HevySetType`, Task 1's `ActivityRecord`, `ActivityAwards.hevyRecordID`.
- Produces: `public struct HevyActivityRow: Sendable, Equatable { public let sourceExerciseIndex: Int; public let record: ActivityRecord }` and `public enum HevyActivityAdapter` with `static let activityByTemplateID: [String: ActivityType]` and `static func rows(workout: HevyWorkout, workoutID: String, occurredAt: Date, templates: [String: HevyExerciseTemplate]) -> [HevyActivityRow]`.

Mapping is by standard template id, never by title (a user can rename nothing on a standard template, but titles are localised and custom templates can copy them). Ids come from `qa/fixtures/exercise-templates.json`. Anything not in the table stays exactly as today.

| Template id | Hevy title | Activity |
|---|---|---|
| `0222DB42` | Rowing Machine | rowing |
| `AC1BB830` | Running | running |
| `243710DE` | Treadmill | running |
| `9283BABA` | Sprints | running |
| `33EDD7DB` | Walking | walking |
| `1C34A172` | Hiking | hiking |
| `B60A678F` | Swimming | swimming |
| `D8F7F851` | Cycling | cycling |
| `7FD2EC3E` | Recumbent Bike | cycling [ASSUMPTION] |
| `213AB238` | Spinning | cycling [ASSUMPTION] |
| `3303376C` | Elliptical Trainer | elliptical |
| `4377A52B` | Stair Machine (Floors) | stairClimbing |
| `4377A52C` | Stair Machine (Steps) | stairClimbing |
| `023947AB` | HIIT | intervals |
| `040BA2E3` | Jump Rope | jumpRope |
| `8C9D2928` | Yoga | yoga |
| `EC2510CD` | Pilates | pilates |

Deliberately unmapped (owner question 3): Air Bike, Ski Erg, Battle Ropes, Aerobics, Boxing, Climbing, Skating, Skiing, Snowboarding, Sled Push, Bear Crawl, Burpee Broad Jumps, Stretching, Warm Up.

Aggregation rule for one exercise entry: count sets whose type is `normal`, `failure` or `dropset`; ignore `warmup`, unknown and missing types (lifting's rule for unrecognised sets, and a warm-up is not the effort). `activeSeconds` is the sum of counted durations only if every counted set has one, else `nil`; `distanceMetres` likewise. If any counted set carries a negative or non-finite figure, that aggregate is `.nan`, so the scorer rejects the row as `invalidMeasurement` instead of quietly summing it smaller. An entry with no counted set produces no record. Floors and steps are not distance: those templates contribute duration only.

- [x] **Step 1: Write the failing tests** — create `Tests/HevyKitTests/HevyActivityAdapterTests.swift`:

```swift
import Foundation
import IronroadCore
import Testing
@testable import HevyKit

private let end = Date(timeIntervalSince1970: 1_758_283_200)

private func template(_ id: String, _ title: String, type: String = "distance_duration",
                      custom: Bool = false) -> HevyExerciseTemplate {
    HevyExerciseTemplate(id: id, title: title, type: type, primaryMuscleGroup: .cardio,
                         secondaryMuscleGroups: [], isCustom: custom)
}

private func workout(_ exercises: [HevyExercise]) -> HevyWorkout {
    HevyWorkout(id: "w", startTime: "2026-09-19T09:30:00Z", endTime: "2026-09-19T11:00:00Z", exercises: exercises)
}

@Suite("Hevy activity adapter")
struct HevyActivityAdapterTests {

    private let rowing = template("0222DB42", "Rowing Machine")

    private func records(_ exercises: [HevyExercise], templates: [HevyExerciseTemplate]) -> [ActivityRecord] {
        HevyActivityAdapter.rows(
            workout: workout(exercises), workoutID: "w", occurredAt: end,
            templates: Dictionary(uniqueKeysWithValues: templates.map { ($0.id!, $0) })
        ).map(\.record)
    }

    @Test func theNineteenSeptemberRowBecomesOneRecord() throws {
        let result = records([
            HevyExercise(title: "Bench", exerciseTemplateID: "t1", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
            HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                         sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
        ], templates: [rowing])
        let row = try #require(result.first)
        #expect(result.count == 1)
        #expect(row.recordID == "hevy-w-1")
        #expect(row.activity == .rowing)
        #expect(row.distanceMetres == 1000 && row.activeSeconds == 300)
        #expect(row.elapsedSeconds == nil)
        #expect(row.windowIsExact == false)
        #expect(row.windowEnd == end && row.occurredAt == end)
    }

    @Test func mappingIsByTemplateIDNotTitle() {
        let impostor = template("CUSTOM1", "Rowing Machine")
        #expect(records([HevyExercise(title: "Rowing Machine", exerciseTemplateID: "CUSTOM1",
                                      sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)])],
                        templates: [impostor]).isEmpty)
    }

    @Test func customTemplateNeverMaps() {
        let custom = template("0222DB42", "Rowing Machine", custom: true)
        #expect(records([HevyExercise(title: "Row", exerciseTemplateID: "0222DB42",
                                      sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)])],
                        templates: [custom]).isEmpty)
    }

    @Test func setsAggregatePerEntryExcludingWarmups() throws {
        let row = try #require(records([HevyExercise(title: "Row", exerciseTemplateID: "0222DB42", sets: [
            HevySet(type: .warmup, distanceMeters: 250, durationSeconds: 90),
            HevySet(type: .normal, distanceMeters: 500, durationSeconds: 110),
            HevySet(type: .normal, distanceMeters: 500, durationSeconds: 115),
        ])], templates: [rowing]).first)
        #expect(row.distanceMetres == 1000)
        #expect(row.activeSeconds == 225)
    }

    @Test func aMissingFigureOnAnyCountedSetLeavesItUnknown() throws {
        let row = try #require(records([HevyExercise(title: "Row", exerciseTemplateID: "0222DB42", sets: [
            HevySet(type: .normal, distanceMeters: 500, durationSeconds: 110),
            HevySet(type: .normal, durationSeconds: 115),
        ])], templates: [rowing]).first)
        #expect(row.distanceMetres == nil)
        #expect(row.activeSeconds == 225)
    }

    @Test func anInvalidSetMakesTheRowInvalidNotSmaller() throws {
        let row = try #require(records([HevyExercise(title: "Row", exerciseTemplateID: "0222DB42", sets: [
            HevySet(type: .normal, distanceMeters: 500, durationSeconds: 110),
            HevySet(type: .normal, distanceMeters: -100, durationSeconds: 115),
        ])], templates: [rowing]).first)
        #expect(row.distanceMetres?.isNaN == true)
        let score = try ActivityScoring.score(row.evidence(), version: .v6)
        #expect(score.method == .invalid && score.explanation == .invalidMeasurement)
    }

    @Test func twoRowsInOneSessionStayDistinct() {
        let result = records([
            HevyExercise(title: "Row", exerciseTemplateID: "0222DB42", sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
            HevyExercise(title: "Row", exerciseTemplateID: "0222DB42", sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
        ], templates: [rowing])
        #expect(result.map(\.recordID) == ["hevy-w-0", "hevy-w-1"])
    }

    @Test func durationTemplatesCarryDurationOnly() throws {
        let hiit = template("023947AB", "HIIT", type: "duration")
        let row = try #require(records([HevyExercise(title: "HIIT", exerciseTemplateID: "023947AB",
                                                    sets: [HevySet(type: .normal, durationSeconds: 1200)])],
                                       templates: [hiit]).first)
        #expect(row.activity == .intervals && row.activeSeconds == 1200 && row.distanceMetres == nil)
    }

    @Test func stairFloorsAreNotDistance() throws {
        let floors = template("4377A52B", "Stair Machine (Floors)", type: "floors_duration")
        let row = try #require(records([HevyExercise(title: "Stairs", exerciseTemplateID: "4377A52B",
                                                    sets: [HevySet(type: .normal, distanceMeters: 30, durationSeconds: 600)])],
                                       templates: [floors]).first)
        #expect(row.distanceMetres == nil && row.activeSeconds == 600)
    }

    @Test func anEntryWithOnlyWarmupsProducesNoRecord() {
        #expect(records([HevyExercise(title: "Row", exerciseTemplateID: "0222DB42",
                                      sets: [HevySet(type: .warmup, distanceMeters: 500, durationSeconds: 120)])],
                        templates: [rowing]).isEmpty)
    }

    @Test func everyMappedTemplateIsStandardInTheCapturedLibrary() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("qa/fixtures/exercise-templates.json")
        let text = try String(contentsOf: url, encoding: .utf8)
        for id in HevyActivityAdapter.activityByTemplateID.keys {
            #expect(text.contains("\"\(id)\""), "\(id) is not in the captured template library")
        }
    }
}
```

- [x] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter HevyActivityAdapterTests`
Expected: compile failure, `cannot find 'HevyActivityAdapter' in scope`.

- [x] **Step 3: Create `Sources/HevyKit/HevyActivityAdapter.swift`**

```swift
import Foundation
import IronroadCore

/// One mapped exercise entry and the record it became.
public struct HevyActivityRow: Sendable, Equatable {
    public let sourceExerciseIndex: Int
    public let record: ActivityRecord
}

/// Turns Hevy's cardio exercises into activity records for the shared
/// scorer. Lifting never sees these; `WorkoutAdapter` still skips them.
public enum HevyActivityAdapter {

    /// Standard templates only, by id (see the stage-2 plan's table for
    /// titles and the templates deliberately left unmapped).
    public static let activityByTemplateID: [String: ActivityType] = [
        "0222DB42": .rowing,
        "AC1BB830": .running, "243710DE": .running, "9283BABA": .running,
        "33EDD7DB": .walking,
        "1C34A172": .hiking,
        "B60A678F": .swimming,
        "D8F7F851": .cycling, "7FD2EC3E": .cycling, "213AB238": .cycling,
        "3303376C": .elliptical,
        "4377A52B": .stairClimbing, "4377A52C": .stairClimbing,
        "023947AB": .intervals,
        "040BA2E3": .jumpRope,
        "8C9D2928": .yoga,
        "EC2510CD": .pilates,
    ]

    public static func rows(
        workout: HevyWorkout, workoutID: String, occurredAt: Date,
        templates: [String: HevyExerciseTemplate]
    ) -> [HevyActivityRow] {
        let windowStart = workout.startDate ?? occurredAt
        return (workout.exercises ?? []).enumerated().compactMap { index, exercise in
            guard let templateID = exercise.exerciseTemplateID,
                  let template = templates[templateID], template.isCustom == false,
                  let activity = activityByTemplateID[templateID] else { return nil }
            let counted = (exercise.sets ?? []).filter { set in
                switch set.type {
                case .normal?, .failure?, .dropset?: true
                default: false
                }
            }
            guard !counted.isEmpty else { return nil }
            // Steps and floors templates record no distance in metres.
            let measuresDistance = template.type == "distance_duration"
            return HevyActivityRow(sourceExerciseIndex: index, record: ActivityRecord(
                recordID: ActivityAwards.hevyRecordID(workoutID: workoutID, exerciseIndex: index),
                source: .hevy, sourceWorkoutID: workoutID, activity: activity,
                windowStart: windowStart, windowEnd: occurredAt, windowIsExact: false, occurredAt: occurredAt,
                activeSeconds: total(counted.map(\.durationSeconds)),
                elapsedSeconds: nil,
                distanceMetres: measuresDistance ? total(counted.map(\.distanceMeters)) : nil,
                averageWatts: nil
            ))
        }
    }

    /// Nil if any counted set lacks the figure; NaN if any is unreadable,
    /// so the scorer rejects the row rather than summing it smaller.
    private static func total(_ values: [Double?]) -> Double? {
        var sum = 0.0
        for value in values {
            guard let value else { return nil }
            guard value.isFinite, value >= 0 else { return .nan }
            sum += value
        }
        return sum
    }
}
```

- [x] **Step 4: Run the tests**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter HevyActivityAdapterTests`
Expected: PASS (11 tests).

- [x] **Step 5: Commit**

```bash
git add Sources/HevyKit/HevyActivityAdapter.swift Tests/HevyKitTests/HevyActivityAdapterTests.swift
git commit -m "hevykit: map standard cardio templates to activity records"
```

---

### Task 3: The lifting adapter labels rows that became activities

**Files:**
- Modify: `Sources/HevyKit/WorkoutAdapter.swift` (the `adapt` signature and the three skip sites for mapped templates)
- Test: `Tests/HevyKitTests/WorkoutAdapterTests.swift`

**Interfaces:**
- Consumes: Task 1's `IngestCopy.scoredAsSeparateActivity`.
- Produces: `WorkoutAdapter.adapt(workout:templates:configuration:attributionConstants:lifting:activityExerciseIndices: Set<Int> = [])`. For a source exercise index in the set, the exercise-level skip reason is `scoredAsSeparateActivity` wherever it would otherwise be `timedOrMeasuredNotScored` or `noMuscleGroupMapping`. Nothing else changes; lifting results are identical.

- [x] **Step 1: Write the failing tests** — append to the existing suite in `Tests/HevyKitTests/WorkoutAdapterTests.swift`:

```swift
    @Test("A row that became an activity says so; the default keeps today's message")
    func activityRowsAreLabelled() throws {
        let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                          primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        let hiit = HevyExerciseTemplate(id: "023947AB", title: "HIIT", type: "duration",
                                        primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        let workout = HevyWorkout(id: "w", startTime: "2026-09-19T09:30:00Z", exercises: [
            HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                         sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)]),
            HevyExercise(title: "HIIT", exerciseTemplateID: "023947AB",
                         sets: [HevySet(type: .normal, durationSeconds: 600)]),
        ])
        let templates = ["0222DB42": rowing, "023947AB": hiit]
        let today = WorkoutAdapter.adapt(workout: workout, templates: templates,
                                         configuration: .init(bodyMassKilograms: 80), lifting: ScoringVersion.v6.lifting)
        #expect(today.skipped.map(\.reason) == [IngestCopy.timedOrMeasuredNotScored.message,
                                                IngestCopy.noMuscleGroupMapping.message])
        let labelled = WorkoutAdapter.adapt(workout: workout, templates: templates,
                                            configuration: .init(bodyMassKilograms: 80), lifting: ScoringVersion.v6.lifting,
                                            activityExerciseIndices: [0, 1])
        #expect(labelled.skipped.map(\.reason) == [IngestCopy.scoredAsSeparateActivity.message,
                                                   IngestCopy.scoredAsSeparateActivity.message])
        #expect(labelled.exercises == today.exercises)
    }
```

- [x] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter WorkoutAdapterTests`
Expected: compile failure, `extra argument 'activityExerciseIndices' in call`.

- [x] **Step 3: Implement** — add the parameter `activityExerciseIndices: Set<Int> = []` as the last argument of `adapt`. At the three places that append a `SkippedExercise` with `timedOrMeasuredNotScored` (the `.timeOrDistance` branch and the `.timed` without-tempo branch) or `noMuscleGroupMapping`, compute the reason as:

```swift
activityExerciseIndices.contains(sourceExerciseIndex)
    ? IngestCopy.scoredAsSeparateActivity.message
    : IngestCopy.timedOrMeasuredNotScored.message   // or .noMuscleGroupMapping at that site
```

Do not move any `continue`; a labelled exercise still never reaches lifting.

- [x] **Step 4: Run the HevyKit tests, including the incident fixture**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "WorkoutAdapterTests|RowingFixtureTests"`
Expected: PASS. `rowingFixtureIsSkippedAsTimedWorkToday` must still pass untouched.

- [x] **Step 5: Commit**

```bash
git add Sources/HevyKit/WorkoutAdapter.swift Tests/HevyKitTests/WorkoutAdapterTests.swift
git commit -m "hevykit: label cardio rows that were scored as their own activity"
```

---

### Task 4: The activity tables

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (append after the last migration)
- Test: `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift` (expected identifiers), `Tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift` (new, schema test only in this task)

**Interfaces:**
- Produces tables `activity`, `activity_award_skill`, `activity_record`, `activity_revision` with exactly the columns below. Later stages rely on every column; `heart_rate_base_xp` is written from stage 3 and `link_state` values other than `founding` from stage 4.

- [x] **Step 1: Write the failing tests** — add `"v57-activity-awards"` to the expected list in `MigrationLedgerTests.registeredLedgerMatchesExpected` (after the last entry), and create `Tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift`:

```swift
import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("SQLite activity awards")
struct SQLiteActivityAwardTests {

    @Test func activityTablesExistWithTheirKeys() throws {
        let database = try IronroadDatabase.inMemory()
        try database.writer.read { db in
            for table in ["activity", "activity_award_skill", "activity_record", "activity_revision"] {
                #expect(try db.tableExists(table), "\(table) missing")
            }
            let recordColumns = Set(try db.columns(in: "activity_record").map(\.name))
            #expect(recordColumns.isSuperset(of: [
                "user_id", "record_id", "activity_id", "source", "source_workout_id", "activity_type",
                "window_start", "window_end", "window_is_exact", "occurred_at", "active_seconds",
                "elapsed_seconds", "distance_metres", "average_watts", "heart_rate_base_xp",
                "rules_version", "link_state", "recorded_at",
            ]))
            let activityColumns = Set(try db.columns(in: "activity").map(\.name))
            #expect(activityColumns.isSuperset(of: [
                "user_id", "activity_id", "activity_type", "occurred_at", "scoring_version", "rules_version",
                "revision", "scored_record_id", "method", "explanation", "speed_factor", "founding_base_xp",
            ]))
        }
    }
}
```

- [x] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "MigrationLedgerTests|SQLiteActivityAwardTests"`
Expected: FAIL — ledger mismatch and `activity missing`.

- [x] **Step 3: Append the migration** (after `v56-quiet-hours-silent-push`, or master's last at build time):

```swift
        // Activity scoring stages 2–5: one canonical activity per real
        // effort, whichever sources recorded it (D4), with its base XP by
        // skill as the scorer priced it and every change audited (D5).
        // Replay grades `activity_award_skill`; it never re-scores
        // `activity_record`. `rules_version` is whose ActivityScoring.Rules
        // priced the base and is never moved by `rescore`; `scoring_version`
        // grades P and may be. `founding_base_xp` is what one-off rewards
        // were rolled against and never changes.
        migrator.registerMigration("v57-activity-awards") { db in
            let skills = Skill.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
            try db.execute(sql: """
                CREATE TABLE activity (
                    user_id TEXT NOT NULL,
                    activity_id TEXT NOT NULL,
                    activity_type TEXT NOT NULL,
                    occurred_at DOUBLE NOT NULL,
                    scoring_version INTEGER NOT NULL,
                    rules_version INTEGER NOT NULL,
                    revision INTEGER NOT NULL CHECK (revision >= 1),
                    scored_record_id TEXT NOT NULL,
                    method TEXT NOT NULL,
                    explanation TEXT NOT NULL,
                    speed_factor DOUBLE,
                    founding_base_xp DOUBLE NOT NULL CHECK (founding_base_xp >= 0),
                    PRIMARY KEY (user_id, activity_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE activity_award_skill (
                    user_id TEXT NOT NULL,
                    activity_id TEXT NOT NULL,
                    skill TEXT NOT NULL CHECK (skill IN (\(skills))),
                    base_xp DOUBLE NOT NULL CHECK (base_xp > 0),
                    PRIMARY KEY (user_id, activity_id, skill),
                    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
                )
                """)
            try db.execute(sql: """
                CREATE TABLE activity_record (
                    user_id TEXT NOT NULL,
                    record_id TEXT NOT NULL,
                    activity_id TEXT NOT NULL,
                    source TEXT NOT NULL CHECK (source IN ('hevy', 'health')),
                    source_workout_id TEXT NOT NULL,
                    activity_type TEXT NOT NULL,
                    window_start DOUBLE NOT NULL,
                    window_end DOUBLE NOT NULL,
                    window_is_exact INTEGER NOT NULL,
                    occurred_at DOUBLE NOT NULL,
                    active_seconds DOUBLE,
                    elapsed_seconds DOUBLE,
                    distance_metres DOUBLE,
                    average_watts DOUBLE,
                    heart_rate_base_xp DOUBLE,
                    rules_version INTEGER NOT NULL,
                    link_state TEXT NOT NULL CHECK (link_state IN ('founding', 'linked', 'pending', 'separated')),
                    recorded_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, record_id),
                    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
                )
                """)
            try db.execute(sql: """
                CREATE INDEX idx_activity_record_match
                ON activity_record (user_id, activity_type, source, window_start)
                """)
            try db.execute(sql: """
                CREATE TABLE activity_revision (
                    user_id TEXT NOT NULL,
                    activity_id TEXT NOT NULL,
                    revision INTEGER NOT NULL,
                    cause TEXT NOT NULL CHECK (cause IN ('initial', 'linked', 'confirmedSame', 'separated', 'correction')),
                    cause_key TEXT NOT NULL,
                    scored_record_id TEXT NOT NULL,
                    method TEXT NOT NULL,
                    base_xp_json TEXT NOT NULL,
                    recorded_at DOUBLE NOT NULL,
                    PRIMARY KEY (user_id, activity_id, revision),
                    UNIQUE (user_id, cause_key),
                    FOREIGN KEY (user_id, activity_id) REFERENCES activity (user_id, activity_id)
                )
                """)
        }
```

  Check `MigrationPortabilityTests` still passes (it forbids CHECK on `ADD COLUMN`, not on `CREATE TABLE`).

- [x] **Step 4: Run the persistence tests that cover migrations**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "MigrationLedgerTests|MigrationPortabilityTests|SQLiteActivityAwardTests|DatabaseTests"`
Expected: PASS.

- [x] **Step 5: Commit**

```bash
git add Sources/IronroadPersistence/Database.swift Tests/IronroadPersistenceTests/MigrationLedgerTests.swift Tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift
git commit -m "persistence: activity award tables (v57)"
```

---

### Task 5: Founding an activity, and replaying it

**Files:**
- Create: `Sources/IronroadPersistence/SQLiteActivityAwards.swift`
- Modify: `Sources/IronroadPersistence/SQLiteProjectionStore.swift` (`ProjectionStreamContext`, `readProjectionStream`, the workout loop's skip)
- Test: `Tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift`

**Interfaces:**
- Consumes: Task 1 types; `ActivityScoring.score(_:version:)`; existing `claimAward`, `writeWorkoutHistory(_:scoringVersion:to:for:)`, `performReplay`.
- Produces (stages 3–5 call these exact names):
  - `@discardableResult func writeFoundingActivity(_ request: ActivityAwardRequest, cause: ActivityRevisionCause = .initial, causeKey: String, recordedAt: Date, in db: Database, for user: UserID) throws -> ActivityScore?` — returns `nil` when the record already exists (retry). Writes no `xp_event`: the caller's `performReplay` does, so callers must replay from an anchor at or before `request.record.occurredAt` in the same transaction.
  - `func flexibilityMinutesEarlier(than occurredAt: Date, excludingRecordID: String?, in db: Database, for user: UserID) throws -> Double` — minutes of yoga and Pilates already credited on the same `Europe/London` calendar day, earlier than `occurredAt` [ASSUMPTION: one fixed day zone, `ActivityDay.timeZoneIdentifier`, until the owner asks otherwise].
  - `func readActivityEntries(in db: Database, for user: UserID) throws -> [DerivedAwardEntry]` — source `"activity"`, `xpBySkill` from `activity_award_skill`.
  - `ProjectionStreamContext.activityAwardIDs: Set<String>`.

- [x] **Step 1: Write the failing tests** — append to `SQLiteActivityAwardTests`:

```swift
    private static let end = Date(timeIntervalSince1970: 86_400 * 20_350 + 11 * 3600)

    private static func row(_ id: String = "hevy-w-4", metres: Double? = 1000, seconds: Double? = 300,
                            activity: ActivityType = .rowing, at: Date = end) -> ActivityAwardRequest {
        ActivityAwardRequest(record: ActivityRecord(
            recordID: id, source: .hevy, sourceWorkoutID: "w", activity: activity,
            windowStart: at.addingTimeInterval(-5400), windowEnd: at, windowIsExact: false, occurredAt: at,
            activeSeconds: seconds, elapsedSeconds: nil, distanceMetres: metres, averageWatts: nil
        ), rulesVersion: 6)
    }

    private static func found(_ request: ActivityAwardRequest, in database: IronroadDatabase) throws -> ActivityScore? {
        try database.writer.write { db in
            let score = try writeFoundingActivity(request, causeKey: "test:\(request.record.recordID)",
                                                  recordedAt: request.record.occurredAt, in: db, for: .owner)
            try performReplay(anchor: request.record.occurredAt, reason: .hevyImport,
                              now: request.record.occurredAt, in: db, for: .owner)
            return score
        }
    }

    private static func earned(_ id: String, _ database: IronroadDatabase) throws -> [Skill: Double] {
        try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, xp FROM xp_event WHERE workout_id = ? AND kind = 'earned'",
                             arguments: [id]).reduce(into: [:]) { $0[Skill(rawValue: $1["skill"])!] = $1["xp"] }
        }
    }

    @Test func foundingActivityPaysTheSignedOffSplitGradedByP() throws {
        let database = try IronroadDatabase.inMemory()
        let score = try #require(try Self.found(Self.row(), in: database))
        #expect(abs(score.baseXP - 700) < 1e-9)
        let paid = try Self.earned("activity-hevy-w-4", database)
        let version = ScoringVersion.v6
        for (skill, base) in [(Skill.conditioning, 700.0), (.back, 231), (.hamstrings, 231), (.core, 231)] {
            let p = version.skillsTakingLevelMultiplier.contains(skill) ? version.levelMultiplier(forLevel: 1) : 1
            #expect(abs((paid[skill] ?? 0) - base * p) < 1e-6, "\(skill)")
        }
        let revisions = try database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT revision, cause FROM activity_revision WHERE activity_id = ?",
                             arguments: ["activity-hevy-w-4"])
        }
        #expect(revisions.count == 1 && (revisions[0]["cause"] as String) == "initial")
    }

    @Test func providerRetryIsIdempotent() throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        #expect(try Self.found(Self.row(), in: database) == nil)
        let counts = try database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity_record")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_event WHERE workout_id = 'activity-hevy-w-4'")!)
        }
        #expect(counts == (1, 1, 4))
    }

    @Test func replayNeverRescoresActivityEvidence() throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        let before = try Self.earned("activity-hevy-w-4", database)
        try database.writer.write { db in
            try db.execute(sql: "UPDATE activity_record SET distance_metres = 5000")
            try performReplay(anchor: nil, reason: .devReplay, now: Self.end, in: db, for: .owner)
        }
        #expect(try Self.earned("activity-hevy-w-4", database) == before)
    }

    @Test func activityWorkoutLogRowIsNotReplayedAsAHevyWorkout() throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        // Would throw missingHistoricalAdaptation if the workout loop read it.
        try database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Self.end, in: db, for: .owner)
        }
    }

    @Test func unscoreableRowIsRecordedWithItsReasonAndNoXP() throws {
        let database = try IronroadDatabase.inMemory()
        let score = try #require(try Self.found(Self.row(metres: 1000, seconds: nil), in: database))
        #expect(score.method == .invalid && score.explanation == .distanceWithoutActiveTime)
        #expect(try Self.earned("activity-hevy-w-4", database).isEmpty)
        let explanation = try database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT explanation FROM activity")
        }
        #expect(explanation == ActivityScoreCopy.distanceWithoutActiveTime.rawValue)
    }

    @Test func flexibilityContinuesTheDailyCurve() throws {
        let database = try IronroadDatabase.inMemory()
        let morning = Self.end.addingTimeInterval(-4 * 3600)
        _ = try Self.found(Self.row("hevy-a-0", metres: nil, seconds: 45 * 60, activity: .yoga, at: morning), in: database)
        let second = try #require(try Self.found(
            Self.row("hevy-b-0", metres: nil, seconds: 30 * 60, activity: .yoga, at: Self.end), in: database))
        #expect(abs(second.baseXP - (15 + 7.5) * 68) < 1e-9)
    }

    @Test func aVersionWithoutActivityRulesIsRefused() throws {
        let database = try IronroadDatabase.inMemory()
        let request = ActivityAwardRequest(record: Self.row().record, rulesVersion: 5)
        #expect(throws: ActivityScoring.Error.versionHasNoActivityRules(versionID: 5)) {
            try database.writer.write { db in
                try writeFoundingActivity(request, causeKey: "k", recordedAt: Self.end, in: db, for: .owner)
            }
        }
    }
```

- [x] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter SQLiteActivityAwardTests`
Expected: compile failure, `cannot find 'writeFoundingActivity' in scope`.

- [x] **Step 3: Create `Sources/IronroadPersistence/SQLiteActivityAwards.swift`**

```swift
import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum ActivityDay {
    /// [ASSUMPTION] The flexibility day curve resets at local midnight in
    /// this zone for every source until a per-user zone is decided.
    public static let timeZoneIdentifier = "Europe/London"

    static func bounds(containing date: Date) -> (start: Date, end: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneIdentifier)!
        let start = calendar.startOfDay(for: date)
        return (start, calendar.date(byAdding: .day, value: 1, to: start)!)
    }
}

enum SQLiteActivityAwardError: Error, Equatable {
    case unknownStoredActivity(String)
}

func flexibilityMinutesEarlier(than occurredAt: Date, excludingRecordID: String?,
                               in db: Database, for user: UserID) throws -> Double {
    let day = ActivityDay.bounds(containing: occurredAt)
    let seconds = try Double.fetchOne(db, sql: """
        SELECT COALESCE(SUM(COALESCE(r.active_seconds, r.elapsed_seconds, 0)), 0)
        FROM activity a JOIN activity_record r
          ON r.user_id = a.user_id AND r.record_id = a.scored_record_id
        WHERE a.user_id = ? AND a.method = 'flexibilityMinutes'
          AND a.occurred_at >= ? AND a.occurred_at < ?
          AND (? IS NULL OR r.record_id != ?)
        """, arguments: [user.rawValue, day.start.timeIntervalSince1970, occurredAt.timeIntervalSince1970,
                         excludingRecordID, excludingRecordID]) ?? 0
    return seconds / 60
}

@discardableResult
func writeFoundingActivity(_ request: ActivityAwardRequest, cause: ActivityRevisionCause = .initial,
                           causeKey: String, recordedAt: Date,
                           in db: Database, for user: UserID) throws -> ActivityScore? {
    let record = request.record
    if try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM activity_record WHERE user_id = ? AND record_id = ?)",
                         arguments: [user.rawValue, record.recordID]) == true {
        return nil
    }
    let version = ScoringVersion.supported(id: request.rulesVersion)
    guard let version, version.activity != nil else {
        throw ActivityScoring.Error.versionHasNoActivityRules(versionID: request.rulesVersion)
    }
    let earlier = (record.activity == .yoga || record.activity == .pilates)
        ? try flexibilityMinutesEarlier(than: record.occurredAt, excludingRecordID: record.recordID, in: db, for: user)
        : 0
    let score = try ActivityScoring.score(record.evidence(flexibilityMinutesEarlierToday: earlier), version: version)
    let activityID = request.activityID
    try claimAward(workoutID: activityID, kind: .earned, occurredAt: record.occurredAt, in: db, for: user)
    try writeWorkoutHistory(
        WorkoutDetailPayload(id: activityID, title: request.title,
                             startedAt: record.windowIsExact ? record.windowStart : nil,
                             endedAt: record.occurredAt, attributions: [], exercises: [],
                             detailsAvailable: true, detailMessage: nil),
        scoringVersion: version.id, to: db, for: user)
    try db.execute(sql: """
        INSERT INTO activity (user_id, activity_id, activity_type, occurred_at, scoring_version, rules_version,
            revision, scored_record_id, method, explanation, speed_factor, founding_base_xp)
        VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, activityID, record.activity.rawValue, record.occurredAt.timeIntervalSince1970,
                         version.id, version.id, record.recordID, score.method.rawValue,
                         score.explanation.rawValue, score.speedFactor, score.baseXP])
    try insertActivitySkills(score.skillShares, activityID: activityID, in: db, for: user)
    try insertActivityRecord(record, activityID: activityID, rulesVersion: version.id,
                             linkState: .founding, recordedAt: recordedAt, in: db, for: user)
    try insertActivityRevision(activityID: activityID, revision: 1, cause: cause, causeKey: causeKey,
                               scoredRecordID: record.recordID, score: score, recordedAt: recordedAt, in: db, for: user)
    return score
}

func insertActivitySkills(_ shares: [Skill: Double], activityID: String, in db: Database, for user: UserID) throws {
    for (skill, base) in shares.sorted(by: { $0.key.rawValue < $1.key.rawValue }) where base > 0 {
        try db.execute(sql: "INSERT INTO activity_award_skill (user_id, activity_id, skill, base_xp) VALUES (?, ?, ?, ?)",
                       arguments: [user.rawValue, activityID, skill.rawValue, base])
    }
}

func insertActivityRecord(_ record: ActivityRecord, activityID: String, rulesVersion: Int,
                          linkState: ActivityLinkState, heartRateBaseXP: Double? = nil,
                          recordedAt: Date, in db: Database, for user: UserID) throws {
    try db.execute(sql: """
        INSERT INTO activity_record (user_id, record_id, activity_id, source, source_workout_id, activity_type,
            window_start, window_end, window_is_exact, occurred_at, active_seconds, elapsed_seconds,
            distance_metres, average_watts, heart_rate_base_xp, rules_version, link_state, recorded_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, record.recordID, activityID, record.source.rawValue, record.sourceWorkoutID,
                         record.activity.rawValue, record.windowStart.timeIntervalSince1970,
                         record.windowEnd.timeIntervalSince1970, record.windowIsExact,
                         record.occurredAt.timeIntervalSince1970, record.activeSeconds, record.elapsedSeconds,
                         record.distanceMetres, record.averageWatts, heartRateBaseXP, rulesVersion,
                         linkState.rawValue, recordedAt.timeIntervalSince1970])
}

func insertActivityRevision(activityID: String, revision: Int, cause: ActivityRevisionCause, causeKey: String,
                            scoredRecordID: String, score: ActivityScore, recordedAt: Date,
                            in db: Database, for user: UserID) throws {
    let sorted = score.skillShares.filter { $0.value > 0 }
        .sorted { $0.key.rawValue < $1.key.rawValue }
        .map { "\"\($0.key.rawValue)\":\($0.value)" }.joined(separator: ",")
    try db.execute(sql: """
        INSERT INTO activity_revision (user_id, activity_id, revision, cause, cause_key, scored_record_id,
            method, base_xp_json, recorded_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, activityID, revision, cause.rawValue, causeKey, scoredRecordID,
                         score.method.rawValue, "{\(sorted)}", recordedAt.timeIntervalSince1970])
}

func readActivityEntries(in db: Database, for user: UserID) throws -> [DerivedAwardEntry] {
    let rows = try Row.fetchAll(db, sql: "SELECT activity_id, occurred_at, scoring_version FROM activity WHERE user_id = ?",
                                arguments: [user.rawValue])
    return try rows.map { row in
        let id: String = row["activity_id"]
        let skills = try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE user_id = ? AND activity_id = ?",
                                      arguments: [user.rawValue, id])
        var xp: [Skill: Double] = [:]
        for skillRow in skills {
            guard let skill = Skill(rawValue: skillRow["skill"]) else { throw SQLiteActivityAwardError.unknownStoredActivity(id) }
            xp[skill] = skillRow["base_xp"]
        }
        return DerivedAwardEntry(id: id, occurredAt: Date(timeIntervalSince1970: row["occurred_at"]),
                                 scoringVersion: row["scoring_version"], xpBySkill: xp, source: "activity")
    }
}
```

  A `WorkoutDetailPayload` with no attributions is what `SQLiteDerivedAwardStore.record` writes for a Health award; follow it. If the JSON string building above trips `DisplayCopyPolicy` or linting, replace it with `JSONEncoder` over a `[String: Double]` with `.sortedKeys`; the stored text must be deterministic.

- [x] **Step 4: Fold activities in replay** — in `SQLiteProjectionStore.swift`:
  - add `var activityAwardIDs: Set<String> = []` to `ProjectionStreamContext`;
  - in `readProjectionStream`, after the `derived` loop:

```swift
    for entry in try readActivityEntries(in: db, for: user) {
        derivedIDs.insert(entry.id)
        context.derivedAwardIDs.insert(entry.id)
        context.activityAwardIDs.insert(entry.id)
        context.occurredAtByWorkoutID[entry.id] = entry.occurredAt
        entries.append(.derivedAward(entry))
    }
```

  The existing `guard !derivedIDs.contains(id) else { continue }` in the workout loop then skips each activity's `workout_log` row.

- [x] **Step 5: Run the tests**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "SQLiteActivityAwardTests|SQLiteProjectionStoreTests|ProjectionMutationTests"`
Expected: PASS.

- [x] **Step 6: Commit**

```bash
git add Sources/IronroadPersistence/SQLiteActivityAwards.swift Sources/IronroadPersistence/SQLiteProjectionStore.swift Tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift
git commit -m "persistence: found activity awards and fold them in replay without re-scoring"
```

---

### Task 6: Existing readers and rescore accept activity awards

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteWorkoutHistoryStore.swift:250`, `Sources/IronroadPersistence/SQLiteSkillLedgerStore.swift:93`, `Sources/IronroadPersistence/SQLiteProjectionStore.swift:62-80` (`rescore`)
- Test: `Tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift`

**Interfaces:**
- Consumes: Task 5's founding writer.
- Produces: `rescore(toScoringVersion:…)` also runs `UPDATE activity SET scoring_version = ? WHERE user_id = ?` and never touches `rules_version`, `activity_award_skill` or `activity_record`.

- [x] **Step 1: Write the failing tests** — append:

```swift
    @Test func workoutListShowsTheActivityWithItsTitleAndNoExercises() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        let page = try await SQLiteWorkoutHistoryStore(database: database).workouts(limit: 10, before: nil, for: .owner)
        let item = try #require(page.workouts.first { $0.id == "activity-hevy-w-4" })
        #expect(item.title == "Rowing")
        let detail = try #require(try await SQLiteWorkoutHistoryStore(database: database)
            .workout(id: "activity-hevy-w-4", for: .owner))
        #expect(detail.exercises.isEmpty)
    }

    @Test func rescoreNeverBackpaysOrRepricesActivities() async throws {
        let database = try IronroadDatabase.inMemory()
        _ = try Self.found(Self.row(), in: database)
        let before = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill ORDER BY skill").map(\.description)
        }
        _ = try await SQLiteProjectionStore(database: database)
            .rescore(toScoringVersion: 5, operationID: "restamp-test", now: Self.end.addingTimeInterval(60), for: .owner)
        let after = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill ORDER BY skill").map(\.description),
             try Row.fetchOne(db, sql: "SELECT scoring_version, rules_version FROM activity")!,
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!)
        }
        #expect(after.0 == before)
        #expect((after.1["scoring_version"] as Int) == 5 && (after.1["rules_version"] as Int) == 6)
        #expect(after.2 == 1)
    }
```

  Before running, open `SQLiteWorkoutHistoryStore` and `SQLiteProjectionStore` and match the exact public read and `rescore` signatures used above (list method name, page type, detail method, the store's initialiser); adjust the test calls, not the production API. If a skill-ledger read test exists in `Tests/IronroadPersistenceTests/` for derived awards, add the same assertion for an activity id beside it.

- [x] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter SQLiteActivityAwardTests`
Expected: FAIL — the detail read throws the attribution-mismatch error for an id with no exercise trace, and `scoring_version` is still 6 after rescore.

- [x] **Step 3: Implement** — at `SQLiteWorkoutHistoryStore.swift:250` change the check to `DerivedAwards.isDerivedAwardID(workoutID) || ActivityAwards.isActivityAwardID(workoutID)`; do the same at `SQLiteSkillLedgerStore.swift:93`; add the `UPDATE activity SET scoring_version` statement to `rescore` beside the existing `UPDATE derived_award` at line 74.

- [x] **Step 4: Run the tests**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "SQLiteActivityAwardTests|SQLiteWorkoutHistoryStore|SQLiteSkillLedger|SQLiteProjectionStoreTests"`
Expected: PASS.

- [x] **Step 5: Commit**

```bash
git add Sources/IronroadPersistence/SQLiteWorkoutHistoryStore.swift Sources/IronroadPersistence/SQLiteSkillLedgerStore.swift Sources/IronroadPersistence/SQLiteProjectionStore.swift Tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift
git commit -m "persistence: history, ledger and rescore understand activity awards"
```

---

### Task 7: Ingest founds activities in the same transaction, only under v6

**Files:**
- Modify: `Sources/IronroadServer/ScoringWorkoutProcessor.swift` (`WorkoutScoreStore` protocol + extension, `processSerially`)
- Modify: `Sources/IronroadPersistence/SQLiteStores.swift` (`commitScore` and a new public overload)
- Test: `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift`, `Tests/IronroadPersistenceTests/ActivityIngestIntegrationTests.swift` (new)

**Interfaces:**
- Consumes: Tasks 2, 3, 5.
- Produces:
  - `WorkoutScoreStore.commit(workoutID:…, scoringInput:, scoringResult:, activities: [ActivityAwardRequest])`. The protocol-extension default throws `ActivityAwardStoreError.storeCannotRecordActivities` when `activities` is non-empty and otherwise forwards to the existing overload, so a test double can never silently drop an award.
  - In `processSerially`, non-revision path only: `let activityRows = stampedScoringVersion.activity == nil ? [] : HevyActivityAdapter.rows(workout:workoutID:occurredAt:templates:)`; `activityExerciseIndices` passed to `WorkoutAdapter.adapt` is `Set(activityRows.map(\.sourceExerciseIndex))`. The revision (`reingest`) path passes the indices of records that already exist for this workout, read through a new `WorkoutScoreStore.activityExerciseIndices(workoutID:) async throws -> Set<Int>` (default `[]`), and never founds activities (D4: Hevy edits stay detection-only).
  - `SQLiteWorkoutScoreStore.commitScore` calls `writeFoundingActivity` for each request, with `causeKey: "hevy-import:\(workoutID):\(record.recordID)"`, after `writeWorkoutHistory` and **before** its `performReplay(anchor: occurredAt, …)`.

- [ ] **Step 1: Write the failing tests** — create `Tests/IronroadPersistenceTests/ActivityIngestIntegrationTests.swift`:

```swift
import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

private struct Templates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] { values.filter { ids.contains($0.key) } }
}

private let bench = HevyExerciseTemplate(id: "bench", title: "Barbell Bench Press", type: "weight_reps",
                                         primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
private let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                          primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)

/// The 19 September shape: a 90-minute lifting session whose fifth
/// exercise is a 1,000 m row in 5:00.
private func incidentWorkout(rowSet: HevySet = HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)) -> HevyWorkout {
    HevyWorkout(id: "incident", startTime: "2026-09-19T09:30:00Z", endTime: "2026-09-19T11:00:00Z", exercises: [
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Bench", exerciseTemplateID: "bench", sets: [HevySet(type: .normal, weightKg: 100, reps: 5)]),
        HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42", sets: [rowSet]),
    ])
}

private func process(_ workout: HevyWorkout, version: ScoringVersion, database: IronroadDatabase) async throws {
    try await ScoringWorkoutProcessor(
        fetchWorkout: { _ in workout },
        templates: Templates(values: ["bench": bench, "0222DB42": rowing]),
        scoreStore: SQLiteWorkoutScoreStore(database: database, bodyMassResolver: { _, _, _ in 80 }, user: .owner,
                                            pilotDropRoll: { 0.999 }),
        configuration: BodyweightConfiguration(bodyMassKilograms: 80),
        scoringVersion: version, dropRoll: { 0.999 }
    ).process(workoutID: workout.id!)
}

@Suite("Activity ingest through the real processor and store")
struct ActivityIngestIntegrationTests {

    @Test func theNineteenSeptemberRowScoresUnderV6() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v6, database: database)
        let base = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT skill, base_xp FROM activity_award_skill WHERE activity_id = 'activity-hevy-incident-4'")
                .reduce(into: [String: Double]()) { $0[$1["skill"]] = $1["base_xp"] }
        }
        #expect(base == ["conditioning": 700, "back": 231, "hamstrings": 231, "core": 231])
        let message = try await database.writer.read { db in
            try String.fetchOne(db, sql: "SELECT message FROM workout_set WHERE workout_id = 'incident' AND exercise_index = 4")
        }
        #expect(message == IngestCopy.scoredAsSeparateActivity.message)
    }

    @Test func rowStaysUnscoredUnderTheCurrentVersion() async throws {
        #expect(ScoringVersion.current == .v5)
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .current, database: database)
        let state = try await database.writer.read { db in
            (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!,
             try String.fetchOne(db, sql: "SELECT message FROM workout_set WHERE workout_id = 'incident' AND exercise_index = 4"))
        }
        #expect(state.0 == 0)
        #expect(state.1 == IngestCopy.timedOrMeasuredNotScored.message)
    }

    @Test func liftingIsIdenticalWithOrWithoutTheRow() async throws {
        func chest(_ version: ScoringVersion) async throws -> Double {
            let database = try IronroadDatabase.inMemory()
            try await process(incidentWorkout(), version: version, database: database)
            return try await database.writer.read { db in
                try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'incident' AND skill = 'chest'") ?? 0
            }
        }
        #expect(try await chest(.v5) == chest(.v6))
    }

    @Test func invalidCardioDoesNotPoisonLifting() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(rowSet: HevySet(type: .normal, distanceMeters: -5, durationSeconds: 300)),
                          version: .v6, database: database)
        let state = try await database.writer.read { db in
            (try String.fetchOne(db, sql: "SELECT method FROM activity"),
             try Double.fetchOne(db, sql: "SELECT SUM(xp) FROM xp_event WHERE workout_id = 'incident'") ?? 0)
        }
        #expect(state.0 == "invalid")
        #expect(state.1 > 0)
    }

    @Test func historicalVersionsRemainStable() async throws {
        let database = try IronroadDatabase.inMemory()
        try await process(incidentWorkout(), version: .v5, database: database)
        let before = try await database.writer.read { db in
            try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill").map(\.description)
        }
        try await database.writer.write { db in
            try performReplay(anchor: nil, reason: .devReplay, now: Date(timeIntervalSince1970: 1_800_000_000), in: db, for: .owner,
                              bodyMassResolver: { _, _, _ in 80 })
        }
        let after = try await database.writer.read { db in
            (try Row.fetchAll(db, sql: "SELECT workout_id, skill, xp FROM xp_event ORDER BY workout_id, skill").map(\.description),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM activity")!)
        }
        #expect(after.0 == before && after.1 == 0)
    }
}
```

  And append to `ScoringWorkoutProcessorTests` (uses its `RecordingWorkoutScoreStore` double, which does not implement the activity overload):

```swift
    @Test("A store that cannot record activities refuses them instead of dropping them")
    func storeWithoutActivitySupportRefuses() async throws {
        let rowing = HevyExerciseTemplate(id: "0222DB42", title: "Rowing Machine", type: "distance_duration",
                                          primaryMuscleGroup: .cardio, secondaryMuscleGroups: [], isCustom: false)
        let workout = HevyWorkout(id: "w9", startTime: "2026-09-19T09:30:00Z", exercises: [
            HevyExercise(title: "Rowing Machine", exerciseTemplateID: "0222DB42",
                         sets: [HevySet(type: .normal, distanceMeters: 1000, durationSeconds: 300)])])
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: StubTemplates(values: ["0222DB42": rowing]),
            scoreStore: RecordingWorkoutScoreStore(), configuration: scoringConfiguration, scoringVersion: .v6)
        await #expect(throws: ActivityAwardStoreError.storeCannotRecordActivities) {
            try await processor.process(workoutID: "w9")
        }
    }
```

  Check `RecordingWorkoutScoreStore`'s initialiser in `Tests/IronroadServerTests/` before running and match it.

- [ ] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "ActivityIngestIntegrationTests|ScoringWorkoutProcessorTests"`
Expected: `theNineteenSeptemberRowScoresUnderV6` fails (no activity rows) and the refusal test fails to compile (`ActivityAwardStoreError`).

- [ ] **Step 3: Add the protocol overload** — in `ScoringWorkoutProcessor.swift`:

```swift
public enum ActivityAwardStoreError: Error, Sendable, Equatable {
    /// A store without activity support was asked to record one. Throwing
    /// keeps an award from vanishing into a default that discards it.
    case storeCannotRecordActivities
}
```

  add to the protocol:

```swift
    func commit(
        workoutID: String, xpBySkill: [Skill: Double], kind: XPKind, occurredAt: Date,
        rollingBests: [String: LiftingXP.RollingBest], workout: WorkoutDetailPayload,
        recoveryEnergyDebit: RecoveryEnergyWorkoutDebit, equipmentDrops: [WorkoutEquipmentDrop],
        petRolls: [Skill: Double], sessionDrops: [SessionDropRoll], clueScrollRoll: Double?, clueScrollChance: Double?,
        scoringVersion: Int, attribution: [Int: [Skill: Double]], unitRolls: [Double],
        scoringInput: WorkoutScoringInput, scoringResult: WorkoutScoring.Result,
        activities: [ActivityAwardRequest]
    ) async throws -> (pets: [Skill], clueScrollOutcome: ClueScrollIssueOutcome)

    func activityExerciseIndices(workoutID: String) async throws -> Set<Int>
```

  and to the `public extension WorkoutScoreStore`: the activity overload throws `.storeCannotRecordActivities` when `activities` is non-empty, else calls the `scoringInput:scoringResult:` overload; `activityExerciseIndices` returns `[]`.

- [ ] **Step 4: Wire the processor** — in `processSerially`, compute the records before `WorkoutAdapter.adapt`, only when `revision == nil`:

```swift
        let activityRows: [HevyActivityRow] = (revision == nil && stampedScoringVersion.activity != nil)
            ? HevyActivityAdapter.rows(workout: workout, workoutID: workoutID, occurredAt: occurredAt, templates: templatesByID)
            : []
        let activityIndices = revision == nil
            ? Set(activityRows.map(\.sourceExerciseIndex))
            : try await scoreStore.activityExerciseIndices(workoutID: workoutID)
```

  pass `activityExerciseIndices: activityIndices` to `WorkoutAdapter.adapt`, and call the new `commit(…, activities: activityRows.map { ActivityAwardRequest(record: $0.record, rulesVersion: stampedScoringVersion.id) })`.

- [ ] **Step 5: Implement the SQLite side** — add the public overload to `SQLiteWorkoutScoreStore` forwarding `activities` into `commitScore` (new trailing parameter `activities: [ActivityAwardRequest] = []`). In `commitScore`, validate up front that every request's `record.sourceWorkoutID == workoutID` and `record.occurredAt == occurredAt` (throw `SQLiteStoreValidationError.invalidOccurrenceDate` otherwise), then inside the write, after `writeWorkoutExerciseAttribution`:

```swift
            for request in activities {
                try writeFoundingActivity(request, causeKey: "hevy-import:\(workoutID):\(request.record.recordID)",
                                          recordedAt: committedAt, in: db, for: user)
            }
```

  Implement `activityExerciseIndices(workoutID:)` by reading `record_id` from `activity_record WHERE source = 'hevy' AND source_workout_id = ?` and parsing the trailing index after the last `-`.

- [ ] **Step 6: Run the tests**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "ActivityIngestIntegrationTests|ScoringWorkoutProcessorTests|ScoringPersistenceIntegrationTests|RowingFixtureTests"`
Expected: PASS, including the unchanged `#expect(ScoringVersion.current == .v5)` at `ScoringWorkoutProcessorTests.swift:155`.

- [ ] **Step 7: Commit**

```bash
git add Sources/IronroadServer/ScoringWorkoutProcessor.swift Sources/IronroadPersistence/SQLiteStores.swift Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift Tests/IronroadPersistenceTests/ActivityIngestIntegrationTests.swift
git commit -m "server: Hevy cardio rows found activity awards in the score commit under v6"
```

---

### Task 8: Full verification, handover and release

**Files:**
- Modify: `HANDOVER.md` (one dated paragraph)
- Modify: `docs/roadmap/*` via `tools/roadmap/claim.py` only

- [ ] **Step 1: Full suite and compile gates**

```bash
./scripts/test.sh --scratch-path "$SPM"
scripts/regenerate-project.sh --check
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO -derivedDataPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/activity-stage2-$(date +%m%d)/dd -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages build | grep -E "error:|BUILD"
```

Expected: suite green; `BUILD SUCCEEDED`. (The app compiles against the new Core types even though it does not use them yet.)

- [ ] **Step 2: Handover paragraph** at the top of `HANDOVER.md`'s dated entries:

```markdown
**ACTIVITY SCORING, STAGE 2 — 2026-09-27.** Hevy cardio exercises (rowing,
running, walking, hiking, swimming, cycling, elliptical, stairs, HIIT, skipping,
yoga, Pilates; table in `Sources/HevyKit/HevyActivityAdapter.swift`) found their
own activity award inside the Hevy score commit, but only under a scoring
version with activity rules. `ScoringVersion.current` is still v5, so live
ingest is unchanged. Replay grades stored base XP and never re-scores evidence.
Plan: `docs/superpowers/plans/2026-09-27-activity-stage2-hevy-rows.md`.
```

- [ ] **Step 3: Release**

Run: `python3 tools/roadmap/claim.py in-hevy-activity --release branch --evidence Tests/IronroadPersistenceTests/ActivityIngestIntegrationTests.swift`

- [ ] **Step 4: Commit**

```bash
git add HANDOVER.md docs/roadmap
git commit -m "Roadmap: in-hevy-activity on branch: Hevy rows scored as activities under v6"
```

## Acceptance criteria

- Under `.v6`, the 19 September shape founds exactly one activity paying Conditioning 700 and back, hamstrings and core 231 each before `P`, and its Hevy set says it was scored as its own activity.
- Under `.current` (v5), every table and message is exactly as before this stage; `ScoringVersion.current == .v5` is still pinned.
- A retry, a replay from scratch and a rescore create no second activity and change no stored base XP.
- `./scripts/test.sh` is green on the branch; iOS compile gate succeeds.

## Self-review record

- Spec coverage: Phase 2's Hevy adapter bullet (Tasks 2, 3, 7); `embeddedCardioUsesItsOwnEvidence` (Tasks 1, 2); `providerRetryIsIdempotent` (Task 5); `invalidCardioDoesNotPoisonLifting` (Task 7); `historicalVersionsRemainStable` (Task 7); D3 skill split and the flexibility day curve (Task 5, via the stage-1 scorer); backpay limit (Task 6's rescore test). Cross-source identity is stage 4 by design.
- Type consistency: `ActivityAwardRequest`, `writeFoundingActivity`, `readActivityEntries`, `ActivityAwards.activityID(foundingRecordID:)` are used identically in Tasks 5–7 and in the stage 3–5 plans.
