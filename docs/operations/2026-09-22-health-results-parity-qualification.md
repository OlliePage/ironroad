# Health results parity (stage 1) — qualification and release notes

**Date:** 23 September 2026. **Branch:** `claude/source-neutral-outcomes`, HEAD `622b00e890eacc8981b87a1e24885dcf2d725995`.
**Spec:** [`docs/superpowers/specs/2026-09-22-source-neutral-outcomes-design.md`](../superpowers/specs/2026-09-22-source-neutral-outcomes-design.md) (stage 1 only; decisions A and B are binding).
**Plan:** [`docs/superpowers/plans/2026-09-22-health-results-parity.md`](../superpowers/plans/2026-09-22-health-results-parity.md).

## What changed

Until this branch, an Apple Health session scored on the phone and posted to
`POST /awards/derived` only ever wrote XP and a history row. A Hevy workout,
by contrast, opens a *result* — the object that drives the congratulations
notice, the result push, the inbox card and the reward rolls. A Health
session opened none of that, so the three-minute mindful session that earned
408 Prayer XP and five levels on 22 September produced no notification at
all.

This branch gives a Health session the same result a Hevy workout gets, in
the same database transaction, with no Energy row written and no change to
Hevy's own output. Three things will look different to Ollie once this is
deployed and the phone/Watch pick it up:

1. **Congratulations and result notifications arrive after a Health session,**
   the same "Congratulations! Your Prayer level is now N." per raised skill,
   the same result push and inbox card, on the phone and on the Watch, gated
   by the same notification switches that already govern Hevy results.
2. **A Health session rolls the same rewards on the same odds a Hevy workout
   rolls** — the equipment drop, skill pets, session drops and the
   clue-scroll issue roll. Where a reward needs evidence a Health session
   cannot supply (judging an already-open clue scroll against sets and reps;
   the barbell equipment tag, which only a Hevy template can carry), that
   reward simply has nothing to match, exactly as it would for a Hevy
   workout with no matching exercise. The odds themselves never depend on
   the source.
3. **The Watch no longer calls a Health session old history.** Its
   empty-exercise panel used to say "This workout predates detailed set
   history," which is false for a Health session — a mindful session never
   had set history to predate. It now reads "Recorded in Apple Health and
   scored on your iPhone. There is no set list for this session," while a
   genuinely old Hevy workout keeps the original wording.

## Evidence

### macOS — full Swift gate (Task 10, Step 1)

```
cd "/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/source-neutral-outcomes"
./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swift/pr105-qualification"
```

- `Test run with 2455 tests in 296 suites passed after 74.558 seconds.`
- `Suite "Hevy outcome characterization" passed after 43.916 seconds.` — the
  Task 1 golden-file lock passed unchanged, so the "Hevy byte-for-byte" global
  constraint holds on this exact HEAD.
- Full log: `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/source-neutral-outcomes-linux-20260923/macos-full-suite.log`.

### Linux — pinned ARM64 qualification (Task 10, Step 2)

Method as the 22 September weekly-decay-digest Linux qualification: the SSD-backed Colima
VM `pr96` (`COLIMA_HOME=$HOME/.ironroad-pr96-colima`), pinned image
`swift:6.2.4-jammy@sha256:194964e01e2d1ad9bb51f547fb7edf91c01c48be6c7a16cd62ec7f1e1ef16b36`
(`arm64`), exact-`HEAD` export of the branch's tracked files via `git archive`, and only the
`checkouts`/`repositories` subdirectories copied read-only from the existing
`ironroad-pr100-linux-build` volume for dependency caching.

- Commit qualified: `622b00e890eacc8981b87a1e24885dcf2d725995`.
- Command: `bash scripts/test.sh --scratch-path /qualification/build --cache-path
  /qualification/cache/swiftpm`, run inside container `ironroad-sno-linux-20260923`
  (owned volume of the same name).
- `libsqlite3-dev` installed in the disposable container (not the host or the VM image):
  SQLite runtime **3.37.2-2ubuntu0.8**, matching the prior qualification exactly.
- Result: **`Test run with 2454 tests in 295 suites failed after 91.403 seconds with 11
  issues.`** Exit code 1.

**All 11 issues are pre-existing and unrelated to this feature.** Every one is a
last-ULP floating-point mismatch (e.g. `0.6688792248416876` vs `0.6688792248416878`)
inside a single test, `WorldGeneratorParityTests.noise()` ("Noise reproduces the
W-NOISE-01 golden lattice and samples"), which does strict `==` comparison of `Double`
noise samples against a golden file recorded on macOS. `git log` shows this test and its
noise code (`Sources/IronroadCore/World/WorldNoise.swift`) came in via commit `e8f516f0`
("World: port the region generator to IronroadCore"), dated 22 September and **not an
ancestor of either commit in the 16 September Linux qualification** — so this is new
Linux territory that has never been qualified before, not a regression this branch
introduced. This branch touches neither that file nor its golden fixture (`git log
3bfa951a..HEAD -- Sources/IronroadCore/World/WorldNoise.swift
assets/world/noise/1.0.0.json` is empty). It is a cross-platform libm determinism gap in
the world-generation subsystem, owed its own fix, separate from this feature.

Every Health-outcome-related and migration-related suite passed on Linux:
`Outcome source migration`, `Health outcome finaliser`, `Session reward draws`,
`Derived awards`, `Derived award route`, `Health session reward visibility`, `The store
rolls Hevy's own session rewards for a Health award (decision A)`, `SQLite derived award
store opens and finishes a Health result`, `SQLite derived award store`, `Replayed
ordinary drops preserve opened bundles and completed clue rewards`, and `A Health post in
the real server composition`.

**Export scope note.** The `assets/world` directory (referenced by
`WorldGeneratorParityTests`) and a minimal reconstructed `.git` (needed by
`ironroad-calibrate`'s `git rev-parse HEAD` provenance check, exercised by
`CalibrationCLITests`) were not in this run's first export pass and were added
mid-run once their absence was diagnosed as an export gap rather than a real failure;
the result above is from the corrected, complete export. Full logs (initial and
corrected runs), the source and git-metadata receipts, and the container/apt/cache logs
are on the SSD at
`/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/source-neutral-outcomes-linux-20260923/`.

**Resources and cleanup.** Internal disk free: 19 GiB before, 16 GiB after (this run
wrote nothing internally beyond a few kilobytes of scratch scripts; the drop tracks
unrelated background system activity, not this qualification). SSD free: 723 GiB before,
646 GiB after. The owned container `ironroad-sno-linux-20260923` was removed after the
run (`docker ps -a` empty on the `pr96` endpoint afterwards); its owned volume of the
same name (~3.4 GB, including the 804 MB of copied dependency checkouts) is retained for
review and is due for cleanup after 2026-09-25 (48 hours). The read-only
`ironroad-pr100-linux-build` cache was left untouched. The `pr96` Colima VM was stopped,
restoring its initial state; the global Docker context was never switched.

The Hevy characterization test (`HevyOutcomeCharacterizationTests`) is
macOS-only by design (`#if os(macOS)`) and did not run on Linux; that is
expected, not a gap — Linux qualifies that the migration and the new Health
write path build and pass everywhere the server actually deploys, and the
Hevy golden lock is already proved on macOS above.

### Golden files unchanged since Task 1

Task 1 (`5fdc39db`, "Lock a Hevy workout's stored outputs before the Health
outcome work") recorded the two characterization golden files. They are
unchanged by every later task on this branch:

```
$ git diff 5fdc39db..HEAD -- qa/fixtures/outcomes
$
```

The diff is empty.

### Migration

The new migration is `v42-health-outcome-source`
(`Sources/IronroadPersistence/Database.swift:1799`), registered with
`foreignKeyChecks: .deferred`, immediately after `v41-decay-digest`
(`:1794`), which is master's current highest migration (PR #114 merged as
`62709616`). No renumbering is needed: this branch's migration sequence —
`v40-decay-pause`, `v41-decay-digest`, `v42-health-outcome-source` — has no
gap against `origin/master`.

**Migration rehearsal on a production copy is owed before deploy.** No
checksum-verified production database copy exists locally
(`/private/tmp/ironroad-production-readiness-*/database-*/verified.sqlite` is
absent), and this task does not download production data without Ollie's
approval. The rehearsal script (`scripts/rehearse-sqlite-migrations.sh`)
should be run against a verified copy, with `SELECT COUNT(*) FROM game_event`,
`PRAGMA foreign_key_check` and `PRAGMA integrity_check` read back, before this
migration reaches the live volume.

## Risks (from the plan)

- **Rare cross-path race.** Hevy reads owned equipment before its transaction
  (`SQLiteStores.swift:240-245`). If a Health session wins the barbell in
  between, the Hevy commit fails on `equipment_drop`'s primary key and the
  ingest retry recovers. Accepted for stage 1; stage 2's single commit path
  removes it.
- **Random default.** A random default `dropRoll` could make an unreviewed
  test flaky; Task 7, Step 4 ran the suite twice to catch that.
- **Merge conflicts.** PR #114 touches `SQLiteGameEventStore` and the outbox,
  not the functions changed here. PR #117 touches only `Activity/`. Both are
  already merged into this branch (`26435341`, `886190b2`), so this risk is
  closed for stage 1.

## Release order

1. **Server first.** The migration and the new Health write/finish path must
   be live on Fly before any phone depends on them; an installed phone
   already decodes `healthKit` as a result source without needing a new
   build.
2. **Phone and Watch, for the Watch copy fix only.** The only app-visible
   change is the Watch's empty-exercise-panel wording
   (`Apps/watchOS/WatchWorkoutReadModels.swift`,
   `Apps/watchOS/WatchSkillGridScreen.swift`); everything else — inbox card,
   congratulations, result push — needs no phone or Watch code change to
   start working once the server ships.

**Deployment to Fly and phone install pending Ollie's go-ahead.**

**No retrospective notices: the 22 September Prayer levels stay silent.**
The migration creates no result for awards recorded before this release, and
replay never writes session-drop rolls or drops for a derived award that has
no stored rolls (`SQLiteProjectionStore.swift:233-238` continues to gate on
this). Only a new, non-duplicate Health post opens a result.

## App gates (Task 9, cited not re-run)

Task 9 (`622b00e8`, "Show a Health result's log entry as recorded in Apple
Health on the Watch") already ran the iOS and Watch simulator gates at this
exact commit, which is also this document's HEAD:

- iOS, `-destination 'platform=iOS Simulator,name=iPhone 17 Pro Max'`: 60
  tests passed (`Test run with 60 tests in 2 suites passed after 5.123
  seconds.`); build succeeded.
- Watch, `-destination 'platform=watchOS Simulator,name=Apple Watch Series 11
  (46mm)'`: 3 tests passed (`Test run with 3 tests in 1 suite passed after
  0.520 seconds.`); build succeeded.

No app code has changed since `622b00e8`, so these gates were not re-run. The
underlying runs: iOS at `-only-testing:IronroadTests/WorkoutOutcomeClientTests
-only-testing:IronroadTests/PhoneOutcomeInboxTests` passed both new tests
("A Health result enters the inbox like a Hevy workout", "A Health result
decodes like a Hevy workout") and reported "Test run with 60 tests in 2
suites passed after 5.123 seconds"; Watch at
`-only-testing:IronroadWatchTests/WatchWorkoutStyleTests` passed "Empty
exercise panel copy names Apple Health for a derived award and keeps the
Hevy summary copy otherwise" and reported "Test run with 3 tests in 1 suite
passed after 0.520 seconds"; both `xcodebuild` invocations reported
`** BUILD SUCCEEDED **`.

## Status

Stage 1 is implemented on branch `claude/source-neutral-outcomes`, pending
review and deployment. The spec's status line has been updated to match.
