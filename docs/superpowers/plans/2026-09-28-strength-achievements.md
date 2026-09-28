# strength-achievements Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task.

**Goal:** Show the existing five server-calculated strength standards in the existing Challenges/Achievements surface.

**Architecture:** Extend the existing flow and its durable authority. Keep this feature independent of the other two concurrent slices; expose minimal interfaces and preserve existing compatibility.

**Tech Stack:** Swift, existing Ironroad Core/Persistence/native SwiftUI targets; existing test frameworks.

**Spec:** docs/product/2026-09-22-collections-achievements-and-quests.md; Sources/IronroadCore/StrengthStandardsPayloads.swift. Owner selected this slice in the current session after the source audit; no new feature selection approval is required.

## Global Constraints

- Isolated existing SSD worktree; canonical repository instructions apply. No deployment, device installation, service configuration, deletion or cleanup.
- Coordinator serialises compiler/native test jobs at two workers and owns roadmap publication, PRs and merge. Do not start a build without an allocated slot.
- Keep caches, dependencies, test outputs and temporary fixtures on the verified SSD using explicit tool options. No credentials in fixtures or logs.
- Preserve other sessions, especially diary PR242. New release note is one UK-English sentence under 100 characters.
- Claimed roadmap node records this slice only. Broader session recovery/achievements must not be promoted as fully complete.

## Review Focus

Missing body mass, no lifts, malformed responses, old account late reply/cache, accessibility and large text.

### Task 1: Reproduce and implement the accepted contract

**Files:** new Apps/iOS/PhoneStrengthStandardsStore.swift and PhoneStrengthStandardsView.swift; Apps/Shared/SkillsAPIClient.swift; minimal PhoneDiaryViews.swift integration; native tests.
**Interfaces:** Read actual payload/store callers before editing. Preserve server contracts unless a change is necessary and backwards compatible; report shared-file changes to the coordinator.

- [x] Read the spec and current production call path; record concrete design rulings in the task ledger.
- [x] Add meaningful failing tests for the missing behaviour; request a serial build slot and preserve RED evidence.
- [x] Implement the minimum cohesive change after RED; avoid unrelated refactors.
- [x] Run focused GREEN checks through the coordinator. Acceptance: Use server rows and thresholds, no invented points/rewards or fabricated attainment. Provide loading/empty/error/retry states and read timestamps if cached. Preserve five lift identities. Inspect PR242 before touching diary integration and keep integration minimal; render actual production view at narrow/large text sizes.
- [x] Add release note and a compact evidence report describing limits; self-review diff and hand off to independent review.

### Task 2: Independent review and integration

- [x] Coordinator arranges independent source/spec review and fixes verified findings.
- [ ] Native/server checks appropriate to changed paths pass; visual changes have inspected renders, not screenshots asserted from tests alone.
- [ ] Coordinator releases roadmap honestly, opens and attaches PR, verifies live PR state, merges accepted work and publishes the canonical pages.

## Implementer checkpoint

Native GREEN3 passed 11 tests in 2 suites; the coordinator inspected 640×3079px normal and 320×4766px accessibility captures, with no clipping/placeholders. Art validation passed. A subsequently added, source-verified eligibility sentence is copy-only; the final combined native gate will refresh proof after integration. Implementation and independent source review are complete; the coordinator still owns final integration verification, roadmap state and PR/merge. See `docs/operations/2026-09-28-strength-achievements.md` and `.Codex/state/strength-achievements/ledger.md`.
