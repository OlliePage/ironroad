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

- [x] Write and run failing core tests for neutral balances, invalid tables, compatibility and derived titles.
- [x] Add `WorkoutXPPolicy.swift`, `WorkoutDisplayTitle.swift`; extend `WorkoutSync.swift` and the existing `withLivePolicy` server response.
- [x] Wire Home/card/detail to the validated table and shared saved-outcome copy; preserve existing multiplier treatment.
- [ ] Run focused host and native tests; commit checkpoint.

## Task 2: Equipped boost summary

- [x] Write a failing equipped/unequipped, multi-effect, tag-qualified test in `EquipmentBoostSummaryTests.swift`.
- [x] Derive rows from actual equipped payload items; show active rows before inactive skills and place the summary before the figure.
- [ ] Run focused tests; commit checkpoint.

## Task 3: Diary standard exclusions and legacy safety

- [x] Write failing dumbbell-bench and unrelated/custom/warm-up tests in `DiaryJudgeLiftTests.swift`.
- [x] Add strict standard near-miss progress text without changing completion rules.
- [x] Inspect original policies and immutable receipts. Add a preservation guard; create v80 only if a provable incorrect-policy predicate exists.
- [ ] Run focused tests; commit checkpoint.

## Task 4: Qualification and review

- [x] Add the player-facing release line and evidence receipt, retaining source/build provenance.
- [ ] Run full host gate, integrate root-provided current master, then affected native build/tests.
- [x] Request runtime transfer before PC7 captures; preserve failures and owned device shutdown receipts.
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

+- Current-master integration13048931 passed full host4,120/484 and generic native build. Root owns later329 integration; do not relabel130 results.
+- Fresh review found only P3 duplicate pending copy. Context now suppresses pending explanation because row/detail empty XP breakdown owns it. Native negative control detects exactly2 copies; exact source restored, then native once-only test passed.
+- Native production-component coverage: all20 XCTest definitions now have passing evidence across bounded runs, plus16 EnergyForecast definitions. Two OCR failures and the first test-fixture compile failure remain retained as failures; three affected cases passed after digits-preserving OCR tolerance.
+- Five PC7 component images promoted with SHA/source/fixture provenance. Root viewed/accepted the injected component scope; actual560pt Home scroll is guarded. Black unused window space, component viewport, full-shell/live/physical limitations remain explicit.
+- Handed-off simulator3C54457A verified Shutdown and released. Seven internal xcresult duplicates were SHA-copied externally, original manifests reverified after preserving supported-export query indexes separately, and only owned internal duplicates removed. Raw results/source snapshot/build output remain under root acceptance/archive hold.
+- Checkpoint does not complete the unapproved deadline sentence. Root will own final narrow review/329 integration/PR merge; next approved implementation lane is327 after root's claim transfer.
