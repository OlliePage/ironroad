# Migration rehearsal portability — 23 September 2026

Roadmap node: `qa-migration-rehearsal-portability`. Branch:
`Codex/migration-rehearsal-portability`. PR: [#145](https://github.com/OlliePage/ironroad/pull/145). Base: `f0b208612f936d815df64c4d7032416aa8aab020`.

## Problem and implementation

The rehearsal helper assumed a repository-local `.build/checkouts` tree and
only searched for `module.modulemap`. This broke explicit external builds and
Xcode-generated module-map layouts already recorded in the lessons learned.
It also accepted a success-token substring from interactive Swift output,
which could be echoed source following an import error.

The helper now requires an absolute `--work-dir` and routes SwiftPM builds,
cache, configuration, security, compiler module caches and temporary files
there. It reads the persistence compiler's actual module maps from SwiftPM's
build plan, including generated map names, and imports noninteractively.
Both successful exit and a standalone success marker are required. The
read checks use SQLite query-only mode while allowing the WAL bookkeeping
files needed by this Mac’s SQLite build for a closed WAL database. SQL writes
remain refused. The existing disposable-copy, configured-database, open-file, integrity,
foreign-key, ledger and protected-data checks remain in place.

The designated SSD must pass mount, UUID, capacity and writability checks
before directories are created; explicit local laptop storage remains
supported. Redirected output paths are refused. The prompt launcher
`scripts/rehearse_sqlite.py` handles paths containing spaces without shell
interpolation. The snapshot workflow forwards the new interface, saves its
selected root and records a separate build path for each attempt. Its
`--build-work-root` switch takes an explicit laptop path, or prompts for one
when given alone, and its local checks select the root before anything is
created on Fly (see the laptop section below).

## Qualification

Branch verification passed on Xcode 26.6 (17F113), Swift 6.3.3:

| Check | Result | Evidence |
| --- | --- | --- |
| Command/guard regressions | 13 passed, including closed WAL, SQL-write refusal, missing/wrong/read-only/full SSD, redirected paths, import failure and module-map layouts | `migration-rehearsal-portability/tests/wal-green.log` |
| Snapshot caller contracts | 7 passed | `scripts/tests/test_snapshot_rehearsal_workdir.py` |
| Existing migration ledger | 6 passed | `tools/qa/test_migration_ledger.py` |
| Actual focused database suite | 22 passed on every real rehearsal | `final-v40-upgrade.log`, `final-v43-repeat.log` |
| Real v40 to v43 upgrade | Passed, appended v41/v42/v43 | `final-v40-upgrade.json` |
| Real closed-WAL repeat | Passed, ledger and all seeded row values identical | `final-v43-repeat.json` |
| Independent source review | No remaining important findings, including final WAL delta | Reviewed scripts, callers, tests and runbook |
| Syntax, prompt help/cancellation, whitespace | Passed | Local checks |

The synthetic fixture contains one XP award, one 123.5-XP event, one workout,
one terminal game event and one receipt. Full values from all five tables were
compared before/after, beyond the helper's existing fingerprints. No live data
was used. Generated-map layout handling is covered by a compiler-boundary
fixture; the actual SwiftPM run used its recorded compiler maps. This does not
claim a separate Xcode 27 or physical-device run.

Two harness mistakes were caught and corrected during qualification: editing
the shell while it was still running, and leaving a Python SQLite reader open.
The latter correctly triggered the open-file refusal. An invalid synthetic
nonterminal receipt was also rejected by the existing database trigger. Their
logs and small fixtures remain in the receipt; none is counted as a passing
rehearsal.

Status is **branch evidence**, not merged/deployed/production-snapshot acceptance.
The next action is to review and merge the implementation PR, then use this
helper for the separately authorized snapshot-backed release rehearsal. The
weekly digest remains default-off and still requires compatible physical
clients before activation.

## Laptop verification — 23 September, evening

The branch was merged with master (through `v48-lamp-spend`) and run on
Ollie's laptop: Xcode 27.0, Swift 6.4, no 2 TB SSD, local storage under the
laptop exception. The first real run did not pass, for two reasons the
Mac mini's Swift 6.3.3 could not show:

- **Swift 6.4 builds with Swift Build by default.** It writes no
  `description.json` build plan, so the helper stopped with "Cannot resolve
  migration module maps from SwiftPM's build plan" after the focused tests
  passed and before the copy was touched. The helper now passes
  `--build-system native` to every SwiftPM command, which is already the
  default on 6.3.3. A toolchain that has dropped the native build system
  refuses the flag at the first Swift command, before the copy is opened for
  migration.
- **Master's test target did not compile on Swift 6.4.** Four closures in
  `SQLiteLampStoreTests` and `SQLiteDerivedAwardRewardTests` returned GRDB
  `Row` values from an async read, and Swift 6.4 rejects that because `Row` is
  not `Sendable`. The focused suite builds every test target, so every laptop
  rehearsal would have stopped here, from master too. Each read now returns
  `SQLiteTestRowSnapshot` values, the repository's `Sendable` row helper that
  the other persistence tests already use; the assertions are unchanged, and
  both suites pass (18 tests). This is the fix in
  [PR #159](https://github.com/OlliePage/ironroad/pull/159) (node
  `qa-test-row-sendable`). This branch carries byte-identical copies of its
  two test files, so either PR can merge first and the other still merges
  cleanly. An earlier commit on this branch mapped the rows to tuples instead;
  review found that it conflicted with #159, and it was replaced.

With both changes, on the laptop:

| Check | Result |
| --- | --- |
| Helper command/guard tests | 13 run, 11 passed, 2 skipped (they need the SSD as the test's temporary directory) |
| Snapshot caller tests | 13 passed, including 6 new ones for the path value and the local-check order |
| Existing migration ledger tests | 6 passed |
| Focused database suite, on every real run | 22 passed |
| Whole Swift suite, same build | 2,570 tests in 305 suites passed |
| Fresh empty database | Passed; 39 migrations applied through `v48-lamp-spend`; about 4 minutes, including a full native build (packages already fetched) |
| Synthetic v40 upgrade | Passed; appended v41, v42, v43, v45 and v48; the ledger prefix was kept |
| Closed-WAL repeat without sidecars | Passed; nothing appended |
| Row-by-row comparison | All 11 seeded tables identical in every original column after the upgrade and after the repeat |
| Work directory on the SSD path | Refused with exit 69 before creating anything, because the SSD is absent |

The v40 database was made with the package's own migrator
(`IronroadDatabase.migrator.migrate(_, upTo: "v40-decay-pause")`), using the
rehearsal's build. It was seeded with one row in each of these tables:
`xp_award`, a 123.5-XP `xp_event`, `workout_log`, the Energy debit and outcome,
a terminal `game_event`, `game_event_skill_award`, `event_receipt` and
`equipment_drop`, as the outcome-source migration test does. It was then
switched to WAL and closed, which leaves no sidecar files, like a downloaded
snapshot. No live data was used. Both unit-test files also now pass under
macOS's default temporary directory: their expected paths are resolved, like
the helper's, through `/var` → `/private/var`.

One run of the build used about 3.8 GiB: 2.0 GiB of build products, about
0.75 GiB of package checkouts and repositories, 0.5 GiB of module caches and
0.4 GiB of package cache. The laptop had about 12 GiB free at the end, with
other work running. The scratch directory was deleted afterwards.

`snapshot_rehearsal.py` changed in two ways:

- `--build-work-root /absolute/path` names the root directly, and a bare
  `--build-work-root` still prompts.
- The local checks now select and check the root before anything is created
  on Fly. Before this, a laptop run without the switch took the snapshot and
  created the volume and Machine, and only then stopped at the rehearse step.

The SSD checks and the refusal to fall back are unchanged. Run on the laptop,
the default stopped with the new message, and the documented
`$PWD/.git/snapshot-rehearsal-build` root was accepted without anything being
created. The same path given from a linked worktree, where `.git` is a file,
is refused as not writable.

### Review round — 23 September, late evening

Review found one overlap: the tuple-based `Row` fix above duplicated PR #159,
and the two PRs conflicted. The branch now carries #159's two test files
unchanged, as described above. It was merged with master again, which added
`v49-visitor-arrival-push`, and the gates were rerun on the laptop from a fresh
work directory:

| Check | Result |
| --- | --- |
| Fresh empty database | Passed; 40 migrations through `v49-visitor-arrival-push` |
| Same synthetic v40 database, closed WAL without sidecars | Passed; appended v41, v42, v43, v45, v48 and v49; the ledger prefix was kept |
| Closed-WAL repeat without sidecars | Passed; nothing appended |
| Row-by-row comparison | All 11 seeded tables identical in every original column after the upgrade and after the repeat |
| Focused database suite, on every real run | 22 passed |
| The two `Row` suites | 18 tests in 2 suites passed |
| Whole Swift suite, same build | 2,586 tests in 306 suites passed |
| Helper and snapshot caller tests | 26 run, OK, 2 skipped (SSD only); ledger tests 6 passed |
| Work directory on the SSD path | Refused with exit 69 before creating anything |

The build directory measured 3.5 GiB and was deleted afterwards.

## SSD integration follow-up — 24 September

Resumed the laptop follow-up at `b3778a93` on the SSD machine. The snapshot
caller still rejected spaces in its checkout path, so it could not reach the
helper from the required external worktree. Its own SQLite reader also retained
`-readonly`, which failed on a closed WAL copy without sidecars even though the
shell helper was repaired. New regression tests reproduced both failures.

The obsolete checkout-path restriction is removed. Caller inspection now uses
an encoded SQLite URI with `mode=rw` and `PRAGMA query_only=ON`: required WAL
bookkeeping is allowed, SQL writes are refused, and missing databases are never
created. Paths containing spaces, `?` and `#` are covered. The release guide now
limits cleanup to an accepted attempt’s recorded `work_dir`, after checking
active users and preserving evidence; other labels and unresolved attempts stay.

Verification on Xcode 26.6 / Swift 6.3.3:

- 13 helper tests, 16 caller tests and 6 ledger tests pass. The new caller tests
  use real closed-WAL SQLite files and retain SQL-write and missing-file guards.
- The real helper migrates an empty synthetic database through v49. A fresh v40
  fixture upgrades through v49, then passes a closed-WAL repeat. Each helper run
  passes the 22 focused database tests. All original values in the five seeded
  tables remain unchanged, including the 123.5-XP event and its receipt.
- The real caller reads the migration ledger after each verification connection
  closes and removes the WAL sidecars. Its result matches the actual ledger.
- Independent review found no remaining actionable issues. Syntax, brand and
  whitespace checks pass. No Fly/Docker run, production snapshot, deployment or
  physical-device acceptance is claimed.

Evidence: `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/migration-rehearsal-20260924`
contains `caller-wal-red.log`, `caller-green.log`, `python-tests.log`,
`empty-rehearsal.log`, `final-v40-upgrade.log`, `final-v49-repeat.log`, the
before/after row snapshots and `receipt.json`. The prior task’s explicit SSD
build/cache directory was reused with no active compiler at pickup; no new
internal environment or cache was selected. Internal free space stayed about
47 GiB. Temporary unit fixtures were removed;
small synthetic fixtures and evidence are retained for review.

After merging current master at `f8bc9af0`, the full Swift suite passed:
2,618 tests in 308 suites. The real helper passed again through v49 with
22 database tests. Both generic simulator compile gates passed at that same
revision: Ironroad for iOS and IronroadWatch for watchOS, using installed
26.5 SDKs, two jobs and no code signing. These are compile checks; native
runtime behavior and physical-device acceptance remain unverified.

The scratch directory contains `post-merge-full-swift.log`,
`post-merge-rehearsal.log` and `native/qualification-receipt.md`, with exact
native commands, exit codes, logs and result bundles. Native outputs measured
3.6 GiB, all externally; final free space was 457 GiB external and 47 GiB
internal. Only rebuildable build/cache directories are Time Machine excluded.

Next action: review/merge PR #145, then obtain separate authorization for
snapshot-backed release qualification. Local implementation and verification
are complete; an unchanged future nightly session should select the next ready
unclaimed roadmap item instead of repeating these gates. The task remains
branch evidence.

## Renamed SSD follow-up — 24 September, morning

Ollie authorized the new mount `/Volumes/2TB_SSD_Storage`; its UUID is unchanged.
The caller, shell helper, SSD test fixtures and roadmap guard now use that path.
The caller again recognizes external paths and applies identity, mount,
writability, capacity and containment checks rather than treating them as local.
A real caller preflight passed without creating a directory or contacting Fly.

After resolving the generated-roadmap conflicts against master, source revision
`1f9edb4f` passed all 29 helper/caller Python tests, all 2,618 Swift tests in
308 suites, and fresh generic iOS and Watch simulator builds. Independent review
found no remaining issue in the mount correction. Earlier real synthetic v49
migration evidence above remains historical; this follow-up did not fetch a
production snapshot or repeat device/runtime qualification.

Fresh builds, dependencies and caches used
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ssd-path-rename-20260924/qualification`.
Status files record exit zero for Swift, iOS and Watch; logs and exact command
records are adjacent. Xcode temporarily allocated a 25 GiB compilation cache,
then released that allocation on close; retained outputs measured 6.9 GiB.
Final free space was about 430 GiB external and 38 GiB internal. The prior
build caches were retained, not rewritten after the volume rename.

PR #172 carries the general repository path update; PR #145 carries its own
migration-specific guards. The repair receipt also records the native Git hook,
automations, worktree repairs and Fleet's separate allocation-identity hold.
Local work is complete and pushed for review; production qualification still
requires separate authorization. Next unchanged nightly run may select a ready
unclaimed roadmap item instead of repeating these checks.

## Storage and continuation

Worktree: `/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/migration-rehearsal-portability`.
Evidence and scratch: `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/migration-rehearsal-20260923`.
`receipt.json` records ownership, paths, storage measurements and retention.
No production snapshot was copied, no service deployed, and no physical device
installed. A snapshot-backed release rehearsal remains a separate gate.

Measured on completion: scratch 4,011,624 KiB, worktree 528,468 KiB. SSD free
space was about 585 GiB; internal free space about 25 GiB (below the 30 GiB
warning threshold). The internal SwiftPM cache showed only about 4.5 MiB of
recent changes; macOS-managed swap was about 14 GiB and concurrent tasks were
active. Compiler jobs are limited to two. No internal bulk output was selected.
Build/cache/module-cache directories are Time Machine excluded; unique source
and evidence are retained. The disposable build can be reviewed for cleanup
after PR acceptance and an active-user check; no automatic deletion is scheduled.
Keep the small evidence for at least 90 days. The external test fixture receipt
records bounded copies and confirms temporary fixture directories were removed.
