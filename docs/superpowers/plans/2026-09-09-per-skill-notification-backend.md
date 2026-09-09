# [Size M] One final-level notification per raised skill — backend handoff

**Date:** 2026-09-09. **Owner:** Noether. **State:** backend component qualified; integrated full suites retain the known calibration failure.
**Roadmap:** `nt-level-up-art-payload`, `nt-per-skill-level-up-delivery`.
This records the backend portion of the [channel work order](2026-09-09-level-up-notification-channels.md)
within the existing integration PR. It supersedes the aggregate artwork preview
at `d68c6b9`; it does not open another scoring or notification pipeline.

> **For agentic workers:** preserve the contracts and named controls below when
> extending this implementation. Root owns integration, roadmap publication,
> Apple qualification and release. No deployment or physical delivery is claimed.

## Contract and production call sites

A workout raising Chest from 1 to 30 and Triceps from 1 to 2 produces two notices:
`Congratulations!` / `Your Chest level is now 30.` and
`Congratulations!` / `Your Triceps level is now 2.` There are no intermediate
threshold messages. The executable example is `SQLitePerSkillNotificationTests`:
it awards exactly `LevelCurve.xp(forLevel: 30)` and `LevelCurve.xp(forLevel: 2)`
to those skills, then uses the real terminal writer and outbox. Two registered
platforms yield four deliveries, two notices, one canonical event and one receipt.

`LevelUpNotificationContent.notices(for:)` validates the frozen canonical outcome,
uses schema-2 positive progression changes or schema-1 award changes, and orders
by `Skill.allCases`. `make(eventID:skill:finalLevel:)` supplies the shared exact copy.
Neither helper calculates XP. `SQLiteWorkoutOutcomeFinalizer` calls it after
writing the canonical receipt, then writes notices/deliveries before the existing
`afterDeliveries` failpoint in the **same transaction**. The original canonical
presentation, XP rows and fetch/seen identity remain unchanged.

| Value | Authority and validation |
|---|---|
| Canonical `event_id` | Existing immutable workout event; valid `evt_` identifier; `/outcomes` detail/seen still use this ID |
| `notification_id` / collapse ID | Exactly `event_id + ".level." + skill.rawValue`; notice uniqueness `(user_id, event_id, skill)` |
| Delivery identity | Persisted independent delivery ID and APNs UUID; unique `(notification_id, installation_id, platform, registration_revision)`; retry reuses them |
| Final level and text | Frozen notice, not current Stats; final integer 1…99, exact bounded title/body; no XP authority |
| Artwork | Whitelisted `skill.<token>` only; no image URL, credential, level parsing from prose or client scoring |

`APNsPushProvider` sends `schema_version: 1`, `level_up_version: 1`, canonical
`event_id`, distinct `notification_id`, `final_level`, `icon_token` and
`route: "workout_outcome"`. Category stays `IRONROAD_LEVEL_UP_V1`. iPhone receives
`aps.mutable-content: 1`; Watch omits it. Existing alert, expiry and topic rules
remain. `LevelUpNotificationPreview.parse(userInfo:title:body:categoryIdentifier:)`
requires the marker, category, route, matching notice identity, known skill,
non-boolean integer and bounded plain text. Invalid/missing/legacy metadata returns
nil so native clients use ordinary text. Added fields do not change old canonical
envelope decoding. The artwork has no custom action controls; native/default taps
still route to the parent event. Apple surfaces are owned separately.

The committed fixtures are `Apps/Fixtures/Notifications/chest-level-30.apns`,
`triceps-level-2.apns` and their `-watch` variants. Both skills share
`evt_00000000000000000000000000000002`, with distinct `.level.chest` and
`.level.triceps` notice IDs.

## Write and compatibility matrix

No new endpoint or user confirmation is introduced. Existing terminalization
triggers perform the bounded write: at most fifteen notices, multiplied by this
user's enabled device registrations. No allocation or scoring formula changes.

| Trigger / state | Write, guard and recovery | Proof |
|---|---|---|
| New terminal outcome, positive gains, push gate on, `levelUps = true` | Insert scoped frozen notices and per-device deliveries; no extra aggregate push; parent terminal guard and scoped FKs | `perSkillPerDeviceAndReplay`, real scoring integration, `pushDeliveryCreationIsScopedByUser` |
| Positive gains, `levelUps = false` | Store notices; preserve the existing independently enabled summary/reward fallback; choose one delivery path | Eight `deliveryGates` combinations |
| Push gate off or all applicable preferences off | Readable canonical receipt and notice audit remain; no delivery | `deliveryGates`, immediate push gates |
| No positive gain / already capped / zero XP | No skill notice; existing summary/zero-XP preference behavior | Core no-increase/cap control, `noLevelSummary`, existing finalizer tests |
| Correction event | Existing neutral correction queue and immutable original workout receipt; no per-skill congratulations | `workerDrainsCorrectionAndWorkout` |
| Duplicate score / terminal retry | Existing duplicate guard or frozen terminal read; no additional XP, notice, receipt or delivery | `perSkillPerDeviceAndReplay`, finalizer reopen tests |
| Failure during terminal transaction | Roll back parent terminalization, receipt, new notices and deliveries together; retry succeeds once | `atomicFanoutRollback`, all six immediate/finalizer failpoints |
| Due pending/retry or expired lease | Existing worker leases new table with current registration revision; bounded batch; stale lease cannot complete | `frozenRetryAndStaleLease`, existing lease controls |
| APNs accepted / retry / invalid token / expiry | Accept only that delivery; preserve copy/IDs on retry; invalid registration cancels remaining eligible siblings on drain; expired delivery cancels | `frozenRetryAndStaleLease`, `expiryAndTokenRevision`, APNs controls |
| Same-time notices | Due/created time, parent ID, `Skill.allCases`, installation/platform, delivery ID; existing aggregate ordering unchanged | `deterministicSkillOrder` uses deliberately reversed delivery IDs |
| Legacy pending/leased/accepted aggregate delivery | Preserve row, copy, lease and identity; no retroactive expansion; ordinary native-preview fallback | Migration snapshot test, legacy outbox suite, APNs legacy controls |

`SQLiteProgressionNotificationOutbox` feeds all three durable tables to the existing
worker. `deadLetterPushes` now counts ordinary, per-skill and correction queues
using the same deployment-wide time window. Provider validation rejects a mismatched
notice/collapse/copy before transport. Stable queue ordering does not promise the
order or timing of Apple's visible alerts.

## v36 migration and copied controls

`v36-per-skill-level-up-notifications` is additive: `workout_level_up_notice` and
`level_up_push_delivery`, scoped parent/device foreign keys, terminal-parent insert
guard and due index. It creates no historical notices or deliveries. F1/accounts
starts at v37+. Existing v23/v24/v25/v29/v33/v34/v35 registrations are unchanged.

- [x] Real migration tests preserve all old rows, including schema-1 terminal
  presentation, seen receipt, pending shell and pending/leased/accepted sends.
  Failed DDL rolls back tables, indexes and trigger; foreign keys remain enabled.
- [x] Offline Linux copied v22 and v33-before-v23 inputs reach 30 registrations,
  preserve the historical ledger prefix and append only missing registrations.
- [x] All 35 protected tables (21 nonempty) retain their existing data; second
  migration is exact; FK checks pass and `integrity_check = ok`; no source input
  or retroactive notice is invented.
- [x] The actual release script's `migration_ledger.py` helper and CLI match
  both migrated copies and refuse duplicate/unknown IDs; the old exact-registration
  comparison would reject the valid v33-before-v23 history. See `ledger-receipt.json`.
- [x] Named rescore of unknown legacy adaptation returns
  `missingHistoricalAdaptation("legacy-terminal")` with every row unchanged.

Receipts and reproducible standalone driver/scripts are retained under
`/tmp/ironroad-per-skill-migration/`: `qualification.json`, `migration-receipt.json`,
`MigrationRehearsal.swift`, `LegacyMigrations.swift`, `link_driver.py` and
`prove_migrations.py`. They use the same direct production migrator and SQLite
online-backup mechanism as the repository rehearsal; its shell REPL path is macOS
specific. The copies are synthetic, never production data. The linked a32b028
Sources/Package inputs are hash-equal to final backend 0578e51.

## Checkpoints and acceptance evidence

- [x] Core/parser: `675836e`; behavioral RED 13 tests / 89 issues, then GREEN
  14 tests / 2 suites. Shared copy, schema fallback, final cap, malformed metadata
  and both phone/Watch fixture pairs are covered.
- [x] Durable fanout/APNs: `a50a292`; actual writer RED 5 tests / 18 issues,
  reversed-order RED 7 tests / 2 issues, APNs RED 12 tests / 23 issues.
  Preference/monitoring RED 18 tests / 2 issues exposed the required summary
  fallback and omitted new-queue monitoring. Final affected gate: **116 tests /
  13 suites passed**, `/tmp/ironroad-per-skill-integration-green2.log`.
- [x] Full-gate compatibility repair: `2351289`; the old multi-user assertion read
  the aggregate table. It now proves actual own-user notice creation and claims,
  zero foreign/extra rows, and unchanged registrations. **20 tests / 1 suite
  passed**, `/tmp/ironroad-per-skill-multiuser-green2.log`.
- [x] Independent root review accepted Core, finalizer, preference fallback,
  migration/rollback, APNs transport and the scoping repair before integration.
- [x] macOS final **0578e51**: **2,078 tests / 238 suites**, only the existing
  StrengthCalibration level-80 assertion fails. Root owns the Release/image gates.
- [x] Pinned Linux final **0578e51**: **2,078 tests / 238 suites**, 2,077 pass,
  one unchanged calibration failure, **zero skips**, 99.557 seconds. Compiler
  errors 0; 45 existing unique warnings; no vacuous-Void assertion warnings.
  All 483 files and one symlink are hash-verified unchanged after execution.
  `/tmp/ironroad-per-skill-linux-0578e51/result.json` and `full.log`; log SHA-256
  `642e2172a4a9b760b993a7c36a24cd588fec80fcce1779ed54f2ed54e3e3722c`.
- [x] **RUNBOOK DELTA:** root integrated v36 queue inspection, per-skill fixtures,
  summary preference fallback and native/physical evidence distinctions in
  [push-notifications.md](../../operations/push-notifications.md), through 0578e51.

Focused commands actually used:

```sh
./scripts/test.sh --jobs 1 --filter 'APNsPushProviderTests|LevelUpNotificationPreviewTests|LevelUpNotificationContentTests|SQLitePerSkillNotificationTests|WorkoutOutcomeSnapshotMigrationTests|MigrationLedgerTests|SQLiteNotificationOutboxTests|SQLiteWorkoutOutcomeFinalizerTests|SQLiteImmediateWorkoutOutcomeTests|ScoringPersistenceIntegrationTests|SQLiteCorrectionStoreTests|PushDeliveryServiceTests|SQLiteMonitoringStoreTests'
./scripts/test.sh --jobs 1 --filter MultiUserScopingTests
```

The full canonical gate is **`./scripts/test.sh --jobs 1`**, without skipped or
relaxed calibration. Generalist level 80 remains **1.4246575342465753 years**
against **1.1 ± 0.15**. No formula, fixture trajectory or tolerance was changed.
Compilation-only fixes and setup failures are not counted as behavioral RED.

## HANDOFF NOTES

Final package revision: `0578e51f285112a3aac1521d4e573db321a825d7`.
Linux uses pinned Swift 6.2.4 / aarch64, network none, CPU2, jobs1 in retained
`ironroad-w7-full-linux-9ad9049`. Complete tracked input contains 483 files and one
symlink, including `qa/push` and `Apps/Fixtures/Notifications`; archive SHA-256
`fcc5b5344c8acbec25c6531541e73a0b675b1cf7d9e1c0336bbcff613280b50c`.
The earlier a32b028 full run is retained with its two honest failures; it is
superseded by the final scoping-test checkpoint.

Noether's independent read-only phone extension review is pinned to `9e2ec96`:
no blocker found in exactly-once completion/expiry/replacement, strict frozen
preview, local bounded assets, absence of credential/network/seen side effects,
minimal embedded targets, plain fallback or captured banner dismissal. The native
harness review confirms fresh Simulator isolation, frozen injection bytes, exact
nonzero case/count checks and truthful unconfigured fallback after ordinary tap.
These are source-review conclusions; builders/root own Apple runtime evidence.

**OPERATOR TODO:** final runtime-image/release packet, calibration decision,
authorized deployment, APNs provisioning and real closed-app phone/Watch delivery.
Native visual/VoiceOver and physical push evidence remain in the shared channel
work order; neither offline Linux nor Simulator injection proves APNs transport.
