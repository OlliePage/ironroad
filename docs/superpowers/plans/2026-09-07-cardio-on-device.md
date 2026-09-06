# Cardio on Device — Implementation Plan (S5)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. One Sonnet implementer per task in its own worktree on this plan's branch, after S1 and S4 have merged; an Opus reviewer reads each task against this plan. Steps use checkbox (`- [ ]`) syntax. Tasks 1 to 5 are SwiftPM-tested; Task 6 is Xcode-gated and says so.

**Date:** 2026-09-07
**Punch card:** W2-S5 in `docs/superpowers/plans/2026-09-07-grill-workstreams.md`.
**Roadmap nodes:** `pr-cardio`, `pr-cardio-attribution`, and the widening of `pr-derived-awards`. Claim `pr-cardio` at Task 1, `pr-cardio-attribution` at Task 2.
**Spec:** `docs/product/2026-09-06-grill-session-decisions.md`, decisions 16, 17, 28 and the *Consistency findings*; the pivot plan's *Plan S5*, C3, C4, A4.
**Depends on:** S1 merged (`ScoringVersion`, `Projection` handling derived awards and Move Points from them); S4 merged (`DisplayCopyRegistry` for the modality titles).

**Goal:** Cardio XP is computed on the phone from heart-rate minutes inside a recorded Health workout only, at 50 XP per MyZone point, flat, attributed to muscle groups by an authored modality map, submitted as one derived award per workout carrying base XP by skill, and pinned to the lifting arc by a calibration test.

**Architecture:** `CardioXP.sessionXP` takes heart-rate segments or, absent any, kilocalories; `CardioModalityMap` in `IronroadCore` turns a modality into skill shares; the derived-award request gains `xpBySkill` and `modality`, the store writes one `xp_event` per skill, and the route accepts lifting skills only from the cardio sources within the map. The phone reads `HKWorkout` samples and their heart-rate series through anchored queries and submits through the outbox S3 introduces.

## Global Constraints

- Everything in S1's Global Constraints. This plan takes migration **`v26-derived-award-skills`**.
- Ambient heart rate never scores: every heart-rate query is bounded by a recorded workout's interval, and a test proves a series outside any workout yields nothing.
- The kilocalorie path is a fallback, never a maximum: with any heart-rate segment present it is not consulted.
- Cardio takes no level multiplier in any version; `ScoringVersion.skillsTakingLevelMultiplier` never contains `.endurance` or `.conditioning`, pinned by test.
- Lifting XP from lifting stays server-only: the route accepts a lifting skill only when the source is one of the four cardio sources and the skill is in the modality's shares.
- Every modality title and award title passes `DisplayCopyPolicy`; "Run · Calves +410" is display copy that names a skill, which is allowed, and no string names a training action.
- Assumption A4 (repeat in the commit): walking and hiking feed endurance 100 and calves, quads and glutes 33. **Assumption**: the arc tolerance is 25 per cent in years-to-level at each milestone.

## What the code says today

- `CardioXP.Constants` (`Sources/IronroadCore/CardioXP.swift` L14–73): `mepScale = 60`, `xpPerMETMinute = 8`, `metMinutesPerKilocaloriePerKilogram = 60`, `ascentSharePer100Metres = 0.02`, `ascentShareCap = 0.30`, `zoneThreeLowerBoundPercent = 70`, `ageFormulaConstant = 220`; `sessionXP(mepTotal:activeEnergyKilocalories:bodyMassKilograms:)` (L187) returns `max(MEP × 60, MET path)`; `ascentBonus` (L228); `classify(medianPercentOfMaximum:activityKind:)` (L327).
- `CardioXPTests` pin the spec's four example rows, the 3.4× per-hour ratio, the hike out-earning intervals, ascent bonuses, and `medianMisclassifiesIntervals` as current behaviour.
- `DerivedAwardRequest` carries one `skill` and one `xp`; `DerivedAwards.validate` refuses `skill.isLifting` outright; `SQLiteDerivedAwardStore.record` writes one `xp_event`; `derived_award` has single `skill`/`xp` columns (`v15`).
- Nothing under `Apps/` reads `HKWorkout` or heart rate; the sleep client is the anchored-query pattern; `SkillsAPIClient.writeRequest` is the write pattern; S3 adds the derived-award outbox.
- `SQLiteClueScrollStore.clueScrollHistory` reads `workout_set` rows, so a derived award never issues or progresses a scroll; unchanged here.

## Decisions

1. **Recorded workouts only, by construction.** `CardioXP.sessionXP(heartRate: [HeartRateSegment]?, activeEnergyKilocalories: Double?, bodyMassKilograms: Double, maximumHeartRate: Double, constants:) -> SessionAward` scores the MEP path when `heartRate` is non-nil and non-empty, else the MET path when kilocalories are present, else throws `CardioXP.Error.noEvidence`. The `max` is gone. On the phone, heart-rate samples are fetched with `HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate)` for each `HKWorkout`; there is no unscoped heart-rate query anywhere in `Apps/`, and a test greps for it.
2. **The rate is 50, flat, in the version.** `ScoringVersion.v2.cardio.mepScale = 50` (`v1` keeps 60); `ascentSharePer100Metres` and `ascentShareCap` are 0 in `v2` and `ascentBonus` is deleted with its tests (the modality map feeds legs). Cardio is never in `skillsTakingLevelMultiplier`.
3. **The modality map is authored in Core.** `CardioModality: String, CaseIterable` = `running, cycling, swimming, rowing, walking, hiking, other`. `CardioModalityMap.shares(for modality: CardioModality, primary: Skill) -> [Skill: Double]` where `primary` is `.endurance` or `.conditioning` from `classify`: running → primary 1.0, the other cardio skill 0.33, calves 0.33, quads 0.33, hamstrings 0.33; cycling → primary 1.0, quads 0.33, glutes 0.33; swimming → primary 1.0, back 0.33, shoulders 0.33, core 0.33; rowing → primary 1.0, back 0.33, hamstrings 0.33, core 0.33; walking and hiking → endurance 1.0 (always endurance, as today), calves 0.33, quads 0.33, glutes 0.33 (A4); other → primary 1.0. The phone maps `HKWorkoutActivityType` to `CardioModality` in one table (`.running` and `.trackAndField` → running; `.cycling`, `.handCycling` → cycling; `.swimming` → swimming; `.rowing` → rowing; `.walking` → walking; `.hiking` → hiking; everything else → other) and that table is a test target.
4. **A derived award carries XP by skill and its modality.** `DerivedAwardRequest` gains `xpBySkill: [Skill: Double]` and `modality: String?`; `skill` and `xp` remain for old clients (**Decision:** for one release the route accepts either shape and normalises to `xpBySkill`). `DerivedAwards.validate` allows a lifting skill only when `source` is `healthkit.workout.endurance` or `.conditioning`, `modality` is present, and the skill is in `CardioModalityMap.shares(for:primary:)`'s keys for that source's primary; any other lifting skill is still `.liftingSkill`. Migration `v26-derived-award-skills`: `derived_award_skill (user_id, award_id, skill, xp, PRIMARY KEY (user_id, award_id, skill), FOREIGN KEY (user_id, award_id) REFERENCES derived_award (user_id, award_id))`, backfilled from `derived_award.skill/xp`; `derived_award.modality TEXT` added. `record` writes one `xp_event` per skill through `writeAward(xpBySkill:)`, which already takes a dictionary. Equality for duplicate detection is on the whole `xpBySkill` map.
5. **The projection already banks Move Points from derived awards (S1)**; the award's base XP is the sum over skills, and `P` never applies to cardio skills but does apply to the attributed lifting skills (**Decision**: attributed calf XP is lifting XP and takes `P` like any lifting XP, because it lands in a lifting skill's ledger and reads as one; the commit says so).
6. **The arc test.** `CalibrationTests.cardioAndLiftingArcsWithinTolerance`: a modelled runner (five hours a week at zone three, 3 points a minute, `v2`) reaches 80, 90, 95 and 99 at 0.85, 2.3, 3.7 and 5.6 years; against the five-day lifter's 1.1, 2.5, 3.6 and 5.0 each milestone is within 25 per cent. The test fails if either arc is retuned without the other.
7. **The session title names the modality, never an action.** Titles: running "Steady run" / "Hard run" by primary, cycling "Ride", swimming "Swim", rowing "Row", walking "Walk", hiking "Hike", other "Steady-state effort" / "Interval effort" (the existing two). All registered with `DisplayCopyRegistry`.

## Wire and schema summary

```
v26-derived-award-skills: CREATE TABLE derived_award_skill (...); ALTER TABLE derived_award ADD COLUMN modality TEXT;  -- backfill from (skill, xp)

POST /awards/derived  (unchanged path, widened body)
  {"awardID": "derived-<uuid>", "source": "healthkit.workout.endurance", "modality": "running",
   "xpBySkill": {"endurance": 4500, "conditioning": 1485, "calves": 1485, "quads": 1485, "hamstrings": 1485},
   "occurredAt": "...", "formulaVersion": 2}
  200 receipt gains "xpBySkill" and "skillsAfter": [SkillPayload]
```

## File structure

- Create: `Sources/IronroadCore/CardioModalityMap.swift`, `Tests/IronroadCoreTests/CardioModalityMapTests.swift`.
- Modify: `CardioXP.swift`, `ScoringVersion.swift`, `DerivedAwards.swift`, `Database.swift` (v26), `SQLiteDerivedAwardStore.swift`, `WebhookRouter.swift`, `Tests/IronroadCoreTests/CardioXPTests.swift`, `DerivedAwardsTests.swift`, `CalibrationTests.swift`, `Tests/IronroadPersistenceTests/SQLiteDerivedAwardStoreTests.swift`, `MigrationLedgerTests`, `Tests/IronroadServerTests/DerivedAwardRouteTests.swift`, `docs/operations/qa-rig.md`.
- Task 6 only: create `Apps/iOS/HealthKitWorkoutClient.swift`, `Apps/iOS/CardioAwardBuilder.swift`, `AppsTests/iOS/HealthKitWorkoutClientTests.swift`, `AppsTests/iOS/CardioAwardBuilderTests.swift`; modify the derived-award outbox from S3, `Apps/iOS/SettingsScreen.swift` (a "Workouts from Health" toggle), `project.yml` (usage description), `Apps/iOS/PrivacyInfo.xcprivacy` (Fitness is already declared).

---

### Task 1: Recorded workouts only; the rate; the fallback

- [ ] **Step 1: Failing tests.** `CardioXPTests`: delete the `max`-based rows (`gentleAmble`, `flatWalk`, `hardIntervals`, `longHike`, `hikeOutEarnsIntervals`, `intensityIsEfficientButWalkingCounts`) and `AscentBonusTests`, naming each in the commit; add `mepPathWhenHeartRatePresent` (segments given, kilocalories given: the MEP path, never the MET path, even when MET would be larger); `kcalPathOnlyWithoutHeartRate`; `noEvidenceThrows`; `rateIsFiftyUnderV2AndSixtyUnderV1`; `perMinuteTable` (a walk at band one pays 50 a minute under v2, zone three 150, hard intervals 200); `cardioNeverTakesP` (`ScoringVersion.v1` and `v2` exclude both cardio skills).
- [ ] **Step 2: Run; expect the old signature.**
- [ ] **Step 3: Implement** Decisions 1 and 2.
- [ ] **Step 4: `./scripts/test.sh --filter CardioXPTests`; count. Commit** "Cardio: recorded workouts only, 50 a point under v2, kcal as fallback; the ascent token goes".

---

### Task 2: `CardioModalityMap` and the titles

- [ ] **Step 1: Failing tests.** `CardioModalityMapTests`: `runningFeedsFiveSkillsAtDecidedShares`; `cyclingSwimmingRowingPerDecision17`; `walkingAndHikingPerA4AndAlwaysEndurance`; `otherFeedsThePrimaryOnly`; `everyModalityResolvesAndSharesArePositive`; `titlesPassTheSpeechRule` (through `DisplayCopyPolicy`); `registeredWithTheDisplayCopyRegistry`.
- [ ] **Step 2: Run; expect "cannot find 'CardioModalityMap'".**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Filter; count. Commit** "CardioModalityMap: the authored shares per modality".

---

### Task 3: The widened award (Core, migration, store, route)

- [ ] **Step 1: Failing tests.** `MigrationLedgerTests` gains `"v26-derived-award-skills"`. `DerivedAwardsTests`: `liftingAcceptedOnlyFromCardioSourcesWithinTheMap` (calves under running from the endurance source passes; chest under running fails `.skillNotFedBySource`; calves under `healthkit.mindful-minutes` fails `.liftingSkill`); `oldShapeStillAccepted` (`skill` + `xp` normalises to a one-entry map); `xpBySkillEachBounded` (every entry finite, ≥ 0, ≤ maximum); `modalityRequiredForLiftingShares`. `SQLiteDerivedAwardStoreTests`: `recordWritesOneXPEventPerSkill`; `migrationBackfillsExistingAwards`; `duplicateComparesTheWholeMap`; `conflictOnAChangedShare`. `DerivedAwardRouteTests`: 200 with `skillsAfter` covering every skill in the map; 400 for chest under running.
- [ ] **Step 2: Run; expect the single-skill shape.**
- [ ] **Step 3: Implement** Decision 4.
- [ ] **Step 4: Filter, full suite, count. Commit** "Derived awards carry XP by skill and a modality; lifting shares only from the cardio sources".

---

### Task 4: The arc test

- [ ] **Step 1: Failing test.** `CalibrationTests.cardioAndLiftingArcsWithinTolerance` per Decision 6, using S1's fixture builder for the lifter and a new `modelledRunner(hoursPerWeek:zone:)` builder; also `CalibrationTests.attributedLegsLevelFromRunning` (a year of running takes calves from 1 to a level the commit records; the test asserts it is above 30 and below the endurance level).
- [ ] **Step 2: Run; iterate; if a milestone falls outside 25 per cent, stop and record the achieved figures rather than widening the tolerance.**
- [ ] **Step 3: Commit** "The cardio and lifting arcs are pinned within 25 per cent".

---

### Task 5: Documents, release

- [ ] **Step 1:** README's *Derived awards* section: the widened body, the modality map, the rate, the fallback, the assumptions (A4; attributed lifting XP takes `P`; the tolerance). HANDOVER: a "**Cardio.**" paragraph. `docs/operations/qa-rig.md`: the Simulator Health fixture recipe (a recorded run with a heart-rate series, and an ambient series outside it: the run scores, the ambient series does not).
- [ ] **Step 2:** Full suite; count; release the two nodes to `branch`, `merged` in the pull request.

---

### Task 6 (Xcode-gated): The phone reads recorded workouts

- [ ] **Step 1: Failing tests** (`xcodebuild test`): `HealthKitWorkoutClientTests.heartRateIsQueriedOnlyInsideWorkoutIntervals` (a spy `HKHealthStore` records every predicate; each is bounded by a workout's start and end); `noUnscopedHeartRateQueryExists` (a source grep test over `Apps/` for `HKQuantityTypeIdentifier.heartRate` without a workout-bounded predicate); `CardioAwardBuilderTests.oneAwardPerWorkoutWithAStableID`; `activityTypeTableCoversEveryCaseWeName`; `medianSplitPicksThePrimary`; `walkingIsAlwaysEndurance`; `baseXPBySkillMatchesTheMap`.
- [ ] **Step 2: Implement** the client (authorisation for workouts, heart rate, active energy; an anchored query over `HKWorkout` since activation; per workout the bounded heart-rate series and `activeEnergyBurned`; `maximumHeartRate` from the trailing year's observed maximum or the age formula), the builder (`CardioXP.mepTotal` → `sessionXP` → `classify` → `CardioModalityMap.shares` → `DerivedAwardRequest` with `formulaVersion: ScoringVersion.current.id`), and the outbox submission.
- [ ] **Step 3: Build both schemes, run the iPhone unit tests, regenerate the project; commit** "The phone scores recorded cardio workouts and submits one award each".

## Acceptance criteria

- `CardioXPTests` rewritten and green; `CardioModalityMapTests` at least 7; `DerivedAwardsTests` gains 4; `SQLiteDerivedAwardStoreTests` gains 4; `CalibrationTests` gains 2; each seen failing once.
- `grep -n "50\|60" Sources/IronroadCore/ScoringVersion.swift` shows the two rates only inside `v1` and `v2`; `grep -rn ascentBonus Sources Tests` is empty.
- `MigrationLedgerTests` ends at `v26-derived-award-skills`.
- `FightEngineTests.golden` unchanged.

## Rejected designs

- **Keeping the `max`.** Decision 16: with heart rate present the kilocalorie path never wins, so the `max` was a second method that never fired.
- **Attributed lifting XP without `P`.** It would be lifting XP that the neglect bonus and the pet curve read but the level multiplier ignored; one rule for a skill's ledger.
- **A per-skill request instead of a map.** Five idempotent posts per run and five outbox entries to keep consistent.
- **An unscoped heart-rate query filtered on the phone.** The gate must be the query's predicate, or one bug scores a day of ambient heart rate.
