# Teardown safety review, 28 September 2026

PR #232 was reviewed at `a563721833af7788d60ecec94fc136642e178838`.
The earlier claim that every safety finding was fixed did not hold: disposable
Git fixtures reproduced removal of resources the command had just reported as
in use. This follow-up preserves those resources and disables unattended deletion.

| Finding | Reproduction before the fix | Result after the fix |
| --- | --- | --- |
| Open build bypass | `.build` skipped by lsof, then removed with its clean merged worktree | Any skipped/failed deletion holds worktree removal |
| Active/protected checkout | A process uses tracked `README.md`; or worktree is dirty, locked, unmerged or holds ignored credentials | Shared preflight preserves checkout and node Scratch build bytes before deletion as well as refusing removal |
| Symlink target | Canonical node path points to another registered worktree | Node paths and parents must be canonical before scanning/removing |
| Ignored basename | `qa/cache/` beneath tracked `qa/`, or a file named `cache`, is ignored | Only exact top-level ignored `.build/` and `DerivedData/` directories qualify |
| Nested checkout | Registered worktree lives beneath parent's ignored `.build/` | Nested-worktree check happens before build deletion |
| Partial snapshot | lsof returns 200 paths plus a permission error | Any nonzero status or warning is untrusted |
| Retention absent | Stale unresolved build qualifies solely by name, age and lsof | Destructive sweep refused; dry-run reports every candidate as held |

## Verification

The regressions above were run against the old behaviour and failed before the
corresponding implementation changes. A further tracked-file-in-ignored-build
test already passed because Git's `check-ignore` protected that case; no change
was needed there. Tests use real disposable Git repositories with a local bare
origin, and injected process snapshots. They do not exercise real deletion targets.

Final checks: `python3 -B -m unittest discover -s tools/roadmap/tests` passed
all 120 tests in 319.907 seconds, exit 0 (`final-accepted-suite.log`). Ruff check
and format, `git diff --check`, and AGENTS.md/CLAUDE.md equality passed. The full Swift and
character/world Python build pipelines were outside this bounded tooling review.
No real teardown/sweep, schedule installation, real worktree removal or deployment
was performed. The claim was committed separately for coordinator publication.

## Remaining limitation

No shared acceptance/hold/failure-retention contract exists in this roadmap tool.
The sweep therefore has no destructive override. Its schedule, if separately
installed, runs `sweep --dry-run`. Restoring deletion requires integrating an
existing owner/acceptance/retention proof contract and testing its hold states.

Explicit per-node teardown still requires the caller to establish ownership and
quiesce its task. The process recheck narrows the race; it is not a filesystem
lease and cannot prevent a new process starting afterwards. Top-level declared
build directories remain regenerable locations, not storage for unique evidence.

## Storage and artifact receipt

- Owner: Codex `review_cleanup`, reporting to the current coordinator chat.
- Source: worktree `MacOffload/Development/Worktrees/ironroad/pl-teardown-gate`;
  starting commit `a563721833af7788d60ecec94fc136642e178838`.
- Scratch created: 2026-09-28T13:24:34+00:00. Scratch and per-process TMPDIR:
  `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pl-teardown-review-20260928`.
- Approved SSD UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, mount and writability
  verified before writing. Initial free capacity: SSD 184 GiB, internal 218 GiB.
- Budget: 100 MB, no environments, dependencies, downloads or build caches.
  Bytecode disabled; ruff uses `--no-cache`. Largest sampled scratch allocation:
  13,136 KiB; final retained allocation: 3872 KiB. Mid-run SSD free 190 GiB and
  internal free 218 GiB. Final disk readback: SSD 145 GiB, internal 215 GiB.
  The task scratch is only 3.8 MiB and no builds/downloads/environments ran here;
  the concurrent disk growth is not attributed to this task and was reported
  to the coordinator for ownership investigation.
- Contents: red/green test logs and test-owned temporary repositories. No live
  state or whole repository was copied. Tests stage only their required roadmap inputs. Unit-test fixtures are removed by their own
  TemporaryDirectory cleanup; retained logs preserve the failing evidence.
- Hold: retain logs until the coordinator accepts the review; review due
  2026-10-12, owner coordinator. No automatic cleanup scheduled. This committed
  report is the durable evidence summary and should remain at least 90 days.
