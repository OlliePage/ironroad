# Slice4 development-cycle qualification — 6 October 2026

The isolated development cycle passed on signed iOS 27 Simulator. This is synthetic QA workout evidence, not production shadow-workout, Health, Linux or physical-phone qualification. Product source was not changed.

## Source and test gates

- Product source commit: `15f4c45292e64f2305aedd42cddcc4bc27e3c540`; acceptance source hashes are in the evidence manifest.
- `testSlice4CachedPhoneCapAndAutomaticSweepCycle`: 1 passed, 0 failures, 162.731 seconds.
- Focused persistence: 28 tests passed (checks, floors, exact retries, foreign account/stale cursor rejection, automatic re-estimates).
- Pure QA contracts: 4 tests passed, after observing the missing-helper failure.
- Controller final package gate at `824b46d7`: **3,787 tests, 440 suites, nine targets passed**, exit 0. Log SHA256 `0b9315cfec8184f0da36487c35314da607a81edf5eef99df951b4bc71cb575e0`.

## Separate proofs

| Phase | Origin | Original → checked | Floor XP | Net canonical XP change |
|---|---|---|---:|---:|
| U | Actual app phone attestation | 22 lowEnergy → 100 freshLegs | 0.000000 | +12872.146183 |
| D | Synthetic QA lower attestation | 100 freshLegs → 7 exhausted | 40749.448308 | -4886.151094 |
| S | Automatic server re-estimate | 100 freshLegs → 92 normal | 821.958046 | -7139.172242 |

U was submitted only by the actual app after its normal Settings connection and activation. The app uploaded a real 100-Energy/cursor-0 snapshot before QA seed 22. Its persisted store identity is different from every QA seed. U changed 3/4 to 11/10, acquired a non-null confirmation time and positive immutable adjustment.

D alone used an explicitly synthetic `qa-slice4-lower-attestation` at balance 7. It changed 11/10 to 1/4; its positive owned floor grants were read from `xp_event`. The exact request retry left check, history-adjustment and XP-event counts unchanged. The full canonical skill set and every pre-check level were preserved.

S used a new QA snapshot 100 at the U+D cursor. L was stashed without import or webhook; its first webhook arrived only after S had scored. The real automatic five-second service changed S to 92/normal (1/1). Before app activation, `check_confirmed_at` was NULL; the next unchanged automatic pass added no check. Subsequent normal app activation confirmed S at 76 in the same Normal tier, without replacing the saved 92 check. The original 100/Fresh Legs score stayed visible.

All `scored_*` columns, original history source rows and original component amounts matched before/after each check and again after final app activation. All evidence rows belong to the disposable owner account. Wrong-account and stale-cursor mutation rejection is additionally covered by the focused persistence tests.

## IDs and real timeline

- U workout `1b0fd6e2-36b3-4d0b-a49c-0bd519cede72`; check `energy-check:911a2089-bd72-4161-a8b9-34d12545e540`; snapshot row 2.
  Seed `2026-10-05T23:01:30.243Z`; original captured `2026-10-05T23:01:42.526Z`; check observed `2026-10-05T23:01:47.754Z`.
- D workout `8b36234c-aea5-4c28-a2de-4b64985efba1`; check `energy-check:09e47096-fa37-4d29-b2bf-cdf2e223e3a6`; snapshot row 4.
  Seed `2026-10-05T23:02:10.404Z`; original captured `2026-10-05T23:02:22.576Z`; check observed `2026-10-05T23:02:22.607Z`.
- S workout `3a13cf41-3286-455e-8f41-23160716a1df`; check `energy-check:45416d53-1039-463f-b477-99a093199862`; snapshot row 6.
  Seed `2026-10-05T23:02:45.446Z`; original captured `2026-10-05T23:03:09.273Z`; check observed `2026-10-05T23:03:14.297Z`.
- L workout `b824a836-7480-4584-a719-3cdbdef278de`; debit sequence 4, original S high-water 3.
- Exact epoch sequence: snapshot B=1791241365.437 < L.end=1791241377.0 < S.start=1791241379.0 < S.end=1791241389.0. L debit occurred_at equals L.end.
- QA offset remained zero. Seeds waited at least 12 real seconds; no future-clock advance or database mutation was used. U/D/S are 10-second derivatives of full-body-a; L is one second. Exercise/set data were retained, with labelled titles and fresh IDs. Snapshot requests have exactly nine fields and RFC3339 dates; D computedAt uses Foundation reference-date seconds. Exact private request bytes and fixture hashes are preserved.

## D canonical levels and uncapped replay

Uncapped raw XP below is `afterRaw − floorCredit`; final raw totals and floor credits are independently stored in the immutable check receipt. This separates the uncapped replay from the actual grant and final canonical totals.

| Skill | Before level | After level | Before total | Uncapped raw | Floor | Final total |
|---|---:|---:|---:|---:|---:|---:|
| chest | 24 | 24 | 7721.531372 | 4390.077970 | 2637.922030 | 7028.000000 |
| back | 40 | 40 | 37798.592695 | 18930.544999 | 18293.455001 | 37224.000000 |
| shoulders | 14 | 14 | 2333.354172 | 1399.918644 | 707.081356 | 2107.000000 |
| biceps | 21 | 21 | 5081.240694 | 2956.844465 | 2061.155535 | 5018.000000 |
| triceps | 14 | 14 | 2333.354172 | 1399.918644 | 707.081356 | 2107.000000 |
| forearms | 21 | 21 | 5081.240694 | 2956.844465 | 2061.155535 | 5018.000000 |
| quads | 27 | 27 | 10366.339394 | 5793.499987 | 3936.500013 | 9730.000000 |
| hamstrings | 29 | 29 | 13197.613439 | 7242.201823 | 4788.798177 | 12031.000000 |
| glutes | 22 | 22 | 6244.937599 | 3579.443886 | 2044.556114 | 5624.000000 |
| calves | 1 | 1 | 0.000000 | 0.000000 | 0.000000 | 0.000000 |
| core | 26 | 26 | 9354.946861 | 5228.256809 | 3511.743191 | 8740.000000 |
| endurance | 1 | 1 | 0.000000 | 0.000000 | 0.000000 | 0.000000 |
| conditioning | 1 | 1 | 0.000000 | 0.000000 | 0.000000 | 0.000000 |
| flexibility | 1 | 1 | 0.000000 | 0.000000 | 0.000000 | 0.000000 |
| prayer | 1 | 1 | 0.000000 | 0.000000 | 0.000000 | 0.000000 |

## What was actually visible

- U, `2026-10-05T23:02:08Z`: `Energy check · started at 100, not 22 · +12872 XP`.
- D, `2026-10-05T23:02:35Z`: `Energy check · started at 7, not 100 · −4886 XP · level kept`.
- S, `2026-10-05T23:03:34Z`: `Energy check · started at 92, not 100 · −7139 XP · level kept`.
- Chest history visibly showed original exercise rows, the positive U check, the negative D check and “Level kept”. Its screenshot shows total Chest XP 7,028. All-skill protection is an API/ledger assertion, not a claim that every skill level was photographed.
- All four exported screenshots were visually inspected. Original workout XP/tier remained displayed above separate signed Energy checks. S additionally showed a separate progression adjustment from late delivery.

## Named review concern: cached-check wording

The capped Task12 example says “not about 44”; current cached-applied checks return `fromProvisional=false` and render “not 44”. The positive example omits “about”, so the examples are inconsistent. `SQLiteEnergyHistoryReaders.swift` derives provisional only from `neutralUnavailable`; the demo gets “about” by setting the field true. This run verifies actual current UI, not exact capped-example compliance. The controller must resolve this wording concern; no product change was made here.

## Evidence, storage and earlier attempts

- Private root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/slice4-cycle`.
- `receipt.json`: complete scoped rows, original/current API skill payloads, original history, floors, counts, wall/monotonic times, first late delivery, post-activation state.
- `qa-run.py` and `run-xcode.py`: exact private orchestration; `qa/data/qa.sqlite`: owned isolated ledger. No other ledger or state root was copied.
- `qa.xcresult` tree SHA256: `7dd67b340451f01cc8b218e3467a88d71e6cf7ad93e1d8301bcd42a1ff826142` (sorted file hashes and relative paths, newline-delimited).
- `evidence-hashes.json`: every result-bundle file, exported attachment and source/helper hash. `screenshots/` contains the four named PNGs.
- Attempts 1–4 are retained separately. Their failures were harness navigation/modal handling, a disappearing lazy-list anchor, wrong “about” expectation, then uppercase history matching. They do not count as passing cycles; their interrupted result bundles are incomplete. Only run 5 is the accepted full cycle.
- Native operations waited for controller handback: first QA Swift build after signed archive/export, then Xcode/simulator only after upload released the slot.
- Correct external UUID verified. Builds reused task10 build/modules/cache and task9 dd/packages/modules/cache. Initial free space: SSD 360 GiB/internal 29 GiB; later SSD 351 GiB/internal 25 GiB. Only owned temporary simulator data used internal storage; direct simulator screenshots required internal `/tmp` staging, immediately hash-verified externally and removed.
- Simulator removal and measured final storage are recorded in `cleanup-receipt.json`. Shared caches, other simulators and Task9/12 evidence were preserved. Retain small reports at least 90 days; failed attempts are resolved by run 5 and retained at least 14 days. No automatic deletion is scheduled.
- No production keys, production writes, deployment, merge, PR/push, roadmap edits or physical-device install occurred. Production enablement and real-workout canary remain separate gates.

## Final correction review and fix qualification

Whole-branch review through `824b46d7` required parent-workout navigation repair, the missing same-workout alternating-check proof, consistent estimate/history copy and removal of new test warnings. One consolidated fix wave landed as `fb5a6bc5bbe299dc8e3970f5630d514c5e7371dc`. One independent scoped re-review passed all four findings; no new blocking defect was identified.

Protected earned and bonus activity rows now open their containing original workout, including a deleted-parent tombstone; an unavailable original tries the live parent, then the child's retained original receipt only if the parent is absent. Non-404 failures propagate. Real persisted activity payloads cover these destinations.

The same workout is checked down/up/down by accepted snapshots and real sweep calls, then confirmed by phone evidence. Every transition reconciles all skill-history pages against canonical totals, retains prior levels, immutable evidence and earlier protection credits, and verifies repeated operations add nothing. The test compares actual persisted floor grants with immutable per-skill check credits and measures cumulative grants, rather than imposing a tier-swing bound. Final phone confirmation closes the challenge; later snapshots do not reopen it, and a full replay preserves totals and prior evidence. No XP accounting implementation changed in the fix wave.

The original estimate now uses past-tense history decoration. Numeric prior cached balances consistently say “about”; the new server estimate also says “about”, while authoritative phone evidence is definite. Actual cached-applied payloads keep `fromProvisional=false`. The U/D/S screenshots above retain their original evidence wording; the later focused phone proof covers the corrected wording. This resolves the named copy concern without rewriting original amounts.

Post-fix covering gates: **26 persistence tests, 18 core/scan tests and 15 native phone tests passed**, plus art validation and whitespace checks. Root and reviewer inspected retained rendered attachments. The complete 3,787-test suite ran before this narrow fix; it was not rerun or represented as an after-fix full-suite result. New source changes are covered by the focused checks and native compilation. Initial fixture clock-skew and no-floor XP assumptions were corrected separately from reproduced product failures; retained reports distinguish them.

Fix evidence root: `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/en-multiplier-on/final-fix`; exact commands, RED/GREEN logs, result bundles, exported screenshots and hashes are in `artifact-receipt.json`. The owned simulator was deleted and its directory verified absent. Shared external build caches remain for rollout work. Small reports/logs are retained at least 90 days.

## Current release boundary and next action

Server v29 is deployed under `immediateNeutral`; TestFlight 3579 is available. The correction-stage PR #343 remains draft and unmerged pending the plan's five real production shadow-workout observations, at least four with a snapshot younger than 24 hours. The retained 100-record Fly log window read at 2026-10-05T23:20:52Z contained no matching scoring lines; this is a bounded observation, not a lifetime count.

Once that gate passes, merge the qualified correction stage, perform the exact Linux v71 production-copy rehearsal (the tool requires a merged candidate), deploy the rehearsed image, and release/install its phone build. Activation still requires the final phone build and at least a day of arriving snapshots, a fresh backup and no pending outcomes, then a real receipt/card/log agreement check. The passing synthetic cycle does not substitute for these checks.

Controller-owned nonblocking follow-up: batch retained Energy history reads in a request-scoped, user-scoped context. Current readers repeat account-wide decoding per returned row. No measured latency regression is claimed; preserve read-only/account-isolation behavior and avoid global caches when addressing it. Review before substantial retained-history growth.
