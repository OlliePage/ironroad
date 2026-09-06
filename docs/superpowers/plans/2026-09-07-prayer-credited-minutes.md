# Prayer Credited Minutes — Implementation Plan (S3)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. One Sonnet implementer per task in its own worktree on this plan's branch, after S1 has merged; an Opus reviewer reads each task against this plan. Steps use checkbox (`- [ ]`) syntax. Tasks 1 to 3 are SwiftPM-tested; Task 4 is Xcode-gated and says so.

**Date:** 2026-09-07
**Punch card:** W2-S3 in `docs/superpowers/plans/2026-09-07-grill-workstreams.md`.
**Roadmap node:** `pr-flex-prayer` (the prayer half; flexibility's rate is still open and its half stays `designed`).
**Spec:** `docs/product/2026-09-06-grill-session-decisions.md`, decisions 8, 29, 30, and the round-three consistency finding that decision 28 resolved the rate; the pivot plan's *Plan S3* and assumption A3.
**Depends on:** S1 merged (`ScoringVersion.v2.cardio.prayerXPPerMinute = 136`, `skillsTakingLevelMultiplier` including `.prayer`, the decay table with prayer at 7 / 21 / 30, and the projection applying `P` to derived awards).

**Goal:** Prayer XP is computed on the phone as 136 XP per credited minute under a curve (the first 60 minutes of a local day at full rate, the next 30 at half, nothing beyond 90; minutes overlapping a detected sleep interval not credited), submitted once per local day as a derived award carrying base XP, and multiplied by `P` and decayed steeply by the projection.

**Architecture:** A pure `PrayerCredit` in `IronroadCore` turns mindful intervals and sleep intervals into credited minutes per local day; `CardioXP.prayerXP` takes credited minutes and the version's rate; the phone reads `mindfulSession` samples through an anchored query, computes one award per day, and submits it through the derived-award outbox. `P` and decay are S1's.

## Global Constraints

- Everything in S1's Global Constraints. No migration here.
- The phone submits **base XP** (rate × credited minutes). It never applies `P`; the projection does, under the award's stamped version (C16 in the pivot plan).
- Sleep exclusion uses the sleep intervals the Energy feature already reads with consent; when sleep recovery is off, no exclusion applies (**Assumption A3**, repeat in the commit).
- No string here names a training action; "Mindful minutes" stays the award's title and passes the scan.
- Tests never read the wall clock; the local day is computed from an injected calendar and time zone.

## What the code says today

- `CardioXP.Constants` (`Sources/IronroadCore/CardioXP.swift` L14–73): `prayerXPPerMinute = 60`, `prayerDailyMinuteCap = 60`; `prayerXP(mindfulMinutes:constants:)` (L267) caps per call, not per day.
- `CardioXPTests.prayerAnnualCalibration` (`Tests/IronroadCoreTests/CardioXPTests.swift` L310–329) pins level 57 at 60 XP/min and asserts it is not 66; `prayerDailyCap` pins 60, 600 and 1,440 minutes all at 3,600 XP.
- `DerivedAwardSources` has `healthkit.mindful-minutes → .prayer`, title "Mindful minutes" (`DerivedAwards.swift` L98–119); the route and store are live; nothing on the phone submits an award yet.
- `HealthKitSleepClient` (`Apps/iOS/HealthKitSleepClient.swift`) is the anchored-query, observer, background-delivery pattern; the Energy document holds the anchor and the attestation outbox (`RecoveryEnergyPersistence.swift`, `RecoveryEnergyStore.submitPersistedXPAttestation`).
- S1 made `ScoringVersion.v2.cardio` carry `prayerXPPerMinute = 136` and put prayer among the skills taking `P`.

## Decisions

1. **Credit is per local day, from unioned intervals.** `PrayerCredit.credited(mindful: [DateInterval], sleep: [DateInterval], day: DateInterval, constants:) -> Double` unions the mindful intervals, subtracts every overlap with a sleep interval, clips to the day, and applies the curve: minutes `≤ fullRateMinutes` (60) count once, the next `halfRateMinutes` (30) count half, the rest zero. The maximum is therefore 75 credited minutes. The local day is midnight to midnight in the phone's time zone at the time of computation (**Assumption**: a session crossing midnight is split between days by the clip).
2. **The constants move into the version.** `CardioXP.Constants` loses `prayerDailyMinuteCap` and gains `prayerFullRateMinutes = 60`, `prayerHalfRateMinutes = 30`; `prayerXPPerMinute` is 60 in `ScoringVersion.v1.cardio` and 136 in `v2.cardio`. `CardioXP.prayerXP(creditedMinutes:constants:)` is `creditedMinutes × rate`. The pinned-57 test is deleted with the constant it pinned; the replacement is a projection-level calibration (Task 2).
3. **One award per local day, issued once the day has ended.** The phone computes awards for closed days only (yesterday and earlier since the anchor), so a day is never submitted twice with different totals; the award id is `derived-<uuid>` minted once per `(day, anchor position)` and persisted in the outbox before submission, so a retry reuses it. `occurredAt` is the last credited minute of that day.
4. **Flexibility is out of scope here.** Its rate is unset; when set, it is one constant on `CardioXP.Constants` and one source already registered; the same `PrayerCredit` shape applies with its own full and half figures (**Assumption**: the same 60 / 30).

## File structure

- Create: `Sources/IronroadCore/PrayerCredit.swift`, `Tests/IronroadCoreTests/PrayerCreditTests.swift`.
- Modify: `Sources/IronroadCore/CardioXP.swift`, `ScoringVersion.swift` (if the v2 cardio constants need the two new fields), `Tests/IronroadCoreTests/CardioXPTests.swift`, `CalibrationTests.swift` (+1), `Tests/IronroadCoreTests/ProjectionTests.swift` (+1).
- Task 4 only: create `Apps/iOS/HealthKitMindfulClient.swift`, `Apps/iOS/DerivedAwardOutbox.swift`; modify `Apps/Shared/SkillsAPIClient.swift` (`submitDerivedAward`), `Apps/iOS/RecoveryEnergyPersistence.swift` or a new `DerivedAwardsDocument`, `Apps/iOS/SettingsScreen.swift` (a "Mindful minutes" toggle), `project.yml` (usage description), `AppsTests/iOS/HealthKitMindfulClientTests.swift`.

---

### Task 1: `PrayerCredit` and the curve

- [ ] **Step 1: Failing tests.** `PrayerCreditTests`: `ninetyMinutesCredits75`; `sixtyMinutesCreditsSixty`; `twoHoursCredits75`; `overlappingMindfulIntervalsAreUnionedNotSummed`; `sleepOverlapExcluded` (30 mindful minutes with 10 inside a sleep interval → 20); `sleepEntirelyCoveringExcludesAll`; `dayBoundaryClips` (a 40-minute session from 23:40 → 20 credited on each day, computed with a fixed time zone); `zeroAndNegativeAreZero`; `constantsAreNamed` (`fullRateMinutes` 60, `halfRateMinutes` 30 on the struct).
- [ ] **Step 2: Run; expect "cannot find 'PrayerCredit'".**
- [ ] **Step 3: Implement** `PrayerCredit` (pure; `DateInterval` arithmetic; no `Calendar` inside, the caller passes the day).
- [ ] **Step 4: `./scripts/test.sh --filter PrayerCreditTests`; read the count. Commit** "PrayerCredit: 60 full, 30 half, none past 90, sleep excluded".

---

### Task 2: The constants and the calibration

- [ ] **Step 1: Failing tests.** `CardioXPTests`: delete `prayerAnnualCalibration` and `prayerDailyCap` (say so in the commit: the constant they pinned is gone); add `prayerXPIsRateTimesCredited` (10 credited minutes at v2's 136 → 1,360; at v1's 60 → 600). `ProjectionTests.prayerAwardTakesPUnderV2` (a derived award of 1,360 base XP to prayer at level 50 lands `1,360 × 3.31` in the ledger under v2 and 1,360 under v1). `CalibrationTests.tenMinutesADayReaches83InAYear` (365 awards of 1,360 base XP under v2 with `P` applied at the running level: level 83 ± 1 after a year; 99 at 3.3 ± 0.3 years) and `CalibrationTests.prayerDecaysToTheFloor` (from 99, no awards: 96 at 14 days, 91 at 30, 76 at 90, 69 at 180, each ± 1, through S1's decay evaluation).
- [ ] **Step 2: Run; expect the old cap and the missing fields.**
- [ ] **Step 3: Implement** Decision 2 in `CardioXP.Constants` and `ScoringVersion` (`v1.cardio` keeps 60; `v2.cardio` 136).
- [ ] **Step 4: Filter, full suite, count. Commit** "Prayer at 136 per credited minute under v2, with P and the steep decay proved end to end".

---

### Task 3: Documents and release

- [ ] **Step 1:** README's *Derived awards* section gains the prayer sentence (credited minutes, one award per day, base XP, `P` in the projection); HANDOVER's open decision 5 becomes closed with the figures. The pivot plan's Task 2 handles the spec.
- [ ] **Step 2:** Full suite; count; release `pr-flex-prayer` to `branch` (evidence: the two test files) and note in the node summary that flexibility's rate is still open; `merged` in the pull request.

---

### Task 4 (Xcode-gated): The phone reads mindful minutes and submits the day

**Files:** as listed. Build and test with `xcodebuild` against the pinned simulator; regenerate the project after adding files.

- [ ] **Step 1: Failing tests** (`AppsTests/iOS/HealthKitMindfulClientTests.swift`): `closedDaysOnlyAreSubmitted` (today is never submitted); `oneAwardPerDayWithAStableID`; `sleepIntervalsFromTheEnergyDocumentAreSubtracted` (when sleep recovery is enabled) and `noExclusionWhenSleepRecoveryIsOff` (A3); `outboxRetriesAfterAFailedPost`; `baseXPNeverIncludesP` (the request's `xp` equals `136 × credited`).
- [ ] **Step 2: Implement.** `HealthKitMindfulClient` on the sleep client's pattern: read authorisation for `HKCategoryType(.mindfulSession)`, an anchored query since the toggle's activation date, samples grouped by local day, `PrayerCredit.credited` with the sleep intervals the Energy document already holds, one `DerivedAwardRequest(source: "healthkit.mindful-minutes", skill: .prayer, xp: base, occurredAt: last minute, formulaVersion: ScoringVersion.current.id)` per closed day into a persisted outbox, drained on foreground and by the background delivery. `SkillsAPIClient.submitDerivedAward` over `writeRequest`.
- [ ] **Step 3: Build both schemes, run the iPhone unit tests, commit** "The phone submits one prayer award per closed day".

## Acceptance criteria

- `PrayerCreditTests` at least 9; `CalibrationTests` gains 2 and they pass inside tolerance; `ProjectionTests` gains 1.
- `grep -n "136\|60\|30" Sources/IronroadCore/CardioXP.swift Sources/IronroadCore/ScoringVersion.swift` shows the rate only inside the two versions and the curve minutes only inside `Constants`.
- `CardioXPTests.prayerAnnualCalibration` no longer exists, and the commit says why.
- `FightEngineTests.golden` unchanged.

## Rejected designs

- **Applying `P` on the phone.** The phone would need the level at the moment of the award and every replay would disagree with it; base XP in, `P` in the projection.
- **Submitting today's partial day.** Two awards for one day with different totals, or an update path the route does not have.
- **Keeping a per-call cap.** A cap that does not know what day it is cannot express "the first 60 minutes today".
