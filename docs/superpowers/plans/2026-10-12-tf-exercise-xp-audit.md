# Deadlift pays Back 132% and Hamstrings 33% → every exercise's muscle split comes from a cited, evidence-based table, and past workouts are rescored

Status: implemented on this branch 12 Oct 2026; full test suite green. Not yet released: the production rescore and the owner's review of the practice report are pending. No device verification claimed.
Roadmap node: `tf-exercise-xp-audit` (area progression, size L, depends on `in-xp-engine`, feeds `go-game-loop`), claimed 12 Oct 2026.
App: Iron Road (6817876444, uk.co.ollie.ironroad); inspected source: f53df493 (origin/master).
Related PRs:
- #291 (MERGED, "Score lifting sets against the pre-session best (scoring version 7)"): the current scoring version that new ingests stamp. This plan adds the next version.
- #362 (MERGED, muscle memory marked on the skill tile it boosted): explains part of the screenshot's Back figure (see Evidence). Unaffected by this plan.
- #126 and #332 (MERGED, strength standards and diaries) and `it-movement-table` (the curated table of about 200 canonical movements, spec §collection log): the audit reuses the movement table's canonical identities so a bench press is audited once, not once per Hevy variant.
- No earlier PR or plan audits lifting attribution. Searches run: `gh pr list --state all --search` for deadlift, muscle weights, exercise audit, xp attribution, skill split, muscle split, exercise catalogue, and the three submission ids.

## Owner rulings (12 Oct 2026, in the TestFlight triage conversation)

1. Yes to an authored, evidence-based per-exercise table. Lifting attribution no longer comes "entirely from Hevy's data" (`ironroad-app-spec.md:55`, amended on this branch). Every row cites where its split came from.
2. Rescore past workouts as well as future ones. Ollie's reason, in his words: "the back skill is too high, and the other skills are too low considering the work I've put in." This is a deliberate, owner-approved exception to grill decision 5 (a workout is scored under the rules current when it happened; `Sources/IronroadCore/ScoringVersion.swift:6-9`). It applies to attribution only; every other constant of a past workout's stamped version stays as it was.

Interpretation note: Ollie wrote "fix only workouts too"; read as "fix old workouts too" because the reason he gives is that his current levels are already wrong. If that reading is wrong, step 6 is dropped and nothing else changes.

## Evidence
Submission marker and content hash: `testflight:local-apple:6817876444:ALnIh9XpdPTIh8ZAbdZ-QfA`, evidence_sha256 `bf737c8803fb984a354d105c62cbf471ddd653a164cd2565de6e4555b10ec185` (hashing method: the collector's canonical evidence hash, sha256 over substantive feedback, build identity and attachment hashes; retrieval time, URLs and paths excluded).
Affected build, device, date, surface: build 3584 (uploaded 11 Oct 2026), iPhone18_1 on iOS 27.0.1, sent 12 Oct 2026 09:06 UK time. Surface: Home → workout detail → Exercise 3, Deadlift (Barbell), 3 sets.
Observed symptom: the exercise page shows +27,428 XP split Back +15,232, Glutes +7,520, Quads +2,408, Hamstrings +2,268. Sets visible: 60 kg × 8 warm-up (+2,581 XP), 110 kg × 9 (+11,691 XP), third set off screen. The tester reports that hamstrings were by far the most worked muscle (sore for days) and back was secondary, and asks for an audit of every exercise's split with its sources, on the grounds that if the deadlift is wrong, others probably are too.
Reproduction: arithmetic reproduced from source and the stored template (below); not reproduced on device.
Private evidence: TestFlight run `ironroad-20261012-0912` (outside Git).
Coverage limitations: one screenshot; the third set and the server's stored attribution rows for this workout were not read.

## Investigation
Verified source:
- `Sources/HevyKit/MuscleGroupAttribution.swift:39-62`: Hevy's `lats`, `upper_back`, `traps` and `lower_back` all map to the one Back skill. `:104-131`: the primary group's skill gets 1.0 and each secondary group's skill gets 0.33, and collapsed groups are summed ("the shares sum rather than the later one overwriting the earlier").
- Hevy's template for Deadlift (Barbell), `C6272009`, as cached in `qa/calibration/fixtures/2026-09-04-verified-workout.json`: primary `glutes`; secondaries `hamstrings`, `quadriceps`, `lower_back`, `upper_back`, `lats`, `traps`. The same fixture records the resulting attribution: back 1.32, glutes 1.0, hamstrings 0.33, quads 0.33. A deadlift therefore pays 298% of each set's base XP, 132 points of it to Back.
- `Sources/IronroadServer/ScoringWorkoutProcessor.swift:759-835`: at ingest, each exercise's absolute shares are written as attribution rows; the projection replays from those rows (`Sources/IronroadCore/Projection.swift:229-284`).
- Workouts scored before the `v23-scoring-version` migration (early September 2026) have no attribution rows. The projection replays them "frozen", re-emitting their recorded per-set, per-skill XP verbatim (`Projection.swift:252-258`, `FrozenWorkoutRecord` at `:287`), under a 2026-09-06 ruling that their per-skill XP "cannot be safely recovered".

The screenshot reconciles with this. Shares alone make Back 1.32 × Glutes; the screenshot shows 2.03 ×. Dividing each figure by its share gives a per-unit amount of about 11,540 for Back against 7,520 for Glutes, 6,870 for Hamstrings and 7,300 for Quads. The extra half on Back is most likely muscle memory (2× XP while a skill climbs back to a level it once held; `Sources/IronroadCore/MuscleMemory.swift`) applying to part of Back's XP [ASSUMPTION: to confirm from the workout's stored bonus rows in step 1]. That part works as designed. The smaller spread between the other three fits the level multiplier, which pays a higher-level skill more per unit (`ScoringVersion.swift:19-22`), also as designed.

The fault is systematic. Any exercise Hevy tags with more than one back area overpays Back: rows, pull-ups, pulldowns and most hinges. Hevy's library holds 451 built-in templates on Ollie's account (`ironroad-app-spec.md`, collection log section).

## Expected behaviour
Each scored exercise splits its XP according to a row in an authored table. The row names the main and supporting muscles for that movement and cites its source. A skill appears at most once in a row. Exercises without a row fall back to Hevy's tags, still with each skill counted once. After the release, Ollie's existing workouts are rescored under the table, so his skill XP and levels reflect the corrected split.

The audit follows the evidence, and the evidence may not match the soreness report exactly. Studies measuring muscle activity in the conventional deadlift tend to rate the spinal erectors and glutes highly and the hamstrings moderately; soreness tracks loading at long muscle length, which is a different measure. In Ironroad the spinal erectors belong to Back. The table cites what it found either way, and the deadlift row is reviewed with Ollie before any code consumes it (step 3).

## Questions with recommended defaults (stand unless Ollie overrides)
- Q1, payout shape. Keep the existing scheme (main muscle 100%, each supporting muscle 33%), allow up to two main muscles where the evidence shows two prime movers, and count each skill once. Recommended, because it keeps the spec's simple rule and changes only who gets what. The alternative, keeping each exercise's current total payout and redistributing it, would preserve the deadlift's inflated 298% total.
- Q2, rewards already banked when a rescore lowers a skill. Kinetics already converted, diary tiers already ticked, items already dropped and level-up notices already sent all stay. Only XP totals and levels are re-derived. One in-game notice explains the change. Recommended, because taking back rewards has no upside for a one-player game and would need its own design.
- Q3, muscle memory after a rescore. A skill's previous peak is re-derived from the rescored history, so a Back level that only existed because of the four-way count does not create a double-XP run back to it. Recommended, because otherwise the inflation would be paid out again.

## Change steps
- [x] 1. Inventory, read-only. From a copy of the production database (never the live volume), list every exercise template Ollie has trained, with set counts and dates. Split the workouts into those with attribution rows and those replayed frozen. Read the 12 Oct workout's stored rows to confirm the muscle-memory explanation above. Write the inventory to `docs/analysis/2026-10-xx-exercise-attribution-inventory.md` (counts and template names only; no personal data).
- [x] 2. Research. For every template in the inventory, then every movement in the curated movement table, research the prime movers and supporting muscles. Sources in order of preference: peer-reviewed EMG and muscle-activation studies and systematic reviews; muscle-length and hypertrophy studies where they exist; then a structured reference such as ExRx's target/synergist listings. Record each row as: canonical movement, Hevy template ids it covers, main muscles, supporting muscles, citations (author, year, title, link), one-line rationale, and confidence. Where sources disagree, say so in the row. Output: `docs/research/2026-10-xx-exercise-muscle-attribution.md` plus the machine-readable table (step 4).
- [ ] 3. Owner review. Present the deadlift row and the ten most-trained exercises' rows to Ollie with their sources and the before/after split for each, before any code consumes the table.
- [x] 4. Table and validator. Add the table as a reviewed data file in Core (location chosen beside the curated movement table). A validator test fails if any row lacks a citation, repeats a skill, uses a share outside the allowed set, or names a Hevy template id that does not exist in the cached library.
- [x] 5. Attribution. `MuscleGroupAttribution.attribution(for:)` looks up the table first; the fallback path collapses Hevy groups by skill and takes the largest share once instead of summing. A new scoring version (v8) carries the table version so ingests stamp it. Unit tests: deadlift under the table matches its row; a lats-plus-upper-back row pays Back once; an exercise with no row falls back with each skill once.
- [x] 6. Rescore past workouts (ruling 2). Recomputable workouts: rewrite their attribution rows from the table and replay. Frozen workouts: recover each set's base XP by dividing its recorded total across skills by its template's old Hevy share sum, then re-split under the table. Before relying on that recovery, prove it on fixtures: recovering and re-splitting under the old shares must reproduce the recorded figures exactly, muscle-memory bonus rows excluded. If it cannot be proved for some workouts, leave those frozen and list them in the report. The rescore runs as a one-off, rehearsed server job with a backup and a dry-run report giving each skill's XP and level before and after.
- [ ] 7. Owner sign-off on the dry-run report, then apply in production as part of a server release (`make update` release flow, receipt and Fly deploy).
- [ ] 8. Player-facing: one in-game notice explaining that exercise splits were corrected and levels recalculated; `Apps/Shared/releases.json` line on the release day; spec section updated from "ruling" to shipped behaviour.

## Acceptance
- The validator and attribution unit tests in steps 4 and 5 fail on unchanged master (or do not compile) and pass after the change; `./scripts/test.sh` passes.
- Fixture proof for step 6 passes before any production rescore.
- The dry-run report on a production copy shows Back's total falling and the other lifting skills' totals rising in line with the table, with no skill's XP changed by anything other than attribution. Ollie approves it before the production run.
- After release, on Ollie's iPhone, the 12 Oct 2026 workout's Deadlift (Barbell) page shows the split the table's deadlift row gives (pending; device check by Ollie on the next TestFlight build).

## Open questions
- None blocking the start of steps 1 and 2. Q1 to Q3 above carry defaults.

## Implementation record (12 Oct 2026)

Changes from the plan above, decided while building:

- Ollie asked (12 Oct) for the table to live as data in SQLite, easy to inspect, audit and change. It is four tables in `content/ironroad-content.sqlite` (`exercise_attribution`, `exercise_attribution_skill`, `citation`, `exercise_attribution_citation`), edited in DataGrip like the diaries, checked by the content checker and compiled into `BuiltInContent.swift`. Guide: `docs/operations/content.md`, "Exercise attribution tables". A live content publish strips the attribution, so scoring changes only with a server release.
- Ollie ruled (12 Oct) two levels only: main 100%, supporting 33% (Q1). Up to three main muscles where measurements cannot be told apart (the conventional deadlift: back, glutes, hamstrings).
- Scope widened at Ollie's request from his 22 trained exercises to all 437 strength templates in Hevy's library. Research record and rulings: `docs/research/2026-10-12-exercise-muscle-attribution/`.
- No scoring version 8: attribution is not part of `ScoringVersion`; it lives only in stored per-exercise rows. Past workouts are rescored by `ironroad-server reattribute --operation <name> [--dry-run]` (`SQLiteLiftingReattribution.swift`, migration `v74-lifting-reattribution`), which rewrites those rows from the table and replays. Runbook: `docs/operations/production-runbook.md`, "Reattribute lifting XP".
- Every production lifting workout has stored rows (none frozen), so the recovery maths for frozen workouts in step 6 was not needed.
- Workouts scored since about 5 Oct keep a frozen "as first shown" copy. The rescore redraws those copies with the new split, unless an Energy check has adjusted the workout (its adjustment rows are the only record of that check); such a workout keeps a folded adjustment line instead.
- Exercises without a table row fall back to Hevy's tags with each skill counted once.
