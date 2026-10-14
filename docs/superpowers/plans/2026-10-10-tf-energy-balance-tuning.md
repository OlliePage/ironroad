# A hard workout barely dents Energy → workout cost follows effort (XP), so a hard session cannot be repeated next day at full XP
Status: superseded 14 Oct 2026. Ollie withdrew the effort cost and slow passive recovery because they punish a split routine; see `docs/superpowers/plans/2026-10-14-tf-energy-assumed-sleep.md`. History below kept as written.
Earlier status: implemented on this branch (10 Oct 2026); iPhone 17 Pro simulator checks run; device, TestFlight and production steps pending.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: 9932471a6ee9ac93748b0a90cdedb66f4ff4dd59 (app and server source identical at 644062f5, 10 Oct 2026).
Roadmap node: `tf-energy-balance-tuning` (area energy, feeds go-progression).
Related PRs:
- Companion plan (separate draft PR): `tf-energy-receipt-multiplier`, the receipt shows only "×1.00". Independent; either can land first.
- #333 (open draft, `sh-energy-truth`) puts "any change to the Energy formula, tier thresholds or the multipliers" out of scope (spec line 55). No overlap.
- #336, #338, #341, #343, #346 (merged 5–6 Oct) built cached-snapshot scoring and Energy checks. Their replay reads the passive interval and balance bounds from the versioned rules, so they must keep working across a rules change.
- #337 (merged, live server XP policy) only switches between `immediateNeutral` and `energyEvidence` (`fly.toml:21`, `Sources/IronroadServer/ServerConfiguration.swift:723`). There is no Energy cost or recovery setting, so this needs code, a phone build and a server deploy.
- #348 (merged, Wiki) states today's rates ("one point every three hours", "8–35 Energy"); it changes in the same work.

## Evidence
Submission markers and content hashes:
- `testflight:local-apple:6817876444:AJHNV83GMam8T2Oh3gHVuac` — evidence_sha256 `8560b75e7bc63d77120a114ff7be5e97ccf528456256ead19ff5d03b6c29f858`

Affected build, device, date, surface: build 3581, iPhone (iPhone18,1, iOS 27.0.1), 8 Oct 2026; Energy balance and workout Energy cost.

Observed symptom: the tester says Energy depletion should be bigger for these workouts and that recovery at one point per three hours is too fast. Screenshots (this report's crop, and a full Log row attached to another report) show balances of about 89 and 83 before workouts on consecutive days, and a 54-minute lower-body strength session (+48,230 XP) costing −19 Energy.

Reproduction: reported; −19 reproduces from the current formula (8 + round(54 / 5) = 19).

Coverage limitations: no device run. Ollie's pre-level-multiplier XP for his sessions was not read (no production data opened in planning); worked examples use the awarded XP shown on screen as a proxy for the ratios [ASSUMPTION: his level multiplier is similar across the skills those sessions train, so the ratio of awarded XP approximates the ratio of pre-multiplier XP].

## Investigation

### Today's rules (shared Swift, used by phone and server)
- `Sources/IronroadCore/RecoveryEnergy.swift:44-59`: balance 0…100; workout cost 8…35 (fallback 15); passive 1 point per 3 h; sleep up to 24 points for 8 h plus up to 4 for continuity; Deep-sleep top-up ×1.1 (`:539-555`).
- `Sources/IronroadCore/RecoveryEnergy.swift:391-418`: cost v1 = `8 + round(durationMinutes / 5)`, duration only.
- `Sources/IronroadCore/RecoveryEnergy.swift:104-118`: `v1` is frozen; `supported(schemaVersion:)` knows only v1; a formula change needs a new version and old workouts are never recalculated.
- Tiers (binding, unchanged): 100 → Fresh legs ×1.10; 30–99 → Normal ×1.00; 10–29 → Low ×0.75; 0–9 → Exhausted ×0.25 (`Sources/IronroadCore/RecoveryEnergyXP.swift:44-80`, `docs/product/2026-09-02-energy-and-sleep-recovery.md:105`).
- Product authority: workout-cost formula and passive restoration rate are listed open calibration decisions (`docs/product/2026-09-02-energy-and-sleep-recovery.md:350-356`).

### Who computes what
- The **server** computes each Hevy workout's cost at scoring (`Sources/IronroadServer/ScoringWorkoutProcessor.swift:835`) and inserts it once (`Sources/IronroadPersistence/SQLiteRecoveryEnergyWorkoutDebitStore.swift:166-192`; cost validated to 0…100 at `:155`). It projects the phone's cached Energy snapshot forward to a workout's start, including passive ticks, under the snapshot's own rules version (`Sources/IronroadPersistence/SQLiteRecoveryEnergyXPStore.swift:803-833`, `Sources/IronroadCore/RecoveryEnergySnapshot.swift:130-173`), and stamps challenges with `RecoveryEnergyRules.default.schemaVersion` (`SQLiteRecoveryEnergyWorkoutDebitStore.swift:209`).
- The **phone** materialises passive and sleep events in its own ledger (`Apps/iOS/RecoveryEnergyStore.swift:247,436`; `Apps/Shared/Orchestration/RecoveryEnergyRefreshOrchestration.swift:253`), applies server debits with the server's cost, and rejects a challenge whose rules version it does not support (`Apps/iOS/RecoveryEnergyStore.swift:965`).
- Only Hevy workouts produce a debit today; Apple Health cardio and recorded activities do not.

### Effort XP is known before the cost is computed (ordering check)
`ScoringWorkoutProcessor.swift:811-815` calls `WorkoutScoring.calculate` and holds `scoring.unmodified`, `baseBeforeP` and `progressionBeforeEnergy` before the debit is built at `:835`. In `Sources/IronroadCore/WorkoutScoring.swift:85-125`:
- `unmodified` = lifting XP including the versioned strength term, **before** equipment boosts, the level multiplier P, muscle memory and Energy;
- `baseBeforeP` = `unmodified` × equipment boosts;
- `progressionBeforeEnergy` = after P and muscle memory.
The Energy multiplier is applied later in the projection, so a cost read from `unmodified` cannot feed back on itself. Each workout's `unmodified` total is already persisted as `workout_base_award.unmodified_base_xp` (`Sources/IronroadPersistence/SQLiteProjectionStore.swift:232`), so a player's recent sessions can be read without re-scoring.

Which XP, and why: `unmodified`. It measures the work (sets, load relative to best, strength) and excludes P (which grows up to 10× with level, `Sources/IronroadCore/ScoringVersion.swift:18-22,70-77`), gear (a barbell should not tire you more) and muscle memory (a returning-player bonus, not effort). Even without P it still grows as the player gets stronger and does more volume, so the cost is made **relative to the player's own recent sessions**, which keeps "a typical hard session" meaning the same at level 20 and level 90 and works for every player without per-person constants.

### The target cannot be met with today's 0–100 floor and unchanged sleep
Ollie's target: after a hard session, one normal night plus a day of passive recovery must leave him below Normal (≤ 29) at the same time next day.

Recovery in 24 h with the agreed passive rate (1 per 6 h = 4) and unchanged sleep:
- 8 h good night with ≥ 90 min Deep: 24 + 4 = 28, top-up +3 → 31; plus 4 passive = **35**.
- 7.5 h, good continuity, no Deep top-up: 23 + 4 = 27; plus 4 = **31**.

With the balance floored at 0, the lowest possible next-day balance is 0 + 31…35 = **31–35, which is Normal**, however big the cost. So either the balance must be allowed below zero (Energy debt), or sleep must restore less (which Ollie ruled out on 10 Oct), or the target relaxes. Ollie chose a small Energy debt (decision 1, 10 Oct 2026).

## Proposed design (Energy rules v2)

**Workout cost v2 (effort):**
`cost = clamp(round(110 × E / Eref), 2, 150)`
- `E` = this workout's `unmodified` XP total.
- `Eref` = the median `E` of the player's previous scored Hevy workouts with `E > 0`, the last 10 within 42 days, excluding this one. Requires at least 3; otherwise use cost v1 (duration). Workouts with `E = 0` (cardio-only or unscored) use cost v1 too [ASSUMPTION: implementer to check whether a Hevy-founded activity's derived base XP should stand in for E; the plan defaults to v1 duration].
- Persist `E`, `Eref` and the cost on the debit row (new nullable columns) so the cost is auditable and never recomputed on edits or replays.

**Balance floor v2:** the balance may fall to **−25** (Energy debt). Anything below 10 is already Exhausted ×0.25; the Fresh legs, Normal and Low bands are untouched. A floor of −25 means one rest day from the floor reaches Low (−25 + 35 = 10) and two reach Normal (45), so no single session can lock a player out for more than two days.

**Passive recovery v2:** 1 point per 6 hours (Ollie, 10 Oct). Sleep unchanged (Ollie, 10 Oct).

### Worked examples (Eref ≈ 50,000 [ASSUMPTION: Ollie's recent median, on the awarded-XP proxy]; 24 h recovery R = 35 good night / 31 ordinary night)

| Session | E (proxy) | Cost v2 | Start 100 → after | Next day, R = 35 | Tier next day |
|---|---|---|---|---|---|
| Day 2 Lower, 54 min | 48,230 | 106 | −6 | 29 | Low ×0.75 |
| Day 1 Upper | 59,043 | 130 | −25 (floor) | 10 | Low ×0.75 |
| Easy 20-min cycle (Hevy, lifting-scored) | 4,000 | 9 | 91 | 100 | Fresh legs ×1.10 |
| Moderate session | 25,000 | 55 | 45 | 80 | Normal ×1.00 |
| Today's v1 cost for the 54-min Lower | — | 19 | 81 | 100 | Fresh legs ×1.10 |

Sequences:
- Upper (start 100) → next day Lower at 10 (×0.75) → 10 − 106 → −25 → next day 10 again (×0.75). Training hard every day settles at Low ×0.75; with an ordinary night (R = 31) it settles at 6, Exhausted ×0.25.
- Hard session → rest day → next day: −25 + 35 + 35 = 45 (Normal). Hard sessions every other day keep full XP.
- Hard session started at 89 (as in the screenshot): Lower 89 − 106 → −17 → 18 next day (Low). The target holds from any starting balance because the median-or-harder session costs more than 106.
- A session at about 85% of his median (E ≈ 42,500 → cost 94): from 100 → 6 → 41 next day, Normal. Only sessions at or above roughly his typical effort trigger the next-day penalty.

### Effect on XP (flag for Ollie)
The XP formula and multipliers do not change, but which multiplier a workout gets depends on the balance at its start, so this change **does change awarded XP**. Under v1 Ollie's back-to-back days started in the 80s–100 (×1.00, sometimes ×1.10). Under v2 a hard session on consecutive days starts at Low (×0.75) or, after short nights, Exhausted (×0.25). His current pattern (Upper, then Lower the next day) would pay about 25% less XP on the second day. Existing workouts keep their stored cost and XP; only workouts scored after the server switch are affected.

## Change steps
- [x] Claim the roadmap node (`tf-energy-balance-tuning`, claimed 10 Oct 2026, pushed to master).
- [x] Ollie answered the open questions on this PR (10 Oct 2026); see Decisions.
- [x] `RecoveryEnergyRules.v2` (schemaVersion 2, workoutFormulaVersion 2): `minimumBalance −25`, `passiveInterval 6 h`, effort-cost constants (reference cost 110, clamp 2…150, window 10 sessions / 42 days, minimum 3). Keep `v1` frozen; extend `supported(schemaVersion:)`. Relax the v1-only preconditions (`minimumBalance == 0`, `maximumWorkoutCost <= maximumBalance`) per version, not globally.
- [x] Pure cost function `RecoveryEnergyCalculator.effortWorkoutCost(effortXP:referenceEfforts:rules:)` with the v1 duration fallback; unit tests for each worked example.
- [x] Server: in `ScoringWorkoutProcessor` pass `scoring.unmodified` total and the player's recent `workout_base_award.unmodified_base_xp` (previous Hevy workouts only, chronological, excluding this one) into the debit; migration adding `effort_xp` and `effort_reference_xp` to `recovery_energy_workout_debit`; widen the cost validation from 0…100 to the version's clamp.
- [x] Negative balances through every bounded boundary: ledger replay and clamp (`RecoveryEnergyLedger`), snapshot validation (`RecoveryEnergySnapshot.swift:58` onwards), pre-workout balance payload validation (`Sources/IronroadCore/RecoveryEnergyXP.swift:486-487`), the server's `recovery_energy_snapshot`/outcome columns, Energy checks (#343), the Watch replica and complications (`Apps/WatchComplicationSupport`), and the bands (`RecoveryEnergyCalculator.band(for:)` → `.low` for negatives). Each boundary gets a test with −25 and with a v1 payload.
- [x] Display debt as the negative number (e.g. "−12") in the decay colour on the Home Energy card, Energy detail, Watch and HUD bar (decision 2).
- [x] Passive cutover on the phone: start a new passive anchor at the switch with ids `passive:v2:…` so v1 interval indices are never reinterpreted; v1 passive events already in the ledger keep their +1. Detail text "Six hours elapsed" for v2 events (`RecoveryEnergy.swift:490`).
- [x] Server snapshot projection across the switch: a v1 snapshot projected to a workout after the switch uses v1 ticks up to the switch instant and v2 ticks after it; test a snapshot taken before and a workout after.
- [x] Copy: Wiki `Apps/iOS/PhoneWikiScreen.swift:141-142` and `EnergyExplainer.evidenceParagraph` `Apps/Shared/RecoveryEnergyPresentation.swift:411` say that harder workouts (by XP earned before bonuses) use more Energy, that Energy can go below zero after a very hard session, and that rest restores one point every six hours plus sleep. Keep the tier table text unchanged.
- [x] Record the calibration decision (effort cost, −25 floor, 6-hour passive) in `docs/product/2026-09-02-energy-and-sleep-recovery.md`, open calibration section, dated 10 Oct 2026.
- [ ] Release order: (1) iPhone build that understands v1 and v2 (negative balances, v2 passive, v2 challenges) ships to TestFlight and is installed; (2) server deploy makes v2 the default (Fly; Ollie starts the release himself per `docs/operations/production-runbook.md`). A phone on an older build that receives a v2 challenge rejects it and falls back to the existing estimate/neutral path, so step 1 must be installed first.
- [x] Release-log line in `Apps/Shared/releases.json` on the server-switch PR, e.g. "Hard workouts now drain Energy for longer, and rest recovers it more slowly." with that day's `"label": "Server vN"`.

## Implementation notes (10 Oct 2026)
- **Rules schedule.** The switch moment is not known in advance, so the server records it: `ENERGY_RULES_VERSION` (default `2`, set in `fly.toml`) is compared at boot with the version in force and, when different, appended as a dated epoch to `recovery_energy_rules_epoch` (migration `v73-energy-rules-v2`). Every debit page carries the epochs. Phone replay, passive ticks, the pre-workout replay and the server roll-forward all judge each fact by the rules in force at its own time (`RecoveryEnergyRulesSchedule`), so a v1 history replays unchanged and a v1 snapshot projects across the switch.
- **Passive cutover.** Each era is anchored at the later of the ledger's anchor and the era's start; IDs are `passive:v<rules>:<anchor>:<index>`, identical to the old IDs for the original v1 era. A phone that materialised v1 ticks after a switch it had not yet seen withdraws only those ticks and rematerialises them under v2.
- **Challenge version.** A workout's challenge names the rules that priced it (the rules at its start). A phone whose schedule disagrees waits for the next page rather than attesting under the wrong era.
- **Rollback.** Setting `ENERGY_RULES_VERSION=1` appends a v1 epoch: new workouts return to the duration cost and three-hour recovery. Debt carried into a v1 era is never deepened by a v1 debit and recovers normally. History is never rewritten. Reverting the server image after the switch is not supported (the older image rejects stored v2 debits above 100).
- **Minus sign.** The house face has no U+2212, so debt displays with the face's own hyphen ("-12"). `CountFormat.whole` formats magnitudes and would drop the sign, so Energy surfaces no longer use it.
- **Effort XP.** `E` is the workout's `scoring.unmodified` total, which equals `workout_base_award.unmodified_base_xp`; the reference sessions join that table to `recovery_energy_workout_debit`, so only scored Hevy sessions count and deleted workouts are excluded. Health-founded activities have no debit and are never priced [ASSUMPTION from the plan holds: v1 duration fallback when `E` is 0].

## Acceptance
- Core tests that fail today: v2 cost gives 106 / 130 / 9 / 55 for the table's E values with Eref 50,000; fewer than 3 reference sessions or E = 0 gives the v1 duration cost; v1 still gives 14 / 19 / 26 for 30 / 54 / 90 minutes.
- Ledger test: start 100, debit 130, one night (+31) and four 6-hour ticks → balance 10, tier Low; with floor, a second debit 106 → −25.
- Passive v2 emits one point per 6 hours and never re-emits a v1 index across the switch.
- Snapshot roll-forward spanning the switch gives the expected balance and tier.
- Replay test: an existing v1 ledger's balance and every stored workout XP are unchanged after upgrading.
- Server ingest test: debit row stores E, Eref and cost; a re-scored (edited) workout keeps its original cost.
- Wiki/explainer copy assertions updated; `DisplayCopyRegistry` and developer-word scans green.
- After deploy: `/health/report` Energy signals stay `ok`; the first natural hard workout shows the larger cost in the Log row and the next-day workout shows ×0.75.

## Decisions (Ollie, 10 Oct 2026, answered on this PR)
1. Overnight target: allow Energy debt down to −25 (sleep restoration unchanged). The balance range for rules v2 is −25…100.
2. Debt display: show the negative number (for example "−12") in the decay colour on every Energy surface (Home card, Energy detail, Watch, HUD bar).
3. Full-price session: the player's own median pre-multiplier XP over the last 10 sessions within 42 days costs 110 Energy.

## Open questions
None. The calibration constants above stand unless the first week of natural workouts shows a problem.
