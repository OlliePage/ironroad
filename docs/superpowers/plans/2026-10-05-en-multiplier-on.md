# Energy XP multiplier, cached and reconciled — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Switch the Energy XP multiplier on in production without ever holding a workout's levels back: the server scores each Hevy workout at once from a cached Energy reading the iPhone uploads, then corrects it in the background with an appended "Energy check" that never takes a skill below a level already shown and stops after seven days. The Home Energy card follows the server's live policy.

**Architecture:** The iPhone uploads a dated Energy snapshot (balance, the instant it was true, the debit cursor it includes and its passive-recovery anchor) at the end of every Energy refresh, through a new app-write route. Under `energyEvidence`, the score transaction rolls the newest snapshot from before the workout's start forward through known workout debits and passive ticks, and finalises the outcome row at that tier in the same transaction `immediateNeutral` uses today; with no snapshot it finalises neutral and marks it provisional. The phone's existing pre-workout attestation, and a server re-estimate sweep, then apply Energy checks: an append-only `recovery_energy_check` row, the outcome row's progression multiplier updated (its first values preserved in `scored_*` columns), a causal-suffix replay, and a granted "level floor" credit where a level would fall. History uses immutable original XP/attribution plus stored signed check and later-operation adjustments; progression uses current amounts. The binding [Energy history accounting amendment](../specs/2026-10-05-energy-history-accounting.md) defines the sidecar, complete mutation coverage and real-time floor ordering for Tasks 7/10/12. `GET /sync` carries the live policy for the card.

**Tech Stack:** Swift 6, Swift Testing, XCTest (app targets), SwiftUI (iPhone), GRDB on SQLite, Hummingbird, Fly.io deploy per `docs/operations/production-runbook.md`, Python 3 stdlib for `scripts/snapshot_rehearsal.py`.

**Spec:** `docs/superpowers/specs/2026-10-05-en-multiplier-on.md` (sections "How it works today", "What to build" and every subsection under it). Prior contracts this must not break: `docs/superpowers/plans/2026-09-08-immediate-workout-outcomes.md` (W1 atomic write contract), `docs/product/2026-09-02-energy-and-sleep-recovery.md` (privacy invariant 10, tier table).

## Owner decisions

- 4 October 2026: "Yes switch on multipler." Push registration: "Pass".
- 5 October 2026, the design: "We should get an idea of the energy before the workout on a given day and store it as a cache and then apply the levels and XP immediately. Only in the background do you do the reconciliation with the server to confirm that the cached logic holds up." No 24-hour deadline.
- Brief rulings kept as assumptions Ollie can overrule: checks both ways with the level floor; checks stop at seven days; provisional 1.00× with no reading.
- Four open questions in the spec ("Open questions for Ollie") have defaults this plan builds to: morning estimates may read low and correct upward (Q1); a provisional workout may be checked downward (Q2); the server keeps a 14-day snapshot timeline (Q3); an upward check that raises a level sends no notice (Q4). If Ollie overrules one, only the task named against it changes: Q1 → Task 7, Q2 → Task 10, Q3 → Task 5, Q4 → Task 12.

## Global Constraints

- **Production stays on `immediateNeutral` until Task 14.** No task before it may change `fly.toml`'s `WORKOUT_XP_FINALIZATION_POLICY`. Every slice must be safe to deploy to production on its own.
- **Release slices.** Each slice is one pull request off master, merged, then released: `make update` for TestFlight and, for server changes, `python3 scripts/snapshot_rehearsal.py all --preapprove-rehearsal` followed by the `fly deploy` it prints, which the controller is authorised to run after the measured gates pass. Slice 0: Task 1. Slice 1: Tasks 2–3. Slice 2: Tasks 4–6. Slice 3: Tasks 7–9. Slice 4: Tasks 10–13. Slice 5: Task 14. Before Task 14, slices add no What's new line except Task 6's automatic Energy refresh when a newly logged workout appears: that behaviour is player-visible while the multiplier remains off. Task 14 adds the multiplier enablement note.
- **Roadmap.** `en-multiplier-on` stays claimed by this branch; each slice PR re-claims it on its own branch per `CLAUDE.md` before editing work files, releases to `branch` with evidence when its tests pass, and pushes roadmap moves with `tools/roadmap/push_roadmap_to_master.sh`. Republish `docs/roadmap/tech-tree.html` to the artifact after every claim or release.
- **Execution authority.** The user authorises the controller to complete this scoped implementation, merges and deployments. This replaces operator-only wording; no rollout evidence gate is waived.
- **Wire compatibility.** `WorkoutXPFinalizationPolicy` keeps exactly two raw values. Every new response field is optional and ignored by older builds. No new `CorrectionCause`, `ProgressionInboxKind` or `projection_run.reason` value. New routes use `APIJSONCoding`.
- **Migrations.** `v69-energy-snapshots`, `v70-energy-cached-scoring`, `v71-energy-checks`; recheck master's highest identifier at each branch cut and renumber before merge if taken. No `ALTER TABLE … ADD COLUMN … CHECK` (`MigrationPortabilityTests`). Additive only; no backfill of existing rows; register each in `MigrationLedgerTests`.
- **Privacy.** The snapshot carries derived values only. A test pins its exact key list. Logs never carry `storeInstanceID`.
- **W1 atomicity holds.** Cached scoring runs inside `commitScore`'s single write transaction; every existing initial-score failpoint must still roll back the whole score.
- **User scoping.** Every new query names `user_id`; the sweep reads each row's own user, as `finalizeExpired` does.
- **No accessibility work** (`CLAUDE.md`, 4 October 2026). Keep `.accessibilityIdentifier` only.
- **Storage.** `S=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on`. Swift: `./scripts/test.sh --scratch-path $S/spm --filter <Suite>`. Xcode: `xcodebuild test -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath $S/dd -clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages -only-testing:<target/suite>`, with `DEVELOPER_DIR` set as the Mac's memory notes say. At most two concurrent Swift builds on the Mac mini. Verify the SSD mount and UUID before the first build of each task.

## Review Focus

1. **A cached score that fails half-way:** the estimate, the outcome update, the replay, the receipt and the loot must all roll back together. Pinned by `cachedScoreFailpointsRollBackEverything` (Task 7).
2. **A downward check across a level boundary, including its knock-on on a later workout:** the skill ends exactly at the boundary, never below. Pinned by `cappedCheckKeepsEveryShownLevel` with the spec's bench figures (Task 10).
3. **An attestation for a workout that is confirmed, closed or disabled:** answers the current outcome, writes nothing. Pinned by `closedOrConfirmedCheckIsInert` (Task 10).
4. **An older app build:** it attests checks through the unchanged protocol and decodes every payload. Pinned by `legacyAttestationBodyAppliesAsCheck` and `outcomePayloadDecodesWithoutNewFields` (Tasks 8, 10).
5. **The history sum after a capped check:** skill-history rows still add up to the skill's total. Pinned by `ledgerRowsSumToTotalsAfterCappedCheck` (Task 12).
6. **Rows already pending under the old policy:** finish on the old path, never enter checks. Pinned by `legacyPendingRowFinishesOnOldPath` (Task 7).

## File structure

- Create `Sources/IronroadCore/RecoveryEnergySnapshot.swift` — upload and receipt payloads, `RecoveryEnergyRollForward`.
- Modify `Sources/IronroadCore/RecoveryEnergy.swift` — `RecoveryEnergyLedger.replay(_:rules:startingBalance:)`.
- Modify `Sources/IronroadCore/RecoveryEnergyXP.swift` — `RecoveryEnergyXPEvidenceSource`, `RecoveryEnergyCheckPayload`, optional `evidenceSource` and `energyChecks` on `RecoveryEnergyXPOutcomePayload`.
- Modify `Sources/IronroadCore/WorkoutSync.swift` — optional `workoutXPFinalizationPolicy`.
- Modify `Sources/IronroadPersistence/Database.swift` — v69, v70, v71.
- Create `Sources/IronroadPersistence/SQLiteRecoveryEnergySnapshotStore.swift`, `Sources/IronroadPersistence/SQLiteRecoveryEnergyCheck.swift`.
- Modify `Sources/IronroadPersistence/SQLiteStores.swift` (`commitScore`), `SQLiteRecoveryEnergyXPStore.swift`, `SQLiteRecoveryEnergyWorkoutDebitStore.swift`, `SQLiteWorkoutHistoryStore.swift`, `SQLiteSkillLedgerStore.swift`, `SQLiteActivityReceipts.swift`, `SQLiteJourneyStore.swift`, `SQLiteMonitoringStore.swift`, `SQLiteStoreSet.swift`.
- Modify `Sources/IronroadServer/Stores.swift`, `WebhookRouter.swift`, `ServerConfiguration.swift`, `ServerComposition.swift`, `Monitoring.swift`; create `Sources/IronroadServer/RecoveryEnergyCheckService.swift`.
- Modify both entrypoints `Sources/ironroad-server/Entrypoint.swift`, `Sources/ironroad-qa-server/Entrypoint.swift` and `Sources/IronroadQA/QAServerConfiguration.swift` only where configuration is threaded.
- Modify `Apps/Shared/SkillsAPIClient.swift`, `Apps/Shared/RecoveryEnergyPresentation.swift`, `Apps/iOS/RecoveryEnergyStore.swift`, `Apps/iOS/RecoveryEnergyPersistence.swift`, `Apps/iOS/PhoneWorkoutRefreshCoordinator.swift`, `Apps/iOS/PhoneRootScreen.swift`, `Apps/iOS/PhoneHomeScreen.swift`, `Apps/iOS/PhoneEnergyCard.swift`, `Apps/iOS/PhoneEnergyDetailScreen.swift`, `Apps/iOS/PhoneAdventureLogScreen.swift`, `Apps/iOS/PhoneSkillDetailScreen.swift`.
- Modify `scripts/snapshot_rehearsal.py`, `fly.toml`, `docs/operations/production-runbook.md`, `docs/product/2026-09-02-energy-and-sleep-recovery.md`, `Apps/Shared/releases.json`, `HANDOVER.md`.
- Tests named in each task.

---

### Task 1: Hold the switch until the last slice (slice 0)

**Files:**
- Modify: `fly.toml`, `docs/operations/production-runbook.md`, `Sources/IronroadPersistence/SQLiteActivityCorrection.swift`, `Sources/IronroadPersistence/SQLiteActivityReceipts.swift`, `Tests/IronroadPersistenceTests/ActivityIngestIntegrationTests.swift`, `Tests/IronroadServerTests/ActivityCorrectionTests.swift` (all by revert)

**Tests to write first:** none; this restores master's behaviour. `ServerConfigurationTests` and the activity tests already pin it.

**Acceptance:** this branch's `fly.toml` reads `immediateNeutral` as master's does; the branch is rebased on master (which carries #318); the spec and this plan are the only additions.

- [ ] **Step 1:** `git revert --no-edit e7d0e95d` on this branch. Keep the commit message's reason line: "Held until the cached-Energy work ships (plan Task 14)."
- [ ] **Step 2:** `git fetch origin && git rebase origin/master`; resolve only roadmap-page conflicts, by re-running the roadmap build.
- [ ] **Step 3:** `./scripts/test.sh --scratch-path $S/spm --filter "ActivityCorrection|ActivityIngestIntegration|ServerConfiguration"` passes with a non-zero test count.
- [ ] **Step 4:** Mark PR #336 ready only for the spec and plan; merge per the global rules.

### Task 2: The server reports its live policy on `/sync` (slice 1)

**Files:**
- Modify: `Sources/IronroadCore/WorkoutSync.swift:5-63`, `Sources/IronroadServer/WebhookRouter.swift:217-236` and the router initialiser, `Sources/IronroadServer/ServerComposition.swift` (pass `configuration.workoutXPFinalizationPolicy`)
- Test: `Tests/IronroadCoreTests/WorkoutSyncPayloadTests.swift` (create if absent), `Tests/IronroadServerTests/WorkoutSyncRouteTests.swift` (or the existing sync route suite)

**Interfaces:**

```swift
public struct WorkoutSyncPayload {
    /// The server's configured finalisation policy, raw. A plain string so a
    /// future value never stops an older build decoding the payload.
    public let workoutXPFinalizationPolicy: String?
    public var liveWorkoutXPFinalizationPolicy: WorkoutXPFinalizationPolicy? { get } // nil when absent or unknown
    public func withLivePolicy(_ policy: WorkoutXPFinalizationPolicy) -> Self
}
```

- [ ] **Step 1: Write the failing tests.** `syncCarriesLivePolicyWhenImportConfigured`, `syncCarriesLivePolicyWhenImportUnconfigured` (route under each policy), `payloadWithoutPolicyDecodes` (a stored JSON body from before the field), `unknownPolicyDecodesAsNil` (`"workoutXPFinalizationPolicy": "somethingNew"`).
- [ ] **Step 2:** Run them; they fail for the right reason.
- [ ] **Step 3:** Add the field with a defaulted initialiser parameter; set it in the route for both branches; thread the policy into the router.
- [ ] **Step 4:** Tests pass; run the whole server and core suites once.
- [ ] **Step 5:** Commit `sync: report the server's live Energy XP policy`.

**Acceptance:** every `/sync` answer names the configured policy; payloads without it still decode.

### Task 3: The Energy card follows the live policy (slice 1)

**Files:**
- Modify: master `Apps/Shared/RecoveryEnergyPresentation.swift:314-335` (`EnergyExplainer`), `Apps/iOS/PhoneHomeScreen.swift:324-326`, `Apps/iOS/PhoneEnergyCard.swift`, `Apps/iOS/PhoneEnergyDetailScreen.swift`, `Apps/iOS/PhoneRootScreen.swift` (hand the sync view model to Home if it is not already reachable)
- Test: `AppsTests/Shared/EnergyForecastTests.swift`

**Interfaces:**

```swift
enum EnergyExplainer {
    /// The live policy wins; the newest saved policy is the fallback.
    static func effectivePolicy(live: WorkoutXPFinalizationPolicy?,
                                workouts: [WorkoutSummaryPayload]) -> WorkoutXPFinalizationPolicy?
}
```

- [ ] **Step 1: Write the failing tests.** `livePolicyOnBeatsSavedNeutral` (live `energyEvidence`, newest saved `immediateNeutral`, Energy 8 → "EXHAUSTED · 0.25× XP"), `livePolicyOffBeatsSavedEvidence` (the rollback case → "NEXT WORKOUT · FULL XP" and the switched-off explainer), `absentLivePolicyFallsBackToSaved`, `unknownLivePolicyFallsBackToSaved`, `noWriteKeyUnderEvidenceSaysFullXPForNow`.
- [ ] **Step 2:** Run; they fail.
- [ ] **Step 3:** Implement `effectivePolicy`; Home reads `workoutCoordinator.syncStatus.snapshot?.liveWorkoutXPFinalizationPolicy` (the cached payload counts); card and detail take the result. Add the copy case "FULL XP FOR NOW" with "Connect fully in Settings → Connection to use Energy." to the presentation, registered where the other Energy strings are.
- [ ] **Step 4:** Tests pass; `IronroadTests` builds.
- [ ] **Step 5:** Commit `energy card: follow the server's live policy`.

**Acceptance:** the spec's three-case test ("present and on", "present and off", "absent") passes; the slice ships with no visible change in production.

### Task 4: Snapshot payload and roll-forward in IronroadCore (slice 2)

**Files:**
- Create: `Sources/IronroadCore/RecoveryEnergySnapshot.swift`
- Modify: `Sources/IronroadCore/RecoveryEnergy.swift:562-595` (`replay`)
- Test: `Tests/IronroadCoreTests/RecoveryEnergySnapshotTests.swift`, `Tests/IronroadCoreTests/RecoveryEnergyRollForwardTests.swift`

**Interfaces:**

```swift
public struct RecoveryEnergySnapshotUploadPayload: Codable, Sendable, Equatable { /* nine fields, spec "The upload contract" */ }
public struct RecoveryEnergySnapshotReceiptPayload: Codable, Sendable, Equatable { /* spec */ }

public extension RecoveryEnergyLedger {
    static func replay(_ events: [RecoveryEnergyEvent], rules: RecoveryEnergyRules = .default,
                       startingBalance: Int) throws -> RecoveryEnergySnapshot
}

public enum RecoveryEnergyRollForward {
    public struct Snapshot: Sendable, Equatable { balance: Int; asOf: Date; workoutCursor: Int64; passiveAnchor: Date }
    public struct Debit: Sendable, Equatable { sequence: Int64; workoutID: String; occurredAt: Date; cost: Int }
    /// The balance immediately before `workoutStartedAt`, never counting sleep.
    public static func balance(from snapshot: Snapshot, debits: [Debit], excludingWorkoutID: String,
                               workoutStartedAt: Date, rules: RecoveryEnergyRules = .default) throws -> Int
}
```

- [ ] **Step 1: Write the failing tests.**
  - `startingBalanceDefaultMatchesExistingReplay` over the existing ledger fixtures.
  - `workedExampleOne` … `workedExampleFour` with the spec's exact inputs and outputs (44, 91, 22, 43).
  - `snapshotAtWorkoutStartIsUnusable`: select only `asOf < workoutStartedAt`, including an exact passive-tick boundary.
  - `ticksAreStrictlyBetweenAsOfAndStart` (a tick exactly at `asOf` and one exactly at the start are both excluded).
  - `debitBeforeAnchorIsIgnored`, `targetWorkoutIsExcluded`, `debitAfterStartIsIgnored`, `includedDebitIsNotCountedTwice` (sequence ≤ cursor).
  - `lateDebitBeforeAsOfIsAppliedAtAsOf`.
  - `estimateNeverExceedsFullReplay`: seeded random ledgers of workouts, passive ticks and sleep events; snapshot taken by replaying a prefix; assert `RecoveryEnergyRollForward.balance ≤ replayImmediatelyBeforeWorkout(...).balance` for 2,000 cases.
  - `uploadPayloadKeysArePinned`: encoded JSON keys equal exactly the nine names, plus round-trip through `APIJSONCoding`.
  - `uploadValidationRejects…` for bad schema, rules version, balance, anchor after `asOf`, non-UUID ID.
- [ ] **Step 2:** Run; they fail.
- [ ] **Step 3:** Implement. Build passive ticks with the same IDs and effective times `RecoveryEnergyCalculator.passiveEvents` uses, debits as `RecoveryEnergyWorkoutDebit.event`, then `replay(startingBalance:)`.
- [ ] **Step 4:** Tests pass. Commit `energy: snapshot payload and roll-forward`.

**Acceptance:** worked examples reproduce exactly; the lower-bound property holds across the random cases; nothing outside `IronroadCore` changes.

### Task 5: The server keeps a snapshot timeline (slice 2)

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (register `v69-energy-snapshots` after v68), `Sources/IronroadServer/Stores.swift` (protocol), `Sources/IronroadServer/WebhookRouter.swift` (route beside `:1406`), `Sources/IronroadPersistence/SQLiteStoreSet.swift`, `Sources/IronroadServer/ServerComposition.swift`
- Create: `Sources/IronroadPersistence/SQLiteRecoveryEnergySnapshotStore.swift`
- Test: `Tests/IronroadPersistenceTests/SQLiteRecoveryEnergySnapshotStoreTests.swift`, `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift`, `Tests/IronroadPersistenceTests/MigrationPortabilityTests.swift` (existing scan covers the new SQL), `Tests/IronroadServerTests/RecoveryEnergySnapshotRouteTests.swift`

**Interfaces:**

```swift
public enum RecoveryEnergySnapshotStoreResult: Sendable, Equatable {
    case stored(RecoveryEnergySnapshotReceiptPayload), duplicate(RecoveryEnergySnapshotReceiptPayload)
    case conflict, invalid(String)   // fixed reason for the log
}
public protocol RecoveryEnergySnapshotStore: Sendable {
    func store(_ payload: RecoveryEnergySnapshotUploadPayload, body: Data, receivedAt: Date,
               for user: UserID) async throws -> RecoveryEnergySnapshotStoreResult
}
```

- [ ] **Step 1: Write the failing tests.** Migration from a populated v68 database leaves every existing table byte-identical and adds the table and index; ledger includes `v69-energy-snapshots`. Store: `storesValidSnapshot`, `identicalRepeatIsDuplicate`, `acceptedRetryAfterFreshnessWindowReturnsOriginalReceipt`, `staleDifferentBodyStillConflicts`, `sameIDDifferentBodyConflicts`, `cursorAboveHighWaterIsInvalid`, `asOfTooFarAheadOrBehindIsInvalid`, `retentionKeepsNewestAndReferencedAndLastFourteenDays` (needs the outcome column from Task 7 later; until then assert newest + 14 days), `snapshotsAreUserScoped`. Route: write key accepted, read key `401`, no write key configured `503`, path/body ID mismatch `400`, body over 4 KiB `413`, conflict `409`, responses use RFC 3339 dates.
- [ ] **Step 2:** Run; they fail.
- [ ] **Step 3:** Implement the migration, store (one writer transaction: after structural validation, compare existing scoped ID/original bytes before relative freshness; duplicate returns original receipt without writes, mismatch conflicts; otherwise validate freshness, insert and prune) and route. Log "Energy snapshot stored" / "rejected" per the spec's table.
- [ ] **Step 4:** Tests pass. Run `./scripts/rehearse-sqlite-migrations.sh` against a disposable copy per its usage to prove v69 on Jammy SQLite.
- [ ] **Step 5:** Commit `energy: store the iPhone's Energy snapshots`.

**Acceptance:** the route is idempotent by snapshot ID, refuses the read key, and the migration is additive.

### Task 6: The iPhone uploads snapshots, and a new workout refreshes Energy (slice 2)

**Files:**
- Modify: `Apps/iOS/RecoveryEnergyStore.swift:182-222` (end of `performRefresh`), `Apps/iOS/RecoveryEnergyPersistence.swift:4-35` (optional `lastSnapshotUpload`), `Apps/Shared/SkillsAPIClient.swift` (`putRecoveryEnergySnapshot`), `Apps/iOS/PhoneWorkoutRefreshCoordinator.swift:111-140`, `Apps/iOS/PhoneRootScreen.swift` (wire the callback to `energyStore.refresh()`)
- Test: `AppsTests/iOS/PhoneEnergyLifecycleTests.swift`, `AppsTests/iOS/PhoneWorkoutRefreshCoordinatorTests.swift`, a new `AppsTests/Shared/RecoveryEnergySnapshotUploadPolicyTests.swift`

**Interfaces:**

```swift
struct RecoveryEnergySnapshotUploadPolicy {
    static func shouldUpload(last: LastSnapshotUpload?, storeInstanceID: String, revision: Int64,
                             now: Date, passiveIsDurable: Bool, hasWriteConfiguration: Bool) -> Bool
    static func payload(from document: RecoveryEnergyLocalDocument, balance: Int, asOf: Date,
                        snapshotID: String) -> RecoveryEnergySnapshotUploadPayload
}
// PhoneWorkoutRefreshCoordinator
var onNewWorkouts: (@MainActor (Set<String>) -> Void)?
```

- [ ] **Step 1: Write the failing tests.** Policy: uploads on a changed revision, after an hour unchanged, never without a write key, never when passive recovery failed. Payload built from a fixture document has exactly the nine fields with `passiveAnchor == activationAt` and `workoutCursor == document.workoutCursor`. Store: a `404` answer records nothing and the next refresh tries again; a success records `lastSnapshotUpload` durably; a document saved before this field decodes. Coordinator: `newWorkoutTriggersEnergyRefreshOnce` (two polls showing the same new ID call the callback once), `firstLoadDoesNotTrigger` (the IDs present on the first read are a baseline).
- [ ] **Step 2:** Run; they fail.
- [ ] **Step 3:** Implement. The upload happens after `publishCurrentDocument` in the same pass, uses `APIJSONCoding`, and never blocks or fails the refresh.
- [ ] **Step 4:** Tests pass. On the simulator against the QA server built from Task 5, open the app and confirm one snapshot row per refresh with `ironroad-qa` or a read of the QA database.
- [ ] **Step 5:** Commit `iPhone: upload an Energy snapshot each refresh`.

**Acceptance:** snapshots reach the server on launch, return to the front, pull-to-refresh, a HealthKit wake and a new workout; the server deploy precedes this build's TestFlight upload.

### Task 7: Score at once from the cached reading (slice 3)

Binding numerical ruling: sidecar adjustments carry finite immutable `after_amount` and explicit scoped per-key `revision`. Exact canonical comparison detects no-ops; deterministic compensated summation computes changed-key residuals. Permit invisible zero checkpoints, transactional revision allocation and immutable operation/key idempotency. Test cancellation, tiny changes, reopening, rollback and isolation.

**Binding amendment:** [Energy history accounting](../specs/2026-10-05-energy-history-accounting.md); its accounting and floor rules govern this task.

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (`v70-energy-cached-scoring`), `Sources/IronroadPersistence/SQLiteStores.swift:643-943`, `Sources/IronroadPersistence/SQLiteRecoveryEnergyXPStore.swift` (new `finalizeFromCachedEnergy`, `readRecoveryEnergyXPOutcome` reads `evidence_source`), `Sources/IronroadPersistence/SQLiteRecoveryEnergyWorkoutDebitStore.swift:167-213` (set `check_closes_at`), `Sources/IronroadPersistence/SQLiteRecoveryEnergySnapshotStore.swift` (retention keeps referenced rows)
- Create: `Sources/IronroadPersistence/SQLiteEnergyHistoryAccounting.swift`; modify `SQLiteProjectionStore.swift`, `SQLiteProjectedDecay.swift`, `SQLiteSkillDecayStore.swift` and activity publication/settlement stores for the narrow hooks.
- Test: `Tests/IronroadPersistenceTests/SQLiteCachedEnergyScoringTests.swift`, `Tests/IronroadPersistenceTests/SQLiteImmediateWorkoutOutcomeTests.swift`, `MigrationLedgerTests`

**Interfaces:**

```swift
func finalizeFromCachedEnergy(workoutID: String, startedAt: Date?, finalizedAt: Date,
                              for user: UserID, in db: Database) throws -> CachedEnergyEstimate
struct CachedEnergyEstimate: Equatable { let tier: RecoveryEnergyXPTier?; let snapshotRow: Int64?;
                                         let snapshotAge: TimeInterval?; let ticks: Int; let debits: Int }
func shadowEstimate(workoutID: String, startedAt: Date?, at: Date, for user: UserID,
                    in db: Database) throws -> CachedEnergyEstimate   // reads only
// Internal scoped helpers; identities and amounts follow the binding amendment.
func readEnergyHistoryContributions(in db: Database, for user: UserID) throws -> EnergyHistoryContributions
func captureInitialEnergyHistory(source: EnergyHistorySource, in db: Database, for user: UserID) throws
func reconcileProtectedEnergyHistory(operation: EnergyHistoryOperation, in db: Database, for user: UserID) throws
// Operation owners: projection(runID), award(stableAwardKey), legacyDecay(operationUUID),
// or check-owned suppression. Initial capture runs after final nested replay/publication.
```

- [ ] **Step 1: Write the failing tests.**
  - Migration: v70 from populated v69 adds the ten named outcome columns, NULL on existing rows, and the three empty history sidecar tables. No legacy backfill; direct award/decay adjustments with nullable run references insert before v71 exists.
  - `cachedScoreIsTerminalBeforeReturn`: under `energyEvidence` with a snapshot, the row is `applied` with the rolled-forward balance and tier, `evidence_source = 'cachedSnapshot'`, `check_closes_at = start + 604800`; result, receipt and loot exist; nothing is `pending`.
  - `cachedScoreUsesWorkedExampleThree`: Low Energy, receipt awards 0.75 of the bench fixture.
  - `noSnapshotScoresProvisionally`: `neutralUnavailable`, `evidence_source = 'none'`.
  - `noStartTimeScoresProvisionallyWithNoCheckWindow`.
  - `cachedScoreFailpointsRollBackEverything`: every `SQLiteInitialScoreInjectedFailure` and terminal-outcome failpoint rolls back award, history, debit, outcome, bests, drops, receipt and deliveries; retry succeeds once.
  - `immediateNeutralWritesShadowOnly`: the outcome row is unchanged from today's neutral shape; the shadow estimate is returned to the caller for logging.
  - `legacyPendingRowFinishesOnOldPath`: a v68-era pending `energyEvidence` row keeps its deadline, accepts a first attestation as today, and times out neutral as today.
  - `retentionKeepsSnapshotsNamedByOutcomes`.
  - `initialHistoryCapturesFinalNestedReplay`, `laterActivityPublicationCapturesOnce`, `protectedClampReconcilesDirectLampAndGrant`, `fallbackDecayReconcilesProtectedHistory`, `directAwardThenReplayTelescopesOnce`: original bonus/activity/set/Move Point amounts, mutation coverage and account isolation. Include origin/adjustment writes in every score rollback assertion.
- [ ] **Step 2:** Run; they fail.
- [ ] **Step 3:** Implement: deadline equals commit time for both policies; call `finalizeFromCachedEnergy` where `finalizeNeutralUnavailable` is called today under `immediateNeutral` (`:804-808`, `:925-929`); under `immediateNeutral` call `shadowEstimate` and log it. Capture original history after the final nested replay/finalization, before commit. Implement protected-history reconciliation at replay completion, projected/fallback decay and complete writeAward, plus final new activity publication capture. Log "scored from cached Energy" or "scored provisionally".
- [ ] **Step 4:** Tests pass; whole persistence suite green; migration rehearsal on a disposable copy.
- [ ] **Step 5:** Commit `workouts: score from the cached Energy reading under energyEvidence`.

**Acceptance:** under `energyEvidence` no new workout ever waits; under `immediateNeutral` behaviour is byte-identical apart from a log line. (Q1 overruled → change the tier rule here only.)

### Task 8: Receipt and history wording for estimated and provisional tiers (slice 3)

**Files:**
- Modify: `Sources/IronroadCore/RecoveryEnergyXP.swift:511-584` (optional `evidenceSource`), master `Apps/Shared/RecoveryEnergyPresentation.swift:95-148`, `Apps/iOS/PhoneAdventureLogScreen.swift` (`PhoneWorkoutXPContext`)
- Test: `Tests/IronroadCoreTests/RecoveryEnergyXPTests.swift`, `AppsTests/iOS/PhoneWorkoutHistoryPolicyTests.swift`

- [ ] **Step 1: Write the failing tests.** `outcomePayloadDecodesWithoutNewFields` (a stored body from today); `evidenceSourceRoundTrips`; presentation for cached applied ("Started at about 22/100 Energy · 452 → 339 XP. Checked next time you open Ironroad."), provisional ("FULL XP FOR NOW" and its explanation), and legacy (unchanged copy). Every new string passes `DisplayCopyPolicy`.
- [ ] **Step 2:** Run; they fail.
- [ ] **Step 3:** Implement; the server sets the field from `evidence_source`.
- [ ] **Step 4:** Tests pass. Commit `outcomes: say when an Energy tier is estimated or provisional`.

**Acceptance:** older builds decode every payload; new builds say "about" for an estimate and "for now" for provisional.

### Task 9: The rehearsal runs what ships; the QA rig proves 30 seconds (slice 3)

**Rollout attribution:** add existing user/workout identifiers to cached, provisional and neutral shadow log lines, including unavailable estimates, so distinct owner workouts can be correlated with committed scoring. Do not log raw Health data or credentials, and preserve non-blocking shadow failures. This narrow observability change belongs to this gate; pin metadata with a focused log-capture test where supported.

**Files:**
- Modify: master `scripts/snapshot_rehearsal.py:1837` and its tests under `scripts/tests`, `docs/operations/qa-rig.md`
- Test: the release-tooling Python suite (`python3 -m unittest discover -s scripts/tests`), focused scoring/log tests and the cached receipt scenario in `Tests/iOSUITests`. The character/world/art suite in `scripts/test-python.sh` does not cover release tooling.

- [ ] **Step 1: Write the failing test.** `rehearsalPolicyComesFromFlyToml`: with a temporary `fly.toml` setting `energyEvidence`, the generated env file carries it; with `immediateNeutral`, that. Also `rehearsalDisablesEnergyCheckSweep` (`ENERGY_CHECK_INTERVAL_SECONDS=0`, for Task 11).
- [ ] **Step 2:** Run; it fails.
- [ ] **Step 3:** Read `[env]` from `fly.toml` with `tomllib` (stdlib) and copy `WORKOUT_XP_FINALIZATION_POLICY`; add the sweep interval. Print the policy in the rehearsal summary, and print the count of `pending` outcome rows from the rehearsal copy.
- [ ] **Step 4:** QA rig: run the QA server under `energyEvidence`, open the app on the simulator, upload a snapshot by opening the app, send a workout with `ironroad-qa send`, and record the time from send to the receipt showing a tier (must be under 30 seconds). Record the steps in `docs/operations/qa-rig.md`.
- [ ] **Step 5:** Commit `rehearsal: use the policy fly.toml will deploy`.

**Acceptance:** the brief's "the rehearsal runs under `energyEvidence`" holds automatically once `fly.toml` says so; the 30-second QA proof is recorded.

**Slice 3 release gate:** after the deploy, five real workouts in production with shadow lines, at least four with a snapshot under 24 hours old. Read with `fly logs -a ironroad --no-tail`.

### Task 10: Energy checks from the phone's attestation, with the level floor (slice 4)

Every check adjustment must store actual final canonical `after_amount` and next scoped revision, including a zero checkpoint when canonical movement requires it. Preserve true after-before check deltas and check-owned replay suppression. Pin check-followed-by-ordinary no-op silence.

**Binding amendment:** [Energy history accounting](../specs/2026-10-05-energy-history-accounting.md); its accounting and floor rules govern this task.

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (`v71-energy-checks`), `Sources/IronroadPersistence/SQLiteRecoveryEnergyXPStore.swift:79-331` (`pendingChallenges`, `apply`), `Sources/IronroadServer/ServerConfiguration.swift` (`ENERGY_CHECKS_ENABLED`, default true), `Sources/IronroadPersistence/SQLiteStoreSet.swift`
- Create: `Sources/IronroadPersistence/SQLiteRecoveryEnergyCheck.swift` (`applyEnergyCheck`, the floor). Modify `Sources/IronroadCore/Projection.swift` and grant reconstruction for a default-false `GrantedXPEntry.isEnergyFloor`, authenticated by scoped ownership; all legacy comparison pairs retain their order.
- Modify: `docs/product/2026-09-02-energy-and-sleep-recovery.md` (amend the two neutral sentences and invariant 7 for the cached path; subject to Q2)
- Test: `Tests/IronroadPersistenceTests/SQLiteEnergyCheckTests.swift`, `Tests/IronroadServerTests/RecoveryEnergyXPRouteTests.swift`, `ServerConfigurationTests`, `MigrationLedgerTests`

**Interfaces:**

```swift
enum EnergyCheckSource: String { case phoneAttestation, serverReestimate }
struct EnergyCheckEvidence { balance: Int; source: EnergyCheckSource; snapshotRow: Int64?;
                             attestation: RecoveryEnergyXPAttestationPayload? }
@discardableResult
func applyEnergyCheck(workoutID: String, evidence: EnergyCheckEvidence, at now: Date, for user: UserID,
                      in db: Database, bodyMassResolver: ProjectionBodyMassResolver) throws -> EnergyCheckResult
enum EnergyCheckResult: Equatable { case confirmed, changed(checkID: Int64, flooredSkills: [Skill]), notOpen }
// GrantedXPEntry adds isEnergyFloor: Bool = false. Only scoped check ownership sets it.
// Check context suppresses ordinary reconciliation and carries pending-floor ownership.
// Final check net is the immutable full-vector delta, not a multiplier-only formula.
```

- [ ] **Step 1: Write the failing tests.**
  - `openWorkoutsAppearAsChallenges` with `deadlineAt == check_closes_at`; `immediateNeutralAndLegacyRowsNeverAppear`; `closedAndDisabledRowsNeverAppear`.
  - `sameTierAttestationConfirms` (check row `changed = 0`, `check_confirmed_at` set, totals unchanged).
  - `upwardCheckWorkedExampleThree` (+113.08 XP at Normal, scored columns hold Low Energy).
  - `cappedCheckKeepsEveryShownLevel`: the spec's floor table to the cent (Chest −186.10 with +68.98 credit; Triceps −24.23 with +59.94), levels 10 and 5 unchanged, credit is a granted award `energy-floor:<id>`.
  - `cappedCheckCoversKnockOnOnLaterWorkout`: a later workout whose muscle-memory bonus shrinks after the replay still leaves no level below what was shown.
  - `provisionalWorkoutCanBeCheckedDown` (Q2 default).
  - `closedOrConfirmedCheckIsInert` and `disabledChecksAreInert`: answer the current outcome, write nothing.
  - `exactRepeatIsDuplicate`, `staleCursorIs412`, `wrongUserIsNotFound`, `recoveryUnavailableKeepsOpen`.
  - `legacyAttestationBodyAppliesAsCheck`: a body captured from today's app.
  - `checkFailureRollsBackEverything`: an injected failure after the replay leaves the row, check log and totals as before.
  - `ledgerAppendOnly`: initial scored shape/origins and committed check/adjustment rows never change.
  - `negativeRawTotalGetsFullFloorCredit`, `floorAtGraceAndMidnightKeepsNoOpReplayStable`, `floorRankPreservesLegacyOrdering`, `floorOwnershipIsUserScoped`, `floorDirectWriteIsOnlyOwnedByCheck`: no fabricated timestamps or extra direct-award adjustment. Bounded summed-total-precision retry preserves all levels.
  - `checkCapturesWholeAccountVectorBeforeMutation`: suffix bonus/P, Hevy activity, earlier decay day, deleted/new keys and floor-only skill are included; final check metadata is post-floor, while the replay receipt remains uncapped.
- [ ] **Step 2:** Run; they fail.
- [ ] **Step 3:** Implement the migration, the binding amendment's transaction (capture contributions/display before multiplier mutation; current replay with reason `energyFinalized` and a UUID operation key; raw-total floor at genuine checkedAt with scoped tie rank; insert complete immutable check and full signed deltas), the challenge query and the `apply` branch. Log "Energy check applied".
- [ ] **Step 4:** Tests pass; whole persistence and server suites green; migration rehearsal on a disposable copy.
- [ ] **Step 5:** Commit `energy: Energy checks with the level floor`.

**Acceptance:** every transition in the spec's "Trigger 1" list behaves as written; no level shown before a check is ever lower after it.

### Task 11: The server re-estimate sweep (slice 4)

**Files:**
- Create: `Sources/IronroadServer/RecoveryEnergyCheckService.swift`
- Modify: `Sources/IronroadServer/Stores.swift` (`RecoveryEnergyCheckSweepStore`), `Sources/IronroadPersistence/SQLiteRecoveryEnergyCheck.swift` (`reestimateOpen(at:limit:)`), `Sources/IronroadServer/ServerConfiguration.swift` (`ENERGY_CHECK_INTERVAL_SECONDS`, default 300, `0` disables), `Sources/IronroadServer/ServerComposition.swift:301` and `:432` (add beside the timeout service), QA configuration passthrough
- Test: `Tests/IronroadServerTests/RecoveryEnergyCheckServiceTests.swift`, `Tests/IronroadPersistenceTests/SQLiteEnergyReestimateTests.swift`

- [ ] **Step 1: Write the failing tests.** Service (injected clock and sleep, as `RecoveryEnergyXPTimeoutServiceTests`): first pass at start, cadence, multi-page drain, non-progressing batch error, survives a store error, interval `0` never runs. Store: `lateDebitLowersLaterEstimate` (out-of-order webhook), `newerSnapshotBeforeStartReestimates`, `unchangedInputsWriteNothing`, `confirmedRowsAreSkipped`, `sweepIsUserScopedPerRow`, `oneFailingRowDoesNotBlockOthers`.
- [ ] **Step 2:** Run; they fail.
- [ ] **Step 3:** Implement; each workout in its own transaction; records new `energy_snapshot_row` and `estimate_debit_high_water` whether or not the tier changes.
- [ ] **Step 4:** Tests pass. Commit `energy: re-estimate open workouts when their inputs change`.

**Acceptance:** a late debit corrects a later workout within one sweep; the sweep can be switched off from configuration.

### Task 12: Energy-check lines in the Adventure Log and skill history (slice 4)

Filter precision-only zero checkpoint rows and zero-net ordinary adjustment groups before counts, LIMIT and hasMore. Keep a genuine changed Energy-check entry even when its level-floor offset makes net XP zero; suppress unchanged confirmations. Use the immutable changed-check header to distinguish these cases, with per-skill entries only for affected skills. Immutable after_amount/revision are precision evidence, never visible XP or progression input.

**Binding amendment:** [Energy history accounting](../specs/2026-10-05-energy-history-accounting.md); its accounting and floor rules govern this task.

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteRecoveryEnergyXPStore.swift:618-642` (read immutable scored shape and stored check adjustments), `Sources/IronroadPersistence/SQLiteWorkoutHistoryStore.swift:575`, `:627`, `:705`, `Sources/IronroadPersistence/SQLiteSkillLedgerStore.swift:311`, `:357`, `Sources/IronroadPersistence/SQLiteActivityReceipts.swift:41`, `Sources/IronroadPersistence/SQLiteJourneyStore.swift:444`, `Sources/IronroadCore/RecoveryEnergyXP.swift` (`RecoveryEnergyCheckPayload`, `energyChecks`), `Sources/IronroadCore/SkillLedgerPayload.swift` (`SkillLedgerEntryKind.energyCheck = "energy_check"`), `Apps/iOS/PhoneAdventureLogScreen.swift`, `Apps/iOS/PhoneSkillDetailScreen.swift` (label, sign and colour for the new kind)
- Test: `Tests/IronroadPersistenceTests/SQLiteEnergyCheckHistoryTests.swift`, `AppsTests/iOS/PhoneWorkoutHistoryPolicyTests.swift`, a skill-detail presentation test

**Interfaces:**

```swift
public struct RecoveryEnergyCheckPayload: Codable, Sendable, Equatable {
    public let checkedAt: Date
    public let source: String            // phoneAttestation | serverReestimate
    public let fromTier: RecoveryEnergyXPTier?   // nil when provisional
    public let toTier: RecoveryEnergyXPTier
    public let toBalance: Int
    public let xpChange: Double          // net, signed, floor credit included
    public let levelKept: Bool
}
```

- [ ] **Step 1: Write the failing tests.** `workoutLineKeepsScoredXPAfterCheck`; `checkLineShowsNetChange` for up, capped and confirmation (a confirmation shows no line); `ledgerRowsSumToTotalsAfterCappedCheck` (sum of every skill-history row equals `SkillTotals.total` for all skills, including bonus, activity, decay, clamp and causal suffix effects); `floorAwardIsFoldedIntoCheckLine` (no separate granted row); `movePointsKeepInitialAwardedAmounts`; `progressionReadsFollowCurrentMultiplier` (totals, decay, Kinetics); phone: "Energy check · started at 48, not about 22 · +113 XP" and "Energy check · started at 7, not about 44 · −186 XP · level kept" render with the right sign and colour.
- [ ] **Step 2:** Run; they fail.
- [ ] **Step 3:** Implement the binding amendment's frozen-origin/stored-adjustment readers. Aggregate check XP from immutable deltas, never current workout rows. Include original bonus and later ordinary-operation adjustments; suppress live protected sources and floor grants before logical-group pagination/counting. Preserve removed-source evidence and live activity questions separately.
- [ ] **Step 4:** Tests pass. Commit `history: show Energy checks as their own lines`.

**Required additional proof:** `historySurvivesHevyEditAndDelete`, `activityPublicationThenSeparationKeepsOneOrigin`, `historyReconcilesAfterWeighInRescoreAndBothDecayPaths`, `protectedClampAfterDirectGrant`, `mixedSignedHistoryPaginationCountsBeforeExpansion`, `oldCheckBytesSurviveLaterReplay`. Drain every page with decay included and assert complete history equals current totals; include current source keys that have disappeared.

**Reader interface clarification (5 October):** The existing ledger only exposes the first 100 logical groups. Add optional scoped `after`/`nextCursor` continuation through the store, route, payload, client and load-more presentation, with nil defaults for existing callers. Validate user, skill and decay-mode scope. Filter and group before seeking/limiting; test real multi-page traversal, not an enlarged test-only limit.

Protected skill entries select an explicit frozen-original mode on the existing workout-detail read, with optional history source identity. It returns original coordinates after edits or deletion; deleted evidence offers no live edit action. Default live reads, main-list deletion eligibility and activity questions/revisions remain separate. Historical readers must not replace current-state helpers used by scoring, capture or replay.

Add optional check identity, fromBalance and provisional provenance from the immutable header, plus optional original bonus/history fields where needed. The owner workout shows the complete stored check net once; each skill shows its own scoped delta. Cached-history accounts also show unprotected current muscle-memory bonus so complete totals reconcile. These are backward-compatible reader/presentation extensions, with no new accounting schema.

**Acceptance:** original protected workout amounts never change; each check and later mutation has its own dated line; complete history sums agree with totals. (Q4 overruled → add the notice here, after every tester's build has this task.)

### Task 13: Logs, health-report signals and runbook (slice 4)

**Files:**
- Modify: `Sources/IronroadServer/Monitoring.swift:8-18` and thresholds, `Sources/IronroadPersistence/SQLiteMonitoringStore.swift`, `docs/operations/production-runbook.md` (§7 rollback levers, §9 monitoring, the Energy section at `:640-663`), `HANDOVER.md`
- Test: `Tests/IronroadServerTests/MonitoringEvaluatorTests.swift`, `Tests/IronroadServerTests/MonitoringRouteTests.swift`

- [ ] **Step 1: Write the failing tests.** `energySnapshotStale` ok/warn/critical at the spec's thresholds, ok when no workout was scored in 72 hours; `energyProvisionalScores` ok/warn/critical; the report's worst-signal rule still holds.
- [ ] **Step 2:** Run; they fail.
- [ ] **Step 3:** Implement. Runbook: what each signal means and what to do; the three rollback levers; the log lines to alert on ("Could not run Energy checks"); how to read the shadow lines. HANDOVER: one paragraph for the next agent.
- [ ] **Step 4:** Tests pass. Commit `monitoring: Energy snapshot and provisional-score signals`.

**Acceptance:** the external monitor would warn if snapshots stop arriving or workouts start scoring provisionally.

**Slice 4 release gate:** on dev, one full cycle proven: a workout scored from a snapshot, an upward phone check, a capped downward check (forced in the QA rig by seeding a lower attestation), and the sweep correcting an out-of-order workout. The slice 4 iPhone build is on Ollie's phone.

### Task 14: Switch on (slice 5)

**Files:**
- Modify: `fly.toml` (`WORKOUT_XP_FINALIZATION_POLICY = "energyEvidence"`, comment naming this plan and both rollback levers), `Apps/Shared/releases.json`, `docs/operations/production-runbook.md`, `docs/roadmap/tech-tree.json` via `claim.py`
- Test: `./scripts/test.sh` (releases.json validation), the rehearsal

- [ ] **Step 1:** Confirm, read-only, that production has no `pending` outcome rows (`/health/report` `overdueEnergy` is ok; the rehearsal prints the count) and that snapshots have been arriving for at least a day (`energySnapshotStale` ok).
- [ ] **Step 2:** Edit `fly.toml`. Add "Your Energy now raises or lowers the XP each workout earns, straight away." to the entry dated on the deploy day (London date), creating it at the top if needed, with `"label": "Server vN"`.
- [ ] **Step 3:** `./scripts/test.sh --scratch-path $S/spm` passes; merge.
- [ ] **Step 4:** The authorised controller runs `python3 scripts/snapshot_rehearsal.py all --preapprove-rehearsal` and then the printed `fly deploy -a ironroad --image … --only-machines …` from the repo root. The rehearsal summary must say `energyEvidence`.
- [ ] **Step 5:** Confirm with `fly config show -a ironroad` (`env` shows `energyEvidence`), the first real workout's receipt showing a tier, `fly logs` showing "scored from cached Energy", and the Home card agreeing.
- [ ] **Step 6:** Tear down per `claim.py <node> --teardown`, then `python3 tools/roadmap/claim.py en-multiplier-on --release live --evidence docs/operations/production-runbook.md`, push the roadmap to master and republish the preview.

**Acceptance:** the multiplier is live in production, levels never wait, and the card, receipt and logs agree on the first real workout.

## Acceptance criteria

- With the app open, a new Hevy workout in the QA rig shows its tier within 30 seconds; a test proves the poll triggers an Energy refresh (Tasks 6, 9).
- Under `energyEvidence` no new workout row is ever `pending` (Task 7).
- A capped check leaves every level shown before it, to the spec's figures (Task 10).
- The card follows the live policy in all three cases (Task 3).
- The rehearsal runs the policy in `fly.toml` (Task 9).
- The first real workout after the switch shows its tier and the card agrees (Task 14).

## Self-review record

- Every spec section maps to a task: data model (5, 7, 10), upload contract (4–6), roll-forward (4, 7), scoring change (7–8), reconciliation (10–12), live policy (2–3), pending migration (7), rollback (10, 13, 14), observability (7, 10, 13), tests (each task), release sequence (global constraints, gates), risks (spec only).
- The switch is the last task, and every earlier slice is inert under `immediateNeutral` in production: Task 7 writes only a log line under that policy, and Tasks 10–12 find no open rows.
- The order of deploys that matters: Task 5's server before Task 6's app build; the slice 4 app build on the phone before Task 14.
