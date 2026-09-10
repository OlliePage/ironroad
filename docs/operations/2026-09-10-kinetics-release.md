# Kinetics workout release

In progress on `codex/kinetics-release`; node `pr-kinetics-workout-release`.

## Runtime decisions

- Fixed 4,000 finalized earned workout XP per coin, pooled across all skills. Includes the same stored progression, muscle-memory and Energy amounts as the canonical workout receipt. Grants/lamps, decay and total accumulated skill XP do not forge coins.
- Represent eligible XP in integer milli-XP; floor once per session after summing skills. Carry survives sessions, devices and process restarts. The conversion version is fixed by migration v37.
- The migration records one cutover instant. Workouts completed before that instant never mint retroactively, including late imports. All valid HealthKit derived-award sources use the same forging writer; those tracking clients remain future functionality, as before.
- XP, ledger mint and canonical forging receipt commit in the existing score transaction. The `(user_id, workout_id)` key prevents duplicates. Retry/seen/read operations do not mint.
- Each original workout receipt remains immutable. Causal replay updates eligible ledger amounts from corrected finalized XP; deletions remove their contribution. The wallet is the sum of those eligible earnings with integer carry. Decay does not remove currency. No spending is enabled in this increment; future spending requires a durable debit ledger, not reusing legacy Move Points or shop coins.
- `/skills` adds an optional Kinetics wallet; workout outcomes add an optional forging receipt. New clients opt in with `X-Ironroad-Kinetics: 1` on list, detail and seen requests. Older clients retain their exact strict outcome schema; older servers and pre-cutover receipts remain readable. The existing scoped cache and refresh coordinator own the wallet. Missing currency data stays unavailable.
- Phone celebration: rolling per-skill and total XP, molten-energy streams, mould illumination, two heavy hammer strikes, batched coin flight, final balance and carry. Skip and Reduce Motion reveal the final receipt; large Dynamic Type uses the accessible static receipt. Existing level congratulations and stored actions follow. Watch uses the same glowing coin, canonical reward and independent wallet refresh.
- Workout summary pushes include the forge result. When coins are forged and workout summaries are enabled, the normal summary is sent alongside separate per-skill notices. No push preference is bypassed.

## Migration coordination

The coordinator allocates **v37-kinetics-forge** to this release and moves the unstarted F1 account reservation to **v38+**. No implemented or deployed migration is renumbered. Earlier plan reservations naming v37 are superseded by this entry and HANDOVER.

## Evidence

- macOS shared/server gate: 2,089 tests in 240 suites pass, including 4,000 XP thresholds/carry, optional wire decoding, immediate multi-skill minting, cutover, duplicate delivery, account isolation, correction and atomic rollback at all terminal failpoints.
- Pinned Swift 6.2.4 Linux gate: 2,090 tests in 240 suites pass, including legacy/new outcome capability tests. Three initially missing fixture directories were supplied to the isolated container and the full run then passed.
- Signed native phone receipt/cache/navigation gate: 71 tests pass. Watch: 77 tests in 7 suites pass, including small-screen layout checks. Follow-up lifecycle gate: 57 tests pass, including the distinction between acknowledging a banner and completing its forge. Phone HTTPS acceptance passes one real configured test with no skips; it imports through the real server, forges, navigates levels/Stats, reopens the receipt without repeating the forge, changes body mass and reconciles deletion to zero coins/carry.
- Production snapshot `vs_RjvZbX7nGeejckQV0aLvD` (2026-09-10T21:57:09Z) was restored to isolated volume `vol_re1kyl8pogojj6l4` and non-serving Machine `7811d23eb37598`. Its consistent copied database passes migration through v37, integrity/foreign-key checks, unchanged protected data and repeat migration. The isolated restore Machine is stopped. Canonical production data is untouched.
- Coin independent score 8.17/minimum 7. Forge stage B scores 8.00/minimum 7 and passes the still-image gate; native captures are in `design/reviews/2026-09-10-kinetics/`. No animation or physical acceptance is inferred from still images.
- Exact production amd64 image `registry.fly.io/ironroad:kinetics-744f3c9`, digest `sha256:37beb47d095e2e2173660352b649fba84fa109ff7abaf8d094522731c03886e3`, passes a network-isolated runtime smoke as UID 10001: health, all 31 migrations, integrity/FKs, scoped reads, zero initial Kinetics, body-mass write/read/idempotency and graceful shutdown. Remote builder cleanup reported a timeout after the manifest had been pushed; pull and local digest verification succeeded.
- Signed phone/embedded Watch Release Simulator build passes. The compact Watch reward refinement retains a passing 77-test gate; it shows coin, forged amount, balance and carry together on the 40 mm Watch.
- Predeploy live read: total level 126, two history identifiers, zero queued/processing/failed imports. Existing XP and credentials are preserved.
- Backend deployment and physical installation: pending.
- The gate/frame prerequisite is merged in PR #69. Its first `make update` run stopped before install because Developer Mode readiness was unavailable. A later direct device read reports that the Watch is locked and has not been unlocked recently; Developer Mode is `unknown`, not confirmed disabled. Awaiting unlock and readiness; not recorded as installed.
- Claude Artifact preview tooling is unavailable in this Codex session. Generated roadmap pages and the master page mirror are published through the repository script; the Claude artifact cannot be republished here.

The general art validator still reports inherited navigation sidecar, AD-010–012 status-vocabulary and gate-review formatting issues. Kinetics numerical review and references are recorded independently; unrelated historical art metadata is not changed in this release.
