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
| Full host `scripts/test.sh` | 4,066 tests in 475 suites passed, 33.105 s |
| Art validator | All rows pass |
| Generic iOS Simulator build | Phone and embedded Watch succeeded |
| Native runtime and captures | Queued with the controlling task; not claimed here |
| Independent review/base integration | Controlling task owns these gates |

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
937 GiB SSD. Keep the build for queued runtime/review. No simulator was booted by
this implementation lane.

The isolated DEBUG capture fixture uses `--ironroad-bonus-weekend-proof`, with
`--bonus-weekend-off` or `--bonus-weekend-receipt` for the other views. It renders
actual Home/receipt components without server/account/notification actions.

`IRONROAD_BONUS_WEEKENDS` defaults false; `fly.toml` explicitly sets false. No
production activation, deployment or TestFlight upload occurred. The activation
PR adds the player-facing release note under the repository's off-flag rule.
Base integration preserves Mixing's v77 migration, followed by Bonus weekends' v78.
