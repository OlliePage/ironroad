# Skill standing and twelve-week training history implementation plan

> **For agentic workers:** Use superpowers:executing-plans, with one bounded parallel weekly-server slice.

**Goal:** Show canonical peak/decay/memory standing and twelve authoritative calendar weeks of training XP, with totals on tap.

**Architecture:** Extend optional read metadata without changing progression. Weekly history is a full account-scoped server aggregation, independent of paged ledger rows. The iPhone draws a house-style line with SwiftUI Path and keeps unknown old-server data unknown.

**Tech Stack:** Swift, GRDB, Swift Testing, SwiftUI Path.

**Spec:** `docs/superpowers/specs/2026-10-05-sh-skill-page-history.md`

## Global constraints

- Training XP only; exclude granted XP, decay and the separate muscle-memory bonus. Preserve canonical Energy treatment of earned XP; never change awards or frozen receipts.
- Exactly twelve zero-filled calendar weeks from the server, regardless of ledger pagination. Follow the diaries' ISO Monday weeks in Europe/London, including DST.
- Peak is the canonical level of earned plus granted XP without decay/memory; it has no achievement date. Owner approved `At peak` / `N levels below` on the native review captures on 15 October 2026.
- Only existing Settings pause affects the Decay box. Reuse capped effective pause intervals and `SkillDecay.graceEndInstant`; no second grace formula.
- Optional/backward-compatible fields. Missing old-server history, peak, decay or date metadata must not become invented known values after cache round trips.
- No new schema, chart library, training recommendations, art, accessibility features, physical device, deployment or TestFlight.
- Root owns graph, publishing, current-master integration, PR and merge. Native runtime requires explicit transfer.
- External node Scratch/cache/tmp, jobs2, cacheNO, explicit arm64 native settings. Keep #333 worktree untouched.

## Review focus

- More than100 rows and13 weeks must not truncate the weekly sums.
- DST, Monday boundaries, year changes and account isolation must preserve exact weekly buckets.
- Current peak includes grants; missing metadata must not claim a training peak or an achievement date.
- Pause grace dates must match canonical capped Settings intervals, with no safe state after grace from unrelated effects.
- New/zero history and max-level/flat graphs must draw safely; taps identify the actual week and formatted total.

## Task 1: Authoritative weekly payload and aggregation (parallel slice)

- [x] Write and run failing core/persistence/route tests: thirteen weeks, over100 rows, empty weeks, non-earned exclusions, Energy, DST and account isolation; old payload decode.
- [x] Add `WeeklyXPPayload` and a calendar helper; extend optional `SkillLedgerPayload.weeklyXP` and `SkillLedgerPage`.
- [x] Aggregate all earned rows within the twelve-week range in SQLite, independent of awardLimit/cursor. Preserve the existing earned/Energy meaning; explicitly exclude memory bonus.
- [x] Wire the existing ledger route and prove focused tests green. Return exact files/results before shared-file integration.

## Task 2: Canonical standing metadata

- [x] Write failing optional/cache-round-trip and canonical grace/pause tests.
- [x] Add optional `decayStartsAt` and metadata-presence handling to `SkillPayload`; preserve unknown legacy fields when encoding.
- [x] Extend the existing coherent `DecaySkillSnapshot` read to supply grace dates through `graceEndInstant`, alongside its totals, then wire `/skills`.
- [x] Preserve canonical peak/decay values in `SkillSnapshot`, grid mapping, seed and preview construction.
- [x] Run focused core/server/persistence tests and commit a clean source checkpoint.

## Task 3: Standing row and line graph

- [x] Add testable presentation for Peak, Decay and Memory including unknown, at-peak, decaying, paused and grace states.
- [x] Add the three boxes after the hero; observe existing `PhoneDecayPauseStore`, refreshing with the page and current account.
- [x] Render twelve points with square markers, gold line/fill, dashed midline, latest highlight and weekly total/date on tap; use XPFormat.whole.
- [x] Use existing ledger view-model refresh and account/stale-read guards; never derive points from entries.
- [x] Add release note and focused tests. Root integrates current master before final full/native gates.

## Task 4: Qualification and handoff

- [x] Run full host and native checks on the root-integrated source; retain exact receipts and failures.
- [x] Request runtime; capture trained, decaying, paused and new skill components/screens with explicit fixture limits and approved real assets.
- [x] Owner approved `At peak` / `N levels below` on actual native images on 15 October 2026 (“Approve these captions”).
- [ ] Obtain independent review through root, resolve findings, release runtime and hand back a clean checkpoint.

## Decisions and execution ledger

- Initial clean source e5f9d08c, normal root refresh through96cc53ce. Root claimed/published node sh-skill-page-history.
- Current diaries use ISO weeks and `DiaryRules.default.weekTimeZoneIdentifier == Europe/London`; no player-time-zone setting is inferred.
- `SkillTotals.peakLevel` is level(earned+granted), not training-only, and ignores decay and memory. Proposed `at peak` / `N levels below` avoids inventing when it was reached.
- Existing earned totals and legacy ledger awards apply canonical Energy projection. Weekly base training excludes the separate muscle-memory log; its exact treatment is guarded in persistence tests.
- The Celebration pair and temporary3C are retired by their owners. No shared device remains; root will allocate a new task-owned runtime after integration.
- Standing focused71defs/11suites and post-caption6defs/2suites passed; weekly focused17defs/3suites and final regression45defs/7suites passed. Full/native and authored native component/read tests remain pending after root integration.
- Task2's clean source checkpoint is being committed after these focused gates. Task3 source is implemented; its native proof is Task4, not implied by its checkbox.
- Exact failed/mixed RED and successful receipts are listed in docs/qa/2026-10-15-skill-history-source-checkpoint.md.


### Final qualification handoff — 15 October

Current qualified source1a46c27d reuses signed4bb binaries after all1,271 source hashes match; the release resource differs only by Serverv37 label. Full host4166tests/492suites passed, affected host99/16 passed, generic native BFT passed, and corrected weekly + focusedpause actual-shell selectors each passed once with no failures/skips. Owner captions are approved. Twelve exact captures combine retained standing-state evidence with new passing full-chart frames; fixture and framing limits are explicit in the QA report/manifest. All raw output is external and verified; the existing phone was handed to root/#411 after Shutdown, serverexit0 and guardrelease. Root owns final independent review, graph/PR/push/merge; no further worker runtime is needed.
