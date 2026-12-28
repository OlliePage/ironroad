---
name: uitest-shared-mac-load
description: iPhone UI tests flake when other sessions build on the same Mac; tight isHittable waits and my own concurrent compile gates both cause it
metadata:
  node_type: memory
  type: project
  originSessionId: c0084ba0-5509-4018-b20a-860c8d3075b6
  modified: 2026-09-28T13:07:06.044Z
---

On 2026-09-28 (PR #236) the Roadwarden walkthrough failed 2 of 5 repetitions with a visible button reported "not hittable". The app idled at 0–4.5 % CPU; the cause was host load from other sessions (load average 7–15): one XCTest query took 4.3 s, launches 13.6 s instead of ~1.3 s, so a 5 s `isHittable` wait fitted a single check. Running my own compile gates alongside made it worse (a 60 s walkthrough took 261 s and XCTest timed out evaluating a query).

**Why:** a flake measured while I am also compiling is contaminated evidence.

**How to apply:** before judging a UI-test flake, check `uptime` and measure the app's own CPU on the scene (`ps -o time= -p <pid>` over 10 s via `simctl launch`); run repetition checks (`-test-iterations N`) with no compile gates of my own running. Related: [[new-mac-mini-m5]].
