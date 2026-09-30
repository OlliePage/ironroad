# Adventure Log tab blur — 30 September 2026

## Finding and correction

The owner supplied an in-app capture of Ironroad's Adventure Log with a broad blur over the Workouts / Lifts first row. The game header and workout cards remain clear.

Source inspection finds that the Log root leaves its native navigation bar enabled under the custom shell header. Home, Skills and Inventory explicitly hide theirs. The Log has no root toolbar content to display. The shell header uses translucent colour, not a blur effect. Apple documents the system scroll-edge effect as a progressive blur beside navigation controls: https://developer.apple.com/documentation/swiftui/scrolledgeeffectstyle.

[ASSUMPTION] That redundant native bar is the blur source in the supplied capture. Source inspection supports it, but the exact intermittent device sequence has not been reproduced here.

The correction puts `.toolbar(.hidden, for: .navigationBar)` on the Log's root ZStack inside its NavigationStack, matching the other root destinations. It preserves the current tabs, list, refresh behaviour and routes. Workout/lift detail destinations retain their existing custom Back treatment through `phoneShellNavigationDepth`. No global UIKit appearance changes or new OS-version-specific APIs are introduced.

## Verification and hold

- Swift parse checks pass for the changed production and native test files.
- Art validation, brand check (4,937 maintained files), release-log shape/order/note-length check, roadmap page freshness and whitespace checks pass.
- Native regression added to `PhoneWorkoutPresentationTests`: twelve distinct workout rows, actual scrollable content, hidden native navigation bar, scroll down/return to top and OCR recognition of both tab labels. It is unexecuted; no red/green or screenshot acceptance is claimed.
- `xcodebuild -checkFirstLaunchStatus` exits 69 on this host. The preceding widget task also established that simctl waits on first-launch setup. No setup/runtime installation was attempted for this task.
- The shared Sources, Tests, package manifests and shared test runner are byte-identical to the preceding widget task's tested revision `b70bf976`, where 3,360 shared tests passed. That evidence does not exercise UIKit or this fix; the unrelated suite was not rerun.
- Independent source review supports the targeted correction. Final diff review found no blocking issues; the native test does not include full-shell geometry or push/Back acceptance.

Draft/merge hold: run the native regression and reproduce the supplied full-shell view. Check initial Log opening, repeated Workouts/Lifts switching, scrolling to the top, workout/lift detail → Back, and closing/reopening Log. Confirm both labels remain sharp and tappable, Back still works and pull-to-refresh remains available. Test the affected OS version and a narrow phone. Until then this is a proposed source fix, not a verified device fix. No merge or installation occurred.

## Storage and handoff

Owner: this Codex log-tab-blur task; branch `Codex/log-tab-blur`, base `d76d4a07`.
Worktree: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/log-tab-blur`.
Scratch: `/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-log-tab-blur`.
Verified mounted SSD UUID `F4A058E2-EB97-4268-A3B0-E4D8147C3AD2`, writable; 909 GiB external and 75 GiB internal free before this task's writes. Expected growth is about 1 GiB for the worktree plus small reports. No new environment, dependency cache, simulator, runtime or diagnostic source/state copies were created.

Keep this worktree and evidence pending native qualification. Review by 14 October 2026; task owner resumes native checks when Xcode setup is available. Retain the small report for at least 90 days. Roadmap changes remain in the PR under the current no-direct-main rule; legacy Claude artifact publication is unavailable and not claimed. The paired instructions carry the same approved SSD path/UUID correction as the preceding widget PR.

Measured storage:

```text
938M	/Volumes/1TB_SSD_Storage/MacOffload/Development/Worktrees/ironroad/log-tab-blur
4.0K	/Volumes/1TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-log-tab-blur
Filesystem        Size    Used   Avail Capacity iused ifree %iused  Mounted on
/dev/disk3s1s1   228Gi    13Gi    75Gi    15%    484k  786M    0%   /
/dev/disk5s1     931Gi    23Gi   908Gi     3%    398k  9.5G    0%   /Volumes/1TB_SSD_Storage
```


## Native qualification on the 2 TB SSD Mac

At source `e86e189260ec136d9dc7103a0b4d4c40877af6ce`, all 14
`PhoneWorkoutPresentationTests` passed on iPhone 17e / iOS 27.0, with zero failures
or skips. The new scroll/navigation-bar regression executed successfully. Both
xcodebuild exit 0 and the xcresult counts were verified. This supersedes the
original environment's first-launch execution blocker, not the remaining
full-shell visual and physical-device acceptance.

Evidence is in
`/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/pr-native-20260930/`:
`pr255-checked.xcresult`, `pr255-native.log`, and `test-summaries.json`.
Runtime code is unchanged. Paired instructions are restored to the current
explicit 2 TB mount and UUID; original 1 TB measurements above remain historical.
