# Workout history account isolation

Node: `pl-workout-history-scoping`. Branch: `Codex/workout-history-scoping`.

Workout summaries, details and skill history now match both the workout ID
and account when reading trace rows or joining Energy outcomes. A foreign
XP event previously changed a 100-XP summary to 800; a foreign Energy
outcome doubled both aggregate and set XP. The regressions reproduce those
failures before the predicates are added.

## Scope and review

- The existing writer already stamps the account on all four history tables;
  its ownership regression remains in `MultiUserScopingTests`.
- Read fixes cover exercise counts, earned and set XP, exercise/set details,
  skill-ledger titles and contributions, and the Energy joins used by skill
  totals (including muscle memory).
- Independent review found no blocking issue. Missing own-account traces
  still fail reconciliation. Foreign metadata is never used to repair them.
- Workout IDs remain globally unique. No migration, account authentication,
  production deployment, device update or historical rewrite is included.
- This closes the history node, not the entire multi-user programme. In
  particular, the separate atrophy query in `SQLiteSkillDecayStore` still
  needs its outcome join reviewed under the two-user qualification node.

## Verification

| Gate | Result |
|---|---|
| Existing history baseline | 6 tests passed before production edits. |
| New regression before fix | 20 issues reproduced, including foreign XP, trace details, metadata and Energy effects. |
| Focused history, ledger and account suites | 37 tests across 4 suites passed. |
| Full macOS Swift suite | 2,283 tests across 273 suites passed. |
| Linux Swift 6.2.4 focused database suites | Pending qualification; recorded below when completed. |

The four new test functions exercise ten cases, including two legitimate
accounts, foreign child rows that satisfy the existing foreign keys, legacy
summary-only awards, foreign pending Energy and missing own-account trace.
The two-account case also checks foreign-ID reads and removal refusal.

## Artifact receipt

Owner: workout-history-scoping task, 15 September 2026. Base source:
`3297fd8`; regression and verification logs belong to this branch.
SSD UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` was verified mounted,
writable and initially had about 854 GiB free. Internal space was about
21 GiB. Estimated task growth is below 10 GiB, all on the SSD.

- Worktree: `/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/workout-history-scoping`.
- Build, temporary files and logs: `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/workout-history-scoping`.
  At macOS qualification this measured 2.7 GiB.
- Swift dependency and module cache: `/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swift/history-scoping`,
  measured 530 MiB. Supported SwiftPM cache/scratch flags and process-local
  module-cache/TMPDIR settings direct generated content externally.
- The build and cache directories are excluded using `tmutil`; the unique
  worktree is retained in backup scope. Calibration test fixtures report
  their bounded copies and verified removal in `macos-full.log`.
- Linux uses the existing external `Cache/ir96q` runtime with a new,
  task-owned Docker volume. No previous qualification volume is overwritten.

Retain small evidence for at least 90 days. Review this task's successful
rebuildable artifacts after 48 hours, on 17 September 2026, once no process
uses them. Failed evidence remains until resolution and for 14 days after.
Unique source and other tasks' retained data are outside cleanup scope.
