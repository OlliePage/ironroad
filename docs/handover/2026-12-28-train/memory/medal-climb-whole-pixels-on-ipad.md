---
name: medal-climb-whole-pixels-on-ipad
description: When the medal climb joins the run's finish, size its sprites to whole screen pixels, iPad included
metadata:
  type: project
---

The "IronRoad as primary workout logger" session reported on 28 December 2026 that Ollie wants sprites as sharp on iPad as on iPhone. `MedalClimbView` scales its whole picture by screen width / 402, so its sprites were not made to land on whole screen pixels on an iPad.

**Why:** sizes in between make some drawn pixels wider than others.
**How to apply:** do it with the finish work (Task 6 of `docs/superpowers/plans/2026-12-28-train-medals.md`), using `WholePixelImage.side(within:grid:displayScale:)` in `app/sources/Shared/ExercisePicture.swift` once pull request 510 is merged; check it still exists. Then look at the climb on an iPad. See [[train-in-ironroad-build]].
