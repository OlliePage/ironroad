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
`--build-work-root` switch prompts for an explicit laptop path.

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
