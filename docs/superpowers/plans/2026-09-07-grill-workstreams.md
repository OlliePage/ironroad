# Grill Workstreams — Punch Cards

> **For agentic workers:** each card below is one punch card, worked by one Sonnet implementer in its own git worktree from `master`, proved by `./scripts/test.sh` on this Mac (and `xcodebuild` where the card says so), reviewed by an Opus agent against the card's plan, and merged by the coordinating session. Steps live in the linked plans and use checkbox (`- [ ]`) syntax; tick them in the commit that completes them. The plan's ledger is the commit history, as in every plan in this folder.

**Date:** 2026-09-07

**Goal:** Build what the three grill rounds decided (`docs/product/2026-09-06-grill-session-decisions.md`, thirty-seven decisions) in the order decision 15 sets: the scoring architecture before any deploy, one deploy, then the game, then friends. Every card moves named nodes on the tech tree and ends with a pull request merged to master.

**Definition of done for a card:** every acceptance criterion in its plan green under `./scripts/test.sh` (and `xcodebuild` where named), the count recorded in the commits, the nodes released to `branch` with evidence and to `merged` in the pull request, the preview republished, the pull request merged.

**Repository baseline:** master at `43d6960` (the three-round tree, 192 nodes). `./scripts/test.sh` passes 1,787 tests in 199 suites at the last recorded run (`HANDOVER.md`); read the count yourself, do not copy it. Xcode 26.6 and the pinned simulators are on this Mac; XcodeGen 2.46.0 regenerates the project after any change under `Apps/`.

**Spec and authority:** the decisions record; `research/art/ironroad-art-brief.md`; the pivot plan `docs/superpowers/plans/2026-09-06-grill-session-pivots.md` (its *The architecture after the grill*, its contradictions table and its *Task 3* briefs are the spec for every card that has no plan yet); `ironroad-app-spec.md` and the product designs where the decisions do not supersede them; `HANDOVER.md`; `docs/lessons-learned.md`.

## Rules for every agent on these cards

- **Your worktree starts on master.** Run from the main repository root; all worktrees live under `.claude/worktrees/`. `git worktree add .claude/worktrees/<card> -b <branch> origin/master`. Work only there. Never `git stash`; never revert by path; never `git reset --hard` with uncommitted edits. Give your test logs a unique prefix; the scratchpad is shared.
- **Claim before the first edit.** `python3 tools/roadmap/claim.py <node-id> "<what>"` for the card's first node; claim the next node when its task starts; release to `branch` when its tests pass; release to `merged` in the pull request. The coordinator republishes the preview after every claim you commit; tell it.
- **Poll, do not wait.** A subagent that arms a monitor and ends its turn is not woken. Run the suite and read the count in the same turn.
- **Assumptions travel.** Every number a decision left open is marked **Assumption** in code, in the node summary and in the commit message; the plan lists them.
- **Prove every guard by breaking it once** and say so in the commit. A filtered run reporting zero tests proved nothing; filter by the type name.
- **Report, never edit, a contract, a decision record or a plan.** If a plan is wrong, say so in the commit and in the pull request; the coordinator changes the plan.
- **Migrations are additive and numbered in the order this document assigns**, whichever card merges first: S1 `v23`, `v24`; S2 `v25`; S5 `v26`; G1 `v27`; G2 `v28`; G6 `v29`; G7 `v30`, `v31`; N1 `v32`; workout-only W1 `v33-workout-xp-policy`; S1 repair `v34`; workout import W6 `v35`; per-skill level-up notifications `v36`; F1 from `v37` (unstarted range reassigned by the 2026-09-09 notification amendment). A card that needs an unassigned number asks the coordinator.
- **No state pokes.** A mechanic's QA affordance is the clock, replay, or a real route; never a set-level or grant.
- **Fighting never writes XP. Nothing is ever taken from training that actually happened. No screen names a training action.**
- **Merge on completion.** Open the pull request, verify, merge; do not hand the owner steps to paste. Only the Apple setup, the deploy window and the open decisions are the owner's.

## Waves

| Wave | Cards | Gate they move | May start |
|---|---|---|---|
| 0 | O1 Apple setup (Ollie), O2 open decisions (Ollie), D documents | — | now |
| 1 | P Python local gate, B prune superseded branches | Master is the only truth | now |
| 2 | S1, S4 in parallel; then S2, S3, S5 | Every XP source live | now (S1, S4); after S1 (S2, S3); after S1 and S4 (S5) |
| 3 | O3 the one deploy, O4 the closed-app proof (Ollie with the runbook) | Production runs master; proven on devices | after wave 2 |
| 4 | G1 to G9, N1 | The game loop; collections; the living world; companions | after wave 2, in `depends` order |
| 5 | F1 accounts (design first) | A friend installs it | after G4 and its design |

---

## Card O1 (Ollie): Apple developer setup

**Purpose.** Decision 15: administrative, external lead time, not a deploy. Push on both App IDs (`uk.co.ollie.ironroad`, `.watch`), the APNs `.p8` key, its secrets staged without echo, signed builds on the real iPhone and Watch, both registered. `docs/operations/push-notifications.md` steps 1, 2 and 6. **Nodes:** `nt-apple-setup`, then `pl-physical-devices`. No agent; the coordinator releases the nodes when Ollie says it is done.

## Card O2 (Ollie): the open decisions

The flexibility rate; the Flee unlock endurance level (default 20); the weekend figure under 2× (default 1.5×); re-base the drop cap or accept flat odds (default flat); re-price tiered terrain over the 10× span (default 1, 2, 4, 7, 10); Second Wind and Temper rates (default 1:1); the arc tolerance (default 25 per cent); A1 to A9. Every card proceeds on the default and marks it; a decision arriving mid-card changes one constant.

## Card D: Correct the documents

**Purpose and spirit.** Every passage the three rounds named as false is corrected in one pass, so a new session reading the spec, README or HANDOVER cold reaches the truth. **Node:** create `qa-grill-docs` under QA with `claim.py --new qa-grill-docs --area quality --title "The documents after the grill" --size M --depends qa-grill-round-three --summary "Every passage the three rounds named as false is corrected: spec, README, HANDOVER, pitch, four product designs, the privacy audit, both contracts, the decision log, lessons-learned."`. **Plan:** the pivot plan, Task 2, Steps 1 to 6, followed literally; each replacement asserts a unique match before it writes. **Worktree:** `.claude/worktrees/grill-docs`, branch `grill-docs`. **Acceptance:** `grep -n "appended, never recomputed\|No coaching\|60 XP per mindful minute\|seven-day expiry\|Coins come only from" ironroad-app-spec.md README.md HANDOVER.md` returns only lines marked superseded; the spec's set-XP block reads `reps × 250 × I^2.5 × P × S`; the schematic already says nine gates. **Out of scope:** any code; the world contract's Python.

## Card P: The Python suites under a local gate

**Purpose and spirit.** The character, world and art suites run only by hand from documented invocations and no gate runs them; a merged branch can rot them unnoticed. Hosted CI is off by decision (`no-paid-github`), so the gate is local and free. **Node:** `qa-python-toolchain`. **Worktree:** `.claude/worktrees/python-gate`, branch `python-gate`. **Files:** create `scripts/test-python.sh`; modify `scripts/test.sh` (a `--python` flag that calls it after the Swift suite), `HANDOVER.md` (*Running it*), `docs/character/avatar-handover.md` (point at the script), `.gitignore` (already ignores `.venv`).

- [ ] **Step 1: The script.** `scripts/test-python.sh`: `set -euo pipefail`; create `.venv` with `python3 -m venv .venv` if absent and install `tools/character/requirements.txt` and `tools/world/requirements.txt` into it (pinned: numpy 2.4.6, scipy 1.17.1, scikit-image 0.26.0, pytest 9.1.1); then, each from inside its own directory because both packages are named `tests`: `tools/character` → `pytest tests -q --ignore=tests/test_conformance.py --ignore=tests/test_validate_smoke.py` and `pytest tests_bake -q`; `tools/world` → `pytest tests -q`; `tools/art` → `pytest tests -q` (Blender tests skip when Blender is absent). `IRONROAD_FAST=1` by default; `--full` runs the conformance suite (about 30 minutes) and says so. Print each suite's count and a final line `python gate: N passed`.
- [ ] **Step 2: The flag.** `scripts/test.sh --python` runs the Swift suite then the script; plain `./scripts/test.sh` is unchanged (the Python suites take six minutes and not every card touches them). The character, world and art cards (G5, G9) must run `--python`; say so in their cards, done below.
- [ ] **Step 3: Prove it.** Run it once green on this Mac and record the counts (expected: 548 character, 153 bake, 273 world, 10 art with 4 skipped, from `docs/character/avatar-handover.md`); break one world test locally, see the gate fail, revert.
- [ ] **Step 4: Documents and release.** `HANDOVER.md` *Running it* gains the two commands; `avatar-handover.md` points at the script. Release `qa-python-toolchain` to `merged` in the pull request.

**Acceptance.** `bash -n scripts/test-python.sh`; `./scripts/test-python.sh` exits 0 with four counts; a deliberately failing test fails it. **Out of scope:** hosted CI (off by decision); pyproject packaging; `.venv` committed.

## Card B: Prune the superseded branches

**Purpose.** A branch's cost rises with its age. `worktree-fights-and-loot-wip` is superseded by the fight-hand plan (its error-envelope change breaks Energy retry semantics and is not wanted); `avatar-p1-texcoords-wip` and its siblings landed in PR #28. **Coordinator's card, no node:** list every remote branch with `git branch -r --merged origin/master` and `--no-merged`; delete merged ones with `git push origin --delete <branch>` one per command (the shared-repo guard refuses a compound command with a stray `-f`); for each unmerged one, record in `HANDOVER.md` under *Repo state* whether it is superseded and why, then delete it; never delete a branch another session's worktree holds (`git worktree list`).

---

## Card S1: Scoring version and projection

**Purpose and spirit.** Decisions 4, 5, 24, 27, 29: the raw stream is the only truth, every workout carries its scoring version, XP and everything derived from it replay, `P` becomes `1 + 9(L/99)²` with base 250, a correction is one notification naming the cause. The keystone: every other wave-2 card and most of wave 4 depend on it. **Nodes:** `in-scoring-version`, `in-projection`, `pr-level-multiplier`, `wd-move-points-projection`, `it-drop-reroll`, `nt-rollback`. **Plan:** `docs/superpowers/plans/2026-09-07-scoring-version-and-projection.md` (ten tasks). **Worktree:** `.claude/worktrees/s1-projection`, branch `s1-projection`. **Migrations:** `v23-scoring-version`, `v24-correction-event`. **Acceptance:** the plan's checklist; `ProjectionTests.replayIsPathIndependent`, `SQLiteProjectionStoreTests.worldStateNeverReplays`, `CalibrationTests.fiveDayLifterMaxesInFiveYears` all green; `MigrationLedgerTests` ends at `v24`. **Depends on:** nothing. **Model roles:** Sonnet per task; Opus reviews each task against the plan before the next; the coordinator merges the tasks' commits into the card branch and opens one pull request.

## Card S4: The speech rule, enforced

**Purpose and spirit.** Decision 1 and the art brief §4: one scan over every display string bans training actions and allows skills, muscles, modalities and world requirements; the fight keeps its stricter style rule under its own name. Runs in parallel with S1; every later surface registers with it. **Node:** `qa-vocabulary-scan`. **Plan:** `docs/superpowers/plans/2026-09-07-vocabulary-scan.md` (four tasks). **Worktree:** `.claude/worktrees/s4-copy`, branch `s4-copy`. **Acceptance:** `DisplayCopyRegistryTests.everyRegisteredStringPasses` green; `grep -rn FightCopyPolicy Sources Tests Apps` empty. **Depends on:** nothing.

## Card S2: Strength term and body mass

**Purpose and spirit.** Decisions 6 and 35: getting stronger finally earns something; body mass enters as a seven-day average and a weigh-in re-scores at most a week. **Nodes:** `pr-weigh-ins`, `in-strength-term`. **Plan:** `docs/superpowers/plans/2026-09-07-strength-term-and-body-mass.md` (five SwiftPM tasks, one Xcode-gated). **Worktree:** `.claude/worktrees/s2-strength`, branch `s2-strength`. **Migration:** `v25-body-mass`. **Acceptance:** `StrengthTermTests` and `SQLiteProjectionStoreTests.weighInReplaysAtMostAWeek` green; `CalibrationTests` still inside tolerance or the figures recorded. **Depends on:** S1 merged.

## Card S3: Prayer credited minutes

**Purpose and spirit.** Decisions 8, 29, 30: 136 XP per credited minute under the 60 / 30 / 90 curve, `P` applied by the projection, decay at 7 / 21 / 30; one award per closed local day from the phone. **Node:** `pr-flex-prayer` (prayer half). **Plan:** `docs/superpowers/plans/2026-09-07-prayer-credited-minutes.md` (three SwiftPM tasks, one Xcode-gated). **Worktree:** `.claude/worktrees/s3-prayer`, branch `s3-prayer`. **Acceptance:** `CalibrationTests.tenMinutesADayReaches83InAYear` and `prayerDecaysToTheFloor` green. **Depends on:** S1 merged. **Out of scope:** flexibility's rate (open).

## Card S5: Cardio on device

**Purpose and spirit.** Decisions 16, 17, 28: recorded workouts only, 50 a point flat, attributed to muscle groups by the modality map, pinned to the lifting arc by a test; a runner's legs level. **Nodes:** `pr-cardio`, `pr-cardio-attribution` (and the widening of `pr-derived-awards`). **Plan:** `docs/superpowers/plans/2026-09-07-cardio-on-device.md` (five SwiftPM tasks, one Xcode-gated). **Worktree:** `.claude/worktrees/s5-cardio`, branch `s5-cardio`. **Migration:** `v26-derived-award-skills`. **Acceptance:** `CalibrationTests.cardioAndLiftingArcsWithinTolerance` green; no unscoped heart-rate query under `Apps/`. **Depends on:** S1 and S4 merged.

---

## Card O3 (Ollie, with the runbook): the one deploy

**Purpose.** Decision 15: after S1 to S5 merge, deploy once: the v10 through v26 migrations, Energy, outcomes and push routes with `PUSH_ENABLED=false`, then the `rescore --to 2` one-off announced in the runbook, then push enabled. `docs/operations/production-runbook.md` end to end, snapshot first. **Node:** `pl-deploy-energy-push`, then `go-server-current`. The coordinator prepares the maintenance record; Ollie authorises the window.

## Card O4 (Ollie): the closed-app proof

**Purpose.** One real Hevy workout with the phone in a pocket arrives as a push on the iPhone and the Watch. `push-notifications.md` step 8. **Node:** `nt-closed-app-proof`, then `go-devices`.

---

## Card G1: Fight rules v3

**Purpose and spirit.** Decisions 10, 10a, 18, 19, 31, 36: an encounter stays open until it ends; Flee is an endurance gamble with a free enemy turn on failure; damage reads the weapon's named lifting skills; hit points read lifting and body mass; five prayers change kind and timing and never a number; the telegraph is stated three ways. One re-pin of the golden fingerprint, in one commit that names every number. **Nodes:** `fi-open-encounter`, `fi-flee`, `fi-damage-skills`, `fi-hit-points`, `fi-prayer-effects`, `fi-telegraph`. **Plan:** to be written by the coordinator from the pivot plan's *Plan G1* before dispatch; the code facts are in this document's companion digest (the fight engine's `run()` at `FightState.swift` L289–299, `CombatRules.v2` in full, `CombatStatistics.project`, `Prayer.swift`'s five buffs, the `fight` table). **Worktree:** `.claude/worktrees/g1-fight`, branch `g1-fight-v3`. **Migration:** `v27-fight-v3` only if the encounter needs a column (`submitted_at IS NULL` is "open" today; it may need none). **Acceptance:** `FightPropertyTests.playNeverMultiplies`, `twoRoutesToEveryWin` under v3, `FightRouteTests.secondOpenIs409`, `resumeReturnsSameSeed`; `FightEngineTests.golden` re-pinned exactly once. **Depends on:** S2 merged (the body-mass average). **Run** `./scripts/test.sh` only; the fight screens' strings are checked by S4's registry. **Out of scope:** the screens' visuals (G5, G9); species pursuit ratings beyond the tier defaults (Assumption).

## Card G2: Region tiers

**Purpose and spirit.** Decision 9 and the round-three re-pricing: each boss opens the next terrain at a higher leg cost; the current region never runs dry; costs span 10×. **Node:** `wd-region-tiers`. **Plan:** to be written from *Plan G2*. **Worktree:** `.claude/worktrees/g2-tiers`, branch `g2-tiers`. **Migration:** `v28-region-progress`. **Acceptance:** `JourneyRouteTests.nextRegionLockedUntilBoss`, `SQLiteFightStoreTests.bossWinOpensNextRegion`, `SQLiteProjectionStoreTests.regionProgressNeverReplays`. **Depends on:** S1 merged; `fi-bosses` designed (a second authored region at tier 2 is part of this card until the generator's Swift port lands).

## Card G3: Session multipliers and lamps

**Purpose and spirit.** Decisions 1, 2, 3: comeback, neglect, weekends at 1.5× under a 2× ceiling, all multiplying; lamps spent one at a time with a sequential batch; potions drunk from the bag. **Nodes:** `pr-bonus-events`, `pr-comeback-neglect`, `it-lamps`, `it-potions`. **Plan:** to be written from *Plan G3*. **Worktree:** `.claude/worktrees/g3-multipliers`, branch `g3-multipliers`. **Migration:** none expected (`bonus_weekend`, `skill_decay_pause`, `pending_multiplier` may need one; ask for a number). **Acceptance:** `MultiplierStackTests.worstCaseIs6_93`, `weekendCeilingIsEnforced`, `LampTests.fiveStandardNeverMakeARadiant`. **Depends on:** S1 merged.

## Card G4 (Xcode): Onboarding, prologue, backfill

**Purpose and spirit.** Decisions 7, 14, 19, 27: everyone starts at level 1, one recent session is backfilled, a prologue teaches the game and every string passes the scan; total level leads Home, fitness level is a headline that reads nothing. **Nodes:** `sh-onboarding`, `in-backfill`, `sh-prologue`, plus the phone halves of S2 (body mass) and S3 (mindful minutes) if not yet done. **Plan:** to be written from *Plan G4*. **Worktree:** `.claude/worktrees/g4-onboarding`, branch `g4-onboarding`. **Acceptance:** `BackfillTests.mostRecentWithinFourteenDaysOnly`, `PrologueCopyTests.everyStringPassesTheScan`, the UI smoke `testPrologueRunsOnceAndShowsThreeTilesMoving` on the pinned simulator. **Depends on:** S2, S4 merged. **Run** `./scripts/test.sh` and `xcodebuild test` for both schemes; regenerate the project.

## Card G5 (Xcode): The character in RealityKit, two treatments

**Purpose and spirit.** Decisions 11, 13, 37 and the art brief: one geometry rendered live, a figure in a place in the world and an illustrated card in a fight; the bake keeps the stills; the concept stage runs the brief's three renders and Ollie chooses the anchor from render C. **Nodes:** `ch-realitykit`, `ch-fight-treatment`, `ch-style-anchor`, `ch-bake-location`. **Plan:** to be written from *Plan G5* and the brief §1a and §5. **Worktree:** `.claude/worktrees/g5-realitykit`, branch `g5-realitykit`. **Acceptance:** `RealityKitAvatarTests.sameHeightInBothTreatments`, `transmissionAtLeast0_35UnderPlateInFightTreatment`, the art validator green, the 30 fps smoke in both scenes. **Depends on:** the avatar line (on master), card P (run `--python`). **The look decision is Ollie's**: the card produces three candidates and stops at the anchor until he chooses.

## Card G6: Scrolls and the movement table

**Purpose and spirit.** Decisions 20, 21: no expiry, one scroll at a time, its own container; a curated table of about 200 movements with variant marks, custom templates outside the log. **Nodes:** `it-scroll-rules`, `it-movement-table`. **Plan:** to be written from *Plan G6*. **Worktree:** `.claude/worktrees/g6-collections`, branch `g6-collections`. **Migration:** `v29-scroll-rules`. **Acceptance:** `ClueScrollTests.neverExpires`, `MovementTableTests.everyBuiltInTemplateMapsToOneMovement` against `qa/fixtures/exercise-templates.json` (451 built-in). **Depends on:** nothing beyond master; may run alongside wave 2.

## Card G7: The Move Point economy

**Purpose and spirit.** Decisions 22 and 32: coins are deleted; Move Points in fixed-point thousandths are the one currency; junk sells by rarity; buying costs four times selling; the pile is priced in points; reforging is gone. **Node:** `wd-move-point-economy`. **Plan:** to be written from *Plan G7*. **Worktree:** `.claude/worktrees/g7-economy`, branch `g7-economy`. **Migrations:** `v30-move-point-thousandths`, `v31-journey-credit`. **Acceptance:** `MovePointsTests.fixedPointNeverDouble` (a grep gate like the Hevy-isolation one), `ShopTests.buyIsFourTimesSell`, `MovePointEconomyTests.lootIncomeBelowFivePercentOfTrainingOverASimulatedYear`. **Depends on:** S1 merged (Move Points as projection).

## Card G8 (Xcode): Live cardio on the Watch

**Purpose and spirit.** Decision 25: during a Watch-recorded cardio workout the Watch shows provisional XP and the distance to the next level, on wrist-raise, silent; never a banner from it. The Watch gains HealthKit for this alone. **Node:** `sh-watch-live-cardio`. **Plan:** to be written from *Plan G8*. **Worktree:** `.claude/worktrees/g8-watch`, branch `g8-watch-live`. **Acceptance:** `WatchLiveCardioTests.provisionalNeverFiresABanner`, `usesTheSameCardioMaths`; both privacy manifests updated. **Depends on:** S5 merged. **Run** `xcodebuild test` for the Watch scheme.

## Card G9: The equipment ladder, the creatures, the ninety-day world

**Purpose and spirit.** Decisions 32, 33, 34, 36: sixty to seventy pieces on a per-region ladder with no equip requirements; twenty-seven blockouts and fifty-four drawings matched to the fight treatment; the generator reads the last ninety days; the compendium may explain a biome afterwards. **Nodes:** `it-equipment-ladder`, `fi-creature-art`, `wd-generator-window`. **Plan:** to be written from *Plan G9* and the brief. **Worktree:** `.claude/worktrees/g9-world`, branch `g9-world`. **Acceptance:** `ItemCatalogTests.ladderCoversFiveHeavySlotsPerTier`, `CreatureAssetTests.everySpeciesHasIdleAndWoundUp`, `WorldGeneratorTests.maxedGridStillHasShape`, `CompendiumTests.biomeExplainedOnlyAfterFirstAppearance`. **Depends on:** G5 (the treatments), G2 (tiers), S1 (the window vector), card P (run `--python`). The drawings themselves go through the art pipeline contract's six stages; the card ships the blockouts, the asset slots and the validator, and stops at each concept gate for Ollie.

## Card N1: The decay digest

**Purpose and spirit.** Decision 23: one push a week at most during a layoff, counting not naming; the inbox carries the detail. **Node:** `nt-decay-warnings`. **Plan:** to be written from *Plan N1*. **Worktree:** `.claude/worktrees/n1-digest`, branch `n1-digest`. **Migration:** `v32-decay-digest`. **Acceptance:** `DecayDigestTests.atMostOnePerWeek`, `countsNotNames`, `silentWhenNothingIsAtRisk`; `ironroad-qa clock advance 22d` yields one digest in the outbox, not fifteen. **Depends on:** `pr-decay` (merged), S4 (copy).

---

## Card F1: Accounts and friends (design first)

**Purpose and spirit.** Decision 26: a friend sees the grid and is ranked on total level; the data seam exists and everything else (sign-in, per-user Hevy keys, webhook routing by secret, push tokens per user, deletion, a privacy policy, TestFlight) is the work. **Nodes:** `pl-auth`, `pl-hevy-per-user`, `sh-friends`, `sh-leaderboard`, `pl-privacy-policy`, `pl-data-deletion`, `pl-accounts`. **First deliverable:** `docs/superpowers/plans/2026-09-1N-accounts-design.md` by the coordinator (Fable), settling sign-in (Sign in with Apple as the default candidate), credentials replacing the three deployment keys, routing, the friend graph and what a friend may read, the deletion path across every scoped table, TestFlight. **Then** the plan and the card. **Worktree:** `.claude/worktrees/f1-accounts`, branch `f1-accounts`. **Migrations:** from `v37` (after the workout-slice and per-skill notification migrations). **Depends on:** G4 (onboarding), the design.

---

## Integration

The coordinating session merges each card's pull request to master on completion, runs `./scripts/test.sh` (and `--python` for G5 and G9) after every merge, and resolves two expected conflicts by hand when wave-2 cards land out of order: the migration registration order in `Database.swift` (the numbers above are the order) and `MigrationLedgerTests.expectedIdentifiers`. After each merge: `push_roadmap_to_master.sh` from a checkout at `origin/master`, and the preview republished.

## Notes for the reviewer

- **The deploy waits.** Nothing in waves 1, 2 or 4 deploys; card O3 is one deploy after wave 2, by the runbook, with the `rescore` one-off announced.
- **Two migrations per card at most**, numbered here; a card that needs a third asks.
- **Every constant is versioned.** `ScoringVersion.v2` (S1) carries the base, `P`, the strength exponent (S2), the cardio rate (S5), the prayer rate and decay (S3); `CombatRules.v3` (G1) carries the fight; nothing else may add a rule struct without a version.
- **The projection's world-state list is the contract.** Every card that adds a world-state table (G2 `region_progress`, G7 `journey_credit`) adds it to `SQLiteProjectionStoreTests.worldStateNeverReplays` in the same pull request.
- **Copy registers or fails.** Every card that adds display strings registers them with `DisplayCopyRegistry` (S4) and adds the registering test.

<!-- END -->
