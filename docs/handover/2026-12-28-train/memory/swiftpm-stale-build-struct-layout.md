---
name: swiftpm-stale-build-struct-layout
description: "Adding stored properties to a Core struct another module embeds can leave SwiftPM's incremental build stale; tests then SIGSEGV at an address that decodes as the new field's Double"
metadata:
  node_type: memory
  type: project
  originSessionId: 60ef465e-7783-4ee5-a169-20e99dc3b53b
  modified: 2026-09-23T09:48:53.996Z
---

On 2026-09-23 (branch claude/tech-tree-ambitious-task-0d0f3b, it-diaries), SQLiteDiaryStoreTests crashed with
EXC_BAD_ACCESS twice, each time right after `DiaryRules` (IronroadCore) gained stored properties. The fault
address decoded as the IEEE-754 bits of the new field's default (1000.0, then 14400.0). `SQLiteDiaryStore`
stores `DiaryRules` inline, and the incremental build in the existing `--scratch-path` did not recompile the
dependents, so stale code read a Double as a pointer. A build into a brand-new scratch directory passed
immediately (25/25).

**Why:** the crash looks like memory corruption in new code and invites a wrong fix; the code was fine.

**How to apply:** when a test target SIGSEGVs after a Core struct's stored properties change, decode the fault
address as a Double first; if it matches a new default, build into a fresh scratch path (no deletion needed,
per [[simple-commands-no-deletes]]) before debugging code. Docker/CI builds are clean, so production is
unaffected.
