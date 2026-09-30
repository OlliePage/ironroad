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
- Original environment: native Simulator tests were unavailable. A bounded `simctl list devices booted` attempt timed out. The Xcode 27 wrapper was waiting on `xcodebuild -runFirstLaunch`; the task-owned pending processes were stopped. No simulator/runtime installation was pursued. Native widget rendering and signed physical Home Screen acceptance remain unverified.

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


## Native qualification on the 2 TB SSD Mac — 30 September 2026

The prior first-launch blocker is resolved on this machine. At submitted code
`b70bf976a1e5f8741ffe05d68ec4aa4ba7807f8b`, the native
`IronroadTests/PhoneSkillsWidgetTests` suite passed all 11 tests with zero failures
and zero skips on iPhone 17e / iOS 27.0 (arm64), built with Xcode 27. The xcresult
summary and process exit 0 were both checked. This exercises the actual phone
publisher and disk snapshot store, including persisted unarmed/barbell portraits,
age boundaries, failed refreshes and account revocation. No runtime source was
changed during qualification.

Evidence is retained on the verified volume (UUID
`74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`) under
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-native-20260930/`:

- `pr254-checked.xcresult`: 11 passed, 0 failed, 0 skipped.
- `pr254-native.log`: completed native build and test log.
- `test-summaries.json` and `native-results.json`: measured counts, exact commands and source SHA.

The paired repository instructions are restored to this task's explicit 2 TB
storage policy. The 1 TB paths above remain the original environment's historical
receipt, not instructions for this machine. Xcode compilation caching is disabled
for this run after its initial cache allocated 37 GiB; packages, DerivedData,
module caches and per-process temporary files are explicitly external.

### Remaining device acceptance

The automated tests do not establish Home Screen rendering or WidgetKit refresh
on a physical device. Before closing that hold, install the signed candidate,
open the connected app once, return to the large Home Screen widget, and confirm
that the portrait remains present after closing the app and crossing the original
one-hour boundary. Check that equipment replacement refreshes the portrait and
account disconnection revokes it. Record OS version, source SHA and observation
times. Do not describe the documented offline cold-launch limitation as fixed.


The generic iOS Debug device build also completed with `BUILD SUCCEEDED` and
exit 0 using existing signing assets; `codesign --verify --deep --strict` passed.
The build includes the embedded Watch app and widgets. Candidate app:
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-native-20260930/device-derived/Build/Products/Debug-iphoneos/Ironroad.app`.
Build log: `pr254-device-build.log` in the same run directory. This is a signed
build, not an installation or observed physical Home Screen pass.

The claim/release scripts regenerated both roadmap pages and returned the
existing node to branch-qualified state. A new evidence entry records the native results; this is branch qualification,
not merged or live status. The legacy Claude
artifact publisher is unavailable in this session.

Owner-authorised installation subsequently succeeded on paired iPhone 17 Pro
`00008150-0006586C0C3B401C`: devicectl reported bundle
`uk.co.ollie.ironroad` installed, exit 0. The user has been asked to open once,
close the app and observe the large Home Screen widget across the hour boundary.
Installation is verified; the subsequent observation is recorded below.


### Owner-confirmed physical hour boundary — 30 September

Installed source remains `b70bf976a1e5f8741ffe05d68ec4aa4ba7807f8b` on the paired iPhone 17 Pro, running iOS 27.0.1 (read-only devicectl details confirmed). Around 09:45 BST the owner confirmed the large Home Screen portrait was visible and the app closed. At approximately 10:46 BST, in response to the one-hour check, the owner confirmed: “Portrait is still visible; app stayed closed”. No replacement build or app launch was performed between observations. This establishes the requested physical closed-app portrait persistence across the original one-hour expiry boundary.

Equipment replacement and account-disconnection rendering on the physical widget remain unobserved; automated revocation and invalid-data tests passed. Keep those distinct from the now-passed ageing check. The existing offline cold-launch limitation is unchanged. No merge or production release is claimed.
