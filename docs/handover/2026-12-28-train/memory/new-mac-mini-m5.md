---
name: new-mac-mini-m5
description: "M5 Pro Mac mini (48 GB): build settings and traps"
metadata:
  node_type: memory
  type: project
  originSessionId: 8fc23066-5de2-4d94-a29c-5584483ba027
  modified: 2026-09-28T20:06:08.159Z
---

Ironroad work runs on an M5 Pro Mac mini (48 GB, since 24 Sep 2026), on Xcode 27.0 / Swift 6.4 since 28 Sep, with iOS and watchOS 27.0 and 26.5 simulators and the Metal Toolchain.

- Default DerivedData and SourcePackages paths are unwritable from the sandbox: pass `-derivedDataPath` and `-clonedSourcePackagesDirPath` under `/Volumes/2TB_SSD_Storage/MacOffload/`.
- Swift 6.4 refuses a GRDB `Row` returned from an async read; return `SQLiteTestRowSnapshot` or plain values.
- One bad file fails its whole compile batch, so the error list names innocent files; read the actual `error:` lines.
- Under heavy parallel builds the disk can stall for minutes; wait rather than kill.
- The Fly image is pinned to its own Swift version and is unaffected by Mac updates.
