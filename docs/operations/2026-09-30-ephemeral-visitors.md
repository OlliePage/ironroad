# Temporary visitor navigation — 30 September 2026

## Outcome and cause

The screenshot showed the live shell's permanent Board destination: `PhoneNoticeBoardScreen` defaulted to Board, and its root builder passed a nil notice to `PhoneRandomEventBoard`. That intentionally rendered the full-height quiet-road artwork even when no encounter existed. This was a navigation design issue, not a failed event fetch.

Challenges now opens achievements directly. A current encounter adds an Achievements / Visitor switch and a small marker on Challenges; its accessible value announces Visitor waiting. Accepting the arrival challenge explicitly opens Visitor. Merely receiving a new event does not change the selected achievements section or discard a diary path. Expiry, account invalidation or the finished farewell removes the temporary destination. An unfinished granted reward remains reachable according to `PhoneRandomEventStore.currentEvent`, including after the visit deadline or when new visits are disabled. Proof, grant, expiry and persisted presentation rules are unchanged.

Diary details have a contextual Achievements return control when the temporary switch is absent. Notice acknowledgement waits four seconds for the current notice list while it is visible: navigation, diary details, Visitor, an encounter cover or backgrounding cancels the delay; late-loaded notices restart it. The isolated art/review specimen can still render the quiet-road scene, but the live shell never constructs a nil-notice board.

## Original branch verification

- Test-first probe against the baseline orchestration module fails because `ChallengesPresentation` does not exist. This is a missing-feature compile failure, not a reproduced runtime failure. Two shared tests cover idle refusal, non-stealing arrival, explicit Visitor selection, same-event refresh retention, removal and replacement.
- Full shared Swift suite: 3,362 tests in 381 suites passed, exit 0; build 525.98 seconds (including the slow dependency checkout), test execution 15.425 seconds. Both new presentation tests passed; the release-note validator passed as part of this run. Existing unrelated compiler warnings were emitted.
- Final native SDK source/module compilation: 141 core sources and 178 app/shared sources passed for arm64 iOS 18 Simulator deployment using the installed iPhone Simulator SDK. This does not link/sign an app, bundle resources, run a simulator or install on a phone.
- Updated native UI-test sources typecheck: idle Challenges, absent Visitor/quiet placeholder/marker, contextual diary return, smoke navigation and native review entry point. These interactions were not executed.
- Independent read-only review: notice timing finding corrected; no remaining concrete source-level finding.
- At original creation, `xcodebuild -checkFirstLaunchStatus` exited 69. Native interaction is held by incomplete Xcode first-launch setup; this task did not install simulator components or run a bulk internal setup.

### Broader acceptance follow-ups

The native follow-up below now proves idle Achievements (earlier two-test run), arrival acceptance and manual return, selected Visitor expiry, expired granted-reward access, farewell removal, and the hosted notice-delay cancellation/restart boundary. Broader follow-ups include expiry/arrival while a diary detail is open and both return routes, real scene-background cancellation and slow late notice refresh, account switch through the live shell, VoiceOver selected/waiting values, and large text. These do not block the scoped navigation/lifecycle fix in the absence of a concrete defect. Physical-device visual/gesture acceptance remains unverified.

The original handoff left this PR draft while native qualification was unavailable. The later 17-test native qualification closes that scoped gate. Integration is now authorised; the parent serialises the GitHub merge with current-base synchronization and the 20-test combined focused check now complete. No deployment or physical-device installation is claimed.

## Storage and handoff receipt

Owner: this Codex ephemeral-visitors task, branch `Codex/ephemeral-visitors`, based on freshly fetched `origin/master` at `d76d4a07`.

- Worktree: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/ephemeral-visitors`.
- Scratch: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-ephemeral-visitors` (logs, native modules, verification commands, per-process temp and Swift build).
- Reusable package cache: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Cache/swift`.
- Verified SSD UUID: `F4A058E2-EB97-4268-A3B0-E4D8147C3AD2`, writable, initially 906 GiB external and 74 GiB internal free. Estimated peak growth under 8 GiB. Compiler/package/temp paths are explicitly external. Native and Swift build outputs are excluded through `tmutil addexclusion`; unique work is not excluded.

No diagnostic clones of player or agent state were made. Rebuildable outputs are retained for integration evidence and optional follow-up; this task owner should review cleanup after PR acceptance, preserving unique work. Review deadline 14 October 2026; retain this report and small verification logs at least 90 days. Do not delete the open-PR worktree.

The mirrored instruction files use the currently approved SSD UUID/path. Roadmap changes travel in the PR under the current no-direct-main rule; hook scratch uses `IRONROAD_ROADMAP_SCRATCH_ROOT`. No Claude live-artifact publishing capability is available, so no live roadmap preview publication is claimed.

Final measured storage: worktree 938 MiB, run scratch 3.4 GiB, reusable Swift cache 420 MiB; 902 GiB external and 74 GiB internal free. No material internal growth was observed.

The full suite created 5 bounded source provenance fixtures under this external worktree and removed every one. Paths, copied byte counts and removal evidence are retained in `test-fixture-receipt.txt` in the run scratch; no such fixture remains. These are automated test inputs, not player or agent-state copies.


## Native qualification follow-up (30 September, 2 TB SSD machine)

Plan: add hosted tests against the actual shell and event store, retaining production defaults; verify timed expiry without a network refresh, persisted completed rewards with an expired deadline, notice acknowledgement cancellation and arrival acceptance. Use existing app-hosted test fixtures and only an optional event-store injection matching the shell's diary/pause seams. Run the focused native suites, review independently, then update this receipt and existing PR. The user subsequently authorised integration; the parent coordinates the GitHub merge. Deployment and physical-device installation are outside this task.

Owner: Codex visitor-native-qualification subtask. Worktree: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Worktrees/Codex/visitor-native-qualification/ironroad`. Scratch: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/visitor-native-qualification`. SSD UUID verified `74D12A56-7E2E-3D69-8DC7-16D8FA0AA851`, writable, initially 116 GiB free; internal disk initially 211 GiB free. Initial estimate was under 12 GiB. Own DerivedData, process temp and module paths are external; existing external package caches are reused with package updates disabled. DerivedData has a supported Time Machine exclusion. Build invocation and logs are recorded by the scratch `run.py` and per-attempt JSON.

The earlier 1 TB receipt above is historical source evidence, not this machine's destination. AGENTS.md and CLAUDE.md are restored together to the current 2 TB path and UUID. Roadmap claimed locally for this qualification; live-artifact publication remains unavailable and no direct master push is made.


### Qualification results

Xcode 27, iPhone 17e Simulator, iOS 27.0 (24A434), device `D788A882-5688-4F77-B21B-07C41B2ADF46`: **17 tests passed, 0 failed, 0 skipped**, `xcodebuild` exit 0, 439 seconds including build/startup. Native result: `visitors-v5.xcresult` (9.2 MiB); complete command and exit in `visitors-v5.json`, log in `visitors-v5.log`, machine-readable count in `summary.json`, all under the follow-up scratch path above.

- Three app-hosted lifecycle tests: the real store's timer publishes expiry and removes the real shell's temporary destination without refresh; a grant with a past `departsAt` and visits disabled survives restart until farewell finishes and does not reappear; the real four-second notice delay cancels when inactive or Visitor is selected, restarts in Achievements, and acknowledges exactly once.
- Three real UI interactions through `PhoneRootScreen`: arrival Continue → challenge Continue selects Visitor, manual navigation away/back retains it; selected Visitor expires to Achievements with marker/quiet scene absent; an expired completed grant opens farewell and Return removes the tab/marker. The DEBUG-only fixture seeds the real store's scoped cached payload; it does not implement the transitions itself. Its launch flag forces isolated credentials even without the additional smoke flag.
- Four existing `PhoneRandomEventStoreTests` and seven `AvatarProofTests`, including qualification-mode isolation, passed in the same run. Earlier parent qualification at `478f3b02` executed the idle Achievements and primary navigation tests; the original 3,362-test shared suite evidence remains applicable to unchanged shared logic.
- Independent read-only review found no production regression. Timing and test-query issues were corrected: wait for actual receipt state, allow cold expiry rendering, require a stable Achievements landmark, and scope Return to the farewell cover. A first fixture compile error and an unsupported hosted accessibility action were corrected/replaced; they were test-development failures, not claimed product failures. V3 proved the other paths but its failure-result collection stalled; that owned process was stopped, and V5 is the authoritative complete passing bundle.

No event, proof, reward or release behavior changed. The only Release-code change is optional store injection into the shell with its existing default preserved. No new player release note is needed for this qualification-only follow-up. The earlier draft hold for unavailable native qualification is resolved by these 17 passing tests. Broader manual acceptance remains a follow-up, not an additional merge gate. No merge, deploy, physical-device install or live-artifact publication is claimed by this receipt.


### Follow-up storage reconciliation

Final worktree: 938 MiB; retained scratch: 1.7 GiB, including the 9.2 MiB passing result bundle and reusable compiled test products. During compilation, Xcode temporarily reported 37 GiB in external `DerivedData/CompilationCache.noindex` even with `COMPILATION_CACHE_ENABLE_CACHING=NO`; after the completed run and a no-holder check it had reduced to 28 KiB, which this task removed. `cache-cleanup.json` records that exact residual removal; no 37 GiB reclaim is attributed to it. Observed final free space was 106 GiB external / 203 GiB internal, compared with 116 / 211 GiB initially, amid concurrent native builds. The existing OS-managed iPhone 17e simulator remained at `/Users/olliepage/Library/Developer/CoreSimulator/Devices/D788A882-5688-4F77-B21B-07C41B2ADF46` (2.9 GiB measured); no unsupported relocation or new simulator was performed. Temporary synthetic UI receipt directories are accounted for separately in `ui-fixture-cleanup.json`; no player/agent state was copied.

Retain the open-PR worktree and the passing result/logs. Rebuildable native products remain available for integration evidence and optional broader follow-up; this task owns their review by 14 October 2026, with small reports retained at least 90 days. No other worker's cache or source was removed. Roadmap was released back to `branch` with this evidence and both pages rebuilt; the parent coordinates master roadmap publication after integration.


### Final integrated qualification

Merged `origin/master` at `a851a13193b5c082c87e6974d62c6715785abd42` (the completed storage, widget, Log and Collections PRs) into this branch at `61d2f6facd1a7fceb413d9616129715a72714fdf`. The canonical master graph already contained the identical Visitor node; it was preserved with all dependencies and both pages regenerated. All four 30 September player release notes remain. Independent review confirmed the source union preserves the preceding features and found no concrete integration blocker. Diary navigation state survives expiry in the source; direct detail-expiry execution remains optional coverage follow-up.

**20 tests passed, 0 failed, 0 skipped**, Xcode 27 / iPhone 17e iOS 27, exit 0, 399 seconds including build. This reruns all 17 qualification tests plus the actual idle diary-detail return, Adventure Log tab switching/reopening, and Collections/Pets routing. `visitors-integrated.xcresult`, `visitors-integrated.log`, `visitors-integrated.json`, `integrated-summary.json` and `run-integrated.py` are retained in the external scratch above. No additional tests are required for this integration.

The result records one SwiftUI warning, “Publishing changes from within view updates is not allowed”. The log attributes it to launch of `testAdventureLogTabsRemainReachableAfterSwitchingAndReopening`; it does not identify the emitting source, so no stronger cause is claimed. That test and all other selected tests passed. This remains a nonblocking investigation follow-up, alongside broader device/background/VoiceOver acceptance.

The run reused the existing external package paths and owned DerivedData, with strict resolved-package flags, compilation caching disabled, serial tests, four build jobs and test diagnostics disabled. External free space was 109 GiB before the run, briefly 68 GiB while compiling, then 139 GiB after completion; internal free space was 200 then 199 GiB. Retained task scratch is 1.7 GiB. No new source/state copies or cleanup of another worker’s artifacts occurred. The PR is ready for the parent’s serial merge; no deployment or physical-device install is claimed.
