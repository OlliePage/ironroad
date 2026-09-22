# Legacy decay account isolation — 16 September 2026

The legacy decay evaluator must use an Energy outcome only when its account
matches the XP event. Previously, a foreign pending outcome suppressed decay;
a foreign finalized outcome changed the peak from which decay was calculated.

## Scope and implementation

Roadmap node: `pr-decay-account-isolation`, under the existing decay work.
Branch: `Codex/decay-account-isolation`, based on `f98e786a`.

The legacy evaluator's Energy join now requires account equality. The chronological
projection already reads Energy outcomes by account and workout ID. This repair
requires no migration and does not change the decay formula or scoring versions.

The schema still keys workout parent rows globally. The public append API does
not support two earned awards sharing an ID. However, XP events and Energy
outcomes have independent account columns, and their foreign keys permit the
legacy mismatch exercised here. This is a repair at the database read boundary,
not a claim that normal ingestion currently produces duplicate account IDs.

The same branch fixes an existing build error in `SkillDecay.PauseRules`: a
public default argument referenced private `secondsPerDay`. The equivalent
literal expression preserves the 28-day allowance. The failure was observed on
Swift 6.2.3 before the account regression could run.

## Verification

- macOS ARM64, Swift 6.2.3: `scripts/test.sh` passed **2,339 tests in 276 suites**.
- Before the join fix, the foreign pending and foreign applied cases failed with
  four assertions; matching-account controls and eight existing tests passed.
- After the fix, all four new cases passed within the full suite.
- Existing pause tests passed with the unchanged four-week allowance.
- Independent source/test review: no actionable findings.
- Roadmap generated-page validation and whitespace checks passed.

Logs: `red.log` (pre-existing compiler failure), `red-regression.log` (observed
account-isolation failures), and `green-full.log` (full suite success), under the
scratch path below. Compiler warnings in unrelated existing files remain.

The new parameterized regression uses a real migrated SQLite database with
foreign keys enabled. It covers foreign pending/applied and matching-account
pending/applied outcomes, checks persisted removal and other-account isolation,
and repeats evaluation to prove idempotency. A one-day grace and one-day
half-life make the expected removals explicit: 50,000 XP for a neutral 100,000
peak, 12,500 for a locally reduced 25,000 peak, and zero while local Energy is
pending.

The initial build failed on the public default argument above. Docker is
installed but its selected daemon is unavailable; Linux and image qualification
have not run. No native UI, deployment, device installation or production data
mutation is included.

This change prevents future cross-account contamination. Previously materialized
incorrect legacy decay rows are not repaired; any historical remediation needs
its own snapshot, rehearsal and approval. PR #104 owns adjacent history, totals,
ledger Energy joins; preserve that independent work.

## Master integration — 21 September 2026

Merged master `9b4e5d3aadc292c68e931417105aa7c972c46d19` into the existing
PR #106 branch from `f0c22e0449c43d26ee49f01642a86680c9dc34a0`, using a
normal merge with **no conflicts**. Master’s Power, client, updater, roadmap
and other changes are preserved. Against that master, the branch retains only
the original scoped Energy join, its regression test and this qualification report.

The merged tree passes **2,349 portable Swift tests in 278 suites** on macOS
ARM64. This includes the four account-isolation cases and existing pause tests.
The roadmap generated-page check and whitespace check also pass; no roadmap
status was changed or released by this integration.

Evidence: `integration-master-20260921.log` and `verify-integration.py` in the
existing external scratch directory listed below. The adjacent `receipt.json`
records the resulting merge head, push verification and storage measurements.
The same explicitly external build, cache, module and temporary paths were reused.

**Linux/image qualification remains pending.** This integration did not run
Docker/Linux or native platform checks, install runtimes, merge PR #106 into
master, deploy anything or repair previously materialized decay rows.

## Qualification continuation — 22 September 2026

The source and tests remain identical to `06396d17`; the continuation first merged roadmap-only master `247aa4b9` and refreshed the claim. Independent review found no actionable source or regression defect. Its record is `.Codex/state/review-pr-106-20260922.md` in the parent worktree.

The unsigned generic Watch Debug build passes on Xcode 26.6. Exact-parent evidence is `native-20260922/watch-compile.log` and `watch-compile.xcresult` in the parent scratch directory. This proves compilation only. The exact-parent iOS attempt exits 70 before compilation because Xcode reports that iOS 26.5 is not installed (`native-20260922/ios-compile.log` and its result bundle). The repository requires both Apple compile gates after integration, so the iOS gap remains a **pre-merge hold**, even though this repair changes only server code.

The existing `pr96` Colima VM was recovered using its task-specific Docker endpoint; its root disk, data disk and downloads resolve on the approved SSD. The pinned Swift 6.2.4 image was already cached. The exact `06396d173ba449c88ea0d7bae5763ca696d49cba` source export passes **2,349 tests in 278 suites** on ARM64 Linux Swift 6.2.4 and SQLite 3.37.2. All 732 exported file hashes and the source revision remain unchanged after testing; no unexpected source files or isolated provenance fixtures remain. The pinned image digest is `194964e01e2d1ad9bb51f547fb7edf91c01c48be6c7a16cd62ec7f1e1ef16b36`. This clears the pinned Linux test hold, not the exact production-image startup gate. Evidence is in sibling scratch `weekly-decay-digest-20260916/linux-20260922/parent-06396d17/`, including `linux-full.log` and `source-receipt.json`. The shared Docker context remains unchanged.

No release image startup, production deployment, physical-device installation or historical data repair is qualified by these checks. Those retain the production runbook's separate gates.

## Nightly continuation

The roadmap node is paused on its preserved branch pending the missing iOS compile gate; PR #106 remains open. A thread continuation named **Ironroad nightly implementation** is active daily at 02:00 in the configured UK timezone. Resume the unfinished platform qualification first; refresh its remote state before proceeding. The dependent `nt-decay-warnings` implementation is preserved in PR #114. Recheck platform availability before repeating qualification; when the same external blocker remains, preserve this checkpoint and advance another ready, unclaimed item with settled requirements.

The Mac must be on, the desktop app running and the approved SSD mounted for
local work. Report completed work, meaningful changes, failures or decisions;
remain quiet when the state is unchanged.

## Storage and retained evidence

Owner: Codex task `01a0a92a-ccfd-7d52-98c9-20b1f5e8503a`.
Verified volume UUID: `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`.
Initial free space: approximately 38 GiB internal and 811 GiB external.
After verification: 37 GiB internal and 807 GiB external. Measured outputs:
446 MiB worktree, 2.7 GiB scratch/build, 531 MiB reusable Swift cache.
Estimated peak growth: 5 GiB external, including 462,356,697 bytes of tracked
source. No production database or live agent state copied. The full suite created
bounded provenance fixtures (243,213 bytes each), then removed them; paths and
verified removal are recorded in the adjacent receipt.

- Worktree: `/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/decay-account-isolation`
- Logs/build/temp and receipt: `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/decay-account-isolation-20260916`
- Swift cache/modules: `/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swift/decay-account-isolation`

Swift scratch, cache, configuration, security, module cache and process temp
paths are explicitly external. The build directory and disposable cache have
verified Time Machine exclusions; the source worktree is not excluded. The
existing internal Swift cache directories predate this run and were not relocated.

Retain unique source and this report. Review rebuildable artifacts on September
18 after qualification and an active-user check. Preserve unresolved failure
logs until resolved plus fourteen days, and small reports at least ninety days.
No deletion is authorized by the review date alone.

## Roadmap publication

The claim and branch release reached master and the public Pages mirror using the supported
HTTPS remote override after default SSH authentication failed. The generated
Claude artifact preview is retained under external roadmap scratch; no callable
Claude artifact publisher is available in this session, so that separate mirror
has not been refreshed.
