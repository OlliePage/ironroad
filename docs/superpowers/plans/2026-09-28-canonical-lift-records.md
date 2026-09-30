# canonical-lift-records Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task.

**Goal:** Use authored canonical movement IDs for lift records while retaining equipment variants and existing scoring.

**Architecture:** Extend the existing flow and its durable authority. Keep this feature independent of the other two concurrent slices; expose minimal interfaces and preserve existing compatibility.

**Tech Stack:** Swift, existing Ironroad Core/Persistence/native SwiftUI targets; existing test frameworks.

**Spec:** docs/product/2026-09-06-grill-session-decisions.md#21-the-collection-log-is-a-curated-movement-table; docs/product/2026-09-22-collections-achievements-and-quests.md. Owner selected this slice in the current session after the source audit; no new feature selection approval is required.

## Global Constraints

- Isolated existing SSD worktree; canonical repository instructions apply. No deployment, device installation, service configuration, deletion or cleanup.
- Coordinator serialises compiler/native test jobs at two workers and owns roadmap publication, PRs and merge. Do not start a build without an allocated slot.
- Keep caches, dependencies, test outputs and temporary fixtures on the verified SSD using explicit tool options. No credentials in fixtures or logs.
- Preserve other sessions, especially diary PR242. New release note is one UK-English sentence under 100 characters.
- Claimed roadmap node records this slice only. Broader session recovery/achievements must not be promoted as fully complete.

## Accepted compatibility rulings

- Later records plan D4 retains custom exercise records. Custom templates remain on the existing fallback and never enter the captured built-in mapping or strength-standard matching.
- Fresh list entries use stable authored IDs; legacy title-key history requests still resolve and echo their requested key for already-installed clients.
- Every captured built-in template receives an explicit mapping and equipment mark; preserve distinct movement patterns even if the total exceeds roughly 200.

## Review Focus

Duplicate sessions across variants, title/localisation changes, custom/unmapped templates, materially distinct motions, legacy saved links.

### Task 1: Reproduce and implement the accepted contract

**Files:** Sources/IronroadCore/LiftMovement.swift; Sources/IronroadCore/LiftRecords.swift; Sources/IronroadPersistence/SQLiteLiftRecordsStore.swift; related Core/Persistence tests; authored mapping data.
**Interfaces:** Read actual payload/store callers before editing. Preserve server contracts unless a change is necessary and backwards compatible; report shared-file changes to the coordinator.

- [x] Read the spec and current production call path; record concrete design rulings in the task ledger.
- [x] Add meaningful failing tests for the missing behaviour; request a serial build slot and preserve RED evidence.
- [x] Implement the minimum cohesive change after RED; avoid unrelated refactors.
- [x] Run focused GREEN checks through the coordinator. Acceptance: Pin every captured built-in template to one stable movement with mark; do not force exactly 200 by merging distinct biomechanics. Sessions count distinct workouts across variants; sets/reps sum, PR/e1RM aggregate correctly. Preserve custom-template boundary and unknown-template fallback without losing training history. Wire standards lookup through the same mapping if the accepted contract requires it; coordinate shared files.
- [x] Add release note and a compact evidence report describing limits; self-review diff and hand off to independent review.

### Task 2: Independent review and integration

- [x] Coordinator arranges independent source/spec review and fixes verified findings.
- [ ] Native/server checks appropriate to changed paths pass; visual changes have inspected renders, not screenshots asserted from tests alone.
- [ ] Coordinator releases roadmap honestly, opens and attaches PR, verifies live PR state, merges accepted work and publishes the canonical pages.

## Verification handoff

Focused acceptance passed: **98 tests in 7 suites**, exit 0, with the original saved-deadlift collision and custom internal/public-key collisions covered. The implementer inspected the coordinator's retained log and result JSON; the exact evidence is in `docs/analysis/2026-09-28-canonical-lift-records.md`. Final scoped independent re-review is clean according to the coordinator.

Full-suite verification and latest-master integration remain pending. The coordinator owns those checks, the roadmap release, commit, PR and merge. No further source edits or compiler runs are authorised for this worker without coordination.
