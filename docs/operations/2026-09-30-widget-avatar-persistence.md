# Widget avatar persistence — 30 September 2026

## Cause and change

The supplied Home Screen screenshot retains skill levels but shows Appearance unavailable at 1 hour 41 minutes. `SkillsWidgetSnapshot.portrait(at:)` discarded equipment portraits after 3,600 seconds; `SkillsWidgetProvider` explicitly scheduled that expiry. The phone restored the portrait by publishing a fresh equipment reading when opened.

The portrait now remains the last validated same-account appearance regardless of elapsed time. The timeline still schedules the skills stale label. Equipment changes replace the portrait through the existing publisher. Generation matching, finite timestamps, future-date rejection, unknown equipment handling and account/disconnect revocation remain in place. No schema migration, networking or background refresh is needed.

This fixes age-based disappearance while the app is closed. A separate existing cold-launch limitation remains: the phone publisher starts a fresh generation, and an offline equipment refresh cannot restore the old portrait. That lifecycle has not been changed or claimed as fixed.

## Verification

- Production Swift probe failed before the fix with `FAIL: portrait survives the one-hour stale boundary`.
- Production probe passes after the fix: both portraits are saved and reloaded through a fresh store reader at 3,599, 3,600, 6,060, 86,400 and 604,800 seconds. Account revocation, late writes, future/nonfinite/mixed equipment, unknown equipment, skill validity and deep links are checked.
- Native test coverage updated for failed equipment refresh retaining the original appearance, and added for both persisted portraits and revocation.
- Swift parse check passed for the widget provider and native test source; art validation and roadmap freshness checks passed.
- Independent read-only review found no blocking findings.
- Shared Swift suite: all 3,360 tests in 381 suites passed (16.822 seconds of test execution; build 248.82 seconds), exit 0. This suite does not execute the UIKit widget publisher tests. Existing unused-variable compiler warnings were emitted in unrelated tests.
- Native Simulator tests: unavailable. A bounded `simctl list devices booted` attempt timed out. The Xcode 27 wrapper was waiting on `xcodebuild -runFirstLaunch`; the task-owned pending processes were stopped. No simulator/runtime installation was pursued. Native widget rendering and signed physical Home Screen acceptance remain unverified.

## Storage and handoff receipt

Owner: this Codex widget-avatar-persistence task, branch `Codex/widget-avatar-persistence`.
Base: `d76d4a07` from freshly fetched `origin/master`.
Worktree: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/widget-avatar-persistence`.
Scratch: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-widget-avatar-persistence`.
Reusable package cache: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Cache/swift`.

Verified volume UUID `F4A058E2-EB97-4268-A3B0-E4D8147C3AD2`, writable; initially 913 GiB external and 76 GiB internal free. Build, compiler-module cache and per-process temporary paths are explicitly external. The Swift build directory, compiler cache and reusable Swift cache are excluded with `tmutil addexclusion`; unique work and reports are not excluded. Allow up to 8 GiB external growth for this run, leaving ample concurrent-job reserve.

No diagnostic source/state copies were made. Invented test fixtures contain no player data. Retain the small red/green/test logs and this report for at least 90 days. Build outputs remain held for native qualification/review; task owner should review removal after PR acceptance, preserving unique work. Review deadline: 14 October 2026. Do not delete the worktree while its PR is open.

The repository's paired instruction files now reference the current approved SSD path/UUID. Roadmap scratch is selected explicitly using `IRONROAD_ROADMAP_SCRATCH_ROOT`. Roadmap changes travel in the PR under the current no-direct-main policy. The legacy Claude artifact publisher is unavailable in this session; no live preview publication is claimed.

Final storage measurement:

```text
938M	/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/widget-avatar-persistence
3.2G	/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-widget-avatar-persistence
419M	/Volumes/1TB_SSD_Storage/MacOffload/Development/Cache/swift
Filesystem        Size    Used   Avail Capacity iused ifree %iused  Mounted on
/dev/disk3s1s1   228Gi    13Gi    75Gi    15%    484k  786M    0%   /
/dev/disk5s1     931Gi    22Gi   909Gi     3%    392k  9.5G    0%   /Volumes/1TB_SSD_Storage
```

Internal free space moved by roughly 1 GiB during the run. Checked internal SwiftPM cache and Xcode DerivedData: both remain 0 bytes; existing CoreSimulator data is 4 KiB and framework modification time predates this run. No task build/cache fallback was found; the remaining system-wide free-space variation is unattributed.
