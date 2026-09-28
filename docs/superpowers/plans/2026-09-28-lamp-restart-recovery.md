# lamp-restart-recovery Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task.

**Goal:** Persist unresolved lamp intents before sending and replay the original request across process restart, scoped to the active account.

**Architecture:** Extend the existing flow and its durable authority. Keep this feature independent of the other two concurrent slices; expose minimal interfaces and preserve existing compatibility.

**Tech Stack:** Swift, existing Ironroad Core/Persistence/native SwiftUI targets; existing test frameworks.

**Spec:** docs/roadmap/2026-09-08-full-game-audit.md; Apps/iOS/PhoneLampSpendSheet.swift. Owner selected this slice in the current session after the source audit; no new feature selection approval is required.

## Global Constraints

- Isolated existing SSD worktree; canonical repository instructions apply. No deployment, device installation, service configuration, deletion or cleanup.
- Coordinator serialises compiler/native test jobs at two workers and owns roadmap publication, PRs and merge. Do not start a build without an allocated slot.
- Keep caches, dependencies, test outputs and temporary fixtures on the verified SSD using explicit tool options. No credentials in fixtures or logs.
- Preserve other sessions, especially diary PR242. New release note is one UK-English sentence under 100 characters.
- Claimed roadmap node records this slice only. Broader session recovery/achievements must not be promoted as fully complete.

## Review Focus

Uncertain server outcome, account switch, corrupt/unwritable storage, zero remaining stock after lost reply, repeat settlement.

### Task 1: Reproduce and implement the accepted contract

**Files:** Apps/iOS/PhoneLampSpendSheet.swift; new focused persistence/coordinator file if needed; AppsTests/iOS/PhoneLampSpendRecoveryTests.swift.
**Interfaces:** Read actual payload/store callers before editing. Preserve server contracts unless a change is necessary and backwards compatible; report shared-file changes to the coordinator.

- [ ] Read the spec and current production call path; record concrete design rulings in the task ledger.
- [ ] Add meaningful failing tests for the missing behaviour; request a serial build slot and preserve RED evidence.
- [ ] Implement the minimum cohesive change after RED; avoid unrelated refactors.
- [ ] Run focused GREEN checks through the coordinator. Acceptance: Test commit with lost response then reinstantiate and retry: exact same request ID/body and no second stock/XP mutation. Persistence failure blocks network sends. A prior account never supplies pending actions or UI to a new account. Reconciliation remains reachable even when the original spend consumed the last lamp.
- [ ] Add release note and a compact evidence report describing limits; self-review diff and hand off to independent review.

### Task 2: Independent review and integration

- [ ] Coordinator arranges independent source/spec review and fixes verified findings.
- [ ] Native/server checks appropriate to changed paths pass; visual changes have inspected renders, not screenshots asserted from tests alone.
- [ ] Coordinator releases roadmap honestly, opens and attaches PR, verifies live PR state, merges accepted work and publishes the canonical pages.
