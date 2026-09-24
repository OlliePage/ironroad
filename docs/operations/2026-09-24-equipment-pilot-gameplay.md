# Six-item workout discovery qualification

Status: implementation and native qualification in progress on
`codex/equipment-pilot-gameplay`. This is not a production deployment receipt.
Roadmap node: `it-equipment-pilot-gameplay`; asset prerequisite: merged PR 171.

## Player behavior

Each newly accepted workout saves six independent equipment decisions. A win
adds one copy to the bag when the workout becomes final. The saved find shows
its artwork, rarity, name and actual combat benefits, then offers Equip or
Keep in bag. Saved owned items remain equippable after keeping them or replacing
them with other equipment. Finds are reachable from Bag, the workout, and the
item-found notification on iPhone and Watch.

The fixed pilot contains Woodcutter's Axe, Leather Hood, Plate Cuirass,
Wayfarer's Boots, Wayfarer's Shield and Road Amulet. The compact amulet artwork
selected in PR 171 is still the same `road_amulet` gameplay item. Original axe,
hood and cuirass stats and requirements remain; boots/shield/amulet add 2/5/2
defence. None adds workout XP multipliers.

[ASSUMPTION] The initial delegated balance is a 5% aggregate pilot-item chance
at 20,000 unmodified XP and 7% at 40,000, capped above that point. Common,
uncommon and rare item weights are 1, 0.7 and 0.35. Existing Barbell odds are
unchanged. New balance versions must not reinterpret stored rolls.

## Durable boundaries

- Migration `v50-equipment-pilot-discovery` stores all six priced rolls,
  including losses, and version 1 of the rules.
- The first successful award transaction draws independently of legacy loot.
  Duplicate ingest, reads, replay, correction and rescore cannot draw again.
- Terminalization credits bag copies, freezes discovery facts and creates
  notification identities in one transaction. Pending Hevy rewards stay hidden;
  Health rewards finalize immediately through their existing award path.
- Reads and actions are user-scoped. Broad app-write authority stays on iPhone;
  Watch sends explicit actions over its existing paired-phone channel.
- A canonical operation UUID binds the exact choice, find and observed state.
  Lost-response retries do not mutate twice. Equip compares all worn generic
  gear and the selected legacy copy, so a delayed action cannot overwrite a
  newer conflicting weapon. Keep only acknowledges the find.
- Generic and legacy weapons share one effective authority. Shield/two-handed
  conflicts are cleared atomically; combat reads both stores in one snapshot.
- The distinct `IRONROAD_EQUIPMENT_FOUND_V1` category opens the exact saved find.
  Its outbox respects the existing notification release flag and Loot Ready
  preference and coexists with level-up notifications. The reveal animates in
  the app; the system's collapsed banner uses its normal presentation.

## Verification ledger

| Gate | Evidence | Result |
| --- | --- | --- |
| Asset preparation | PR 171, approved pilot manifest and native art qualification | Merged |
| Portable tests | `full-integration-final.log`, 2,644 tests in 312 suites | Pass |
| Replay and correction | Actual Hevy process, replay, reingest correction and rescore preserve exact roll/find/bag/notice rows | Pass |
| Terminal rollback | Injected failure after terminal grants; no partial writes, successful retry grants once | Pass |
| Equipment actions | Exact retries, UUID case normalization, body conflict, stale cross-slot action, lost ownership, account isolation | Pass |
| Notifications | Release/preference gates, recipient isolation, coexistence, retry identity, stale lease and completion | Pass |
| Art registry | `art-validation.log` | Pass |
| iPhone and Watch Debug builds | Native build logs | Pass before final UI refinements; final checks pending |
| Native model tests | iPhone 18 focused tests; Watch 29 focused tests | Pass |
| iPhone UI flow | Six finds, benefits, both choices, Keep/reopen/Equip and saved state with Reduce Motion | Pass; final palette capture pending |
| Release builds | Native qualification | Pending final source builds |
| Independent source review | Backend and native findings corrected; paired-phone change signal checked after scope/version validation | Pass by source inspection |

Independent review found and prompted fixes for stale cross-slot overwrites,
UUID spelling reuse, split combat equipment snapshots and an Equip button that
disappeared after Keep. It also required refreshing retained equipment and bag
models after an action, including actions relayed from Watch. Native test execution is recorded separately from
source review; no physical-device, real APNs delivery or production deployment
claim is made here.

## Storage and retained artifacts

Owner: this equipment-pilot gameplay task, 24 September 2026. SSD volume
`/Volumes/2TB_SSD_Storage`, UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, verified
writable. Workspace, logs, test databases, build outputs and package caches
remain under `/Volumes/2TB_SSD_Storage/MacOffload`:

- `Development/Worktrees/ironroad/equipment-pilot-gameplay`: unique source work.
- `Development/Scratch/ironroad/equipment-pilot-gameplay`: test and native
  evidence; measured 4.1 GiB during qualification.
- `Development/Cache/ironroad-equipment-pilot-gameplay`: compiler and package
  caches; measured 1.3 GiB, disposable cache excluded from Time Machine.

Internal free space stayed at approximately 38 GiB; external free space was
424 GiB at the intermediate check. Native Simulator uses the previously
approved OS-managed allowance. No generated-image exception was used for this
gameplay phase. Tests' temporary provenance fixtures reported verified removal.
Retain failed and native proof outputs until qualification resolves; review
rebuildable outputs 48 hours after accepted completion. Keep this small receipt
and unique source/proof evidence. No other task's artifacts were removed.
