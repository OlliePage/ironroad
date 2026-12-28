---
name: spare-build-macs
description: The M4 Mac mini may be used for Ironroad builds (Ollie said yes, 28 Dec 2026); reach it with ssh m4 and the builders' m4.py
metadata:
  type: project
---

On 28 December 2026 Ollie said "yes, use the spare M4 Mac mini". On 28 September Ollie had offered it and an M2, rather than cap the number of builds on the M5.

- `ssh m4` works from the M5 (key already set up). M4, 10 cores, 16 GB, macOS 27.0, Xcode 27.3 (the M5 has 27.0), iPhone and Watch simulators, about 47 GB free inside and 826 GB on `/Volumes/1TB_SSD_Storage`.
- It is not idle: it runs the David Lloyd booking deploys, the release runners of Spending Stone and Stone Business, and the drive librarian. So builds run at low priority, one at a time, only inside `MacOffload/Development/Scratch/ironroad-builder` there. Leave `~/Developer` on it alone.
- `Scratch/ironroad/builders/m4.py <node-id> '<command>'` on the M5 copies a worktree over and runs the command there.
- The M2 (`rh-mac-mini-m2`, a MacBook Air M2) has not been offered for this again: ask first.

See [[many-builders-at-once]], [[new-mac-mini-m5]], [[testing-never-eats-the-day]].
