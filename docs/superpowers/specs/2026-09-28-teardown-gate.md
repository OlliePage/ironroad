# Teardown before a roadmap item counts as done

Ollie, 28 September 2026: "we're not cleaning up after ourselves … no matter how big the space is, it's inevitably going to get clogged up." That morning the 2 TB SSD fell to 8 GB free during a production release rehearsal. 108 GB of it was rebuildable build output in `Scratch/ironroad/`, left by 72 finished tasks from 15–26 September. Agents follow the roadmap contract because hooks enforce it, so teardown goes into that contract: an item cannot be marked `merged` or `live` while the resources used to build it are still on disk.

## Conventions this relies on

- Each roadmap item builds in `MacOffload/Development/Scratch/ironroad/<node-id>/` and, when it needs one, a worktree at `MacOffload/Development/Worktrees/ironroad/<node-id>` on branch `claude/<node-id>` (or any branch recorded on the node). Builders already follow this. CLAUDE.md and AGENTS.md state it.
- **Build output** means directories the tools regenerate on demand, identified by name: `DerivedData`, `dd`, `derived`, `derived-data`, `.build`, `spm`, `spm-packages`, `SourcePackages`, `build`, `cache`. Logs, reports, receipts, screenshots, database copies and anything else are never touched.

## Behaviour

1. **`claim.py <id> --teardown`** runs from any checkout. It:
   - deletes build-output directories under `Scratch/ironroad/<id>/` (at any depth up to 3) and at the top level of the item's worktree. It refuses any directory that a running process has open, which it checks with `lsof +D` limited to that directory, and reports it instead;
   - removes the item's worktree with `git worktree remove` (never `--force`), only when it has no uncommitted or untracked changes and its HEAD is contained in `origin/master` (after a fetch). Otherwise it says why and leaves it. When the worktree is the current checkout, it leaves it and prints the exact command to run from elsewhere;
   - appends an evidence line to the node: `teardown YYYY-MM-DD: freed N.N GB; worktree removed|kept (<reason>)`, then saves and rebuilds like every other write.
2. **Gate.** `claim.py <id> --release merged|live` refuses when either of these holds:
   - build output still exists under `Scratch/ironroad/<id>/` or at the top level of the item's worktree;
   - the item's worktree still exists and is not the current checkout.

   The refusal names what is left and the `--teardown` command. A release to `branch`, `paused`, `designed`, `open`, `blocked` or `out` is not gated, because review fixes still need the build.
3. **Recorded escape.** `--release merged|live --keep-resources "<reason>"` bypasses the gate, and the node's evidence records the reason (for example, a rehearsal Machine kept until sign-off). An empty reason is refused.
4. **Nightly sweep for abandoned work:** `python3 tools/roadmap/teardown.py sweep [--dry-run] [--root PATH]`. The default root is `MacOffload/Development/Scratch`, covering all repositories. It deletes build-output directories more than 48 hours old by newest mtime anywhere inside, found up to depth 4, that no process has open. It also deletes build output at the top level of worktrees under `MacOffload/Development/Worktrees/` that has not changed for 48 hours. It never removes worktrees, and never deletes outside those roots or by any other name. It verifies the SSD UUID first, as `storage.py` does, and exits non-zero without touching anything if the SSD is missing. Each run appends a receipt, with time, every path and size, and total freed, to `MacOffload/Development/Scratch/_sweeps/YYYY-MM.log`.
5. **Install:** `python3 tools/roadmap/teardown.py install-schedule` writes `~/Library/LaunchAgents/com.clonway.scratch-sweep.plist` to run the sweep daily at 04:30 and loads it with `launchctl bootstrap gui/$UID`. `uninstall-schedule` reverses that. Both print what they do. Ollie approved the nightly sweep on 28 September 2026.

## Not in scope

Deleting worktrees in the sweep, `.git/ironroad-rehearsals` database copies, Fly rehearsal Machines and volumes, simulator data, and other repositories' own contracts, which the sweep covers but no gate does.

## Tests (tools/roadmap/tests/test_teardown.py, stdlib unittest, temp dirs only)

- Teardown deletes only build-output names and keeps logs next to them. Build output that a process has open is kept and reported (the lsof call is injected as a stub).
- A dirty worktree is kept, and so is one whose HEAD is not in origin/master. A clean, merged one is removed. Use a temp git repo with a fake origin.
- The gate refuses `merged` while build output remains and allows it after teardown. `--keep-resources` with a reason passes and is recorded, and an empty reason is refused.
- The sweep respects the 48-hour age, ignores other names, and refuses when the root is outside the allowed prefix. `--dry-run` deletes nothing.
- A `branch` release is never gated.

## Plan

- [ ] Claim `pl-teardown-gate` (new node, platform, M) connected into `qa-release-rehearsal`; open a draft PR with this spec.
- [ ] `tools/roadmap/teardown.py`: path rules, build-output finder, open-file check, worktree lookup and removal, sweep, and the schedule installer. Tests first.
- [ ] Wire `--teardown`, the gate and `--keep-resources` into `claim.py`. Tests.
- [ ] CLAUDE.md and AGENTS.md (kept identical): add rule 2a under the roadmap contract, "Tear down before merged/live". Update the builder brief conventions.
- [ ] Dry-run the sweep against the real SSD and attach the output to the PR.
- [ ] Release to branch, ready the PR, review, merge, then run `install-schedule`.
