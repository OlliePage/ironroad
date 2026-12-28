---
name: ship-small-and-often
description: "Release each finished Ironroad feature at once, one branch, PR and release per card"
metadata:
  node_type: memory
  type: feedback
  originSessionId: 5ac33805-b0f4-49e6-9950-b588e5e154b0
  modified: 2026-09-27T20:13:56.839Z
---

Ollie: "ship small and often" (27 Sep 2026). He wants each feature as soon as it passes review, never batched.

On 4 Oct five cards sat on one unpushed branch for 13 hours: "I want to be agile in our delivery, delivering small and often with concrete value to the user, not just waterfall."

A multi-card plan gets one branch, PR and TestFlight release per card, cut from master once the last passes review. Release with `make update` ([[release-apps-via-testflight]]), plus the server release when the server changed.
