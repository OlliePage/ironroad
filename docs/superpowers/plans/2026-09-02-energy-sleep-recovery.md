# [Size L] Energy and Sleep Recovery — Implementation Plan

> **For agentic workers:** implement in task order using test-driven slices. Mark a checkbox only after its named proof passes. Preserve unrelated dirty-worktree changes and do not hand-edit generated Xcode project structure.

**Date:** 2026-09-02

**Status:** Energy, sleep recovery, the same-night Deep-sleep top-up, and Energy-aware workout XP are implemented locally. Full regression/build gates are recorded below; signed physical-device acceptance and production deployment remain pending.

**Design authority:** `docs/superpowers/plans/2026-09-02-energy-sleep-recovery-design.md`

**Product authority:** `docs/product/2026-09-02-energy-and-sleep-recovery.md`

**Goal:** Integrate one auditable `0...100` Energy resource across server, iPhone, Apple Health, and Apple Watch without making sleep a skill, and finalise completed-workout XP from the exact authoritative pre-workout Energy tier without allowing missing evidence to become a penalty.

**Architecture:** The base-score transaction stores immutable scoring facts, a versioned workout debit, and a pending XP challenge. A cursor-complete authenticated feed delivers server facts and a high-water mark to an event-sourced, protected iPhone ledger. The phone adds deterministic passive and optional sleep restoration, including a same-night Deep top-up, and may return only a derived pre-workout balance through an iPhone-only authenticated route after reaching that mark. The server atomically revalidates the claimed cursor before mapping the balance to one terminal XP tier or neutral fallback. The phone renders authoritative Energy and publishes a bounded revisioned snapshot through the existing WatchConnectivity owner.

**Tech stack:** Swift 6, Hummingbird, GRDB, SwiftUI, HealthKit, WatchConnectivity, swift-testing, XcodeGen.

## Scope and execution wave

This is one cross-layer implementation wave with no external code dependency. It begins from repository `HEAD ed91796` plus the user's existing uncommitted skill-ledger and UI work. Those edits are out of scope and must remain intact.

Phase 1 and bounded Phase 2 ship together: Energy foundation, Apple Health sleep restoration, the Deep-sleep top-up, iPhone UI, in-app Watch UI, and two-phase Energy-aware workout XP. Phase 3 widgets, complications, charts, morning notifications, personal baselines, and animation are explicitly deferred.

## Binding constraints

- Read the product and technical design before editing.
- Never model sleep or its Deep top-up as `Skill`, `XPKind`, or a direct XP event. Energy modifies only a completed workout's immutable base XP through the explicit v1 terminal outcome.
- Preserve the existing base workout calculation byte-for-byte. Apply one server-derived rational multiplier uniformly only after the base trace exists.
- Put the debit and pending Energy-XP outcome inside the existing base-score transaction; no network call occurs there.
- Cursor by insertion sequence, replay by effective date.
- Persist a feed page and cursor atomically.
- A target debit alone never proves completeness: drain to a server-issued high-water mark and atomically reject finalisation if the server's current maximum debit sequence has advanced beyond the claimed cursor.
- Never send raw HealthKit data to the server or Watch and never log it.
- Send only a derived pre-workout balance plus bounded non-HealthKit version/freshness facts to the XP-finalisation route.
- Authenticate writes with a distinct iPhone-only `APP_WRITE_API_KEY`; never accept `READ_API_KEY` or the Hevy webhook secret for mutation, and never send the write key to Apple Watch.
- Missing, stale, unavailable, incomplete, pre-activation, or invalid-start evidence finalises at neutral `1.00x`, never Low Energy or Exhausted.
- Treat HealthKit observer delivery as a hint and read changes with an anchored query.
- Keep `ConnectionSettings` as the sole `WCSession.default.delegate`.
- Extract the supplied Classic boot and moon concept artwork into transparent,
  shared 1x/2x/3x assets; do not substitute code-drawn approximations.
- Edit `project.yml`, install/use XcodeGen, and regenerate `FitnessXP.xcodeproj`; do not manually add project references.
- Do not commit or discard unrelated working-tree changes.

## Canonical gates

```sh
swift test
xcodegen generate
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXP \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project FitnessXP.xcodeproj -scheme FitnessXPWatch \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
git diff --check
```

The simulator proves compilation and deterministic fixtures, not HealthKit background delivery. The final handoff must call out the signed physical-device verification still required.

## Task 1: Add the dependency-free Energy contract and fold

**Files:**

- Create: `Sources/FitnessXPCore/RecoveryEnergy.swift`
- Create: `Sources/FitnessXPCore/RecoveryEnergyPayloads.swift`
- Test: `Tests/FitnessXPCoreTests/RecoveryEnergyTests.swift`
- Test: `Tests/FitnessXPCoreTests/RecoveryEnergyPayloadTests.swift`

**Interfaces:**

```swift
public enum RecoveryEnergyBand: String, Codable, Sendable
public struct RecoveryEnergyRules: Sendable, Equatable
public struct RecoveryEnergyWorkoutDebit: Codable, Sendable, Equatable
public struct RecoveryEnergyEvent: Codable, Sendable, Equatable, Identifiable
public struct RecoveryEnergyLedgerEntry: Codable, Sendable, Equatable, Identifiable
public struct RecoveryEnergySnapshot: Codable, Sendable, Equatable
public enum RecoveryEnergyCalculator
public enum RecoveryEnergyLedger
public struct RecoveryEnergyWorkoutDebitPayload: Codable, Sendable, Equatable
public struct RecoveryEnergyWorkoutDebitPagePayload: Codable, Sendable, Equatable
```

- [x] Write failing tests for exact band edges, `0...100` clamps, requested versus applied deltas, spend-at-zero visibility, deterministic late ordering, exact duplicates, contradictory immutable duplicates, correctable sleep upsert, and replay through an intervening clamp.
- [x] Write failing formula fixtures for 20/60/90/180-minute workouts, invalid duration fallback, passive interval boundaries/clock rollback, the 7h42 + 18m sleep example, and the separate `90m` Deep `27 -> +3` top-up.
- [x] Implement the versioned rules, validation, formulas, fold, and Codable payloads without importing UI, HealthKit, Hummingbird, or GRDB.
- [x] Run `swift test --filter RecoveryEnergy` and then `swift test`.

## Task 2: Persist one debit inside every new score transaction

**Files:**

- Modify: `Sources/FitnessXPCore/WorkoutPayloads.swift`
- Modify: `Sources/FitnessXPServer/ScoringWorkoutProcessor.swift`
- Modify: `Sources/FitnessXPPersistence/Database.swift`
- Modify: `Sources/FitnessXPPersistence/SQLiteStores.swift`
- Create: `Sources/FitnessXPPersistence/SQLiteRecoveryEnergyWorkoutDebitStore.swift`
- Modify/Test: `Tests/FitnessXPPersistenceTests/DatabaseTests.swift`
- Modify/Test: `Tests/FitnessXPPersistenceTests/SQLiteStoresTests.swift`
- Modify/Test: `Tests/FitnessXPServerTests/ScoringWorkoutProcessorTests.swift`
- Modify/Test: `Tests/FitnessXPServerTests/ScoringPersistenceIntegrationTests.swift`

- [x] Write a failing additive-migration test for `v4-recovery-energy-workout-debits`, foreign key, unique workout, cost/version checks, and reopen persistence.
- [x] Add optional debit metadata to workout detail/history payloads so older encoded data still decodes. Do not infer a debit for legacy rows.
- [x] Compute formula-v1 cost from generic workout start/end metrics before commit.
- [x] Insert the debit immediately after workout history within the existing GRDB writer transaction.
- [x] Prove one debit for a normal and a zero-XP supported workout, one after retry/recovery, and none for a pre-migration legacy workout.
- [x] Inject a debit-write failure and prove XP, history, bests, and debit all roll back.
- [x] Re-run focused persistence/integration tests and `swift test`.

## Task 3: Expose the authenticated cursor-complete debit feed

**Files:**

- Modify: `Sources/FitnessXPServer/Stores.swift`
- Modify: `Sources/FitnessXPServer/WebhookRouter.swift`
- Modify: `Sources/fitness-xp-server/Entrypoint.swift`
- Modify: `Apps/Shared/SkillsAPIClient.swift`
- Test: `Tests/FitnessXPPersistenceTests/SQLiteRecoveryEnergyWorkoutDebitStoreTests.swift`
- Test: `Tests/FitnessXPServerTests/RecoveryEnergyRouteTests.swift`

- [x] Write failing store tests for ascending insertion sequence, backdated workout times, `limit + 1`, empty pages, and no gaps across 135 rows.
- [x] Implement `WorkoutEnergyDebitStore` and the GRDB reader with `after` and `limit`.
- [x] Write failing route tests for read-key auth, defaults, exact boundary values, malformed/unknown query parameters, 400, and unavailable-store 503.
- [x] Implement `GET /energy/workout-debits`, inject the production store, and add the shared app client method.
- [x] Prove old clients can still decode workout payloads and all existing routes remain unchanged.
- [x] Run `swift test --filter RecoveryEnergy`, route tests, and `swift test`.

## Task 4: Build the protected iPhone ledger coordinator

**Files:**

- Create: `Apps/iOS/RecoveryEnergyPersistence.swift`
- Create: `Apps/iOS/RecoveryEnergyStore.swift`
- Test through dependency-free Core fixtures and debug-only deterministic previews; no app test target exists in the current project.

- [x] Implement a versioned per-server document under Application Support using atomic replacement, backup exclusion, and complete-until-first-authentication protection.
- [x] Quarantine invalid/unknown documents rather than partially trusting them.
- [x] Merge all feed pages and cursor as one state update. Ignore pre-activation debits while advancing the cursor.
- [x] Materialise stable passive events through injected `now`, handling exact interval edges and clock rollback.
- [x] Publish one validated snapshot, connection state, loading state, and bounded history to SwiftUI.
- [x] Trigger refresh on app launch, foreground, pull-to-refresh, server setting changes, and successful HealthKit reconciliation.
- [x] Add preview fixtures at 0/29/30/59/60/79/80/100 and a 61 -> 88 moon restoration. (Reusable DEBUG-only fixtures now replay through the production ledger and compile in both Apple targets.)

## Task 5: Add anchored Apple Health sleep reconciliation

**Files:**

- Create: `Apps/iOS/HealthKitSleepClient.swift`
- Create: `Sources/FitnessXPCore/SleepRecovery.swift`
- Modify: `Apps/iOS/FitnessXPApp.swift`
- Modify: `project.yml`
- Create: `Apps/iOS/FitnessXP.entitlements`
- Test: `Tests/FitnessXPCoreTests/SleepRecoveryTests.swift` for all dependency-free interval and source algorithms.

- [x] First implement/test pure sample descriptors, interval union, supported category mapping, noon-UTC night identity, deterministic source precedence, duration/continuity calculations, and derived event replacement.
- [x] Prove duplicate/overlapping samples, two competing trackers, manual-only data, split sleep, timezone changes, explicit deletion, and correction through a clamp.
- [x] Add explicit Settings-driven read authorisation for only `sleepAnalysis`; handle Health data unavailable and operational errors without claiming read denial.
- [x] Install an observer at application launch when enabled, enable background delivery, and reconcile through an anchored query on callbacks and foreground.
- [x] Persist sample changes, deletions, query anchor, derived event changes, and snapshot coherently. An empty query must preserve known data.
- [x] On disable, stop observation/background delivery and purge local raw/minimal sample state and anchor while retaining derived Energy history.
- [x] Add the HealthKit framework, purpose string, and only the iPhone HealthKit/background-delivery entitlements in `project.yml`.
- [x] Retain exact local Core/Deep/REM identity without breaking legacy coarse sample decoding; map only HealthKit `.asleepDeep` to Deep.
- [x] Union unambiguous Deep intervals inside the already-selected automatic source and add a stable, separate `:deep-bonus` event only at `5,400` seconds or more.
- [x] Keep `5,399s`, user-entered stages, unavailable/unknown stages, conflicting overlap, and non-selected tracker stages neutral; never derive a trend, percentage, quality score, or penalty.
- [x] Reconcile corrected/deleted samples across the base and top-up event IDs in the same canonical night bucket.
- [x] Run the focused Deep fixtures. (`6` tests across `2` suites passed.)
- [x] Re-run the complete Swift suite and both generic simulator builds after the Deep change. (`459` tests across `64` suites; both builds passed after the XP phase.)

## Task 6: Merge the revisioned snapshot into Watch connectivity

**Files:**

- Modify: `Apps/Shared/ConnectionSettings.swift`
- Create: `Sources/FitnessXPCore/RecoveryEnergyDeviceSnapshot.swift`
- Test: `Tests/FitnessXPCoreTests/RecoveryEnergyDeviceSnapshotTests.swift`

- [x] Extend the existing complete application context; every send retains server URL, read key, and Energy snapshot.
- [x] Encode only bounded derived data—never HealthKit descriptors, UUIDs, sources, stages, or query anchor.
- [x] Persist the latest Watch replica in `UserDefaults`.
- [x] Accept a different store-instance ID or a greater revision; ignore old/equal revisions for the same instance.
- [x] Keep one `WCSessionDelegate` and make credential-only or Energy-only changes republish the complete context.

## Task 7: Integrate iPhone Energy and sleep surfaces

**Files:**

- Create: `Apps/Shared/RecoveryEnergyPresentation.swift`
- Create: `Apps/Shared/SkillAssets.xcassets/Energy/RecoveryEnergyBoot.imageset`
- Create: `Apps/Shared/SkillAssets.xcassets/Energy/RecoverySleepMoon.imageset`
- Create: `design/recovery-energy-boot-source.png`
- Create: `design/recovery-sleep-moon-source.png`
- Create: `Apps/iOS/PhoneEnergyDetailScreen.swift`
- Create: `Apps/iOS/PhoneEnergyCard.swift`
- Modify: `Apps/iOS/PhoneHomeScreen.swift`
- Modify: `Apps/iOS/PhoneRootScreen.swift`
- Modify: `Apps/iOS/SettingsScreen.swift`
- Modify: `Apps/iOS/FitnessXPApp.swift`

- [x] Extract the supplied Classic boot and moon artwork into shared transparent
  asset sets and define the band colour mapping without changing existing skill assets.
- [x] Add the home card with boot, `n/100`, neutral state label, and latest material moon/boot change.
- [x] Push the detail screen with balance, bounded history, “How Energy works”, and Apple Health state.
- [x] Add a Settings toggle and permission/status guidance. Never present sleep as a skill, score, XP, streak, or requirement.
- [x] Add explicit accessibility labels/values and redundant numeric/text state.
- [ ] Verify 0, 29/30, 59/60, 79/80, 100, missing sleep, no history, offline/stale, and long-title previews. (All named previews now exist and build; Xcode Canvas/device visual sign-off remains.)

## Task 8: Integrate the Watch HUD and detail

**Files:**

- Create: `Apps/watchOS/WatchEnergyDetailScreen.swift`
- Modify: `Apps/watchOS/WatchSkillGridScreen.swift`

- [x] Add the golden-boot whole-number balance to the existing status strip without adding a seventh primary navigation destination.
- [x] Make the Energy value tappable and present current state plus bounded recent events.
- [x] Use the moon only for sleep restoration rows and preserve the last accepted offline snapshot.
- [x] Add `Energy 88, Energized` accessibility output and avoid colour-only communication.
- [ ] Verify representative 40, 41, and 46 mm layouts and Reduce Motion-compatible static presentation. (Named device and Reduce Motion previews now exist and build; visual/physical sign-off remains.)

## Task 9: Add two-phase Energy-aware workout XP v1

**Status:** Implemented and verified locally. Production deployment and the signed physical-device acceptance flow remain separate operator gates.

**Files:**

- Modify: `Sources/FitnessXPCore/RecoveryEnergy.swift`
- Modify: `Sources/FitnessXPCore/RecoveryEnergyPayloads.swift`
- Modify: `Sources/FitnessXPCore/WorkoutPayloads.swift`
- Modify: `Sources/FitnessXPServer/ScoringWorkoutProcessor.swift`
- Modify: `Sources/FitnessXPServer/Stores.swift`
- Modify: `Sources/FitnessXPServer/WebhookRouter.swift`
- Modify: `Sources/fitness-xp-server/Entrypoint.swift`
- Modify: `Sources/FitnessXPPersistence/Database.swift`
- Modify: `Sources/FitnessXPPersistence/SQLiteStores.swift`
- Modify: `Sources/FitnessXPPersistence/SQLiteWorkoutHistoryStore.swift`
- Modify: `Sources/FitnessXPPersistence/SQLiteSkillLedgerStore.swift`
- Modify: `Apps/Shared/SkillsAPIClient.swift`
- Modify: `Apps/Shared/ConnectionSettings.swift`
- Modify: `Apps/iOS/RecoveryEnergyPersistence.swift`
- Modify: `Apps/iOS/RecoveryEnergyStore.swift`
- Modify: `Apps/iOS/PhoneAdventureLogScreen.swift`
- Modify: `Apps/iOS/SettingsScreen.swift`
- Test: Core, server route/processor, persistence integration/history/ledger, and iPhone dependency-injected orchestration suites described below.

**Binding interfaces:**

```swift
public enum RecoveryEnergyXPTier: String, Codable, Sendable
public enum RecoveryEnergyXPStatus: String, Codable, Sendable
public struct RecoveryEnergyXPChallengePayload: Codable, Sendable
public struct RecoveryEnergyXPAttestationPayload: Codable, Sendable
public struct RecoveryEnergyXPOutcomePayload: Codable, Sendable
public enum RecoveryEnergyXPCalculator
```

- [x] Write pure boundary tests first: `100 -> Fresh legs 110/100`; `99` and `30 -> Normal 100/100`; `29` and `10 -> Low 75/100`; `9` and `0 -> Exhausted 25/100`.
- [x] Prove a target workout uses the balance immediately before valid `startedAt`, includes only facts with `effectiveAt < startedAt`, excludes its own later debit and facts exactly at the boundary, and never substitutes `endedAt` for a missing start.
- [x] Add additive migrations `v5-recovery-energy-xp`, `v6-recovery-energy-xp-deadline`, and `v7-recovery-energy-xp-evidence-version`: preserve immutable base `xp_event`/set trace, create one pending outcome/challenge in the base-score transaction, derive its deadline from injected server commit time rather than Hevy timestamps, and interpret legacy rows as unchanged `1.00x` without an invented label.
- [x] Change every effective-XP projection through one shared rational multiplier path. Prove headline totals, per-skill ledger, workout, exercise, set, and attribution sums reconcile without independent storage rounding; rolling bests remain base performance facts.
- [x] Extend the debit/pending read contract with authoritative `startedAt`, target insertion sequence, challenge, formula/evidence version, deadline, and an explicit server high-water mark when the debit feed is drained. Keep old payload decoding compatible.
- [x] Add a bounded `PUT /energy/workouts/:workoutID/xp-finalisation` authenticated only by the new `APP_WRITE_API_KEY`. Reject `READ_API_KEY` and webhook credentials; disable loudly when the write secret is absent.
- [x] Keep `APP_WRITE_API_KEY` logically distinct inside one crash-consistent, this-device-only iPhone Keychain configuration record. Never add it to WatchConnectivity or the Watch target.
- [x] Extract dependency-free iPhone refresh orchestration and persist a byte-stable finalisation outbox before attempting the write. Remove an item only after a terminal server response and retry its exact encoded bytes after transport failure or restart.
- [x] Submit a claim only after the correct server scope is active, the debit feed is durably drained through its issued high-water mark, passive facts exist through start, the ledger is valid, and all evidence needed for any non-neutral tier—including Fresh legs—is complete. Include the drained cursor as `workoutCursor`; never use `0` as an unavailable balance sentinel.
- [x] Add an injected-server-clock neutral finaliser: missing, stale, incomplete, unavailable, pre-activation, or invalid-start evidence stays pending during the grace window and transitions once to `neutralUnavailable` at `1/1` when `now >= deadline`. A phone unavailable report cannot finalise early.
- [x] Implement one compare-and-set terminal transaction. For a pending row it requires `workoutCursor` to equal the current maximum debit sequence (lower is retryably stale; higher is invalid). A stored terminal fingerprint is checked first, so exact retries still return the result after later debits; contradictory retries return conflict; claim/timeout and new-debit/claim races have one serial winner; webhook retry never resets pending or terminal state; a failed terminal write remains wholly pending.
- [x] Add optional typed XP outcome metadata to workout summary/detail payloads and render pending, Fresh legs, Normal Energy, Low Energy, Exhausted, neutral unavailable, base XP, multiplier, and final XP without recomputing from the current Energy balance.
- [x] Prove wire privacy: the claim, response, logs, and Watch context contain no HealthKit UUID, interval, stage, source, Deep/total sleep duration, metadata, or anchor.
- [x] Add compatibility/failure tests for legacy workouts, omitted v1 wire fields, a missing write secret, stale cursor retry, and a retained exact-byte outbox. Preserve the deploy order: migration/read compatibility, write secret, write route, then phone client.
- [ ] Run focused XP finalisation tests, the full Swift suite, XcodeGen, both generic app builds, `git diff --check`, and the signed physical-device acceptance flow before marking the release ready. Automated local gates may be checked independently below; physical acceptance remains open.

## Task 10: Generate, document, and run release gates

**Files:**

- Modify: `FitnessXP.xcodeproj/project.pbxproj` by `xcodegen generate` only
- Modify: `README.md`
- Modify: `Apps/README.md`
- Modify: `HANDOVER.md`
- Update: this plan's checkboxes and handoff record

- [x] Install XcodeGen through the repository-compatible Homebrew package when absent. (`xcodegen 2.46.0`)
- [x] Run `xcodegen generate` and inspect the diff for intended files, HealthKit framework, entitlements, and purpose string only.
- [x] Run the original Energy implementation's full `swift test` gate and record test/suite counts. (`393` tests across `59` suites before the Deep additions.)
- [x] Run both generic simulator build gates for the original Energy implementation.
- [x] Re-run the full suite and both builds after the Deep and XP additions. (`459` tests across `64` suites; iPhone and Watch generic simulator builds passed.)
- [x] Run `git diff --check` and inspect `git status --short` to distinguish Energy changes from the user's pre-existing work.
- [x] Document the Energy, sleep, and Deep formulas, privacy boundary, optional permission flow, local/server responsibility, and signed physical-device test steps.
- [x] Document workout-XP v1, two-phase finalisation, derived-balance-only writes, neutral fallback, race semantics, migration, and its deterministic test matrix.
- [x] Record the remaining real-device gate: Apple Health authorisation, background observer wake-up, sample deletion/correction, and paired-Watch convergence.

## Manual acceptance script

1. Launch a fresh signed iPhone build: Energy is 100, the boot is labelled, Skills are unchanged, and sleep is not requested automatically.
2. Enable sleep recovery in Settings and grant Apple Health sleep read access. Confirm the state does not claim more permission knowledge than HealthKit provides.
3. Import one selected automatic source with 7h42 asleep, 18m awake, and exactly 90m of unambiguous Deep sleep. Reopen or deliver the observer callback; one base `+27` row and a separate `+3` Deep bonus row appear under the same canonical night.
4. Verify 89m59s of Deep, manual staged data, unavailable stages, conflicting overlaps, and Deep from a non-selected tracker produce the ordinary base row only, with no penalty or trend copy.
5. Deliver the same samples again; the balance and history do not change. Delete or correct Deep below the threshold; only the stable bonus row disappears and the ledger refolds. Delete the remaining night; its base row also disappears.
6. Ingest a 60-minute Hevy workout twice. One immutable base score, one `-20` debit, and one pending XP challenge commit; the retry creates nothing else and Energy never gates the workout.
7. With complete evidence, exercise pre-start balances `100`, `99`, `30`, `29`, `10`, `9`, and `0`; history reports exactly `1.10x`, `1.00x`, `1.00x`, `0.75x`, `0.75x`, `0.25x`, and `0.25x`. Confirm the workout at `0` is still accepted.
8. Take the phone offline or make its scope/cursor/evidence stale through the finalisation deadline. Also leave the target debit present while withholding a later page, then advance the server high-water mark before a claim commits. The stale or unavailable report remains pending for retry before the deadline; at the deadline the server records a neutral `1.00x` unavailable-evidence outcome, never Fresh legs, Low Energy, or Exhausted. Race a valid claim with timeout and confirm one terminal outcome.
9. Leave the phone offline while more than 50 debits exist, reconnect, and verify the cursor feed catches up without a gap and an identical queued claim retries safely.
10. Open the paired Watch app offline after one successful sync. Its boot value and state match the last phone snapshot; an older context cannot roll it back, and the iPhone write key is absent from the context.
11. Disable sleep recovery. Passive restoration continues, existing derived history remains, and raw/minimal HealthKit state is purged locally.
12. With VoiceOver and Reduce Motion enabled, verify that balance, state, latest change, and stored workout-XP outcome remain understandable without colour or animation.

## Handoff record

- Baseline before Energy: 330 tests across 51 suites passed; generic iOS and watchOS simulator builds passed.
- Original local Energy result: 393 tests across 59 suites passed before the Deep additions. The complete Energy, Deep, and Energy-aware workout-XP implementation now passes 459 tests across 64 suites after XcodeGen 2.46.0 regeneration, and both generic simulator compile gates pass. The iPhone Home card and 40/46 mm Watch launchers were visually checked in Simulator; the remaining unchecked preview/layout rows require the full boundary matrix, 41 mm detail layout, and accessibility settings rather than being inferred from compilation.
- Energy-aware workout XP: implemented locally with an iPhone-only write credential, pending/terminal schema, server-owned tier selection, rational projections, neutral timeout, exact-byte retry, and stored history presentation. It is not live on Fly until an authorised migration/secret/deployment is completed.
- Existing dirty work: skill ledger, navigation artwork, and current phone/Watch UI refinements are user-owned and deliberately preserved.
- XcodeGen: installed as version 2.46.0 and used to regenerate the project from `project.yml`; generated structure was not hand-edited.
- Production/server deployment: not authorised or performed. The live Fly service has not been migrated and its Energy route has not been verified.
- HealthKit/Watch validation: a signed isolated Simulator run proves HealthKit authorisation, a real `sleepAnalysis` Deep sample read, anchored reconciliation, and deletion. Physical-iPhone observer background delivery and paired-Watch convergence remain required; generic unsigned compile gates cannot establish either.
