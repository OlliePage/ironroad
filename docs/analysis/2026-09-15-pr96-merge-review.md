# PR #96 merge review — 15 September 2026

**Status: fixes verified and pushed; platform qualification still blocks merge.**
[PR #96](https://github.com/OlliePage/ironroad/pull/96) had no review comments
or inline questions when inspected. Its two unchecked items were the pinned
Linux suite and Docker image build. The branch also conflicted with master.

## Review outcome

| Finding | Resolution and evidence |
|---|---|
| Generated roadmap pages conflicted with master | Merged current master and regenerated both pages from the merged graph. No generated HTML was hand-edited. |
| A changing manifest/source/fixture could publish misleading provenance | Decode and hash the same manifest bytes; fingerprint sources, dependency lockfile and fixtures before calculation; compare before atomic publication. Four mutation cases failed before the fix and pass after it; aborted runs leave no published output or staging directory. |
| The advertised external-build helper rejected a mounted SSD | `diskutil` supplies `MountPoint`, not `Mounted`, on this Mac. The helper now checks the exact mount point with the existing UUID, writability and reserve checks. Two stdlib tests cover acceptance and invalid metadata. |
| Current-master replay tests did not compile | Used the existing Sendable row snapshot for the held-workout attribution assertion and explicit Double intermediates for two expected-peak assertions. The original queries, values and comparisons remain intact. |

The independent review traced scoring reuse, equipment chronology, seed
pairing, censoring of unreached milestones, manifest validation and offline
isolation. It found no further demonstrated scoring defect. The coordinator
reviewed the corrections and ran the full suite and actual CLI acceptance.

## Visual extension after this review

The user approved adding browser curves to this PR. The
[visual verification record](2026-09-15-calibration-visual-report.md) records
source `69f4e9a`, 2,205 passing tests, browser checks and two identical 448-career
runs including HTML. The evidence below remains the earlier review checkpoint;
it is not relabelled as the visual extension run. Platform gates remain pending.

## Fresh evidence at the review checkpoint

Code source: `f857401695e3a7017639a1b80312c9bec9d78fa3`. Later integration
and handoff commits change roadmap/documentation only.

- Apple Swift 6.2.3: **2,198 tests in 256 suites pass**, including replay,
  historical workouts, actual CLI output and all four mutation cases. No
  unexpected skips. The final run used the freshly built products; this is
  not a claim based only on the old PR's 2,171-test result.
- Storage helper: **2 stdlib tests pass**, with the valid-metadata failure
  reproduced before the one-line correction.
- Two actual CLI runs each completed **390 groups / 780 careers**, covering
  all 50 candidates at the full horizon with seeds 0 and 1. JSON, CSV and
  Markdown output are byte-identical between these two runs.
- Compared with the retained current-master qualification: **all 780 career
  records, 50 candidate definitions, 390 groups and 1,900 numeric panels
  match exactly**. Fixture and manifest hashes and adaptation records match.
- The original 99,840-career screen remains pinned to its original source.
  This review did not rerun or relabel that 256-seed screen.

The [machine-readable review receipt](2026-09-15-pr96-review-receipt.json)
retains both source fingerprints, the exact comparison and repeat-run hashes.

## Questions closed within E0

**Does the new current scoring version invalidate the v2 controls?** No.
Master now selects v3 for timed holds, while E0 explicitly selects registered
v2 for its historical controls and experimental base. The exact numeric
comparison above confirms the integration did not change these experiments.
No v2/v3 runtime constants, migrations, catalogue or saved progress changed.

**Must E0 select new rewards before it can merge?** No. Its work order delivers
measurement, with E1 responsible for the product contract. The lower-base
candidates still yield 0–1 starting Kinetics on the representative fixture,
versus the 5–10 target. Keep 4,000 XP per Kinetic fixed; E1 must resolve that
starting-reward conflict, early equipment usability, loot basis/probabilities
and current-versus-peak equip requirements with the user. This review does
not select constants, activate personal-record bonuses or rescore history.

**Does the provenance guard attest to a prebuilt binary?** No. The documented
contract is to build and run from the same unchanged worktree. Endpoint hash
checks detect persistent input edits, not an edit/revert between checks.
`sourceRevision` identifies the checkout; it is not an embedded build identity.

## Gates still owed

| Gate | Current result |
|---|---|
| Pinned Swift 6.2.4 Linux full suite | Pending. Existing Docker app was absent and its socket refused connections. A separate Colima backend was installed and booted, then stopped before testing. |
| Dockerfile image build | Pending; no image-build success is claimed. |
| Current-source macOS Release server build | Pending. The older integration's passing Release build remains historical evidence only. |

During setup internal free space fell from about 31 GiB to 15 GiB alongside
concurrent work and swap growth. The task VM was stopped and its root disk
moved to the verified SSD with a SHA-256 comparison. All VM disks and build
layers are now external; only about 19 MiB of control metadata remain locally.
Internal free space recovered to about **19 GiB**, below the workspace rule:
“defer new disk-heavy work below 20 GiB.” The resume preflight refuses this
state. No user override was received during the review. No other application,
worker, existing Docker data or retained earlier E0 scratch was removed.

Once at least 20 GiB is free, the prepared local runner can execute the
remaining gates without changing production:

`python3 /Users/olliepage/Developer/ironroad/.claude/worktrees/progression-calibration/.Codex/state/pr96-platform-gates.py`

It prompts for a step or all steps, prints commands, logs actual results and
checks the SSD UUID, writability and both disk locations. Source and Git
metadata are read-only container mounts; Linux build/test scratch uses
run-owned volumes. Docker receives only an allowlisted archive of committed
build inputs, not local credentials or agent state. The runner is syntax-
checked and its low-space refusal executed; its Linux/image/release steps
are prepared, **not yet qualified**. Inspect failures and stop the task VM
before handoff; do not turn an unexecuted command into a checked PR gate.

## Artifacts and handoff

Owner: PR96 merge review, `Codex/progression-calibration`, 15 September 2026.
The approved SSD UUID was verified as
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851` and writable with ample reserve.

| Artifact | Location / disposition |
|---|---|
| Fresh CLI runs | `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/pr96-qualification/acceptance-a` and `acceptance-b`; about 101 MiB each, exact hashes in the receipt. |
| Disposable VM and downloads | Same run root, `container-cache` and `brew-cache`; about 39.3 GiB and 87 MiB allocated. Both excluded through Time Machine's supported control. VM stopped. |
| Control metadata | `/Users/olliepage/.ironroad-pr96-colima`; root disk and data-disk locations point to the task SSD. Preserve until qualification is complete. |
| Environment receipt and logs | Worktree `.Codex/state/pr96-environment-receipt.json`, `pr96-*.log`, `pr96-platform-gates.py`, `pr96-compare.py`. No secrets included in committed receipts. |
| Regression fixtures | Exact source allowlists and byte budgets recorded in `.Codex/state/pr96-provenance-regression-receipt.md`; all temporary copies removed and verified. |

Review retained task scratch on **22 September 2026** after platform
qualification. Keep failure evidence through resolution and for 14 days
thereafter; keep small committed evidence at least 90 days. Earlier E0
artifacts retain their original holds. This record grants no blanket deletion
authority. The unused short socket alias `/tmp/ironroad-pr96-colima` points
only to this task's external cache and may be removed with task cleanup.

The public roadmap mirror is published via the repository helper's HTTPS
remote option. The separate Claude Artifact tool is unavailable; its private
preview is not claimed as refreshed. Hosted Actions remain disabled.
