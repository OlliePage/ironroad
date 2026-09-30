# Temporary visitor navigation — 30 September 2026

## Outcome and cause

The screenshot showed the live shell's permanent Board destination: `PhoneNoticeBoardScreen` defaulted to Board, and its root builder passed a nil notice to `PhoneRandomEventBoard`. That intentionally rendered the full-height quiet-road artwork even when no encounter existed. This was a navigation design issue, not a failed event fetch.

Challenges now opens achievements directly. A current encounter adds an Achievements / Visitor switch and a small marker on Challenges; its accessible value announces Visitor waiting. Accepting the arrival challenge explicitly opens Visitor. Merely receiving a new event does not change the selected achievements section or discard a diary path. Expiry, account invalidation or the finished farewell removes the temporary destination. An unfinished granted reward remains reachable according to `PhoneRandomEventStore.currentEvent`, including after the visit deadline or when new visits are disabled. Proof, grant, expiry and persisted presentation rules are unchanged.

Diary details have a contextual Achievements return control when the temporary switch is absent. Notice acknowledgement waits four seconds for the current notice list while it is visible: navigation, diary details, Visitor, an encounter cover or backgrounding cancels the delay; late-loaded notices restart it. The isolated art/review specimen can still render the quiet-road scene, but the live shell never constructs a nil-notice board.

## Verification

- Test-first probe against the baseline orchestration module fails because `ChallengesPresentation` does not exist. This is a missing-feature compile failure, not a reproduced runtime failure. Two shared tests cover idle refusal, non-stealing arrival, explicit Visitor selection, same-event refresh retention, removal and replacement.
- Full shared Swift suite: 3,362 tests in 381 suites passed, exit 0; build 525.98 seconds (including the slow dependency checkout), test execution 15.425 seconds. Both new presentation tests passed; the release-note validator passed as part of this run. Existing unrelated compiler warnings were emitted.
- Final native SDK source/module compilation: 141 core sources and 178 app/shared sources passed for arm64 iOS 18 Simulator deployment using the installed iPhone Simulator SDK. This does not link/sign an app, bundle resources, run a simulator or install on a phone.
- Updated native UI-test sources typecheck: idle Challenges, absent Visitor/quiet placeholder/marker, contextual diary return, smoke navigation and native review entry point. These interactions were not executed.
- Independent read-only review: notice timing finding corrected; no remaining concrete source-level finding.
- `xcodebuild -checkFirstLaunchStatus` exits 69. Native interaction is held by incomplete Xcode first-launch setup; this task did not install simulator components or run a bulk internal setup.

### Required before release

Use a qualified simulator or phone to verify: idle achievements with no Visitor tab/indicator/quiet scene; arrival and accept-to-Visitor; manual return through Challenges; expiry while Visitor is selected; expiry/arrival while a diary detail is open and both return routes; granted reward access after the original deadline; farewell removes the tab/marker; account switch; VoiceOver selected/waiting values and large text. Check notice delay after a slow refresh, while a detail/encounter is open, and after backgrounding. Source compilation and pure state tests do not satisfy these integration/visual gates.

Draft PR only. No merge, deployment or installation is claimed. Earlier widget, Log blur and Inventory relocation fixes are independent PRs based on the same master; this branch does not incorporate their unmerged changes.

## Storage and handoff receipt

Owner: this Codex ephemeral-visitors task, branch `Codex/ephemeral-visitors`, based on freshly fetched `origin/master` at `d76d4a07`.

- Worktree: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/ephemeral-visitors`.
- Scratch: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-ephemeral-visitors` (logs, native modules, verification commands, per-process temp and Swift build).
- Reusable package cache: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Cache/swift`.
- Verified SSD UUID: `F4A058E2-EB97-4268-A3B0-E4D8147C3AD2`, writable, initially 906 GiB external and 74 GiB internal free. Estimated peak growth under 8 GiB. Compiler/package/temp paths are explicitly external. Native and Swift build outputs are excluded through `tmutil addexclusion`; unique work is not excluded.

No diagnostic clones of player or agent state were made. Rebuildable outputs are held for the native qualification gate; this task owner should review cleanup after PR acceptance, preserving unique work. Review deadline 14 October 2026; retain this report and small verification logs at least 90 days. Do not delete the open-PR worktree.

The mirrored instruction files use the currently approved SSD UUID/path. Roadmap changes travel in the PR under the current no-direct-main rule; hook scratch uses `IRONROAD_ROADMAP_SCRATCH_ROOT`. No Claude live-artifact publishing capability is available, so no live roadmap preview publication is claimed.

Final measured storage: worktree 938 MiB, run scratch 3.4 GiB, reusable Swift cache 420 MiB; 902 GiB external and 74 GiB internal free. No material internal growth was observed.

The full suite created 5 bounded source provenance fixtures under this external worktree and removed every one. Paths, copied byte counts and removal evidence are retained in `test-fixture-receipt.txt` in the run scratch; no such fixture remains. These are automated test inputs, not player or agent-state copies.
