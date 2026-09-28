# Teardown before a roadmap item counts as done

Ollie, 28 September 2026: "we're not cleaning up after ourselves … no matter how big the space is, it's inevitably going to get clogged up." That morning the 2 TB SSD fell to 8 GB free during a production release rehearsal. 108 GB of it was rebuildable build output in `Scratch/ironroad/`, left by 72 finished tasks from 15–26 September. Agents follow the roadmap contract because hooks enforce it, so teardown goes into that contract: an item cannot be marked `merged` or `live` while the resources used to build it are still on disk.

## Conventions this relies on

- Each roadmap item builds in `MacOffload/Development/Scratch/ironroad/<node-id>/` and, when it needs one, a worktree at `MacOffload/Development/Worktrees/ironroad/<node-id>` on branch `claude/<node-id>` (or any branch recorded on the node). Builders already follow this. CLAUDE.md and AGENTS.md state it.
- **Build output** means directories the tools regenerate on demand, identified by name: `DerivedData`, `dd`, `derived`, `derived-data`, `.build`, `spm`, `spm-packages`, `SourcePackages`, `build`, `cache`. Logs, reports, receipts, screenshots, database copies and anything else are never touched.

## Behaviour

1. **`claim.py <id> --teardown`** runs from any checkout. It:
   - deletes build-output directories under `Scratch/ironroad/<id>/` (at any depth up to 3, all ten names) and, in the item's worktree, only a top-level `.build` or `DerivedData` that `git check-ignore` confirms is actually ignored there — a worktree holds real tracked source, and a directory literally named `build` or `cache` could legitimately be checked in, so those names are never touched inside one, unlike Scratch. It refuses any directory that a running process has open (see the lsof note below) and reports it instead;
   - removes the item's worktree with `git worktree remove` (never `--force`), only when it has no uncommitted or untracked changes, no ignored files other than known regenerable build output (a stray `.env`, `qa/data/`, `Secrets/`, `*.p8`, a private settings file all block removal — `git status --porcelain` never lists ignored paths, and `git worktree remove` deletes them anyway), no worktree nested under it, and its HEAD is contained in `origin/master` (after a fetch). Otherwise it says why and leaves it. When the worktree is the current checkout, it leaves it and prints the exact command to run from elsewhere;
   - verifies the SSD identity first, the same as the sweep, and refuses a symlinked or escaping Scratch/worktree path rather than following it;
   - appends an evidence line to the node: `teardown YYYY-MM-DD: freed N.N GB; worktree removed|kept (<reason>)`, then saves and rebuilds like every other write.
2. **Gate.** `claim.py <id> --release merged|live` refuses when either of these holds:
   - build output still exists under `Scratch/ironroad/<id>/` or at the top level of the item's worktree (the same restricted `.build`/`DerivedData` check as `--teardown`);
   - the item's worktree still exists and is not the current checkout.

   The refusal names what is left and the `--teardown` command. A release to `branch`, `paused`, `designed`, `open`, `blocked` or `out` is not gated, because review fixes still need the build. `--teardown` and `--release` cannot be given on the same call — run teardown, then release, separately.
3. **Recorded escape.** `--release merged|live --keep-resources "<reason>"` bypasses the gate, and the node's evidence records the reason (for example, a rehearsal Machine kept until sign-off). An empty reason is refused, and so is a non-empty one attached to any status other than `merged`/`live`.
4. **Nightly sweep for abandoned work:** `python3 tools/roadmap/teardown.py sweep [--dry-run] [--root PATH]`. The default root is `MacOffload/Development/Scratch`, covering all repositories except `Scratch/fleet-qa`, which Fleet retains on its own schedule. It deletes build-output directories more than 48 hours old — by the latest of mtime *and* ctime found anywhere inside, so a tree copied with preserved old mtimes (`cp -p`, `rsync -a`) is not mistaken for stale — found up to depth 4, that no process has open, re-confirmed with a fresh check immediately before each delete to close the race between evaluation and deletion. **The sweep never touches `Worktrees` at all** — teardown of a worktree's build output is the merged/live gate's job, not the sweep's, so a worktree's own build output is only ever cleared by `--teardown`. `--root` must resolve inside the Scratch root (not merely somewhere on the approved SSD) and must not be a symlink. It verifies the SSD UUID first, as `storage.py` does, and exits non-zero without touching anything if the SSD is missing, or if a global `lsof` snapshot comes back implausibly small (fewer open files than a booted Mac ever has, meaning lsof itself cannot be trusted). A per-directory `rmtree` failure is logged and does not stop the rest of the run. Each run appends a receipt incrementally as it deletes, with time, every path and size, any errors, and total freed, to `MacOffload/Development/Scratch/_sweeps/YYYY-MM.log`.
5. **Install:** `python3 tools/roadmap/teardown.py install-schedule` writes `~/Library/LaunchAgents/com.clonway.scratch-sweep.plist` to run the sweep daily at 04:30 and loads it with `launchctl bootstrap gui/$UID`, having first run `launchctl bootout` so re-running install-schedule is idempotent. Refuses unless run from the primary checkout. `uninstall-schedule` reverses that. Both print what they do. Ollie approved the nightly sweep on 28 September 2026.

## Not in scope

`.git/ironroad-rehearsals` database copies, Fly rehearsal Machines and volumes, simulator data, and other repositories' own contracts. Worktrees are not merely "not deleted" by the sweep — the sweep never enters `Worktrees` at all; only the gate/`--teardown` path touches a worktree, and only its `.build`/`DerivedData`.

## Tests (tools/roadmap/tests/test_teardown.py, stdlib unittest, temp dirs and real disposable git repos only)

- Teardown deletes only build-output names and keeps logs next to them. Build output that a process has open is kept and reported (lsof is always a stub in tests).
- A dirty worktree is kept, and so is one whose HEAD is not in origin/master, one holding non-regenerable ignored files (the real case: `qa/data/qa.env` and `qa.sqlite`), or one with a nested worktree under it. A clean worktree with only regenerable ignored output is removed. Real disposable git repos with a fake origin and a realistic `.gitignore`.
- In a worktree, only `.build`/`DerivedData` confirmed ignored by `git check-ignore` are candidates; `build`/`cache` are never touched there even when present.
- The gate refuses `merged` while build output remains and allows it after teardown. `--keep-resources` with a reason passes and is recorded; an empty reason, or one attached to a non-merged/live status, is refused. `--teardown` combined with `--release` is refused.
- `is_stale` is not fooled by a preserved-but-stale mtime when ctime is fresh (simulating a copied tree), and is confirmed to check both mtime and ctime.
- The sweep respects the 48-hour age, ignores other names, never touches Worktrees, excludes `fleet-qa`, refuses a symlinked root or one outside the Scratch root, re-checks staleness and a fresh lsof snapshot immediately before each delete, records a per-directory delete error without stopping the batch, and writes its receipt incrementally. `--dry-run` deletes nothing.
- An implausibly small lsof snapshot is treated as untrustworthy (everything counts as open). The CLI rejects an unknown flag (a typo can never fall through into a real sweep) and a `--root` missing its value.
- Node ids are validated against `^[a-z0-9][a-z0-9-]*$` before touching any path.
- A `branch` release is never gated.

## Revision, 28 September 2026 — independent safety review

An independent review of the first implementation found one blocker and twelve should-fix items before this shipped; all are folded into the behaviour above and covered by tests. The blocker: worktree removal checked `git status --porcelain` without `--ignored`, so a worktree holding real credentials or a QA database (the `log-lifts` worktree's `qa/data/qa.env` and `qa.sqlite`) looked "clean" and `git worktree remove` would have deleted them along with everything else. The should-fixes covered: dropping worktrees from the nightly sweep entirely; refusing to follow a symlinked or escaping Scratch/worktree path; re-checking lsof and staleness with a fresh snapshot immediately before each delete rather than trusting an earlier pass; handling a per-directory `rmtree` failure without aborting the batch and writing the receipt incrementally; a stricter CLI that rejects unknown flags and validates `--root`; weighing ctime as well as mtime so a freshly copied tree isn't mistaken for stale; restricting worktree-side teardown to `.build`/`DerivedData` confirmed ignored by `git check-ignore` (never `build`/`cache`, which can be real tracked source there) and adding the SSD identity check to `--teardown` as well as the sweep; guarding `install-schedule` to the primary checkout and making it idempotent (bootout before bootstrap) with a properly escaped plist; validating node ids before they reach any path; distrusting an implausibly small lsof snapshot; refusing to combine `--teardown` with `--release`, and refusing `--keep-resources` on any status other than merged/live; and excluding `Scratch/fleet-qa` from the sweep, since Fleet retains that on its own schedule.

## Plan

- [x] Claim `pl-teardown-gate` (new node, platform, M) connected into `qa-release-rehearsal`; open a draft PR with this spec.
- [x] `tools/roadmap/teardown.py`: path rules, build-output finder, open-file check, worktree lookup and removal, sweep, and the schedule installer. Tests first.
- [x] Wire `--teardown`, the gate and `--keep-resources` into `claim.py`. Tests.
- [x] CLAUDE.md and AGENTS.md (kept identical): add rule 2a under the roadmap contract, "Tear down before merged/live". Update the builder brief conventions.
- [x] Dry-run the sweep against the real SSD and attach the output to the PR.
- [x] Independent safety review: one blocker and twelve should-fixes, all fixed and tested (see the revision note above).
- [ ] Release to branch, ready the PR, review, merge, then run `install-schedule`.
