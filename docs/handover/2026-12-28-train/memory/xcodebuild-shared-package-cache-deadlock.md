---
name: xcodebuild-shared-package-cache-deadlock
description: Concurrent xcodebuild runs sharing one -clonedSourcePackagesDirPath deadlock (zero CPU in SwiftDriver planning); give each builder its own
metadata:
  node_type: memory
  type: project
  originSessionId: 5ac33805-b0f4-49e6-9950-b588e5e154b0
  modified: 2026-09-27T19:52:26.460Z
---

On 2026-09-27 (activity stage 3, PR #187) an `xcodebuild test` on the M5 Mac mini hung for 23+ minutes at zero CPU in LibSwiftDriver module-dependency planning while two other xcodebuild runs shared the same `-clonedSourcePackagesDirPath /Volumes/2TB_SSD_Storage/MacOffload/Development/Cache/ironroad-spm-packages`. Rerun alone with fresh derived data, it progressed normally.

**Why:** parallel builders were all told to use that one shared package cache.

**How to apply:** when several builders run at once, give each its own `-clonedSourcePackagesDirPath` (and `-derivedDataPath`) under its own `Development/Scratch/ironroad/<topic>/`; a run silent for 10+ minutes should be killed and rerun on separate paths. Related: [[new-mac-mini-m5]].
