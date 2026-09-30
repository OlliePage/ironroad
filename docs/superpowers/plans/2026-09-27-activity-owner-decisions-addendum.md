# Activity scoring — owner decisions of 27 September 2026, addendum to stage 2

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Apply Ollie's answers of 27 September 2026 (17:45 UTC) to the work stage 2 builds. That means three things: a general-cardio activity for the fourteen Hevy templates stage 2 left unmapped, the Energy rule for Hevy-founded activities, and keeping a Hevy row inside its workout's Adventure Log entry. The loot decision and the 5-minute timing grace belong to stages 3–5 and are written into those plans.

**Architecture:** Four self-contained tasks, built on stage 2's code:

- General cardio is a new `ActivityType`, priced by the existing duration-estimate path and registered in v6. Task A1 explains why v6 and not v7.
- An activity remembers the Hevy workout it was founded from, and replay folds it with that workout's terminal Energy multiplier.
- The workout list hides activities that hold a Hevy record and adds their XP to the workout's entry.

**Tech Stack:** as stage 2 (Swift 6.2, Swift Testing, SwiftPM, GRDB, HevyKit).

**Spec:**
- `docs/superpowers/plans/2026-09-27-activity-stage2-hevy-rows.md`: the plan this amends, including its *Contract shared by stages 2–5*.
- `docs/superpowers/plans/2026-09-19-source-agnostic-activity-scoring.md` (D2, D5).
- `qa/calibration/activity-scoring/report.md`.

**When to run:** after stage 2's Tasks 1–7 and before its Task 8 release, on the same branch. If stage 2 has already merged, run these as the first tasks of the stage 3 branch. Stage 3 may not start until this addendum is merged.

## The decisions (27 September 2026, 17:45 UTC)

| # | Question | Ollie's answer | Where it is built |
|---|---|---|---|
| 1 | Energy for activities | A Hevy-founded activity takes its workout's Energy tier; Health-founded activities stay at 1 | This addendum, Task A3; stage 4 keeps it through links |
| 2 | Loot | Must be the same whichever app's record arrives first | Stage 4 (*Settlement*), stage 3 (defers loot), stage 5 (display) |
| 3 | Fourteen unmapped Hevy templates | Scored as general cardio at a moderate flat rate by time | This addendum, Tasks A1–A2 |
| 4 | Timing grace | 5 minutes, not 60 seconds | Stage 4 |
| 5 | Ties | Health figures pay (default kept) | Stage 4 |
| 6 | Adventure Log | A Hevy row stays inside its workout's entry; the explanation appears within it | This addendum, Task A4; stage 5 |
| 7 | Granularity | One activity per Hevy exercise entry (default kept) | Stage 2 |
| 8 | Health duplicates | Two apps writing one workout into Health still pay twice (default kept) | Stage 4 |
| 9 | Flexibility day | Midnight Europe/London (default kept) | Stage 2 |

**Consequence of decision 1, for the record.** The Energy tier follows the *founding* record. For an effort recorded in both apps, the credited XP therefore depends on which app's record arrived first:

- Hevy first: the activity is credited at the Hevy workout's tier.
- Health first: it is credited at 1.

Loot is not affected, because stage 4 settles it from inputs that do not depend on arrival order.

Today this makes no difference in production. `fly.toml` sets `WORKOUT_XP_FINALIZATION_POLICY = "immediateNeutral"`, which finalises every workout at the neutral multiplier, so both orders credit the same XP.

If Energy tiers become live, there is an order-independent alternative: take the tier whenever the activity holds a Hevy record. It is a one-line change in Task A3. Ask Ollie before making it.

## Global Constraints

- `ScoringVersion.current` stays `.v5`, and every stage-2 switch-off guarantee holds.
- Storage: `SPM=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/activity-addendum-$(date +%m%d)/spm`.
- Migration: one migration, appended after the last one on master *and* on this branch at build time. Stage 2 writes `v57-activity-awards` and this addendum writes `v58-activity-energy`, so stage 4's migration moves to the next number.
- UK English; new strings registered and passing `DisplayCopyPolicy`.

## Review Focus

1. **A v6-stamped row already in production when general cardio is added to v6.** That would silently change what v6 means. Task A1 Step 6 runs a read-only production check, which must return zero before this ships.
2. **A Hevy workout whose Energy is still pending.** Its activities must count as zero until the outcome is terminal, exactly like the workout, and must not reach Kinetics early. Pinned by `pendingEnergyCountsAsZeroUntilFinalised` (Task A3).
3. **Distance logged on a general-cardio set with no time** (Sled Push, 20 m). It must not be refused as "distance without active time", because distance does not measure general cardio. Pinned by `generalCardioIgnoresDistance` (Task A2).
4. **The workout list total** for a Hevy workout with a row must equal what the skills received from that session, row included. Pinned by `workoutTotalIncludesItsRowActivities` (Task A4).

---

> **Superseded, 27 September 2026 (stage 3 reconciliation).** Stage 2 already
> mapped the fourteen unmapped Hevy templates to the existing
> `ActivityType.mixedCardio` (MET 5.0, duration-dependent
> Conditioning/Endurance, no muscle shares) — see
> `Sources/HevyKit/HevyActivityAdapter.swift`'s `activityByTemplateID` and its
> comment at question 3. That already delivers "a moderate flat rate by
> time" for those templates without a new `ActivityType`, so Tasks A1 and A2
> below (a new `.generalCardio` case and its v6 registry entry) are
> **superseded and must not be built**: adding a second type for the same
> fourteen templates would leave `.mixedCardio`'s existing mapping
> orphaned and duplicate the registry entry for no behavioural difference.
> Tasks A3 and A4 are unaffected by this note; stage 3's plan defers them to
> stages 4 and 5 (Adventure Log placement) and leaves the Energy tier for a
> Hevy-founded activity to whichever branch implements A3.

### Task A1: General cardio, registered in v6 — SUPERSEDED, see note above

**Decision: amend v6 rather than add a v7.**

Decision 5 freezes a version once something has been scored under it, because a replay must reproduce that score. v6 has never priced a stored award:

- `ScoringVersion.current` is v5.
- The server stamps `current` on every Hevy workout and Health award.
- The phone stamps `current` in `formulaVersion`.
- Every stage 2–4 path that can stamp v6 is switched off.

Adding a registry entry to v6 now therefore changes no stored result. A v7 would leave behind a v6 that nothing ever used, identical except for one row, and stage 5 would flip to v7 instead. v6 becomes frozen at the stage 5 flip.

Task A1 Step 6's production check is what makes this safe. If it finds any v6 row, stop and use v7 instead: a copy of v6 with this entry and `id: 7`. Every later "v6" in stages 3–5 then reads as "v7".

**Constants** [ASSUMPTION: these numbers are my reading of Ollie's "moderate flat rate by time"]:
- MET 5.0, the same moderate assumption the sign-off accepted for cross-training and mixed classes.
- No reference pace or power, so only the duration estimate applies. Under decision D2 that is paid at 50 per cent and labelled "estimated from duration".
- MET 5.0 is 44.4 per cent of heart-rate reserve, which is band 1: 2 points a minute × 35 = 70, halved to **35 base XP a minute**.
- Skill rule: duration-dependent. Ten active minutes or less go to Conditioning; longer sessions go to Endurance.
- No muscle shares: these templates range from boxing to sled pushes, and no single muscle map fits them.
- Heart rate would take precedence if present, but Hevy supplies none.

| Worked | Base XP | Skill |
|---|---|---|
| 10 minutes | 350 | Conditioning |
| 30 minutes | 1,050 | Endurance |
| 60 minutes | 2,100 | Endurance |

These figures are below 60 minutes of tennis estimated from duration (4,200) and below every measured distance effort in the report, as a catch-all should be. Against the lifting working set (946.6 base XP), 27 minutes of general cardio is worth one set.

**Files:**
- Modify: `Sources/IronroadCore/ActivityScoring.swift` (`ActivityType` gains `generalCardio`, after `jumpRope`)
- Modify: `Sources/IronroadCore/ActivityScoringRules.swift` (`Rules.v6.registry[.generalCardio]`)
- Modify: `Sources/IronroadCore/ActivityDisplayCopy.swift` (title "General cardio")
- Modify: `Tests/IronroadCalibrationTests/ActivityScoringMatchesSignOffTests.swift` (`candidateType` becomes optional; fixtures unchanged)
- Create: `Tests/IronroadCoreTests/GeneralCardioCalibrationTests.swift`
- Modify: `qa/calibration/activity-scoring/report.md` (append a dated section)

- [ ] **Step 1: Write the failing tests.** Create `Tests/IronroadCoreTests/GeneralCardioCalibrationTests.swift`:

```swift
import Foundation
import Testing
@testable import IronroadCore

/// Ollie's decision of 27 September 2026: Hevy's unmapped cardio templates
/// score as general cardio at a moderate flat rate by time. These are the
/// figures recorded in the calibration report's addendum.
@Suite("General cardio calibration")
struct GeneralCardioCalibrationTests {

    private func score(minutes: Double, metres: Double? = nil) throws -> ActivityScore {
        try ActivityScoring.score(ActivityEvidence(activity: .generalCardio, source: .hevy,
                                                   activeSeconds: minutes * 60, distanceMetres: metres), version: .v6)
    }

    @Test func thirtyFiveBaseXPAMinuteEstimatedFromDuration() throws {
        let ten = try score(minutes: 10)
        #expect(ten.method == .durationEstimate && ten.explanation == .estimatedFromDuration)
        #expect(abs(ten.baseXP - 350) < 1e-9)
        #expect(ten.skillShares == [.conditioning: 350])
        #expect(try score(minutes: 30).skillShares == [.endurance: 1050])
        #expect(abs(try score(minutes: 60).baseXP - 2100) < 1e-9)
    }

    @Test func moreTimeNeverEarnsLess() throws {
        let xp = try [5.0, 10, 10.02, 20, 45, 90].map { try score(minutes: $0).baseXP }
        for (shorter, longer) in zip(xp, xp.dropFirst()) { #expect(longer >= shorter) }
    }

    @Test func distanceDoesNotChangeTheScore() throws {
        #expect(try score(minutes: 20, metres: 400) == score(minutes: 20))
    }

    @Test func generalCardioSitsBelowEveryNamedActivityForTheSameHour() throws {
        let general = try score(minutes: 60).baseXP
        for activity in ActivityType.allCases where activity != .generalCardio && activity != .yoga && activity != .pilates {
            let named = try ActivityScoring.score(ActivityEvidence(activity: activity, source: .hevy, activeSeconds: 3600),
                                                  version: .v6).baseXP
            #expect(general <= named, "\(activity) pays less than general cardio for an hour")
        }
    }
}
```

  In `ScoringVersionV6Tests`, `everyActivityOutsideFlexibilityHasARegistryEntry` already covers `.generalCardio` once the case exists. Also add `#expect(ActivityScoring.Rules.v6.registry[.generalCardio]?.met == 5.0)` to it.

- [ ] **Step 2: Run to confirm failure**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "GeneralCardioCalibrationTests|ScoringVersionV6Tests"`
Expected: compile failure, `type 'ActivityType' has no member 'generalCardio'`.

- [ ] **Step 3: Implement.** Add the case, then add this to the registry after `.jumpRope`:

```swift
                // Owner decision, 27 September 2026: Hevy's unmapped cardio
                // templates, at a moderate flat rate by time. Assumption:
                // MET 5.0, as for cross-training and mixed classes.
                .generalCardio: Entry(met: 5.0, skillRule: .durationDependent),
```

  Then:
  - Add `case .generalCardio: "General cardio"` to `ActivityDisplayCopy.title`.
  - In `ActivityScoringMatchesSignOffTests`, change `candidateType` to return `ActivityCandidate.ActivityType?` with `case .generalCardio: nil`, and `try #require` the result in `coreMatchesCandidate`. No fixture uses general cardio, so the signed-off cross-check is unchanged.

- [ ] **Step 4: Run the Core and calibration suites**

Run: `./scripts/test.sh --scratch-path "$SPM" --filter "GeneralCardioCalibrationTests|ScoringVersionV6Tests|ActivityScoringTests|ActivityScoringMatchesSignOffTests|ActivityAwardsTests|DisplayCopyRegistryTests"`
Expected: PASS. If `generalCardioSitsBelowEveryNamedActivityForTheSameHour` fails for an activity, report it to the strategist rather than changing a constant. A failure would mean the chosen MET is not "moderate" relative to that activity.

- [ ] **Step 5: Record the addendum in the calibration report.** Append to `qa/calibration/activity-scoring/report.md`:

```markdown
## Addendum — general cardio (owner decision, 27 September 2026)

Fourteen standard Hevy templates with no specific activity (Air Bike, Ski Erg,
Battle Ropes, Aerobics, Boxing, Climbing, Skating, Skiing, Snowboarding, Sled
Push, Bear Crawl, Burpee Broad Jumps, Stretching, Warm Up) score as general
cardio: MET 5.0 (assumption, as for cross-training), duration estimate at 50 per
cent, so 35 base XP a minute; Conditioning up to 10 active minutes, Endurance
beyond; no muscle shares. 10 minutes = 350, 30 = 1,050, 60 = 2,100. Registered
in scoring version 6 before v6 became current, so no stored score changed.
Pinned by `Tests/IronroadCoreTests/GeneralCardioCalibrationTests.swift`.
```

- [ ] **Step 6: Production check (read-only, before this reaches production).** Ask Ollie to run this, or run it through the read-only production procedure in `docs/operations/production-runbook.md`:

```sql
SELECT (SELECT COUNT(*) FROM workout_log WHERE scoring_version >= 6)
     + (SELECT COUNT(*) FROM derived_award WHERE scoring_version >= 6) AS v6_rows;
```

  Expected: `0`. Record the result and date in the PR description. If it is not zero, stop and switch to the v7 route described above.

- [ ] **Step 7: Commit**

```bash
git add Sources/IronroadCore/ActivityScoring.swift Sources/IronroadCore/ActivityScoringRules.swift Sources/IronroadCore/ActivityDisplayCopy.swift Tests/IronroadCoreTests/GeneralCardioCalibrationTests.swift Tests/IronroadCoreTests/ScoringVersionV6Tests.swift Tests/IronroadCalibrationTests/ActivityScoringMatchesSignOffTests.swift qa/calibration/activity-scoring/report.md
git commit -m "core: general cardio at 35 base XP a minute, registered in v6 before it is current"
```

---

### Task A2: The fourteen Hevy templates map to general cardio — SUPERSEDED, see note above Task A1

**Files:**
- Modify: `Sources/HevyKit/HevyActivityAdapter.swift` (`activityByTemplateID`; distance dropped for general cardio)
- Test: `Tests/HevyKitTests/HevyActivityAdapterTests.swift`

| Template id | Hevy title |
|---|---|
| `43573BB8` | Air Bike |
| `5D99A2FA` | Ski Erg |
| `084A67CA` | Battle Ropes |
| `5E0DDACE` | Aerobics |
| `A0D8FA1B` | Boxing |
| `E23F1F2B` | Climbing |
| `24A809EF` | Skating |
| `84325755` | Skiing |
| `911A58D3` | Snowboarding |
| `7757171F` | Sled Push |
| `B3B1D947` | Bear Crawl |
| `115CC72C` | Burpee Broad Jumps |
| `527DA061` | Stretching |
| `79EF4E4F` | Warm Up |

  Stretching and Warm Up are included because the decision names all fourteen. In Hevy's library, Stretching is tagged `other` and Warm Up `full_body`.

  Health never produces `generalCardio`, so a general-cardio activity never links to a Health workout in stage 4 and is always single-source.

- [ ] **Step 1: Write the failing tests.** Append:

```swift
    @Test func theFourteenTemplatesAreGeneralCardio() {
        let ids = ["43573BB8", "5D99A2FA", "084A67CA", "5E0DDACE", "A0D8FA1B", "E23F1F2B", "24A809EF",
                   "84325755", "911A58D3", "7757171F", "B3B1D947", "115CC72C", "527DA061", "79EF4E4F"]
        for id in ids { #expect(HevyActivityAdapter.activityByTemplateID[id] == .generalCardio, "\(id)") }
        #expect(HevyActivityAdapter.activityByTemplateID.count == 31)
    }

    @Test func generalCardioIgnoresDistance() throws {
        let sled = template("7757171F", "Sled Push")
        let row = try #require(records([HevyExercise(title: "Sled Push", exerciseTemplateID: "7757171F", sets: [
            HevySet(type: .normal, distanceMeters: 20, durationSeconds: 40),
            HevySet(type: .normal, distanceMeters: 20),
        ])], templates: [sled]).first)
        #expect(row.distanceMetres == nil)
        #expect(row.activeSeconds == nil)
        let score = try ActivityScoring.score(row.evidence(), version: .v6)
        #expect(score.method == .insufficientEvidence)
    }
```

  `everyMappedTemplateIsStandardInTheCapturedLibrary` already covers the new ids.

- [ ] **Step 2: Run.** `--filter HevyActivityAdapterTests` → FAIL.
- [ ] **Step 3: Implement.** Add the fourteen entries, and set `measuresDistance` to `template.type == "distance_duration" && activity != .generalCardio`.
- [ ] **Step 4: Run.** `--filter "HevyActivityAdapterTests|WorkoutAdapterTests|ActivityIngestIntegrationTests"` → PASS.
- [ ] **Step 5: Commit.** `git commit -m "hevykit: fourteen unmapped cardio templates score as general cardio"`.

---

### Task A3: A Hevy-founded activity takes its workout's Energy tier

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (migration `v58-activity-energy`)
- Modify: `Sources/IronroadCore/Projection.swift` (`DerivedAwardEntry.energyMultiplier`, `apply(derivedAward:)`)
- Modify: `Sources/IronroadPersistence/SQLiteActivityAwards.swift` (write and read the tier)
- Modify: `Sources/IronroadPersistence/SQLiteKineticsStore.swift:49-62` (`kineticsEligibleXP`)
- Test: `Tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift`, `Tests/IronroadCoreTests/ProjectionTests.swift`, `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift`

**Interfaces:**
- **Migration:** `ALTER TABLE activity ADD COLUMN energy_workout_id TEXT`, with no CHECK (see `MigrationPortabilityTests`).
  - Set it to `record.sourceWorkoutID` when the founding record's source is Hevy; otherwise leave it NULL.
  - Never update it afterwards. D5 keeps the originally stamped Energy tier, and stage 4 pins that links do not change it.
- **`DerivedAwardEntry`** gains `public let energyMultiplier: Double?` as its last init parameter, defaulting to `1`.
  - `nil` means pending and behaves exactly as a pending workout: XP credited as zero, and no Move Points.
  - Legacy Health awards keep `1`.
- **`readActivityEntries`** sets the multiplier to the terminal Energy of `energy_workout_id`, read the same way `terminalEnergy(workoutID:)` reads it for workouts, or to `1` when the column is NULL.
- **`kineticsEligibleXP(workoutID:)`:** for an `activity-` id with an `energy_workout_id`, read the status and multiplier from that workout's `recovery_energy_xp_outcome` row.

- [ ] **Step 1: Write the failing tests.**
  - In `ProjectionTests`, add `derivedEntryWithPendingEnergyCreditsNothingYet`. An entry with `energyMultiplier: nil` adds zero to the totals and emits no Move Points; with `0.5` it adds half.
  - In `SQLiteActivityAwardTests`, add the following. Seed each Hevy workout's `recovery_energy_xp_outcome` row the way the `SQLiteRecoveryEnergyXPStore` tests do.
    - `hevyFoundedActivityTakesItsWorkoutsEnergyTier`: with the workout's outcome applied at 3/4, the activity's credited Conditioning in `SQLiteSkillXPStore` totals is 3/4 of `700 × P`. Its `xp_event` row stays pre-Energy, as for workouts.
    - `healthFoundedActivityStaysAtOne`: a Health record founds the activity, `energy_workout_id` is NULL, and the totals take the full figure.
    - `pendingEnergyCountsAsZeroUntilFinalised`: while the outcome is pending, the totals are unchanged by the activity and `kineticsEligibleXP` is 0. After finalisation, both follow the tier.
  - Add `"v58-activity-energy"` to the ledger in `MigrationLedgerTests`.
- [ ] **Step 2: Run.** `--filter "ProjectionTests|SQLiteActivityAwardTests|MigrationLedgerTests"` → FAIL.
- [ ] **Step 3: Implement** as specified. In `apply(derivedAward:)`, pass `energy: award.energyMultiplier ?? 0` to `credit`. Emit the Move Points award only when `energyMultiplier != nil`, using `Journey.movePoints(baseSessionXP: base, multiplier: energy)`.
- [ ] **Step 4: Run.** `--filter "ProjectionTests|SQLiteActivityAwardTests|SQLiteDerivedAward|Kinetics|MigrationLedgerTests|ScoringReplayAgreementTests"` → PASS.
- [ ] **Step 5: Commit.** `git commit -m "persistence: Hevy-founded activities take their workout's Energy tier (v58)"`.

---

### Task A4: A Hevy row stays inside its workout's Adventure Log entry

**Files:**
- Modify: `Sources/IronroadCore/IngestCopy.swift` (`scoredAsSeparateActivity` message)
- Modify: `Sources/IronroadPersistence/SQLiteWorkoutHistoryStore.swift` (list query and list totals)
- Test: `Tests/IronroadPersistenceTests/SQLiteActivityAwardTests.swift`, `Tests/IronroadPersistenceTests/ActivityIngestIntegrationTests.swift`

**Interfaces:**
- `IngestCopy.scoredAsSeparateActivity.message` becomes "Scored as an activity; how it was scored is shown with this workout." The case name is unchanged.
- **Workout list:** omit any `activity-` id whose activity holds a `founding` or `linked` Hevy record:

  ```sql
  EXISTS (SELECT 1 FROM activity_record r
          WHERE r.activity_id = workout_log.workout_id
            AND r.source = 'hevy'
            AND r.link_state IN ('founding','linked'))
  ```

  Health-only activities keep their own entry, titled from `ActivityDisplayCopy`.
- **Hevy workout list total:** add the earned XP of the activities whose Hevy record's `source_workout_id` is that workout.
- **Hevy workout detail:** its attributions stay the workout's own, because they reconcile with its set rows. Stage 5 attaches the activity receipts to the detail.
- An activity stays reachable by id (`workout(id:)`), so the skill ledger and stage 5's receipts can resolve it.

- [ ] **Step 1: Write the failing tests.**
  - `hevyRowActivityIsNotASeparateAdventureLogEntry`: after `theNineteenSeptemberRowScoresUnderV6`'s ingest, the list has exactly one item, `incident`.
  - `workoutTotalIncludesItsRowActivities`: its `totalXP` equals the sum of every earned `xp_event` for `incident` and `activity-hevy-incident-4`.
  - `healthOnlyActivityKeepsItsOwnEntry`: a founding Health record lists as its own item.
  - Rename stage 2's `workoutListShowsTheActivityWithItsTitleAndNoExercises` to `activityIsReachableByIDButNotListed` and update it to match.
- [ ] **Step 2: Run.** `--filter "SQLiteActivityAwardTests|ActivityIngestIntegrationTests"` → FAIL.
- [ ] **Step 3: Implement** as specified.
- [ ] **Step 4: Run.** `--filter "SQLiteActivityAwardTests|ActivityIngestIntegrationTests|SQLiteWorkoutHistory|DisplayCopyRegistryTests"` → PASS.
- [ ] **Step 5: Commit.** `git commit -m "persistence: a Hevy row's activity stays inside its workout's entry"`.

## Acceptance criteria

- The fourteen templates score as general cardio under v6 at 35 base XP a minute. The calibration report and its test record the figures, and the production v6 check returned zero and is recorded.
- A Hevy-founded activity is credited at its workout's terminal Energy tier and a Health-founded one at 1; pending Energy counts as zero.
- The Adventure Log shows one entry for a Hevy workout with a row, and that entry's total includes the row.
- The full suite is green, and `ScoringVersion.current == .v5` is still pinned.
