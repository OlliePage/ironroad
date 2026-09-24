# Renamed SSD path repair — 24 September 2026

Ollie authorized replacing the old space-containing mount path with
`/Volumes/2TB_SSD_Storage` everywhere it controls current work. The physical
volume is unchanged: UUID `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`.
All new work and output paths remain under its `MacOffload` directory.

## Repository change

The roadmap storage guard, calibration runner and test fixture, logged-exercise
art helper, armoury-sheet helper, agent instructions and active run instructions
now use the renamed mount. UUID, mount-point, write-access and capacity guards
remain in place. AGENTS.md and CLAUDE.md remain identical.

Historical receipts and completed-run records retain their original paths.
To locate those artifacts on this machine, replace the old mount prefix with
`/Volumes/2TB_SSD_Storage`; this mapping does not alter their recorded evidence.
Previously compiled Swift/Xcode caches may contain absolute paths and require
fresh external build directories; no binary caches were edited in place.

## Local control repairs

- Updated the global Codex and Claude storage instructions.
- Updated the Ironroad nightly and paused Factory overnight automation prompts
  through the app, preserving schedules, target tasks and active/paused state.
- Retargeted the Git-native pre-push hook to this retained repair worktree after
  verifying identical hook/guard code and a path-only storage change. The repair
  worktree must remain until the hook is pointed at adopted source.
- Updated and validated the disabled Factory heartbeat LaunchAgent definition;
  it was not loaded or restarted.
- Repaired 36 Ironroad and 100 other non-Fleet Git worktree registrations using
  Git's repair command, preserving source, branches, HEADs and locks.
- Retargeted 16 compatibility symlinks only after confirming the renamed
  destinations existed and the original link targets had not changed.

44 existing Fleet-managed registrations remain held: the watcher is running,
the durable policy and 257 unreleased allocation permits still name the old
root, and the installed runtime exposes no supported rename/rebind command.
The Fleet operator must coordinate a guarded runtime migration before those
registrations are repaired; changing only the Git pointers would leave the
allocation authority inconsistent. This task does not start or stop Fleet.
The heartbeat source default is corrected separately in
[Fleet PR #688](https://github.com/hearth-care/fleet-foundry/pull/688); the
disabled LaunchAgent now points at that verified helper after a byte comparison
proved its only change is the mount constant. It remains unloaded. Retain that
helper worktree until the LaunchAgent is pointed at adopted source.
Missing
retired registrations were retained, not recreated or pruned. The owning run's
receipts record the remaining paths and the supported-repair investigation.
The primary Ironroad checkout remains at its existing internal location while
its separate ownership-aware relocation is pending; this task repairs a volume
rename and does not move primary checkouts or live services.

## Verification and receipt

37 roadmap tests and four calibration storage tests pass. The real roadmap
preflight resolves to the renamed SSD, with its UUID and mount checks enabled.
Brand, changed-Python syntax, whitespace and LaunchAgent plist checks pass.
No product runtime behavior changed, and no native/device qualification is
claimed by this path-only task.

Evidence and bounded rollback copies:
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/ssd-path-rename-20260924`.
The run started with 438 GiB free externally and 35 GiB internally, with a
1 GiB allowance for the isolated checkout and small receipts; no dependency
installation or build cache was needed. Preserve small receipts for 90 days;
review bounded control-file backups after acceptance. No source was deleted.
