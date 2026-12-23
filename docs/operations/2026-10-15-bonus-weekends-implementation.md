# Surprise bonus weekends — implementation qualification

15 October 2026; PR #330; node `pr-bonus-events`.

The source implements six globally shared surprise weekends each year, Saturday
00:00–Monday 00:00 UTC, with at least 28 days between starts across year
boundaries. System-generated entropy and the persisted schedule remain server-only.
The scored occurrence/end time selects the source's window. Insert-once source
records persist the concrete 1/1.5 factor and original window, including neutral
legacy decisions. Activity records retain their stamp across a later Separate
answer. Replay never consults today's flag or schedule.

The factor multiplies both P-graded XP and muscle memory before Energy. Generated
pre-Energy set/award rows include it, preserving Energy's base/awarded identity.
All workout/cardio training paths consume the stamp; lamp grants do not. Historical
workout/activity receipts and outcome payloads carry the original reason.

Only the currently live window crosses `/skills` and enters forecasts. Moving or
repeating a planned session beyond its end becomes neutral. Home uses the shipped
`WorldClosedGate` stone steps, house fonts/bronze frame and a native blue pennant,
with a slow shine. It retires at the server-provided end. The optional start push
uses Bonus events and the existing durable delivery worker; each account/window
is recorded once, including opt-out/push-off decisions, preventing backlogs.

| Gate | Evidence |
|---|---|
| Focused Core/persistence/server | 14 tests in 4 suites passed |
| Full host after master integration | 4,087 tests in 478 suites passed, 32.460 s |
| Art validator | All rows pass |
| Generic iOS Simulator build | Phone and embedded Watch succeeded |
| Native isolated runtime | Four captures saved, hash-verified and viewed; live/mid-shine/off/receipt |
| Base integration | Normal merge `26c28623`, incoming master `614a3db7`; v77 then v78 preserved |
| Focused integration | 106 tests in 11 suites passed |
| Independent review | Final independent source/evidence review approved `f06974c5`; no blockers |

The first native attempt exposed a cross-file `fileprivate` style helper; the
receipt now uses shared `stoneSurface`, and the repaired/final builds passed.
Xcode scheduling used `-jobs 2`, compilation cache NO and external build/package/
module-cache/TMPDIR paths. The effective Swift driver still puts generated `-j18`
after supplied `-j2`; this receipt does not claim a two-job Swift-driver bound.

Logs, hashes and the storage receipt are under
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-bonus-events/`:
`focused-extra.log`, `full-host-final.log`, `native-build-final.log`,
`art-validation.log`, `proof-manifest.json`, `implementation-receipt.md`.
Observed node Scratch: 6.8 GiB; free space after verification: 65 GiB internal,
937 GiB SSD. Retain the build and original diagnostics under the recorded scoped retention proof. Root explicitly transferred simulator
`3C54457A-7493-47B1-9DBC-B53EAE5E0F7C`; only that simulator was booted for
the isolated fixture, then terminated and verified Shutdown before release.

The isolated DEBUG capture fixture uses `--ironroad-bonus-weekend-proof`, with
`--bonus-weekend-off` or `--bonus-weekend-receipt` for the other views. It renders
actual Home/receipt components without server/account/notification actions.

`IRONROAD_BONUS_WEEKENDS` defaults false; `fly.toml` explicitly sets false. No
production activation, deployment or TestFlight upload occurred. The activation
PR adds the player-facing release note under the repository's off-flag rule.
Base integration preserves Mixing's v77 migration, followed by Bonus weekends' v78.

**22 December 2026:** Ollie switched them on, so `fly.toml` now sets true. They go
live in the release after December's (`pr-bonus-weekends-on`).


After master integration, SwiftPM reused one unchanged HevyKit test object with
the old ContentDocument initializer, while Core had rebuilt Mixing's new recipes
argument. Touching only that unchanged consumer forced recompilation; no source
content or global cache was changed. The repaired focused gate and full suite
passed. Native integration build also passed.

Runtime captures are committed under
`design/reviews/2026-10-03-app-audit/after/bonus-weekend/`. Original captures,
`runtime-capture-repair.log` and `runtime-release-receipt.json` remain in node
Scratch. The capture helper is `tools/qa/capture_bonus_weekend.py`; it never boots,
creates, deletes or shuts down a simulator and requires an explicitly supplied,
already-booted UDID. CoreSimulator could not write directly to the external SSD,
so this run used scoped `/tmp` PNG staging, verified each external copy's SHA-256,
then removed its staged original and directory. Device data remains owned by the
controller; no previous Mixing receipt was removed. No physical device was used.

Final independent review approved source checkpoint `f06974c5` after reading the integrated raw logs and verifying every evidence/capture hash. Root also viewed all four captures. Production activation and physical notification delivery remain separate release gates.
