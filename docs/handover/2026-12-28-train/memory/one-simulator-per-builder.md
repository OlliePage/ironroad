---
name: one-simulator-per-builder
description: "Parallel builders must each use their own cloned simulator; FC41C678 (QA-connected) gets wiped by IronroadTests and clobbered by other installs"
metadata:
  type: feedback
---

On 5 Oct 2026, two builders running at once (house font #317 and the #283 split #318) both used simulator FC41C678. One builder's install replaced the app mid-run and 15 of 18 UI tests crashed. Running `IronroadTests` there also overwrites the app's saved connection to the local QA server (it ends up pointing at `https://w3.invalid`), so captures fail afterwards.

**Why:** builder briefs named FC41C678 for every test run, so parallel work collided on one device.
**How to apply:**
- Each builder clones its own simulator for unit, UI and capture runs, and deletes it when finished.
- Keep FC41C678 for QA-connected captures only.
- After any unit-test run on FC41C678, re-enter the QA setup code in Settings > Connection.

Related: [[uitest-shared-mac-load]], [[simulator-review-screenshots]].
