# Strength Term and Body Mass — Implementation Plan (S2)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. One Sonnet implementer per task in its own worktree on this plan's branch, after S1 has merged; an Opus reviewer reads each task against this plan. Steps use checkbox (`- [ ]`) syntax; tick them in the commit that completes them. Tasks 1 to 5 touch nothing under `Apps/`; Task 6 is Xcode-gated and says so.

**Date:** 2026-09-07
**Punch card:** W2-S2 in `docs/superpowers/plans/2026-09-07-grill-workstreams.md`.
**Roadmap nodes:** `pr-weigh-ins`, `in-strength-term`. Claim `pr-weigh-ins` at Task 1 and `in-strength-term` at Task 4.
**Spec:** `docs/product/2026-09-06-grill-session-decisions.md`, decisions 6, 19 (the body-mass half), 35; the pivot plan's *Plan S2* and assumptions A1, A2.
**Depends on:** S1 merged (`ScoringVersion.v2`, `Projection.replay`, `SQLiteProjectionStore.replay(fromDate:reason:)`, `WorkoutEntry.bodyMassKilograms`).

**Goal:** Lifting XP gains the absolute-strength term `S = (e1RM / bodyMass)^0.5` under scoring version 2, body mass enters as a seven-day rolling average of dated readings with the last known figure as fallback, a new reading re-scores at most the week it touches, and the strength standards and (later) hit points read the same average.

**Architecture:** A `body_mass_reading` table fed by an idempotent `POST /body-mass` route; a pure `BodyMass.average` in `IronroadCore`; a `BodyMassProviding` implementation over the readings that S1's stream reader uses to fill `WorkoutEntry.bodyMassKilograms`; the projection multiplies each set's XP by `S` for entries whose version has a `strengthExponent`. No change to `LiftingXP.calculate`.

## Global Constraints

- Everything in S1's Global Constraints. This plan takes migration **`v25-body-mass`** (S1 took v23 and v24).
- Body mass is never a reward or a penalty in copy: no string here says anything about the number (decision 35 withdrew the framing in both directions).
- `S` applies to lifting sets only, never to derived awards; cardio, prayer and flexibility do not read body mass for XP (hit points do, in G1).
- Assumption A1 (repeat in the commit): `S` is part of base XP, so Move Points and drop odds read it. Assumption A2: bodyweight exercises get no special case; their load already contains body mass, so `S ≥ 1` for them, shown in a table in the commit.
- Readings are clamped to `40 … 250 kg` at the route and refused outside (`400 body_mass_invalid`); the average never divides by zero because a reading of zero cannot be stored.

## What the code says today

- `BodyMassProviding` (`Sources/IronroadServer/Stores.swift` L161–163): `func bodyMass(on date: Date, for user: UserID) async throws -> BodyMassReading?`; `ConfiguredBodyMass` wraps `ServerConfiguration.bodyMassKilograms(for:)`; `UnknownBodyMass` returns nil; `SQLiteStoreSet` defaults to `UnknownBodyMass()` (L61) and the entrypoints pass `ConfiguredBodyMass`.
- `BodyMassReading { kilograms, measuredAt: Date?, source: .configured | .measured }` (`StrengthStandards.swift` L219–235); `isVerified` greys out a measured reading older than `bodyMassStaleAfterDays = 14`.
- Bodyweight loads: `HevyKit/HevyExerciseType.swift` `resolveLoad(type:setWeightKilograms:configuration:)` substitutes `BodyweightConfiguration.bodyMassKilograms` into the set's `weightKilograms` before `LiftingXP` sees it.
- `LiftingXP.estimatedOneRepMax(weightKilograms:repetitions:constants:)` is public (L251); `Result.setResults` carries per-set `xpBySkill` and the set index, so a per-set multiplier can be applied after `calculate` without touching it.
- No table stores a body-mass reading; nothing on the phone reads Health's `bodyMass`.

## Decisions

1. **Readings are a table, keyed by a client id.** Migration `v25-body-mass`: `body_mass_reading (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT NOT NULL, reading_id TEXT NOT NULL, kilograms DOUBLE NOT NULL CHECK (kilograms > 0), measured_at DOUBLE NOT NULL, source TEXT NOT NULL CHECK (source IN ('healthkit','manual')), received_at DOUBLE NOT NULL, UNIQUE (user_id, reading_id))`, index `(user_id, measured_at DESC)`. `reading_id` matches `\Amass-[0-9a-f]{8}-…\z` (the derived-award pattern with a `mass-` prefix), so a retry never stores twice. The range check (40 to 250) is a Swift validation at the route and in the store, not a `CHECK`, because the ceiling is a guess (**Assumption**).
2. **The average is pure and lives in Core.** `BodyMass.average(readings: [BodyMassSample], endingAt: Date, windowDays: Double = 7) -> Double?` returns the mean of readings with `measuredAt` in `(endingAt − 7 days, endingAt]`; if none, the latest reading before `endingAt`; if none, `nil`. `BodyMassSample { kilograms, measuredAt }`. The caller (the provider) substitutes the configured value for `nil`.
3. **One provider, two consumers.** `SQLiteBodyMassProvider: BodyMassProviding` over the table, returning `BodyMassReading(kilograms: average, measuredAt: latest reading in the window, source: .measured)` or the configured reading. `SQLiteStrengthStandardsStore` takes it in place of `ConfiguredBodyMass` so a standard reads the same average; S1's stream reader calls it per workout to fill `WorkoutEntry.bodyMassKilograms`. **No snapshot column on `workout_log`**: the pivot plan's earlier `body_mass_kg` idea is dropped, because a snapshot goes stale the moment the next reading lands and the projection would then disagree with it (record as rejected).
4. **`S` in the projection, per set.** `ScoringVersion.v2.strengthExponent = 0.5`. In `Projection.replay`, after `LiftingXP.calculate` for a workout entry whose version has an exponent, each `SetResult` is scaled by `S = (e1RM_set / bodyMass)^exponent` where `e1RM_set = LiftingXP.estimatedOneRepMax(weightKilograms: set.weightKilograms, repetitions: set.repetitions)` and `bodyMass` is the entry's figure; warm-up sets use their actual load. An entry with `bodyMassKilograms == nil` under a version with an exponent throws `ProjectionError.bodyMassRequired(workoutID)`, which the store reports and the run refuses: the provider always resolves at least the configured value, so this only fires when the composition forgot the provider (a test proves it).
5. **A reading re-scores at most a week.** `POST /body-mass` records, then calls `ProjectionStore.replay(fromDate: measuredAt, reason: .weighIn)` when any non-deleted workout has `ended_at >= measuredAt` (a reading dated after every workout changes nothing and skips the replay, with a `projection_run` row still written by S1's rule). Because the window is seven days ending at each workout, only workouts in `[measuredAt, measuredAt + 7 days)` change; older ones are replayed unchanged, which the path-independence test already guarantees.
6. **The phone.** Onboarding types a mass and, with permission, reads Health's `bodyMass` samples through an anchored query and submits each as a reading through the same outbox pattern the Energy attestation uses. That is Task 6, Xcode-gated, and the only part of this plan under `Apps/`; G4 (onboarding) owns the screen that asks.

## Wire and schema summary

```
v25-body-mass: CREATE TABLE body_mass_reading (...); CREATE INDEX idx_body_mass_user_measured (user_id, measured_at DESC);

POST /body-mass   Authorization: <APP_WRITE_API_KEY>
  {"readingID": "mass-<uuid>", "kilograms": 82.4, "measuredAt": "2026-09-07T07:10:00Z", "source": "healthkit"}
  200 {"readingID", "kilograms", "measuredAt", "source", "duplicate": false, "averageKilograms": 82.1, "replayed": true}
  400 body_mass_invalid {reason}, 409 body_mass_conflict, 413, 401, 503
GET  /body-mass   Authorization: <READ_API_KEY>
  200 {"averageKilograms", "latest": {kilograms, measuredAt, source} | null, "windowDays": 7, "source": "measured" | "configured"}
ironroad-qa weigh-in <kg> [--at <ISO date>]   -> posts through the real route
```

## File structure

- Create: `Sources/IronroadCore/BodyMass.swift`, `Sources/IronroadCore/BodyMassPayloads.swift`, `Sources/IronroadPersistence/SQLiteBodyMassStore.swift` (the store and the provider), `Sources/ironroad-qa/BodyMassCommands.swift`; tests `Tests/IronroadCoreTests/BodyMassTests.swift`, `StrengthTermTests.swift`, `Tests/IronroadPersistenceTests/SQLiteBodyMassStoreTests.swift`, `Tests/IronroadServerTests/BodyMassRouteTests.swift`.
- Modify: `Database.swift` (v25), `ScoringVersion.swift` (`v2.strengthExponent = 0.5`), `Projection.swift` (Decision 4), `SQLiteProjectionStore.swift` (fill `bodyMassKilograms` through the provider), `SQLiteStrengthStandardsStore.swift` and `SQLiteStoreSet.swift` (the provider), `Stores.swift` (`BodyMassStore`), `ServerStores.swift`, `ServerComposition.swift`, `WebhookRouter.swift` (two routes), `UnconfiguredWriteRouteTests` (+1 row), `MigrationLedgerTests` (+1), `QACommandLine.swift`, `ironroad-qa/Entrypoint.swift`, `QAServerClient.swift`, `docs/operations/qa-rig.md`; Task 6 only: `Apps/iOS/HealthKitBodyMassClient.swift` (create), `Apps/iOS/RecoveryEnergyPersistence.swift` (the outbox document), `Apps/Shared/SkillsAPIClient.swift` (`submitBodyMass`), `project.yml` (`NSHealthShareUsageDescription` reworded), `Apps/iOS/PrivacyInfo.xcprivacy`.

---

### Task 1: `BodyMass.average` and the payloads

**Files:** create `BodyMass.swift`, `BodyMassPayloads.swift`, `Tests/IronroadCoreTests/BodyMassTests.swift`.

**Interfaces.**
```swift
public struct BodyMassSample: Sendable, Equatable { public let kilograms: Double; public let measuredAt: Date }
public enum BodyMass {
    public static let windowDays: Double = 7
    public static let minimumKilograms: Double = 40, maximumKilograms: Double = 250   // Assumption
    public static func average(readings: [BodyMassSample], endingAt: Date, windowDays: Double = windowDays) -> Double?
    public static func validate(kilograms: Double) -> Bool
}
public struct BodyMassReadingRequest: Codable { readingID, kilograms, measuredAt: Date, source: String }
public struct BodyMassReceiptPayload: Codable { readingID, kilograms, measuredAt, source, duplicate: Bool, averageKilograms: Double, replayed: Bool }
public struct BodyMassStatePayload: Codable { averageKilograms: Double, latest: BodyMassLatestPayload?, windowDays: Double, source: String }
public enum BodyMassValidationError: Error { malformedReadingID, kilogramsOutOfRange, unknownSource, measuredInTheFuture }
public enum BodyMassReadings { public static func validate(_ request: BodyMassReadingRequest, now: Date) throws(BodyMassValidationError) }
```

- [ ] **Step 1: Failing tests.** `BodyMassTests`: `sevenDayWindowIsAMean` (three readings in the window → their mean); `windowIsHalfOpen` (a reading exactly seven days before `endingAt` is excluded, one a second later included); `fallsBackToLatestBefore` (no reading in the window, two older ones → the latest); `nilWithNoReadings`; `readingsAfterEndingAtAreIgnored`; `validateRange` (39.9 and 250.1 refused; 40 and 250 accepted); `requestValidation` (bad prefix, future by six minutes, unknown source, each its own error; five minutes in the future accepted).
- [ ] **Step 2: Run; expect "cannot find 'BodyMass'".**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: `./scripts/test.sh --filter BodyMassTests`; read the count.**
- [ ] **Step 5: Commit** "BodyMass.average: the seven-day window and the fallback".

---

### Task 2: Migration `v25-body-mass`, the store and the provider

**Files:** modify `Database.swift`; create `SQLiteBodyMassStore.swift`, `Tests/IronroadPersistenceTests/SQLiteBodyMassStoreTests.swift`; modify `Stores.swift`, `SQLiteStoreSet.swift`, `SQLiteStrengthStandardsStore.swift`, `MigrationLedgerTests`, `DatabaseTests`.

**Interfaces.**
```swift
public enum BodyMassRecordResult: Sendable, Equatable { case recorded(BodyMassStatePayload), duplicate(BodyMassStatePayload), conflict }
public protocol BodyMassStore: Sendable {
    func record(_ request: BodyMassReadingRequest, receivedAt: Date, for user: UserID) async throws -> BodyMassRecordResult
    func state(at date: Date, for user: UserID) async throws -> BodyMassStatePayload
    func earliestWorkoutEndedAtOrAfter(_ date: Date, for user: UserID) async throws -> Date?
}
public struct SQLiteBodyMassProvider: BodyMassProviding { init(database:, configured: any BodyMassProviding) }
```

- [ ] **Step 1: Failing tests.** `MigrationLedgerTests` gains `"v25-body-mass"`; `DatabaseTests` pins the table. `SQLiteBodyMassStoreTests`: `recordThenStateReportsTheAverage`; `duplicateSameBodyIsDuplicate`; `duplicateChangedBodyIsConflict`; `providerAveragesOverTheWindowEndingAtTheDate` (three readings, a workout date, the mean of the two inside the window); `providerFallsBackToConfigured` (no readings → the configured reading with `source: .configured`); `providerMeasuredAtIsTheLatestInWindow`; `secondUserInvisible`; `strengthStandardsReadTheAverage` (seed readings and a bench set; the standard's `bodyMassKilograms` equals the average, `bodyMassSource == "measured"`).
- [ ] **Step 2: Run; expect the ledger mismatch and the missing store.**
- [ ] **Step 3: Implement.** The migration; the store; the provider; `SQLiteStoreSet` constructs the provider over its database with the injected configured provider and hands it to the strength-standards store and (Task 4) the projection store.
- [ ] **Step 4: Filter, full suite, count. Commit** "v25-body-mass: readings, the seven-day provider, standards read it".

---

### Task 3: The routes and the QA command

**Files:** modify `WebhookRouter.swift`, `ServerStores.swift`, `ServerComposition.swift`; create `Tests/IronroadServerTests/BodyMassRouteTests.swift`; modify `UnconfiguredWriteRouteTests`; `QACommandLine.swift`, `ironroad-qa/Entrypoint.swift`, `QAServerClient.swift`; create `Sources/ironroad-qa/BodyMassCommands.swift`; modify `QACommandLineTests`, `docs/operations/qa-rig.md`.

- [ ] **Step 1: Failing tests.** `BodyMassRouteTests`: 200 with the receipt and `replayed: false` when no workout follows the date (a projection-store double records the call); `replayed: true` and the double called with `fromDate == measuredAt`, `reason == .weighIn` when a workout follows; duplicate → 200 `duplicate: true`; conflict → 409; each 400 reason; 413; 401 with the read key; 503 without the write key or the store; `GET /body-mass` shape for measured and configured. `UnconfiguredWriteRouteTests` gains the `POST /body-mass` row. `QACommandLineTests` (+2): `weigh-in 82.4`, `weigh-in 82.4 --at 2026-09-01T07:00:00Z`; a non-numeric mass is `dataError`.
- [ ] **Step 2: Run; expect 404s and the missing grammar.**
- [ ] **Step 3: Implement.** Guard order as `POST /awards/derived`: store and key (503) → auth (401) → body size (413) → decode (400) → validate (400 with `reason`) → record → replay if needed → 200/409. The CLI posts a `mass-<uuid>` it mints. `docs/operations/qa-rig.md` gains "Weighing in" beside *Correcting a session*: `weigh-in 90 --at <a date before the last session>`, then `GET /skills` moves.
- [ ] **Step 4: Filter, full suite, count. Commit** "POST /body-mass and GET /body-mass; ironroad-qa weigh-in".

---

### Task 4: `S` in the projection

**Files:** modify `ScoringVersion.swift`, `Projection.swift`, `SQLiteProjectionStore.swift`; create `Tests/IronroadCoreTests/StrengthTermTests.swift`; modify `ProjectionTests` (+2), `SQLiteProjectionStoreTests` (+2), `CalibrationTests` (the five-day lifter fixture gains a body mass of 80 kg and a starting bench of 0.4 × bodyweight rising to 1.5 ×; re-check decision 27's milestones still land).

- [ ] **Step 1: Failing tests.** `StrengthTermTests`: `twiceBodyweightEarns2_6xThirdBodyweight` (same set, e1RM 160 vs 26.7 at 80 kg: ratio 2.6 ± 0.05 after the square root, i.e. `sqrt(2.0) / sqrt(0.333) = 2.45`; **the decision's 2.6 assumes exponent 0.5 over 2.0 / 0.33 with the beginner at a third; assert 2.45 ± 0.05 and quote the decision's rounding in the test**); `cutBuysNoise` (80 kg at 140 kg max → 1.323; 72 kg at 133 → 1.359, up 2.7 per cent ± 0.2); `bulkIsFlat` (90 kg at 154 → 1.308); `firstSessionLandsNearLevel17` (I = 1.0, mass 0.4 × bodyweight, `v2` base 250, three sets of eight: the resulting level is 16 to 18); `bodyweightExerciseCarriesSAtLeastOne` (a pull-up set at body mass with ten reps → S = sqrt(1.33) ≈ 1.15; the commit shows the table for 5, 10, 15 reps and for dips at +20 kg); `v1EntriesIgnoreS`. `ProjectionTests.bodyMassRequiredUnderV2ThrowsWhenNil`; `ProjectionTests.strengthTermScalesSetXPNotAttribution` (the skill split is unchanged). `SQLiteProjectionStoreTests.streamReaderFillsBodyMassFromTheProvider`; `weighInReplaysAtMostAWeek` (readings and four workouts across a month; a new reading dated day 10 changes only the workouts in days 10 to 16, asserted by comparing `xp_event` rows before and after).
- [ ] **Step 2: Run; expect no `S` applied.**
- [ ] **Step 3: Implement** per Decision 4, the provider wiring in the store's stream reader, and the trigger already written in Task 3 now exercised end to end.
- [ ] **Step 4: Filter, then `CalibrationTests`, then the full suite; record the count. If the five-day lifter now misses a milestone, record the achieved figures and stop; do not retune the base here (that is Ollie's).**
- [ ] **Step 5: Commit** "S = (e1RM / bodyMass)^0.5 under v2, per set, in the projection; a weigh-in replays a week".

---

### Task 5: Documents, release, pull request

- [ ] **Step 1:** README: a "### Body mass" section after *Derived awards* (the routes, the window, the fallback, that a reading replays at most a week, the assumptions A1, A2, the range). HANDOVER: a "**Body mass and the strength term.**" paragraph (what exists, the provider, the rejected snapshot column, the phone task still owed). The pivot plan's Task 2 handles the spec.
- [ ] **Step 2:** Full suite; count; release both nodes to `branch`, then `merged` in the pull request; republish the preview after each `claim.py` write.
- [ ] **Step 3: Commit and open the pull request** with the count and the assumptions.

---

### Task 6 (Xcode-gated): The phone submits readings

**Files:** create `Apps/iOS/HealthKitBodyMassClient.swift`; modify `Apps/Shared/SkillsAPIClient.swift` (`submitBodyMass(_:) async throws -> BodyMassReceiptPayload` over `writeRequest`), `Apps/iOS/RecoveryEnergyPersistence.swift` (a `bodyMassOutboxByReadingID` document field, drained like the attestation outbox), `Apps/iOS/SettingsScreen.swift` (a "Body mass from Health" toggle beside "Sleep recovery"; the typed value moves to G4's onboarding), `project.yml` (`INFOPLIST_KEY_NSHealthShareUsageDescription` reworded to name sleep and body mass; run `xcodegen generate`), `Apps/iOS/PrivacyInfo.xcprivacy` (no new type: Health is already declared), `AppsTests/iOS/HealthKitBodyMassClientTests.swift`.

- [ ] **Step 1: Failing tests** (`xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17'`): `HealthKitBodyMassClientTests.samplesBecomeRequestsWithStableIDs` (the same `HKSample.uuid` maps to the same `mass-<uuid>` on every run); `outboxDrainsAndRetries`; `disabledToggleClearsAnchorKeepsReadingsOnServer` (nothing is deleted server-side).
- [ ] **Step 2: Implement** on the sleep client's pattern: authorisation for `HKQuantityType(.bodyMass)` read only, an anchored query, `HKQuantity` in kilograms, the outbox drained on foreground.
- [ ] **Step 3: Build both schemes for the Simulator (`CODE_SIGNING_ALLOWED=NO`), run the iPhone unit tests, regenerate the project; commit** "The phone submits Health body-mass readings".

## Acceptance criteria

- `BodyMassTests` at least 7; `SQLiteBodyMassStoreTests` at least 8; `BodyMassRouteTests` at least 9; `StrengthTermTests` at least 6; each seen failing once.
- `MigrationLedgerTests` ends at `v25-body-mass`; `MigrationPortabilityTests` green.
- `CalibrationTests` still inside tolerance, or the achieved figures recorded and the task stopped.
- `grep -n "0.5" Sources/IronroadCore/ScoringVersion.swift` shows the exponent only inside `v2`; `grep -rn "windowDays" Sources` only in `BodyMass.swift` and its callers by name.
- `JourneyTests.baseSetXPIsUnscaledByLevel` and `FightEngineTests.golden` unchanged.

## Rejected designs

- **A `body_mass_kg` snapshot on `workout_log`.** Stale on the next reading; the projection is the truth and the provider is cheap.
- **Applying `S` inside `LiftingXP.calculate`.** It would give `LiftingXP` a body-mass input and make the per-set trace version-dependent; the projection already owns the version.
- **Raw readings instead of the average.** Decision 35: a day's swing is 2.5 per cent of mass and every raw reading would trigger a replay.
- **A `CHECK` on the kilogram range.** The ceiling is a guess; Swift validation can move without a migration.
