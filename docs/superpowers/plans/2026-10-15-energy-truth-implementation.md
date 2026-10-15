# Energy truth implementation plan

> **For agentic workers:** Use superpowers:executing-plans to implement this plan task by task.

**Goal:** Publish the server's XP policy and render clear forecasts, receipts, equipped boosts and diary exclusions without changing awards.

**Architecture:** Extend the existing sync-status policy transport with an optional validated table built from scoring rules. Keep forecasts separate from saved outcomes. Derive titles and equipment rows without changing stored facts; count diary near misses alongside the existing strict matcher.

**Tech Stack:** Swift, Swift Testing, SwiftUI, GRDB.

**Spec:** `docs/superpowers/specs/2026-10-05-sh-energy-truth.md`

## Global constraints

- Preserve XP, balances, frozen receipts and stored workout titles.
- Short titles belong only on the Energy card; Log titles remain original.
- Do not deploy, run TestFlight or use a physical device.
- Root owns roadmap, publishing, integration, pushing and merging.
- Owner approval is pending for the missing-reading receipt sentence; elapsed time is not approval.
- No accessibility features; identifiers remain allowed.

## Review focus

- Missing, unknown or malformed live policy tables must preserve older-server fallback.
- Current forecasts must not relabel saved historical outcomes.
- Equipped copies alone contribute boosts, including every tag-qualified catalogue effect.
- Near misses must belong to the same strict standard, excluding custom, warm-up and unrelated movements.
- Migration defaults cannot distinguish genuine historical Energy timeouts from neutral awards.

## Task 1: Published policy, title and outcome presentation

- [ ] Write and run failing core tests for neutral balances, invalid tables, compatibility and derived titles.
- [ ] Add `WorkoutXPPolicy.swift`, `WorkoutDisplayTitle.swift`; extend `WorkoutSync.swift` and the existing `withLivePolicy` server response.
- [ ] Wire Home/card/detail to the validated table and shared saved-outcome copy; preserve existing multiplier treatment.
- [ ] Run focused host and native tests; commit checkpoint.

## Task 2: Equipped boost summary

- [ ] Write a failing equipped/unequipped, multi-effect, tag-qualified test in `EquipmentBoostSummaryTests.swift`.
- [ ] Derive rows from actual equipped payload items; show active rows before inactive skills and place the summary before the figure.
- [ ] Run focused tests; commit checkpoint.

## Task 3: Diary standard exclusions and legacy safety

- [ ] Write failing dumbbell-bench and unrelated/custom/warm-up tests in `DiaryJudgeLiftTests.swift`.
- [ ] Add strict standard near-miss progress text without changing completion rules.
- [ ] Inspect original policies and immutable receipts. Add a preservation guard; create v80 only if a provable incorrect-policy predicate exists.
- [ ] Run focused tests; commit checkpoint.

## Task 4: Qualification and review

- [ ] Add the player-facing release line and evidence receipt, retaining source/build provenance.
- [ ] Run full host gate, integrate root-provided current master, then affected native build/tests.
- [ ] Request runtime transfer before PC7 captures; preserve failures and owned device shutdown receipts.
- [ ] Obtain fresh independent review through root, resolve findings and stop at a clean checkpoint for root's PR integration.

## Decisions and execution ledger

- Initial source a30d79be, branch claude/sh-energy-truth, clean. PR318 merged; PC6 diary integration present.
- Existing sync transport supersedes the old brief's suggested `/workouts` wrapper.
- Existing receipt multiplier is 15pt, XP caption 12pt; October receipt simplification supersedes obsolete 8pt headline references.
- Existing pre-v33 migration fixtures contain genuine applied and unavailable Energy outcomes. Absence of a reading is insufficient to relabel these rows. No migration added without stronger provenance.
- SSD UUID verified, writable; 951GiB external and 58GiB internal free before implementation. Outputs stay in the node's external Scratch.

+- Focused host checkpoint: 73 test definitions across 10 suites passed, exit 0; policy guards cover all 126 balances (-25...100) for each policy. Exact hashes and raw logs: external node Scratch `verification/checkpoint-focused.json` and `focused-final.log`.
+- Diary RED reproduced the missing exclusion sentence. API RED probes preserved for the new table/rows/deadline reason. Two compiler diagnostics and one incomplete test-only provenance tuple were corrected; failed logs retained.
+- Root ruling: no reliable repair predicate/receipt exists; the brief's legacy misclassification assumption is not established. v80 remains unused. Existing migration guards preserve the old facts and XP and do not fabricate a calculation receipt.
+- Current cache estimates with source `none` are not historical deadline timeouts. Optional `neutralReason` is derived read-only only for a proven deadline settlement; copy remains pending owner approval.
+- Equipment summary lists actual effects instead of 15 empty dashes, precedes the figure, and honours stale equipment hidden by a resolved bag loadout.
+- First build produced about 40GiB of rebuildable Swift output and 10GiB reusable cache externally. Internal free space 54GiB and external 909GiB at checkpoint. No simulator or other task's output touched.
