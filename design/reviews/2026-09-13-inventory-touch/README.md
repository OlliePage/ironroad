# Inventory touch follow-up — native qualification

2026-09-13. Branch: `codex/inventory-touch-review`, worktree
`.claude/worktrees/inventory-touch-review`. Resumed from Ollie's saved checkpoint.
The final implementation passes the native and portable gates below.

## Implemented

- Opening Skills from another tab or after closing it resets its navigation
  stack to the overview; background refresh does not reset an open ledger.
- Inventory uses direct finger dragging, with a moving sprite and destination
  outline, move/swap persistence and cancellation outside the grid. Its scroll
  view and pull-to-refresh recognizer are removed.
- Phone coin artwork is enlarged; Watch keeps its existing scale. Six temporary
  Debug-only samples show 1, 3, 8, 16, 60 and 250 alongside the real balance.
  Sample IDs are stripped before persistence and WatchConnectivity transfer.
  Artwork is capped inside each slot so the overflowing pouch stays fully visible;
  the final capture retains the increasing visual size of the pouch stages.
- The sword was investigated, not changed: the server's `combatLevel` is the
  weighted Fitness level. Its existing action opens Home, so tapping it while
  already on Home has no visible effect.

## Evidence

- Final portable suite: **2,099 tests in 241 suites**, zero failures, in
  `/tmp/ironroad-inventory-touch-portable.log`.
- Final native suite: **75 XCTest presentation/service tests, 298 Swift Testing
  tests in 40 suites, and all four interaction UI tests**, zero failures, in
  `/tmp/ironroad-inventory-touch-resumed.xcresult` with matching `.log`.
  Includes existing refresh/jitter, notification and workout-history regressions.
- iOS and embedded Watch compiled through the native iOS test scheme.
- Five `PhoneFeedbackTests` pass, including sample/persisted-inventory isolation.
- Four inventory/navigation UI scenarios now pass: immediate drag persistence
  through relaunch and a balance/stage change; vertical dragging, swapping and
  cancellation outside the grid; Skills root reset; equipped-item absence and
  bell placement. The first run had one test-selector failure querying a
  non-exposed grid container. The test now compares actual slot bounds, and
  the affected scenario passes on rerun.
- Results: `/tmp/ironroad-inventory-touch-tests.xcresult` (initial run, three UI
  scenarios pass) and `/tmp/ironroad-inventory-touch-retry.xcresult` (remaining
  UI scenario passes). Logs use matching `.log` paths.
- `scripts/regenerate-project.sh --check` passes, including its five tests.

![Enlarged artwork and six review stages](inventory.png)

## Physical review

Gesture behavior and final artwork have simulator evidence. Physical thumb/finger
acceptance remains Ollie's review after installation. Remove the six temporary
samples only after that artwork review. Device installation is recorded separately;
the simulator capture is not evidence of an installed physical build.

The separate Claude roadmap Artifact tool was unavailable. Roadmap status is
published with the standard master/page-mirror script.

## Read-only Colima audit requested during this work

No Docker or Colima cleanup was performed. The stopped `ironroad-workout-slice`
profile has no current pipeline references; its configuration isolates the old
`fitscape-workout-immediate-xp` checkout with a read-only mount and disables
automatic context activation. It can be retired for current Ironroad work.
Keep `default` for Linux builds/tests. Its unused images are rebuildable; its
two named volumes, `ironroad-linux-build` and `ironroad-queue-scroll-build`, were
inspected and contain Swift build/dependency caches. They are unused and can
be removed. `docker system prune -a --volumes` leaves named volumes intact.
The only running container, `ironroad-w7-full-linux-9ad9049`, runs only `sleep`;
prune retains that container and its image. The updater's current Docker-built
push helper is already cached on the host. Colima 0.10.3 requires `--data` when
deleting the profile to remove its runtime disk. Ollie coordinates all cleanup.
