# Activity scoring, stage 5 — receipts and switching on Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show the player, on iPhone and Watch, how every activity award was worked out (method, measured or estimated, credited XP by skill, which apps recorded it, every revision, its finds once settled, and any "Same activity?" question), inside the Hevy workout's own entry when a Hevy row recorded it, then make scoring version 6 current and turn the Health route on, with the 19 September row corrected once by a previewed operator action.

**Architecture:** The server attaches an `ActivityReceiptPayload`, built from the stored activity, its records, revisions and credited `xp_event` rows, to the detail of the Hevy workout whose row recorded it (`activities`, owner decision 6), or, for an activity with no Hevy record, to that activity's own detail (`activity`). The phone's Adventure Log and the Watch's workout detail render it; the phone answers questions through stage 4's route. A new `ironroad-server activity-correction` command previews and applies the single backpay. Only then does `ScoringVersion.current` move to v6 (server and phone both compile it) and `ACTIVITY_SCORING_ENABLED` become true in `fly.toml`. Workouts and awards already recorded keep their stamped versions and replay unchanged.

**Tech Stack:** Swift 6.2, Swift Testing, XCTest UI tests (`Tests/iOSUITests`), SwiftUI (iPhone and watchOS), GRDB, Hummingbird, Fly.io deploy per `docs/operations/production-runbook.md`.

**Spec:** `docs/superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md` (Phase 4, *Acceptance invariants* rows `historicalVersionsRemainStable`, `correctionIsAtomicAndIdempotent`, `receiptSurfacesAgree`, *Backpay*), `docs/product/2026-09-22-activity-scoring-amendment.md` (passages to amend when the version ships), plans for stages 2–4 (`docs/superpowers/plans/2026-09-27-activity-stage{2,3,4}-*.md`).

## Owner decisions (27 September 2026, 17:45 UTC)

- **Adventure Log (6):** a Hevy row stays inside its workout's entry. Its receipt, with any linked Health recording and its finds, appears within that workout's detail; only an activity with no Hevy record (a Watch-only run, say) has an entry of its own. Tasks 1–4 are written to this.
- **Loot (2):** the receipt shows the activity's finds once it has settled (stage 4), or that they are still to be decided. The 19 September correction settles *waived*: backpay is XP only (Task 5).
- **General cardio (3):** receipts show it as "General cardio", estimated from duration.
- **Energy (1), grace (4), ties (5), granularity (7), Health duplicates (8), Flexibility day (9):** built in the addendum and stage 4; nothing further here.

## Global Constraints

- **Entry gate:** stages 2, 3 and 4 and `docs/superpowers/plans/2026-09-27-activity-owner-decisions-addendum.md` merged **and deployed switched off** (current v5, flag false), and Ollie has answered stage 4's question 10 (the six-hour settlement window) or accepted its default. If the addendum's production check forced v7, read every "v6" below as "v7". The deployed stage-4 image is the rollback target: an image older than stage 2 cannot read activity rows and would refuse to replay once any exists. Claim `sh-activity-receipts`.
- Switching on is the last task, in its own commit, after every receipt surface and the correction tool are green. Until that commit, every pin that says `current == .v5` stays.
- Already-scored workouts and awards keep their stamped `scoring_version` (decision 5): no restamp, no global rescore, no backpay except the one previewed 19 September correction.
- Receipts expose no raw Health data: method, measured/estimated, credited amounts, source names and revision reasons only.
- Displayed XP uses the app's existing whole-XP formatter; phone, Watch and API show the same credited amounts (`receiptSurfacesAgree`).
- Every string is an enumerable copy case registered in `DisplayCopyRegistry` and passes `DisplayCopyPolicy`; reword a rejected string, never weaken the policy. UK English.
- Operator steps (install, flag, deploy, correction apply) are Ollie's; the plan prepares and rehearses them, it does not run them against production.
- Storage: `SPM=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/activity-stage5-$(date +%m%d)/spm`; Xcode `-derivedDataPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/activity-stage5-$(date +%m%d)/dd -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages`. Simulator screenshots per the repository's simulator-review notes (simctl cannot write to the SSD; copy afterwards).

## Review Focus

1. **A legacy `derived-` Health award graded after the flip:** the route stamps `ScoringVersion.current.id`, so it becomes v6-stamped; its XP must be identical to v5 grading. Pinned by `legacyDerivedAwardGradesIdenticallyUnderV5AndV6` (Task 6).
2. **A phone test that relied on `.current` meaning v5:** after the flip it silently exercises the activity path. Every such test passes `version: .v5` explicitly. Pinned by `currentVersionNowUsesTheActivityRoute` plus the renamed legacy tests (Task 6).
3. **An activity with a pending question and a revision on the Watch** (small screen, no buttons): the Watch shows that it is counted once and waiting, without offering an answer. Pinned by `watchShowsPendingWithoutAnswerButtons` (Task 4).
4. **The correction applied twice, or after the row's evidence was edited in the database:** the second apply is a duplicate; a changed evidence digest refuses. Pinned by `correctionIsIdempotentByOperation` and `correctionPreviewDigestMustMatch` (Task 5).
5. **The same Health workout sent twice from a reinstalled phone:** the Adventure Log shows one entry. Pinned by `addingTheSameRecordingTwiceShowsOneEntry` (Task 3).

## File structure

- Create `Sources/IronroadCore/ActivityReceipts.swift` — payload types and `ActivityReceiptCopy`.
- Modify `Sources/IronroadCore/WorkoutPayloads.swift` — optional `activity` and `activities` on `WorkoutDetailPayload`; `Sources/IronroadCore/SkillLedgerPayload.swift` — optional `parentWorkoutID` and `parentWorkoutTitle` on `SkillLedgerEntryPayload`.
- Modify `Sources/IronroadCore/DisplayCopyRegistry.swift` — register the receipt copy under `activities`.
- Create `Sources/IronroadPersistence/SQLiteActivityReceipts.swift`; modify `SQLiteWorkoutHistoryStore.swift` (detail read).
- Modify `Apps/iOS/PhoneAdventureLogScreen.swift` (:333, :363, :492), `Apps/iOS/PhoneSkillDetailScreen.swift` (:681-796), `Apps/Shared/SkillsAPIClient.swift`; create `Apps/iOS/PhoneActivityReceiptView.swift`.
- Modify `Apps/watchOS/WatchWorkoutReadModels.swift:164`; create `Apps/watchOS/WatchActivityReceiptView.swift`.
- Create `Sources/IronroadServer/ActivityCorrection.swift`; modify `Sources/IronroadServer/ServerCommandLine.swift`, the server entry point that dispatches `ServerCommand`, `Sources/IronroadPersistence/SQLiteActivityIdentity.swift` (`foundingCause:`).
- Modify `Sources/IronroadCore/ScoringVersion.swift` (`current`), `fly.toml`, `ironroad-app-spec.md`, `docs/product/2026-09-06-grill-session-decisions.md`, `docs/operations/production-runbook.md`, `docs/operations/qa-rig.md`, `HANDOVER.md`.
- Tests: `Tests/IronroadCoreTests/ActivityReceiptsTests.swift`, `Tests/IronroadPersistenceTests/ActivityReceiptTests.swift`, `Tests/IronroadServerTests/ActivityCorrectionTests.swift`, `Tests/IronroadServerTests/ServerCommandLineTests.swift`, `AppsTests/iOS/PhoneActivityReceiptPresentationTests.swift`, `AppsTests/watchOS/WatchActivityReceiptTests.swift`, `Tests/iOSUITests/IronroadActivityReceiptAcceptanceTests.swift`, `Tests/IronroadPersistenceTests/ActivityRolloutTests.swift`.

---

### Task 1: The receipt payload and its words

**Files:**
- Create: `Sources/IronroadCore/ActivityReceipts.swift`
- Modify: `Sources/IronroadCore/WorkoutPayloads.swift:210-250`, `Sources/IronroadCore/DisplayCopyRegistry.swift`
- Test: `Tests/IronroadCoreTests/ActivityReceiptsTests.swift`

**Interfaces:**
- Produces:

```swift
public enum ActivityReceiptCopy: String, Sendable, CaseIterable {
    case measured, estimated
    case recordedInHevy, recordedInHealth, recordedInBoth
    case revisedLinked, revisedConfirmedSame, revisedSeparated, revisedCorrection
    case questionPrompt, questionDetail, answerSame, answerSeparate, questionWaitingOnWatch
    case findsPending, noFinds
    public var message: String { get }
}
public struct ActivitySourcePayload: Codable, Sendable, Equatable { source: ActivitySource; state: ActivityLinkState; isPaying: Bool }
public struct ActivityRevisionPayload: Codable, Sendable, Equatable { revision: Int; cause: ActivityRevisionCause; reason: String?; recordedAt: Date }
public struct ActivityQuestionPayload: Codable, Sendable, Equatable { recordID: String; source: ActivitySource; prompt: String; detail: String; sameLabel: String; separateLabel: String }
public struct ActivityReceiptPayload: Codable, Sendable, Equatable {
    activityID: String; activity: ActivityType; title: String
    method: ActivityScoreMethod; explanation: String; evidenceLabel: String   // measured or estimated
    speedFactor: Double?
    credited: [WorkoutXPAttributionPayload]   // what the skills actually received (after P), from xp_event
    sources: [ActivitySourcePayload]; sourcesLine: String
    revisions: [ActivityRevisionPayload]      // revision 1 has reason nil
    question: ActivityQuestionPayload?
    settled: Bool                              // stage 4's activity_settlement row exists
    finds: [SessionDropItemPayload]            // the activity's session drops once settled; empty before
}
public enum ActivityReceipts {
    public static func sourcesLine(for sources: [ActivitySourcePayload]) -> String
    public static func reason(for cause: ActivityRevisionCause) -> String?
    public static func evidenceLabel(for method: ActivityScoreMethod) -> String
}
```

  `WorkoutDetailPayload` gains two optional properties, last in storage and init order, both defaulting to `nil` and decoded with `decodeIfPresent` if the type has a custom decoder, so older payloads and older apps keep working:
  - `activity: ActivityReceiptPayload?` — only on the detail of an activity with no Hevy record (its own Adventure Log entry).
  - `activities: [ActivityReceiptPayload]?` — on a Hevy workout's detail, one per activity whose `founding` or `linked` Hevy record came from that workout, in source exercise order. The receipt sits under that exercise in the detail (owner decision 6).

  `SkillLedgerEntryPayload` gains `parentWorkoutID: String?` and `parentWorkoutTitle: String?`, set for an `activity-` entry that holds a Hevy record, so the skill history names and opens the workout, not a separate activity. `finds` uses the existing `SessionDropItemPayload` (`Sources/IronroadCore/SessionDropPayloads.swift`), the type the bag already shows.

  Copy (reword only if `DisplayCopyPolicy` rejects): measured "Measured"; estimated "Estimated from duration"; recordedInHevy "Recorded in Hevy"; recordedInHealth "Recorded in Apple Health"; recordedInBoth "Recorded in Hevy and Apple Health, and counted once"; revisedLinked "Updated when the other app's recording of this activity arrived"; revisedConfirmedSame "Updated after you confirmed these were the same activity"; revisedSeparated "Counted on its own after you said these were separate"; revisedCorrection "Corrected once under the activity rules introduced in September 2026"; questionPrompt "Same activity?"; questionDetail "Hevy and Apple Health both recorded something like this. It counts once until you choose."; answerSame "Same"; answerSeparate "Separate"; questionWaitingOnWatch "Counted once. Answer Same activity? on your iPhone."; findsPending "Finds for this activity are decided once both apps have had time to record it."; noFinds "No finds this time."

- [ ] **Step 1: Write the failing tests**:

```swift
import Foundation
import Testing
@testable import IronroadCore

@Suite("Activity receipts")
struct ActivityReceiptsTests {

    @Test func everyReceiptStringIsRegisteredAndPassesThePolicy() {
        let registered = Set(DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "activities" }.map(\.text))
        for copy in ActivityReceiptCopy.allCases {
            #expect(registered.contains(copy.message), "\(copy) is not registered")
        }
    }

    @Test func sourcesLineNamesBothAppsOnlyWhenBothPay() {
        let both = [ActivitySourcePayload(source: .hevy, state: .founding, isPaying: false),
                    ActivitySourcePayload(source: .health, state: .linked, isPaying: true)]
        #expect(ActivityReceipts.sourcesLine(for: both) == ActivityReceiptCopy.recordedInBoth.message)
        let pending = [ActivitySourcePayload(source: .hevy, state: .founding, isPaying: true),
                       ActivitySourcePayload(source: .health, state: .pending, isPaying: false)]
        #expect(ActivityReceipts.sourcesLine(for: pending) == ActivityReceiptCopy.recordedInHevy.message)
    }

    @Test func revisionReasonsCoverEveryCauseButTheFirst() {
        #expect(ActivityReceipts.reason(for: .initial) == nil)
        for cause in ActivityRevisionCause.allCases where cause != .initial {
            #expect(ActivityReceipts.reason(for: cause) != nil, "\(cause)")
        }
    }

    @Test func estimatedMethodsAreLabelledEstimated() {
        #expect(ActivityReceipts.evidenceLabel(for: .durationEstimate) == ActivityReceiptCopy.estimated.message)
        #expect(ActivityReceipts.evidenceLabel(for: .performanceDistance) == ActivityReceiptCopy.measured.message)
    }

    @Test func olderWorkoutDetailsStillDecode() throws {
        let json = #"{"id":"w","title":"Workout","endedAt":"2026-09-19T11:00:00Z","totalXP":0,"attributions":[],"exercises":[],"detailsAvailable":true}"#
        let decoded = try APIJSONCoding.decode(WorkoutDetailPayload.self, from: Data(json.utf8))
        #expect(decoded.activity == nil)
    }
}
```

  Adjust the legacy JSON to the exact keys `WorkoutDetailPayload` encodes today (encode a value and copy its keys) before running.

- [ ] **Step 2: Run** — `--filter ActivityReceiptsTests` → compile failure.
- [ ] **Step 3: Implement** the types, copy, helpers, registration (`ActivityReceiptCopy.allCases.map(\.message)` added to the `activities` context) and the optional payload field.
- [ ] **Step 4: Run** — `--filter "ActivityReceiptsTests|DisplayCopyRegistryTests|WorkoutPayload"` → PASS.
- [ ] **Step 5: Commit** — `git commit -m "core: activity receipt payload and its copy"`.

---

### Task 2: The server builds the receipt from what was stored

**Files:**
- Create: `Sources/IronroadPersistence/SQLiteActivityReceipts.swift`
- Modify: `Sources/IronroadPersistence/SQLiteWorkoutHistoryStore.swift` (detail read for `activity-` ids)
- Test: `Tests/IronroadPersistenceTests/ActivityReceiptTests.swift`

**Interfaces:**
- Produces: `func readActivityReceipt(activityID: String, in db: Database, for user: UserID) throws -> ActivityReceiptPayload?`. `credited` is `SELECT skill, xp FROM xp_event WHERE workout_id = ? AND kind = 'earned'` in `Skill.allCases` order; `explanation` is `ActivityScoreCopy(rawValue: activity.explanation)!.message`; `sources` lists `founding`, `linked` and `pending` records (`isPaying` for `scored_record_id`); `question` is built from the first `pending` record by `record_id`; `revisions` from `activity_revision` in order.

- [ ] **Step 1: Write the failing tests** — using stage 4's `arrive` helpers (copy them):
  - `receiptSurfacesAgree` — after a Hevy row links with a Health workout, the detail's `activity.credited` equals the `xp_event` rows for that id, `method` and `explanation` equal the stored ones, `sourcesLine == recordedInBoth`, and `revisions.map(\.cause) == [.initial, .linked]`.
  - `pendingQuestionAppearsOnTheReceipt` — a doubtful Health workout yields `question.recordID == "health-a"` and `sourcesLine == recordedInHevy`.
  - `estimatedRowSaysSo` — a duration-only Hevy row yields `evidenceLabel == estimated.message`.
  - `hevyWorkoutDetailCarriesItsRowReceipts` — the incident workout's detail has `activities?.map(\.activityID) == ["activity-hevy-w-4"]` and `activity == nil`; its row's set message is `IngestCopy.scoredAsSeparateActivity.message`; a linked Health workout adds no second receipt.
  - `healthOnlyActivityHasItsOwnReceipt` — a founding Health record's own detail carries `activity`, and no Hevy detail lists it.
  - `findsAppearOnlyOnceSettled` — before settlement `settled == false` and `finds` is empty; after stage 4's `settleDueActivities` they equal the activity's `session_drop` rows.
  - `skillLedgerNamesTheWorkoutForAHevyHeldActivity` — the Conditioning ledger entry for `activity-hevy-w-4` has `parentWorkoutID == "w"` and the workout's title.
- [ ] **Step 2: Run** — `--filter ActivityReceiptTests` → FAIL.
- [ ] **Step 3: Implement** the reader; attach `activity` in the detail read of an `activity-` id with no Hevy record, and `activities` in a Hevy workout's detail read (activities whose Hevy record's `source_workout_id` is that workout); fill the ledger's parent fields in `SQLiteSkillLedgerStore`.
- [ ] **Step 4: Run** — `--filter "ActivityReceiptTests|SQLiteWorkoutHistory|SQLiteActivityAwardTests"` → PASS.
- [ ] **Step 5: Commit** — `git commit -m "persistence: activity receipts built from stored awards and revisions"`.

---

### Task 3: The iPhone Adventure Log explains each activity and asks the question

**Files:**
- Create: `Apps/iOS/PhoneActivityReceiptView.swift`
- Modify: `Apps/iOS/PhoneAdventureLogScreen.swift` (the Hevy workout detail renders each `activities` receipt directly under the exercise it came from; an activity-only entry (:333, :363, :492) treats `ActivityAwards.isActivityAwardID` like a derived id for the empty exercise panel and renders `activity`), `Apps/iOS/PhoneSkillDetailScreen.swift` (an entry with `parentWorkoutID` shows `parentWorkoutTitle` and opens that workout; a Health-only activity entry reads "Recorded activity" and its sources line), `Apps/Shared/SkillsAPIClient.swift` (`answerActivityQuestion(recordID:answer:) async throws -> ActivityAnswerReceiptPayload`, `POST activities/questions/<id>/answer`, app write key, same headers and timeout as `submitDerivedAward`)
- Test: `AppsTests/iOS/PhoneActivityReceiptPresentationTests.swift`, `Tests/iOSUITests/IronroadActivityReceiptAcceptanceTests.swift`
- Run `scripts/regenerate-project.sh` after adding files.

**Interfaces:**
- `PhoneActivityReceiptView(receipt: ActivityReceiptPayload, answer: (ActivityAnswer) async -> Void)` shows, top to bottom: title; `explanation`; `evidenceLabel`; one row per `credited` skill with the whole-XP formatter the workout detail already uses; `sourcesLine`; each revision's `reason` with its date; and, when `question != nil`, a card with `prompt`, `detail` and two buttons labelled `sameLabel` and `separateLabel`. Accessibility identifiers: `activity-receipt-explanation`, `activity-receipt-credited-<skill>`, `activity-receipt-sources`, `activity-question-same`, `activity-question-separate`.
- The receipt also shows `finds` when `settled`, `findsPending` before, and `noFinds` for a settled activity without drops. Identifier `activity-receipt-finds`.
- Demo fixture: a `--ironroad-demo-activity-receipts` launch argument (wired like `--ironroad-demo-skills`) that serves an in-app fixture: a Hevy workout titled `Full body` whose fifth exercise is the 19 September row (performance distance, Conditioning credited 701 whole XP at the fixture's levels, settled, with one find), and a second Hevy workout, `Leg day`, whose row has a pending question.

- [ ] **Step 1: Write the failing tests.** Presentation (`PhoneActivityReceiptPresentationTests`, host the view the way `PhoneWorkoutPresentationTests` hosts screens): `rendersMethodEvidenceCreditedAndSources`, `questionCardOnlyWhenPending`, `tappingSameCallsTheClientOnceAndRefreshes`, `addingTheSameRecordingTwiceShowsOneEntry` (two identical Health submissions through the fake client produce one Adventure Log row), `hevyRowReceiptSitsUnderItsExercise`, `findsPendingUntilSettled`. UI acceptance (`IronroadActivityReceiptAcceptanceTests`, pattern: `IronroadWorkoutOutcomeAcceptanceTests`):

```swift
import XCTest

final class IronroadActivityReceiptAcceptanceTests: XCTestCase {
    func testTheNineteenSeptemberRowExplainsItself() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-activity-receipts"]
        app.launch()
        app.tabBars.buttons["Adventure Log"].tap()
        // Owner decision 6: no separate "Rowing" entry; the row is inside the workout.
        XCTAssertFalse(app.staticTexts["Rowing"].exists)
        app.staticTexts["Full body"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["activity-receipt-explanation"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["activity-receipt-finds"].exists)
        XCTAssertEqual(app.staticTexts["activity-receipt-explanation"].label,
                       "Scored from distance and time against this activity's reference pace.")
        XCTAssertTrue(app.staticTexts["activity-receipt-credited-conditioning"].label.contains("701"))
    }

    func testAPendingQuestionCanBeAnsweredSeparate() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ironroad-ui-smoke", "--ironroad-demo-activity-receipts"]
        app.launch()
        app.tabBars.buttons["Adventure Log"].tap()
        app.staticTexts["Leg day"].firstMatch.tap()
        XCTAssertTrue(app.buttons["activity-question-separate"].waitForExistence(timeout: 5))
        app.buttons["activity-question-separate"].tap()
        XCTAssertFalse(app.buttons["activity-question-separate"].waitForExistence(timeout: 2))
    }
}
```

  Match the tab label, the smoke argument and the "701" figure to the fixture you build (compute it from the fixture's level with `ScoringVersion.v6.levelMultiplier` and the app's formatter; do not hard-code a guess).

- [ ] **Step 2: Run to confirm failure**

```bash
xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:IronroadTests/PhoneActivityReceiptPresentationTests -only-testing:IronroadUITests/IronroadActivityReceiptAcceptanceTests -derivedDataPath "$DD" -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages | grep -E "error:|Test Suite|Executed|TEST"
```

- [ ] **Step 3: Implement** the view, the Adventure Log and skill-detail changes, the client method and the demo fixture.
- [ ] **Step 4: Run** the same command → PASS. Take a simulator screenshot of the receipt and of the question card for the PR (copy from the simulator's own path to the SSD scratch folder).
- [ ] **Step 5: Commit** — `git commit -m "ios: explained activity receipts and the Same activity? question"`.

---

### Task 4: The Watch shows the same figures

**Files:**
- Create: `Apps/watchOS/WatchActivityReceiptView.swift`
- Modify: `Apps/watchOS/WatchWorkoutReadModels.swift:164` (a Health-only activity id gets its own empty-panel copy: title `RECORDED ACTIVITY`, message the receipt's `sourcesLine`) and the Watch workout detail (renders `activities` receipts after the exercise list)
- Test: `AppsTests/watchOS/WatchActivityReceiptTests.swift`

**Interfaces:** `WatchActivityReceiptView(receipt:)` shows title, `explanation`, `evidenceLabel`, each credited skill with the shared formatter, `sourcesLine`, and, when `question != nil`, `ActivityReceiptCopy.questionWaitingOnWatch.message` with no buttons.

- [ ] **Step 1: Write the failing tests**: `watchCreditsMatchThePhone` (same `ActivityReceiptPayload` → the Watch's formatted credited strings equal the phone view model's), `watchShowsPendingWithoutAnswerButtons`, `watchShowsRowReceiptsInsideTheWorkout`, `activityIDsAreNotOldHistory` (`WatchWorkoutDetailCopy.emptyExercisePanel(workoutID: "activity-hevy-w-4", …)` title is `RECORDED ACTIVITY`).
- [ ] **Step 2: Run** with `-scheme IronroadWatch -destination 'platform=watchOS Simulator,name=<an available watch>'` and `-only-testing:` the new suite → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** → PASS; Watch compile gate `generic/platform=watchOS Simulator` → `BUILD SUCCEEDED`.
- [ ] **Step 5: Commit** — `git commit -m "watch: activity receipts with the phone's figures"`.

---

### Task 5: The one previewed correction for 19 September

**Files:**
- Create: `Sources/IronroadServer/ActivityCorrection.swift` (pure preview and digest), `Sources/IronroadPersistence/SQLiteActivityCorrection.swift` (read stored evidence, apply)
- Modify: `Sources/IronroadServer/ServerCommandLine.swift`, the executable's dispatch of `ServerCommand` (search `case .rescore` in `Sources/`), `Sources/IronroadPersistence/SQLiteActivityIdentity.swift` (`resolveActivity` gains `foundingCause: ActivityRevisionCause = .initial`)
- Test: `Tests/IronroadServerTests/ServerCommandLineTests.swift`, `Tests/IronroadServerTests/ActivityCorrectionTests.swift`

**Interfaces:**
- Commands: `ironroad-server activity-correction preview --workout <hevy-workout-id> --exercise <index>` and `ironroad-server activity-correction apply --workout <id> --exercise <index> --digest <64 hex> --operation <stable-name>`. `ServerCommand` gains `.activityCorrectionPreview(workoutID:exerciseIndex:)` and `.activityCorrectionApply(workoutID:exerciseIndex:digest:operationID:)`.
- Preview reads only stored rows (`workout_log`, `workout_exercise.template_id`, `workout_set` `set_type`, `distance_metres`, `duration_seconds`), rebuilds the record with stage 2's aggregation rule and window, scores it under `.v6`, and prints JSON: workout id, exercise index, template id, activity, evidence, rules version 6, base XP by skill, credited XP by skill at the levels immediately before the workout, secondary effects (`"none: settled waived, so no drops, pets, clue scrolls, Kinetics or notices"`), and `digest` = SHA-256 of the canonical JSON (sorted keys) of `{workoutID, exerciseIndex, templateID, evidence, rulesVersion, baseXPBySkill}`.
- Apply recomputes the preview inside one write transaction and refuses unless: the digest matches; the workout exists, is not deleted and is stamped with a version whose `activity` is nil (it was never scored for activities); its template maps; no record `hevy-<workout>-<index>` exists. Then `resolveActivity(…, causeKey: "correction:<operation>", foundingCause: .correction, …)` and `performReplay(anchor: min(workout end, resolution anchor), reason: .activityRevision, …)`. Then `settleActivity(activityID, now:, waive: true, …)` (stage 4), so the corrected row is settled with cause `waived` and never rolls loot: backpay is XP only. A second apply with the same operation returns the first result without writing.
- Backpay limit: the command takes exactly one workout and one exercise; there is no batch form.

- [ ] **Step 1: Write the failing tests** — `ServerCommandLineTests`: `parsesActivityCorrectionPreviewAndApply`, `rejectsABatchOrAMissingDigest`. `ActivityCorrectionTests` (seed a v5 workout shaped like the incident through the real processor, as stage 2's `ActivityIngestIntegrationTests` does):
  - `previewReadsOnlyStoredEvidence` — the preview's evidence is 1,000 m and 300 s; base Conditioning 700; no Hevy fetch closure is involved.
  - `correctionPreviewDigestMustMatch` — apply with a digest from before `UPDATE workout_set SET distance_metres = 1100` refuses and writes nothing.
  - `correctionIsIdempotentByOperation` — apply twice with one operation: one activity, one revision (cause `correction`).
  - `targetedCorrectionLeavesUnrelatedActivitiesUnchanged` — with another activity and another v5 workout present, every other `xp_event` row for other ids is unchanged except for P-driven re-grading at later timestamps (assert the other activity's `activity_award_skill` and the other workout's `workout_set_xp` rows are byte-identical).
  - `correctionRefusesAWorkoutAlreadyScoringActivities` — a v6-stamped workout refuses.
  - `correctionSettlesWaivedAndRollsNothing` — after apply, `activity_settlement.cause == 'waived'` and there are no `session_drop_roll`, `kinetics_forge`, `skill_pet` or pilot-roll rows for the activity; a later `settleDueActivities` changes nothing.
- [ ] **Step 2: Run** — `--filter "ServerCommandLineTests|ActivityCorrectionTests"` → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Add the runbook delta** to `docs/operations/production-runbook.md` (a section *Activity scoring rollout*, see Task 7 for the full text) covering preview, review and apply for this one row, and to `docs/operations/qa-rig.md` the rehearsal command against a private copy.
- [ ] **Step 6: Commit** — `git commit -m "server: previewed, one-row activity correction for 19 September"`.

---

### Task 6: Scoring version 6 becomes current

**Files:**
- Modify: `Sources/IronroadCore/ScoringVersion.swift` (`current` → `v6`, and its doc comment: "New ingests stamp v6")
- Modify the pins: `Tests/IronroadServerTests/ScoringWorkoutProcessorTests.swift:155` (`== .v6`), `Tests/IronroadCoreTests/ScoringVersionV6Tests.swift` (`v6IsRegisteredButNotCurrent` → `v6IsCurrent`), stage 2's `rowStaysUnscoredUnderTheCurrentVersion` → pass `.v5` explicitly and rename `rowStaysUnscoredUnderV5`, every `CardioAwardStoreTests` case that relied on the legacy default → pass `version: .v5`, stage 3's `currentVersionNeverUsesTheActivityRoute` → `currentVersionNowUsesTheActivityRoute`.
- Modify: `fly.toml` `[env]`: `ACTIVITY_SCORING_ENABLED = "true"` with a comment naming this plan.
- Modify: `ironroad-app-spec.md`, `docs/product/2026-09-06-grill-session-decisions.md` — apply every row of the amendment's *Passages to amend when the version ships* table verbatim in meaning.
- Test: `Tests/IronroadPersistenceTests/ActivityRolloutTests.swift`

- [ ] **Step 1: Write the failing tests** (`ActivityRolloutTests`):

```swift
import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Activity rollout: what switching on changes and what it does not")
struct ActivityRolloutTests {

    @Test func v6IsCurrentAndIngestStampsIt() {
        #expect(ScoringVersion.current == .v6)
        #expect(ScoringVersion.current.activity == .v6)
    }

    @Test func legacyDerivedAwardGradesIdenticallyUnderV5AndV6() throws {
        let totals = Dictionary(uniqueKeysWithValues: Skill.allCases.map {
            ($0, SkillTotals(skill: $0, earned: Double(LevelCurve.xp(forLevel: 40)), granted: 0))
        })
        for skill in [Skill.endurance, .conditioning, .prayer, .flexibility] {
            let v5 = try WorkoutScoring.grade(baseXPBySkill: [skill: 1_250], version: .v5, totalsBefore: totals)
            let v6 = try WorkoutScoring.grade(baseXPBySkill: [skill: 1_250], version: .v6, totalsBefore: totals)
            #expect(v5 == v6, "\(skill)")
        }
    }
}
```

  And, reusing stage 2's `process` helper: `alreadyScoredWorkoutsKeepTheirStamp` — ingest the incident workout under `.v5`, then flip nothing but ingest a second workout under `.current`, replay from scratch, and assert the first workout's `workout_log.scoring_version == 5`, it has no activity, and its `xp_event` rows are byte-identical to before; the second founds its row's activity.

- [ ] **Step 2: Run** — `--filter ActivityRolloutTests` → `v6IsCurrentAndIngestStampsIt` fails.
- [ ] **Step 3: Flip `current`**, update the pins listed above, and set the flag in `fly.toml`.
- [ ] **Step 4: Run everything**

```bash
./scripts/test.sh --scratch-path "$SPM"
xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath "$DD" -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages | grep -E "error:|Executed|TEST"
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO -derivedDataPath "$DD" build | grep -E "error:|BUILD"
python3 tools/art/validate_art.py
python3 tools/roadmap/build_tech_tree.py --check
git diff --check
```

  Expected: all green. Any test that now fails because it assumed `.current` meant v5 gets an explicit `.v5`; a test that fails for any other reason is a real regression to diagnose, not to re-pin.

- [ ] **Step 5: Apply the spec amendments** (app spec *Cardio (2)*, *Cardio XP (MyZone bands)*, grill decisions 16, 17, 39, Flexibility) and mark `docs/product/2026-09-22-activity-scoring-amendment.md`'s status line "applied on <date> with v6".
- [ ] **Step 6: Commit** — `git commit -m "scoring: version 6 is current; activity scoring on"`.

---

### Task 7: Rollout record, runbook and release

**Files:** `docs/operations/production-runbook.md`, `HANDOVER.md`, `docs/roadmap/*` via `claim.py`.

- [ ] **Step 1: Write the runbook section *Activity scoring rollout*** with this order, each step's command and its check:
  1. Confirm the deployed image is stage 4 or later (`--print-migrations` lists `v57-activity-awards` and `v58-activity-revision-reason`). This is also the rollback floor.
  2. Rehearse on a private copy of the production database (per `qa-rig.md`): run the new image's migrations, replay from scratch, and compare `/skills` totals before and after (expected identical: nothing has v6 stamps yet).
  3. **Install the phone build first.** It queues Health workouts for `/activities/health`; the deployed stage-4 server answers 503 (flag off) and the phone keeps them, byte for byte. This order means no Health workout is ever sent as a legacy award while the server pays Hevy rows (the only double-pay window).
  4. Deploy the server image with `current = v6` and `ACTIVITY_SCORING_ENABLED = "true"`. Check: a Hevy webhook for a workout with a row founds an activity; the queued Health workouts arrive and link or found.
  5. Run `activity-correction preview` for the 19 September workout and exercise 4; Ollie reads the JSON (expected base Conditioning 700, back, hamstrings and core 231 each; secondary effects none); then `apply` with that digest and operation `activity-correction-2026-09-19-row`. Check the receipt on the phone.
  6. Post-deploy: receipts on phone and Watch show the same credited figures for one activity; a deliberately repeated Health workout shows once.
  6a. Settlement: `ACTIVITY_SETTLEMENT_INTERVAL_SECONDS` is unset (default 300) or positive in `fly.toml`; six hours after the first activity, its receipt shows its finds, and a Hevy row's finds appear inside its workout, not as a separate entry.
  7. Rollback: set `ACTIVITY_SCORING_ENABLED = "false"` to stop the Health route (the phone queues); to stop Hevy rows, redeploy the stage-4 image (current v5). Never deploy an image older than stage 2 once any activity exists.
- [ ] **Step 2:** `HANDOVER.md` dated paragraph: what the player sees, what was switched on, the one correction and its operation id, the rollback floor.
- [ ] **Step 3:** `python3 tools/roadmap/claim.py sh-activity-receipts --release branch --evidence Tests/IronroadPersistenceTests/ActivityRolloutTests.swift`; commit `HANDOVER.md`, the runbook and `docs/roadmap`.
- [ ] **Step 4 (after Ollie's deploy, not before):** `--release live --evidence <device receipt screenshot path>` only with real device proof of step 6.

## Acceptance criteria

- A player tapping the 19 September row sees how it was scored, that it was measured, the XP each skill received, and that it was corrected once; the Watch shows the same figures.
- A Hevy row's receipt and finds appear inside its workout's entry; only activities with no Hevy record have entries of their own.
- A linked activity names both apps and counts once; a doubtful one asks "Same activity?" on the phone and waits quietly on the Watch.
- `ScoringVersion.current == .v6`; every earlier workout and award keeps its stamp and replays unchanged; legacy Health awards grade identically.
- The correction is previewed, digest-checked, idempotent and touches one row.
- Full Swift suite, iOS tests, Watch build, art and roadmap checks green.

## Self-review record

- Spec coverage: Phase 4 bullets (receipts phone and Watch: Tasks 3–4; native tests through navigation: Task 3's UI tests; rowing end to end then other families: stages 2–3 fixtures plus this stage's receipts; read-only rehearsal: Task 7 step 2; runbook delta: Tasks 5 and 7; server before clients with old clients working: Task 7's order and Task 6's legacy test; operator correction: Task 5; spec amendments: Task 6). Invariants `historicalVersionsRemainStable` (Task 6), `receiptSurfacesAgree` (Tasks 2–4), `targetedCorrectionLeavesUnrelatedActivitiesUnchanged` (Task 5).
- Type consistency: `ActivityReceiptPayload`, `ActivityReceiptCopy`, `readActivityReceipt`, `answerActivityQuestion` (client) and `resolveActivity(…, foundingCause:)` match stage 4's names.
