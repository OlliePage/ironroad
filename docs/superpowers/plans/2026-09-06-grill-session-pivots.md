# Grill Session Pivots Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the thirty-seven decisions of the three 6 September grill sessions into a tech tree that builds them (done, Task 1), documents that no longer contradict them (Task 2), and commissioned sub-plans for every architecture and logic change they create (Task 3), in the ship order decision 15 sets.

**Architecture:** This is a programme plan. The tree edit is executed; the document corrections are specified passage by passage; the code is specified as fifteen sub-plans, one per subsystem, because a single plan producing working software for scoring, cardio, fights, the economy, the world, the character and accounts at once would rot before its second task. Every sub-plan carries the nodes it moves, the design points it must honour, schema and route shapes, the tests it must name, its QA affordance and the assumptions it must flag. The section *The architecture after the grill* states, once, what the system becomes.

**Tech Stack:** Swift 6.1 (IronroadCore, IronroadServer, IronroadPersistence on GRDB 7, Hummingbird 2), SwiftUI on iOS 18 and watchOS 11, HealthKit on both, RealityKit for the live character, Python 3.11 for the character and world tooling, `tools/roadmap/*.py` for the tree.

**Spec:** `docs/product/2026-09-06-grill-session-decisions.md` (Ollie's consolidated record, verbatim: decisions 1 to 37, the correction to round one, the consistency findings). Companion: `research/art/ironroad-art-brief.md` (the fight and world treatments, the fight screen's approved layout and language). Both supersede `ironroad-app-spec.md`, `README.md`, `HANDOVER.md`, the product designs, the contracts and the pitch wherever they disagree, until Task 2 corrects them.

## Global Constraints

- The speech rule (1): no display string names a training action (exercise, load, rep count, frequency, session). Skill names, verbs and world requirements are allowed. The fight surface speaks in Hit points, Stamina and Chi and names a skill only on a lock label (brief §4). The scan enforces the rule; a failing string fails the build.
- Nothing is ever taken from training that actually happened (4). World state never replays (4). Every workout carries its scoring version (5).
- `setXP = reps × 250 × I^2.5 × P × (e1RM / bodyMass)^0.5`, `P = 1 + 9 × (level/99)²` (6, 27). Cardio is 50 XP per MyZone point, flat, inside recorded workouts only, attributed by an authored modality map (16, 17, 28). Prayer is 136 XP per credited minute with `P`; flexibility takes `P` at a rate not yet set (8, 29). Prayer and flexibility decay at grace 7, half-life 21, floor 30 (30). Body mass is a seven-day rolling average (35).
- Session multipliers multiply, uncapped; weekends 1.5×, never above 2× (2). Lamps never merge (3).
- Damage reads the weapon's named lifting skills; hit points read lifting and body mass; Stamina and Flee read cardio; Chi reads prayer; no prayer changes a number; fitness level reads nothing (18, 19, 31). Fights never write XP.
- One open encounter at a time (10). The telegraph is stated three ways, always (36).
- Scrolls never expire, one open at a time (20). The collection log is a curated movement table (21). One currency, Move Points, in fixed-point thousandths (22). Reforging is cut; equip requirements are retired (32).
- At most one decay push a week (23); a correction is one push per event naming the cause (24).
- The generator reads ninety days (33); the world explains itself only retrospectively (34).
- One geometry, two treatments; creatures are two drawings over a blockout (36, 37). Painterly; the body follows current level (11, 12).
- Friends see the grid and are ranked on total level (26).
- Every fixed number lives in a named constant on a versioned rules struct; every open number is marked **Assumption** in code, commit and node. Every mechanic ships with its QA affordance; no state pokes. UK English; the roadmap contract.
- The anti-cheat frame is withdrawn (round three). No recommendation in this plan rests on treating the user as a likely cheat.

---

## What the code says about the questions the rounds called "checkable"

Checked on master at `e54c31b`.

- **The drop table's 1,250 XP cap.** Every entry reaches its cap at exactly 1,250 base XP; so does the Barbell. Under decision 27's 2.5× base every real session clears it by a wide margin, so the odds are effectively constant (fragments 50 %, potions 10 %, lamps 20 / 8 / 3 / 0.5 %). Round three's suspicion is right: the cap is inert. Re-basing it, or accepting flat odds, is an open tuning (below).
- **Hevy's library.** 451 built-in and 13 custom templates on the owner's account, 20 primary groups. Decision 21's assumption holds.
- **Derived awards** refuse lifting skills today, by test; decision 17 reverses that for the four cardio sources only.
- **The Watch** has no HealthKit today; decision 25 adds a read of heart rate and workouts.
- **Flee today**: `escapeThreshold` per species, `character.escape` the mean of both cardio levels, no Stamina cost, no free turn. **Combat statistics today**: `maxHit = mean(lifting)`, `hitPoints = base + perFitness × fitnessLevel`. **Prayers today**: five buffs (Ward, Strength, Eagle Eye, Steady, Redemption) that drain Chi; decision 31 replaces all five.
- **Coins, scrolls, cardio today**: `ItemCatalog.coins`; `ClueScrollRules.maximumActiveScrolls = 3, expiryDays = 7`; `CardioXP.Constants.mepScale = 60` with ascent shares.
- **Lamps under decision 27**: the grade term dominates the session term from level 74 as before; at 94 it is 41,347 against 4,315.

---

## Contradictions resolved and assumptions flagged

The later or more specific decision wins. Every default is an **Assumption** until Ollie confirms it.

| Id | Where | Resolution or default |
|---|---|---|
| C1 | Prayer 136 against cardio (round two) | **Resolved by 28**: at 50 XP a point a walk pays 50 a minute, a run 150, intervals 200; prayer sits between a hike and a run. `pr-flex-prayer` is unblocked. |
| C2 | Fitness level "decides hit points" (14) against hit points from lifting and body mass (19) | 19 wins; fitness level stays on the character and fight screens as a headline. |
| C3 | Cardio attributing to lifting skills (17) against the derived-award route refusing them | The route accepts attributed lifting XP from the four cardio sources; Hevy stays the only source of lifting XP from lifting. |
| C4 | The README's "a cardio-tagged lift must not create lifting-sourced cardio XP" | Still true in that direction; gains its converse. |
| C5 | No expiry (20) against the `sessions_in_window` template | Becomes `sessions_since_issue`, completing on the *n*th later session. |
| C6 | Move Points as currency (22) against integer points, coin `sellPrice`, the pile's "lowest value first" | Fixed-point thousandths (`Int`); `sellPrice` re-expressed; the pile keeps its rule in the new unit. |
| C7 | The Watch reading heart rate (25) against "no HealthKit on the Watch" and the manifests | The Watch gains the read during a Watch-recorded workout only; both manifests and the Energy design's sentence are corrected. |
| C8 | Friends (26) against "not shipping to the App Store" | TestFlight is the distribution path; the privacy audit's six blockers become work. |
| C9 | Walking and hiking absent from the modality map (17) | **A4.** Endurance 100; calves, quads, glutes 33. |
| C10 | The naked hand names no skills (18) | **A6.** Punch chest and triceps; Kick quads and glutes. |
| C11 | No hit-point formula (19) | **A7.** `base 20 + 4 × mean(lifting) × (bodyMass / 80)^0.5`, mass clamped 40 to 160 kg. |
| C12 | Junk priced "by rarity" without a table (22) | **A8.** Common 0.25, uncommon 0.5, rare 1.0; gear 2, 4, 8 by tier. |
| C13 | Friends against the schematic's definition of production-ready | **A9.** Tier 3, one gate, inside the goal; one edge to remove if disagreed. |
| C14 | The art brief's fight layout (Map tile lit; BAG in the loadout strip) against `it-bag-ui`'s "the Map tile becomes the Bag tile" | The brief is current; the bag is the loadout strip's BAG box and its stacks are cards. |
| C15 | The brief's "never write Chest, Legs, Cardio, Run, Workout anywhere" against decision 1 allowing skill names | The scan bans training actions app-wide (1); the fight surface avoids muscle and modality words by style and names a skill only on a lock label (PRAYER 35, ENDURANCE 30). A craft rule, not a scan rule. |
| C16 | Prayer and flexibility take `P` (29) while the phone computes their XP | Derived awards carry base XP (rate × credited minutes); the projection applies `P` server-side where a skill takes it, so replay is consistent and the phone never needs the level. |
| C17 | `P` in `setXP` and Move Points reading base XP before `P` (9, 27) | Unchanged: Move Points read base XP after Energy, before `P`; income rises 2.5× with the base constant. |
| C18 | The generator's input `levels[15]` (world contract) against the ninety-day window (33) | The generator's input becomes the ninety-day XP-by-skill vector normalised to the same 0 to 1000 channel range; the contract's W-GEN rules re-run on it; the region-start record stores the vector and the hash. |
| C19 | The ten-per-cent ceiling on new bests (round two finding) against round three's withdrawal of the cheat frame | Not filed. It rested on the frame. |
| — | A1 (strength term inside base XP), A2 (bodyweight exercises unchanged), A3 (no sleep exclusion when sleep recovery is off) | Unchanged. |

---

## The architecture after the grill

What the system becomes, stated once, so every sub-plan argues from the same picture.

**1. The raw stream is the only truth.** Two kinds of input enter it: a Hevy workout (fetched on webhook, or one backfilled session at connect) with its immutable per-set trace, its Energy tier once terminal, its scoring version and its body-mass figure; and a derived award from the phone (cardio with heart-rate minutes inside a recorded workout, mindful minutes under the credited-minute curve, flexibility minutes), carrying base XP by skill under the modality map, its source, date and version. Nothing else writes XP.

**2. One versioned rules registry.** `ScoringVersion` in `IronroadCore` names, per version, every constant that turns the stream into XP: the lifting base (250), the intensity exponent (2.5), the strength exponent (0.5), `P`'s coefficient (9), attribution shares, the cardio rate (50), the prayer rate (136), the flexibility rate (open), the decay table per skill group (lifting 21 / 28 / 12; cardio 7 / 28 / 25; prayer and flexibility 7 / 21 / 30), muscle memory (2×), comeback (2×), the weekend ceiling (2.0), which skills take `P` (lifting, prayer, flexibility) and which do not (cardio). `v1` is what runs today; `v2` is everything the grill decided. Each workout and award is stamped with the version current at ingest.

**3. The projection.** `Projection.replay(stream, versions) → state` is a pure, deterministic, path-independent function producing per-skill earned and granted XP events, peaks, decay events, muscle-memory events, fitness level, and the Move Point award list (base XP after Energy before `P`, over 1,000, in thousandths). It runs on the server; the persistence layer materialises it into the existing event tables from the first changed workout onward. A Hevy edit or delete, a body-mass reading that changes a workout's seven-day average, or a named re-score triggers it. World state is a separate set of append-only tables the projection never touches: spends, sales, node events, gathers, fights, bag, pile, opened drops, pets won, region progress. Unopened drops re-roll. A replay that changes a level writes one correction outcome naming the cause.

**4. The economy.** Move Points, fixed-point thousandths, are the one currency: earned by training through the projection, spent walking (cost per leg by region tier, spanning 10×), buying (four times selling), and recovering the pile; credited by selling loot at a rarity price. The balance may go negative after a correction. The drop table's cap is inert under the new base and is an open tuning.

**5. The fight.** `CombatRules.v3`: max hit from the worn weapon's named lifting skills; hit points from mean lifting and body mass; Stamina from cardio; Chi from prayer; Flee an endurance gamble against the species' pursuit rating with a free turn on failure and a Stamina cost; five prayers that change kind and timing only; an encounter open on the server until a win, a death or a Flee, one at a time; the telegraph stated as a wound-up drawing, an intent icon and the exact number. The engine stays a pure function replayed by the server against a server seed.

**6. The character.** One geometry, shape keys from the six display channels of current level, garments by socket, rendered live in RealityKit under two treatments: the world's perspective follow-camera with hourly light and cloth, and the fight's orthographic banded outlined card. Painterly, chosen through the concept stage from the brief's three renders. The bake keeps the stills. Creatures are two drawings each over a blockout, matched to the flat treatment.

**7. The world.** The generator reads the last ninety days of XP by skill, so a maxed grid still has shape; regions tier behind bosses; the current region never runs dry; the compendium may say afterwards what a biome follows. The equipment ladder is authored one tier per region, sixty to seventy pieces, no equip requirements.

**8. Notifications.** One outcome per scoring; one correction per replay event; one decay digest a week; the Watch shows provisional cardio XP during a recorded workout and never fires a banner from it.

**9. Accounts.** The data seam exists (every row carries a user id; one resolver). Friends see the grid and are ranked on total level; authentication, per-user Hevy keys, webhook routing by secret, push tokens per user, deletion and a privacy policy are the work, behind a technical design.

**10. Enforcement.** The vocabulary scan over every display string; property tests for two routes to every win and the cardio-versus-lifting arc tolerance; the golden fight fingerprint re-pinned once; determinism tests for the projection, the generator and the economy's fixed point; the Swift-versus-Python golden vectors.

---

## File Structure

| Path | Responsibility |
|---|---|
| `docs/product/2026-09-06-grill-session-decisions.md` | The spec, Ollie's consolidated record verbatim under a precedence header. Written. |
| `research/2026-09-06-grill-session-decisions.md`, `research/art/*` | Ollie's source record and the art brief with its three prompts. Committed as written. |
| `docs/roadmap/tech-tree.json` and built pages | Task 1. Executed in this revision. |
| `ironroad-app-spec.md`, `README.md`, `HANDOVER.md` | Task 2. |
| `docs/product/2026-09-06-ironroad-pitch.md`, the four product designs, the privacy audit | Task 2. |
| `docs/character/character-contract.md`, `docs/world/world-contract.md` (branch state on master since PR #28), `docs/art/decision-log.md` | Task 2. |
| `docs/roadmap/production-schematic.md`, `docs/lessons-learned.md` | Task 2. |
| `docs/superpowers/plans/2026-09-0N-*.md` | The fifteen sub-plans Task 3 commissions. |

---

### Task 1: Edit the tech tree — executed

**Files:** `docs/roadmap/tech-tree.json`, the built pages, `tools/roadmap/build_tech_tree.py`, `docs/roadmap/tech-tree.template.html`, `docs/roadmap/README.md`.

- [x] **Step 1:** Thirty-one nodes filed for the work the three rounds create: `in-scoring-version`, `in-projection`, `nt-rollback`, `wd-move-points-projection`, `it-drop-reroll`, `in-strength-term`, `in-backfill`, `sh-prologue`, `wd-region-tiers`, `fi-open-encounter`, `fi-flee`, `ch-realitykit`, `qa-vocabulary-scan`, `pr-cardio-attribution`, `fi-damage-skills`, `fi-hit-points`, `it-scroll-rules`, `it-movement-table`, `wd-move-point-economy`, `sh-watch-live-cardio`, `pl-auth`, `pl-hevy-per-user`, `sh-friends`, `sh-leaderboard`, `pl-privacy-policy`, `fi-prayer-effects`, `fi-telegraph`, `fi-creature-art`, `ch-fight-treatment`, `it-equipment-ladder`, `wd-generator-window`.
- [x] **Step 2:** Blockers closed on `pr-bonus-events`, `pr-comeback-neglect`, `it-lamps`, `sh-onboarding`, `ch-style-anchor`, `ch-bake-location`; `pr-flex-prayer` designed under decisions 29 and 30; `pl-accounts` designed; `wd-reforge` and `nt-live-activities` out; the deploy re-sequenced behind the scoring architecture. Twenty-five summaries rewritten to the decisions.
- [x] **Step 3:** A third tier, *Friends*, with the gate `go-friends`; every gate's dependencies widened; the goal reads "all nine gates".
- [x] **Step 4:** Built, checked, verified: the only nodes off every road are the QA process nodes and the avatar line's `ch-body-resculpt-wip`; no blocker remains that a decision closed.

The script that did it is in this branch's history (`Roadmap: the three grill rounds on the tree`); re-running it is not needed.

---

### Task 2: Correct the documents

Claim a node before the first edit. Each bullet names the file, the passage (verbatim from master at `e54c31b`; `grep -n` and assert a unique match), and the replacement.

**Files:** `ironroad-app-spec.md`, `README.md`, `HANDOVER.md`, `docs/product/2026-09-06-ironroad-pitch.md`, `docs/product/2026-09-03-fights-monsters-and-loot.md`, `docs/product/2026-09-02-world-map-and-journey-progression.md`, `docs/product/2026-09-03-journey-view-and-living-world.md`, `docs/product/2026-09-02-energy-and-sleep-recovery.md`, `docs/product/2026-09-02-privacy-manifest-audit.md`, `docs/character/character-contract.md`, `docs/world/world-contract.md`, `docs/art/decision-log.md`, `docs/roadmap/production-schematic.md`, `docs/lessons-learned.md`.

- [ ] **Step 1: `ironroad-app-spec.md`**

1. The opening "**Serves one person today.** …" paragraph becomes "**Serves one person today, and friends are decided (decision 26).** A second user sees a friend's total level and skill grid and is ranked among friends on total level. Rows, stores and routes are already scoped by a user identity; authentication, per-user Hevy keys, webhook routing, push tokens per user, deletion and a privacy policy are the work that remains, and Hevy Pro is required of every user."
2. The precedence table: add a first row "| `docs/product/2026-09-06-grill-session-decisions.md` | Thirty-seven decisions from the three 6 September grill sessions. **Binding**; wins over every passage below it names as superseded, until that passage is corrected. |"
3. *Data sources*: the HealthKit row gains "recorded workouts only: heart-rate minutes inside a workout count, ambient heart rate never (decision 16)". "Only Hevy's standard exercise templates are used, so muscle group attribution comes entirely from their data. No hand-maintained mapping table." becomes "Only Hevy's standard exercise templates are used for lifting, so lifting attribution comes entirely from their data. One authored table exists: the cardio modality map (decision 17)."
4. *The fifteen skills*, after "Walks and hikes are endurance by definition …": "A cardio session also feeds muscle groups: running feeds endurance at 100 per cent and conditioning, calves, quads and hamstrings at 33; cycling quads and glutes; swimming back, shoulders and core; rowing back, hamstrings and core; walking and hiking endurance and calves, quads and glutes (decision 17; the walking row is an assumption)."
5. Both set-XP blocks become
   ```
   P     = 1 + 9 × (skillLevel / 99)²
   S     = (e1RM / bodyMass)^0.5
   setXP = reps × 250 × I^2.5 × P × S
   ```
   and the paragraph "`P` scales set XP by the level of the skill receiving it: 1.0 at level 1, 2.0 at level 50, 5.0 at level 99." becomes "`P` scales set XP by the level of the skill receiving it: 1.0 at level 1, 3.3 at level 50, 10.0 at level 99 (decision 27). `S` is the absolute-strength term (decision 6): a lifter at twice bodyweight earns 2.6× a beginner at a third of bodyweight for the same set. Body mass is the seven-day rolling average of readings (decision 35)." The two calibration tables under *Level-scaled set XP* and *The late-game wall* are replaced by one table for a five-day lifter hitting each muscle 1.4 times a week: 80 at 1.1 years, 90 at 2.5, 95 at 3.6, 99 at 5.0; a specialist three times a week on one muscle at 99 in 2.3. "Calibration target: a well-trained muscle group … should reach level 70 in about a year" becomes "Calibration target: a five-day lifter maxes in five years; someone training hard and consistently is in the top few per cent inside five years, and the curve should say so (decision 27)."
6. Both sentences "`P` is evaluated at ingest … never recomputed." become "`P` is evaluated against the level at that moment, under the scoring version stamped on the workout; a replay reproduces it exactly (see *Architecture*)."
7. *Cardio XP*: "Multiply the raw MEP total by 60 …" becomes "Multiply the raw MEP total by 50 (decision 28). Cardio takes no level multiplier; a test asserts the cardio and lifting arcs stay within a stated tolerance, because two unrelated mechanisms tracing the same curve is a coincidence that needs a guard." *The AFK path*: "So score every cardio session both ways and take the higher:" becomes "The kilocalorie path is the fallback for a session without heart-rate data, never a second method (decision 16); with heart rate present it cannot win." The example table is deleted; "Hikes with elevation also feed legs …" is deleted (the modality map feeds legs).
8. The Prayer paragraph becomes "**Prayer** is 136 XP per credited minute (decision 8): the first 60 minutes each day at full rate, the next 30 at half, nothing beyond 90; minutes overlapping a detected sleep interval are not credited, computed on device. Prayer takes the full level multiplier `P` (decision 29): ten minutes a day reaches 83 in year one and 99 in 3.3 years, the fastest skill in the game, balanced by its decay (below). **Flexibility** takes the same curve and `P` at a rate not yet set."
9. *Atrophy* table: the Flexibility and Prayer rows become "| Flexibility | 7 days | 3 weeks | peak − 30 levels |" and "| Prayer | 7 days | 3 weeks | peak − 30 levels |", with a sentence: "Prayer and flexibility decay steeply (decision 30): a fast-earning skill that must be held daily is honest; the level means *I meditate*, present tense; muscle memory makes the return quick."
10. *Weigh-ins*: "Reward the act of measuring, never what the scale says." and "Body mass stays out of XP entirely …" become "Body mass is an input to lifting XP through the strength term, to hit points, to fitness level and to the strength standards, as a seven-day rolling average (decisions 6, 19, 35). The reward-the-act framing and the cutting objection are withdrawn: a 2.7 per cent effect is not a driver of behaviour."
11. *Notifications*: the rate-limit bullet becomes the decision-23 digest and the decision-24 correction text (as the previous revision).
12. *Collection log*: the item-table sentence becomes the decision-21 text (as the previous revision).
13. *Drops → What drops*: the Clue scroll entry loses its expiry and gains "one open at a time" (20). Under *Drops*: "The roll's quality scales with session XP …" gains "Under decision 27 every real session clears the 1,250 XP cap, so the odds are effectively flat; re-basing the cap is open."
14. *Freedom to combine* and *Bag*: the two **Open** items become the decision-2 and decision-3 texts (as the previous revision); "Clue scrolls keep their expiry" becomes "Clue scrolls have no expiry either (decision 20)".
15. *Quests tab*: the decision-20 text (as the previous revision).
16. *Screens*: the headline-placement paragraph (14, 19) and the Watch live-cardio sentence (25), as the previous revision.
17. *Architecture*: the projection, versioning, speech-rule and withdrawn-economy paragraphs (as the previous revision), plus "**HealthKit XP is computed on-device** … " gaining "Awards carry base XP; the projection applies `P` where a skill takes it (decision 29)."
18. *Rewards → PROPOSED: charged XP items*: unchanged; note "still proposed; `it-charged-items` remains blocked".

- [ ] **Step 2: `README.md`**

As the previous revision's Step 2 (intro commitments; users; Settled; Open; architecture reasoning; the cardio converse; derived awards; coins superseded; scrolls; collection log; Live Activities), with these changes: the *Open* paragraph's still-open list becomes "the flexibility rate; the endurance level at which Flee unlocks; the exact weekend figure under 2×; re-basing the drop cap; re-pricing tiered terrain against the 10× Move Point span"; the *Settled* list gains "- **The earn rate is a five-year max.** Base 250, `P` to ten, cardio 50 a point flat, prayer 136 a minute with `P` and a steep decay (decisions 27 to 30)."

- [ ] **Step 3: `HANDOVER.md`**

As the previous revision's Step 3, with the grill-decisions section extended to round three: "the earn rate is a five-year max with `P` to ten; cardio is 50 a point, flat, pinned to lifting by a test; prayer and flexibility take `P` and decay steeply; the five prayers change kind and timing, never a number; the catalogue becomes a sixty-to-seventy-piece ladder and reforging is cut; the generator reads ninety days; the world may explain itself afterwards; body mass is a seven-day average; fights shunt and creatures are two drawings; the character has two treatments on one geometry; the anti-cheat frame is withdrawn."

- [ ] **Step 4: `docs/product/2026-09-06-ironroad-pitch.md`**

As the previous revision's Step 4, plus: §5.1's "Level scaling `P`" row becomes "`1 + 9 × (level/99)²`, max ten, base 250: a five-day lifter maxes in five years, 80 at 1.1 (decision 27; the earlier 'a level at 94 falls from 2.4 years to 0.5' modelled a specialist and is withdrawn)"; §5.3's lamps bullet gains "checked under the new curve: still an event"; §5.5's prayers sentence becomes the five named effects (31) and "thirty-nine catalogue items with per-skill equip requirements" becomes "a sixty-to-seventy-piece ladder, no equip requirements (32)"; §5.4's generator sentence gains "from the last ninety days (33)"; Commitment 7's "the app never explains why the coast appeared" becomes "the app never explains in advance why the coast appeared; afterwards the compendium may (34)"; §5.6 gains the two treatments (37); §8.2's reforging item is struck (32) and its weigh-ins item loses "reward the act" (35); §8.5's body-mass row is struck (35); Appendix A becomes the constants in *Global Constraints* above.

- [ ] **Step 5: product designs, contracts, audit, schematic, lessons**

1. Fight design: the amendment block gains 31 (five effects), 36 (shunt motion, the stated damage, two drawings) and the art brief as the current layout.
2. World design: the amendment block gains 32 (ladder per region, reforging cut), 33 (ninety-day window), 34 (retrospective explanation).
3. Journey view design: an amendment block for 37 (two treatments) and 33.
4. Energy design and privacy audit: as the previous revision (25, 26).
5. `docs/character/character-contract.md` §13: append §13.24: painterly (11); live RealityKit with two treatments, the world's and the fight's, on one mesh (13, 37); §13.2's rejection of live 3D withdrawn; the bake keeps every still; the creature blockouts share the fight camera. `docs/world/world-contract.md`: an amendment that the generator's input is the ninety-day XP-by-skill vector (33) and that W-COPY-01's banned list narrows to training actions (1). `docs/art/decision-log.md`: AD-010 accepted painterly; AD-011 live RealityKit, two treatments; AD-012 creatures as two drawings over blockouts; the art brief and its three prompts as the concept-stage inputs.
6. Schematic: **done in this revision** (nine gates in three tiers, the Tier 3 row, §5 rewritten to the open decisions and assumptions, a dated §6 paragraph).
7. Lessons: the two entries of the previous revision, the second rewritten: "Two calibrations, each right alone … resolved by raising cardio to 50, not by lowering prayer; and a third: the round-one time-to-level table modelled a specialist and presented it as the arc, understating the timeline fivefold. A calibration table must say whose training it models."

- [ ] **Step 6: Commit, release, pull request** as before.

---

### Task 3: Commission the sub-plans

Fifteen plans, each written with `superpowers:writing-plans` from the decisions record, the art brief and the brief below; each executed subagent-driven. Waves follow decision 15.

**Wave 0, now, no code:** Ollie starts the Apple developer setup; Tasks 1 and 2 land; the art brief's three renders go through the concept stage (`ch-style-anchor`).

**Wave 1:** `qa-python-toolchain`; prune the superseded fights branch.

**Wave 2, before any deploy:** S1 to S5.

**Wave 3:** `pl-deploy-energy-push` once, then `nt-closed-app-proof`.

**Wave 4, the game:** G1 to G9 and N1.

**Wave 5, friends:** F1 after its technical design.

#### Plan S1: `2026-09-07-scoring-version-and-projection.md`

Nodes: `in-scoring-version`, `in-projection`, `nt-rollback`, `wd-move-points-projection`, `it-drop-reroll`, `pr-level-multiplier`. Size L.

Design points: the `ScoringVersion` registry as *The architecture after the grill* §2, with `v1` today's constants and `v2` the grill's (base 250, `P` coefficient 9, strength exponent 0.5 pending S2, cardio 50, prayer 136, the decay table with prayer and flexibility at 7 / 21 / 30, which skills take `P`); migration `v23-scoring-version` (`workout_log.scoring_version`, `projection_run`); `Projection.replay` as §3, with derived awards in the stream contributing Move Points and taking `P` server-side for prayer and flexibility (C16); triggers (a reconciliation revision, a body-mass average change from S2, a named re-score); the never-replays table list pinned by tests; unopened drops re-roll; the balance may go negative; the correction outcome (24); Energy as an input. `P` lands here, in the projection, evaluated against the level at that workout's position in the stream.

Tests: `ScoringVersionTests.everyVersionResolvesConstants`; `ProjectionTests.replayIsDeterministic`; `ProjectionTests.replayIsPathIndependent`; `ProjectionTests.mistypedWeightCorrected`; `ProjectionTests.stampedVersionWins`; `ProjectionTests.derivedAwardsBankMovePoints`; `ProjectionTests.prayerTakesPFlexibilityTakesPCardioDoesNot`; `LevelMultiplierTests.oneToTenQuadratic` (1.0, 3.3, 10.0 at 1, 50, 99); `CalibrationTests.fiveDayLifterMaxesInFiveYears` (a modelled stream: 80 at 1.1 ± 0.15 years, 99 at 5.0 ± 0.5); `SQLiteProjectionTests.worldStateNeverReplays`; `SQLiteProjectionTests.unopenedDropsReroll`; `SQLiteProjectionTests.openedDropsNever`; `JourneyTests.balanceMayGoNegative`; `JourneyRouteTests.spendRefusedWhileNegative`; `CorrectionOutcomeTests.onePushPerEventNamingTheCause`; `OutcomeBannerTests.largestLevelUpShownRestCounted`; `ProductionRouterDevRoutesTests.projectionReplayIs404InProduction`.

QA affordance: `ironroad-qa projection replay --from <workout>`; `ironroad-qa send --edit <fixture> --set <n> --weight <kg>`.

#### Plan S2: `2026-09-07-strength-term-and-body-mass.md`

Nodes: `pr-weigh-ins`, `in-strength-term`. Size M. Depends on S1.

Design points: `body_mass_reading` (`v24`); `POST /body-mass` idempotent on a client id; `bodyMassKilograms(for:at:)` is the seven-day rolling average of readings ending at `at`, else the last known figure, else the configured value (35); `workout_log.body_mass_kg` snapshot; `S = (e1RM / bodyMass)^0.5` in `v2`; bodyweight exercises shown in a calibration table (A2); a new reading re-scores at most the last week (35); strength standards and hit points read the same average.

Tests: `StrengthTermTests.twiceBodyweightEarns2_6xThirdBodyweight`; `StrengthTermTests.firstSessionLandsNearLevel17` (I = 1.0, mass 0.4 × bodyweight, base 250); `BodyMassAverageTests.sevenDayWindow`; `BodyMassAverageTests.fallsBackToLastKnown`; `SQLiteBodyMassTests.weighInReplaysAtMostAWeek`; `BodyMassRouteTests.idempotentOnClientID`.

QA affordance: `ironroad-qa weigh-in <kg> --at <date>`.

#### Plan S3: `2026-09-07-prayer-credited-minutes.md`

Node: `pr-flex-prayer` (prayer half; flexibility's rate open). Size M. Unblocked by decision 28.

Design points: `prayerXPPerMinute = 136`, `prayerFullRateMinutes = 60`, `prayerHalfRateMinutes = 30`; `PrayerCredit.credited(minutes:sleep:day:)`; sleep intervals only when sleep recovery is enabled (A3); one derived award per local day carrying base XP; `P` and the steep decay apply in the projection (S1).

Tests: `PrayerCreditTests.ninetyMinutesCredits75`; `PrayerCreditTests.sleepOverlapExcluded`; `PrayerCreditTests.dayBoundaryIsLocal`; `CalibrationTests.tenMinutesADayReaches83InAYear` (through S1's projection with `P`); `DecayTests.prayerFloorsAt30BelowPeak` (99 → 96 at a fortnight, 91 at a month, 76 at three, 69 at six).

#### Plan S4: `2026-09-07-vocabulary-scan.md`

Node: `qa-vocabulary-scan`. As the previous revision, plus: the fight surface's style rule (C15) as a second, softer policy `FightSurfaceStyle` that warns on muscle and modality words in fight copy and is exempt on lock labels.

#### Plan S5: `2026-09-07-cardio-on-device.md`

Nodes: `pr-cardio`, `pr-cardio-attribution`, `pr-derived-awards`. Size L. Depends on S1 and S4.

Design points: recorded workouts only through `HKWorkout` predicates (16); `mepScale = 50` flat (28); the kilocalorie fallback; `CardioModalityMap` per decision 17 and A4; the ascent constants deleted; the derived-award route accepts attributed lifting XP from the four cardio sources (C3); the arc tolerance test: a five-hour-a-week zone-3 runner reaches 80 at 0.85 years, 90 at 2.3, 95 at 3.7, 99 at 5.6 against the lifter's 1.1, 2.5, 3.6, 5.0, within **Assumption** 25 per cent in years-to-level at each milestone.

Tests: `CardioXPTests.ambientHeartRateNeverScores`; `CardioXPTests.kcalPathOnlyWithoutHeartRate`; `CardioModalityMapTests.runningFeedsFiveSkillsAtDecidedShares`; `CardioModalityMapTests.everyActivityTypeResolves`; `DerivedAwardsTests.liftingAcceptedOnlyFromCardioSourcesWithinTheMap`; `CalibrationTests.cardioAndLiftingArcsWithinTolerance`; `AdventureLogTests.attributedAwardNamesItsModality`.

QA affordance: a Simulator Health fixture with a recorded run and an ambient series outside it.

#### Plan G1: `2026-09-08-fight-rules-v3.md`

Nodes: `fi-open-encounter`, `fi-flee`, `fi-damage-skills`, `fi-hit-points`, `fi-prayer-effects`, `fi-telegraph`. Size L. Depends on S2.

Design points: open encounters (10) as before; `CombatRules.v3` with pursuit ratings, the Flee roll, the free turn and the Stamina cost (10a); `damageSkills` per weapon and the naked hand (18, A6); hit points from mean lifting and the body-mass average (19, A7); the five prayers as effects (31): Stone Skin (negate the telegraphed heavy move this turn), Iron Grip (the next attack reads the highest lifting skill), Second Wind (Chi to hit points at a fixed rate, **Assumption** 1:1), Quickening (act before the enemy next turn), Temper (Stamina to Chi and Chi to Stamina, **Assumption** 1:1 each way, once per turn); every prayer is a card with a Chi cost, none a multiplier; the telegraph (36): the enemy's chosen move, its kind icon and its exact damage are in the fight state and on the intent panel every turn, the name and gloss gated by the compendium; `FightPropertyTests.playNeverMultiplies` (for any two identical bodies and gear, the set of reachable outcomes differs only in timing, never in a damage figure) pins decision 31. One golden re-pin.

Tests: the previous revision's list plus `PrayerEffectTests.stoneSkinNegatesTheTelegraphedMove`; `PrayerEffectTests.ironGripReadsHighestLifting`; `PrayerEffectTests.secondWindConvertsChiToHitPoints`; `PrayerEffectTests.quickeningTakesTheTurn`; `PrayerEffectTests.temperConvertsBothWays`; `FightPropertyTests.playNeverMultiplies`; `TelegraphTests.damageIsAlwaysStated`; `TelegraphTests.nameGatedByCompendium`.

QA affordance: `ironroad-qa fight replay --flee-at-turn n`; `ironroad-qa fight open`.

#### Plan G2: `2026-09-08-region-tiers.md`

Node: `wd-region-tiers`. As before, with leg costs authored to span 10× across tiers (**Assumption**: 1, 2, 4, 7, 10 thousandths-scaled per tier, the open re-pricing) and `region_progress` opened by a boss win.

#### Plan G3: `2026-09-08-session-multipliers-and-lamps.md`

Nodes: `pr-bonus-events`, `pr-comeback-neglect`, `it-lamps`, `it-potions`. As before; `P` itself now lives in S1. `MultiplierStackTests.worstCaseIs6_93` stands.

#### Plan G4: `2026-09-08-onboarding-prologue-backfill.md`

Nodes: `sh-onboarding`, `in-backfill`, `sh-prologue`. As before; the first-session expectation is level 17 (27).

#### Plan G5: `2026-09-08-realitykit-two-treatments.md`

Nodes: `ch-realitykit`, `ch-fight-treatment`, `ch-style-anchor`, `ch-bake-location`. Size L. Depends on the avatar line (on master) and the brief.

Design points: the RealityKit path from build-time USDZ with shape keys from the Swift port and garments by socket; two camera and material stacks on one entity, switched by scene: the world (perspective ~40 mm follow-camera behind and above, hourly light, sky ambient, physically based shading, no outline, cast and contact shadows, depth of field and haze, walk cycle, cape cloth, idle fidgets) and the fight (orthographic fixed three-quarter-rear, one flat frontal key, a rim in the enemy's key colour, three or four shading bands, a heavy warm-brown outline varying at overlaps, specular killed except one glint on metal, paper grain, one hard ground ellipse, occlusion baked into bands, shunt translation and a two-frame breathing bob); the fight stance keeps arms and weapon clear of the torso so silhouette carries the read; the concept stage runs the brief's three prompts and Ollie chooses the anchor from render C; the bake keeps the stills; Reduce Motion turns shunts into scale pulses.

Tests: `AvatarChannelsTests.swiftMatchesPythonGoldenVectors`; `RealityKitAvatarTests.sameKeySameMesh`; `RealityKitAvatarTests.sameHeightInBothTreatments`; `RealityKitAvatarTests.transmissionAtLeast0_35UnderPlateInFightTreatment`; the art validator on the concept files; a Simulator smoke test at 30 fps in both scenes (**Assumption**: simulator stands in for the device floor).

QA affordance: `IRONROAD_AVATAR_LEVELS=<15 ints>` and `IRONROAD_AVATAR_SCENE=world|fight` launch arguments.

#### Plan G6: `2026-09-08-scrolls-and-movement-table.md`

Nodes: `it-scroll-rules`, `it-movement-table`. As before.

#### Plan G7: `2026-09-08-move-point-economy.md`

Node: `wd-move-point-economy`. As before; reforging is cut, so the shop has stock, sell and buy and nothing else; the ratio guard test stays as an economy sanity check, not a cheat guard.

#### Plan G8: `2026-09-08-watch-live-cardio.md`

Node: `sh-watch-live-cardio`. As before, using S5's rate of 50.

#### Plan G9: `2026-09-09-equipment-ladder-and-creatures.md`

Nodes: `it-equipment-ladder`, `fi-creature-art`, `wd-generator-window`. Size L. Depends on G5 (the treatments), G2 (tiers) and S1 (the ninety-day vector from the projection).

Design points: the ladder (32): five heavy slots × one tier per region, the light slots as distinctive pieces, sixty to seventy entries in `ItemCatalog` with `damageSkills` for weapons and no equip requirements, authored to the garment guide, each tier's pieces dropping in its region; creatures (36): twenty-seven blockouts under the fight camera, fifty-four drawings (idle, wound-up), one backdrop per family recoloured, the drawings doubling as bestiary cards; the generator window (33): `generate(seed, window[15])` where `window` is the last ninety days of XP by skill from the projection, normalised to the channel range, recorded with the document hash at region start; the compendium's retrospective line per biome (34).

Tests: `ItemCatalogTests.ladderCoversFiveHeavySlotsPerTier`; `ItemCatalogTests.noEquipRequirements`; `CreatureAssetTests.everySpeciesHasIdleAndWoundUp`; `WorldGeneratorTests.windowVectorNotLifetime`; `WorldGeneratorTests.maxedGridStillHasShape` (fifteen nines lifetime, a skewed window, a non-uniform region); `CompendiumTests.biomeExplainedOnlyAfterFirstAppearance`.

#### Plan N1: `2026-09-08-decay-digest.md`

Node: `nt-decay-warnings`. As before.

#### Plan F1: `2026-09-1N-accounts-and-friends.md`

Nodes: `pl-auth`, `pl-hevy-per-user`, `sh-friends`, `sh-leaderboard`, `pl-privacy-policy`, `pl-data-deletion`, `pl-accounts`. As before, behind `2026-09-1N-accounts-design.md`.

---

## Open decisions after this plan

| Decision | Blocks | Default until taken |
|---|---|---|
| The flexibility rate | the flexibility half of `pr-flex-prayer` | none; prayer ships first |
| Flee unlock endurance level | `fi-flee` | 20 |
| The weekend figure under 2× | `pr-bonus-events` | 1.5× |
| Re-basing the drop cap, or accepting flat odds | `it-drop-table` tuning | flat odds accepted |
| Re-pricing tiered terrain over the 10× span | `wd-region-tiers` | 1, 2, 4, 7, 10 per tier |
| A1 to A9 | as listed | as listed |
| Second Wind and Temper rates | `fi-prayer-effects` | 1:1 |
| The arc tolerance | `pr-cardio-attribution` | 25 per cent in years-to-level |
| Accounts technical design | F1 | to be written |

Accepted risks carried forward, per the record: no invariant on loot-derived Move Points (G7 adds a sanity test anyway); distance-to-next-level on the wrist; friend boards ranked on total level.

Not yet grilled: the species and bosses as encounters (behaviour, tiering, difficulty), the diaries, the compendium's four reveal states, onboarding's HealthKit consent sequence, the Adventure Log. G1 carries assumptions for the first; G4 for the fourth.

---

## Self-review

**Spec coverage.** Decisions 1 to 26 as the previous revisions mapped them. 27 → S1 (`pr-level-multiplier`, base 250, `P` to ten, the calibration test), Task 2 (spec formula, calibration, pitch §5.1), `wd-move-points-projection` and `wd-region-tiers` summaries. 28 → S5 (rate 50, the arc test), C1 resolved. 29 → S1 (`P` for prayer and flexibility in the projection, C16), S3. 30 → S1's `v2` decay table, S3's decay test, Task 2 (spec atrophy). 31 → G1 (`fi-prayer-effects`, `playNeverMultiplies`), Task 2 (fight design, pitch §5.5). 32 → G9 (`it-equipment-ladder`), `wd-reforge` out, `it-catalogue` summary, Task 2. 33 → G9 (`wd-generator-window`), C18, Task 2 (world contract, journey design). 34 → G9 (compendium line), `wd-composer` and `fi-compendium` summaries, Task 2 (Commitment 7). 35 → S2 (the average), `pr-weigh-ins` and `in-strength-term` summaries, Task 2 (spec weigh-ins, pitch §8.2, §8.5). 36 → G1 (`fi-telegraph`), G9 (`fi-creature-art`), Task 2. 37 → G5 (`ch-fight-treatment`), `ch-realitykit` summary, Task 2 (contract §13.24). The correction to round one → Task 2 (spec calibration, pitch §5.1). The withdrawn cheat frame → C19, no ceiling node. "New work created" for all three rounds → every item a node. "Still open" → the table above.

**Placeholder scan.** No "TBD"; every sub-plan names its tests, routes, tables and constants; open numbers carry a default marked Assumption; F1 is gated on a design it names.

**Type consistency.** `ScoringVersion.v2` (S1) carries every grill constant and is what S2, S3, S5 and G3 read; `Projection.replay` (S1) feeds S2's re-score, S5's awards, G2's region test and G9's window vector; `DisplayCopyPolicy` (S4) is what G4, G1, N1 and G8 copy tests call; `CombatRules.v3` (G1) is the only fight-rules change; `CardioModalityMap` (S5) is shared by G8; `MovePoints` in thousandths (G7) is what G2's costs and the pile read; `body_mass_reading` and its average (S2) are what G1's hit points read; the two treatments (G5) are what G9's blockouts match.
