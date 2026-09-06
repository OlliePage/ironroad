# Grill Session Pivots Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the twenty-six decisions of the two 6 September grill sessions into a tech tree that builds them, documents that no longer contradict them, and commissioned sub-plans for every piece of code they create, in the ship order decision 15 sets.

**Architecture:** This is a programme plan, not a code plan. Its own executable tasks are three: edit the tech tree (a script over `docs/roadmap/tech-tree.json`), correct the documents (named passages, exact replacement text), and write the sub-plans for the code. The code spans seven subsystems (scoring, progression, cardio, fights, world and economy, notifications, character, accounts) and each gets its own plan, because a plan that produced working software for all of them at once would be several thousand lines and would rot before its second task. Every sub-plan is specified here to the level a plan author needs: the nodes it moves, the design points it must honour, the schema and route shapes, the tests it must name, the QA affordance it must ship with, and the assumptions it must flag.

**Tech Stack:** Swift 6.1 (IronroadCore, IronroadServer, IronroadPersistence on GRDB 7, Hummingbird 2), SwiftUI on iOS 18 and watchOS 11, HealthKit on both, RealityKit for the live character, Python 3.11 for the character and world tooling, `tools/roadmap/*.py` for the tree.

**Spec:** `docs/product/2026-09-06-grill-session-decisions.md` (decisions 1 to 26 and the consistency findings, verbatim). It supersedes `ironroad-app-spec.md`, `README.md`, `HANDOVER.md`, the product designs and the pitch wherever they disagree, until Task 2 corrects them.

## Global Constraints

- The speech rule (decision 1): no display string names a training action: no exercise, no load, no rep count, no frequency, no session. Skill names, verbs and world requirements ("Haul · Back 60", "Flee · Endurance 30", "soft to blunt") are allowed. The scan enforces this; a string that fails the scan fails the build.
- Nothing is ever taken from training that actually happened (decision 4's replacement for "appended once, never recomputed").
- World state never replays: visited nodes, resolved fights, gathers, purchases, sales, opened drops, pets won, region progress (decision 4).
- Every workout carries the scoring version that scored it; replay uses the stamped version (decision 5).
- `setXP = reps × 100 × I^2.5 × P × (e1RM / bodyMass)^0.5` (decision 6). Body mass is required at ingest.
- Session multipliers stack multiplicatively, uncapped; bonus weekends 1.5×, never above 2× (decision 2).
- Lamps never merge; batch spend is sequential under one confirmation (decision 3).
- Cardio reads heart-rate minutes inside a recorded workout only; the kilocalorie path is a fallback, never a second method (decision 16). Cardio attributes to muscle groups by an authored modality map at about 20 XP per MyZone point (decision 17).
- Damage comes from the weapon's named lifting skills; hit points from lifting and body mass; Stamina and Flee from cardio; Chi from prayer; fitness level is a headline no mechanic reads (decisions 18 and 19).
- Fights never write XP; a fight reads no session, day or Energy (unchanged; levels and body mass are allowed inputs).
- Clue scrolls never expire; one open at a time; their own container (decision 20).
- One currency: Move Points, in fixed-point thousandths, never floating point (decision 22). Buying costs four times selling.
- At most one decay push a week, counting not naming (decision 23); a correction is one push per correction event naming the cause (decision 24).
- Friends see each other's grid and are ranked on total level (decision 26).
- Every number a decision fixes lives in a named constant on a versioned rules struct; every number a decision leaves open is marked **Assumption** in the code, the commit message and the node summary.
- Every new mechanic ships with the QA affordance it needs, decided in its plan, and no state pokes.
- UK English; the roadmap contract: claim before editing, release with evidence, republish the preview, roadmap-only commits straight to master.
- The device floor for the app is a current-generation iPhone (decision 13). The server stays one 256 MB machine.

---

## What the code says about the questions both rounds called "checkable"

Checked on master at `ed9bca5`.

**Does the drop table's 1,250 XP cap neutralise XP inflation on drops?** Yes. Every entry in `SessionDropTable.default` reaches its `maximumChance` at exactly 1,250 base XP (0.50 × 2,500; 0.10 × 12,500; 0.20 × 6,250; 0.08 × 15,625; 0.03 × 41,667; 0.005 × 250,000), and the Ironbound Barbell caps at 0.25 × 5,000, the same point. Inflation only lifts the odds of sessions below 1,250. Not capped: skill pets (peak earned XP over 13,034,431, corrected by replay) and Move Points (linear, handled by decisions 4, 9 and 22).

**How many templates does Hevy ship (decision 21's assumption)?** The owner's captured library holds 464 templates: 451 built-in and 13 custom, over 20 primary muscle groups (292 `weight_reps`, 112 `reps_only`, 24 `duration`, 14 `distance_duration`, 10 `bodyweight_weighted`, 5 `bodyweight_assisted`, 5 `short_distance_weight`, 1 `floors_duration`, 1 `steps_duration`). "Several hundred built-in, unlimited custom" is confirmed; a curated table of about 200 movements is less than half the library.

**Do derived awards refuse lifting skills (decision 17)?** Yes, by design and by test: `DerivedAwards` accepts only endurance, conditioning, flexibility and prayer, and its doc comment says a lifting skill "is never accepted, regardless of source". Decision 17 reverses this for cardio-attributed lifting XP; Hevy-sourced lifting XP stays server-only.

**Is there a ten-per-cent ceiling on new rolling bests?** No. `LiftingXP` has no ceiling of any kind on a new best; the consistency finding is correct that it is one line.

**Does the Watch have HealthKit (decision 25)?** No. `project.yml` links HealthKit to the iOS target only; the Watch reads Energy as a replica and never touches Health. Decision 25 adds a HealthKit read for heart rate inside a Watch-recorded workout, which changes the Watch entitlements and both privacy manifests.

**What does Flee do today (decision 10a)?** `CombatRules.v2` has `escapeBasePercent`, `escapePerPointPercent`, `minimumEscapePercent`, `maximumEscapePercent`; each species has an `escapeThreshold` (30, 50, 70 across the boss tiers); `character.escape` is the mean of the two cardio levels; Run is locked below the threshold and otherwise rolls `base + (escape − threshold) × perPoint`, clamped. No Stamina cost, no free enemy turn on failure. The `fight` row has `opened_at`, `submitted_at`, `outcome`; nothing refuses a second `POST /fights` while a row has `submitted_at` NULL.

**What do combat statistics read today (decisions 18 and 19)?** `maxHit = mean(lifting)`, `accuracy = mean(core, forearms, conditioning)`, `defence = mean(endurance, flexibility)`, `hitPoints = baseHitPoints + hitPointsPerFitnessLevel × fitnessLevel`. Fitness level is a combat input today; decision 19 removes it.

**What do coins, scrolls and cardio look like today (decisions 20, 22, 16, 17)?** `ItemCatalog.coins` is an item of kind `.coin` with `sellPrice` 1; the shop moves coins and items in one transaction each. `ClueScrollRules` has `maximumActiveScrolls = 3` and `expiryDays = 7`; the `sessions_in_window` template needs a deadline. `CardioXP.Constants` has `mepScale = 60`, `xpPerMETMinute = 8`, `ascentSharePer100Metres = 0.02`, `ascentShareCap = 0.30`.

---

## Contradictions the plan resolves, and assumptions it flags for Ollie

The decisions document names one live contradiction (prayer against cardio). The plan found nine more places where a decision meets another decision or the code, and resolves each below with the later or more specific decision winning. Every default is an **Assumption** until Ollie confirms it.

| Id | Where | Resolution or default |
|---|---|---|
| C1 | Prayer at 136 XP/min (8) against cardio at about 20 XP/point (17): sitting still pays 1.7× hard intervals per minute | **Unresolved; blocks the prayer plan.** The plan builds the curve with the rate as its one constant. Note the trade-off: at 40 to 60 XP/min, ten minutes a day lands level 55 to 60 in year one, not the spec's 66; the target gives, or the practice must be twenty minutes. |
| C2 | Fitness level "decides hit points" (14) against hit points from lifting and body mass (19) | 19 wins. Fitness level stays on the character and fight screens as a headline and reads nothing. |
| C3 | Cardio attributing to lifting skills (17) against the derived-award route refusing lifting skills | The route accepts attributed lifting XP from the four cardio sources and still refuses lifting XP from any other source; Hevy remains the only source of lifting XP from lifting. |
| C4 | Decision 17 against the README's "a cardio-tagged lift must not create lifting-sourced cardio XP" | Still true in that direction; the sentence gains its converse. |
| C5 | No expiry (20) against the `sessions_in_window` template | The template becomes `sessions_since_issue` ("Log *n* sessions"); it completes on the *n*th later session. |
| C6 | Move Points as the one currency (22) against integer Move Points, coin `sellPrice`, and the pile's "lowest value first" | Move Points become fixed-point thousandths (`Int`); `sellPrice` is re-expressed in thousandths; the pile keeps "lowest value first" in the new unit. |
| C7 | The Watch reading heart rate (25) against "the Watch target has no HealthKit capability" (Energy design) and the privacy manifests | The Watch gains a HealthKit read of heart rate and workouts only during a Watch-recorded workout; both manifests and the Energy design's sentence are corrected. |
| C8 | Friends (26) against "not shipping to the App Store" | A second person needs a distribution path. TestFlight is the default; the six App Store blockers in `pl-privacy` become live work; `pl-data-deletion` joins the road. |
| C9 | Decision 17 lists running, cycling, swimming, rowing; walking and hiking are not listed | **A4.** Walking and hiking map to endurance 100 and calves, quads and glutes at 33. |
| C10 | Decision 18 names weapons' skills; the naked hand (Punch, Kick) names none | **A6.** Punch reads chest and triceps; Kick reads quads and glutes. |
| C11 | Decision 19 gives no formula for hit points | **A7.** `hitPoints = base + perLevel × mean(lifting) × (bodyMass / 80 kg)^0.5`, `base` 20, `perLevel` 4, body mass clamped to 40 to 160 kg. |
| C12 | Decision 22 prices junk "by rarity" without a table | **A8.** Common 0.25, uncommon 0.5, rare 1.0 Move Points; gear at 2, 4, 8 by tier; lamps and fragments unsellable as today. |
| C13 | Decision 26 against the schematic's definition of production-ready as the owner's own devices | **A9.** Production-ready now includes one friend installing it: a third tier with one gate. One edge to remove if Ollie disagrees. |
| — | Round one's A1 (strength term inside base XP for Move Points and drops), A2 (bodyweight exercises under the term), A3 (sleep-overlap exclusion when sleep recovery is off) | Unchanged: inside; no special case, table shown; no exclusion. |

---

## File Structure

| Path | Responsibility |
|---|---|
| `docs/product/2026-09-06-grill-session-decisions.md` | The spec: both rounds verbatim, with a precedence header. Written. |
| `docs/roadmap/tech-tree.json` | The graph. Task 1 edits it by script; the built pages follow. |
| `docs/roadmap/production-schematic.md` | A third tier, §5 decisions table, a dated note. Task 2. |
| `ironroad-app-spec.md` | Formula, cardio, prayer, weigh-ins, scrolls, collection log, notifications, architecture, no-coaching, accounts. Task 2. |
| `README.md` | Intro, Settled, Open, architecture reasoning, derived awards, coins, scrolls, collection log, Live Activities, users. Task 2. |
| `HANDOVER.md` | Settled, Still open, seams, fights, items, coins, a pointer to the decisions. Task 2. |
| `docs/product/2026-09-06-ironroad-pitch.md` | Commitments 2 and 5, §0, §5.3 to §5.7, §8.5, §9, §10, Appendix A and B. Task 2. |
| `docs/product/2026-09-03-fights-monsters-and-loot.md` | Amendment block: 10, 10a, 18, 19. Task 2. |
| `docs/product/2026-09-02-world-map-and-journey-progression.md` | Amendment block: 1, 4, 9, 22. Task 2. |
| `docs/product/2026-09-02-energy-and-sleep-recovery.md` | One sentence on the Watch and HealthKit (25). Task 2. |
| `docs/product/2026-09-02-privacy-manifest-audit.md` | Watch HealthKit; the blockers become live under 26. Task 2. |
| `docs/character/character-contract.md`, `docs/art/decision-log.md` | §13.24 (11, 13); AD-010 accepted, AD-011 added. Task 2. |
| `docs/lessons-learned.md` | Two entries. Task 2. |
| `docs/superpowers/plans/2026-09-0N-*.md` | The fourteen sub-plans Task 3 commissions. |

---

### Task 1: Edit the tech tree

**Files:**
- Modify: `docs/roadmap/tech-tree.json` (by the script below)
- Regenerate: `docs/roadmap/index.html`, `docs/roadmap/tech-tree.html` (by `build_tech_tree.py`)

**Interfaces:**
- Consumes: the node ids on master at `ed9bca5` (asserted by the script).
- Produces: twenty-six new node ids that Task 3's sub-plans claim, and one new gate, `go-friends`, in a new tier 3.

- [ ] **Step 1: In a worktree on a fresh branch from master, run the script**

Roadmap files are exempt from the claim rule; the script is the whole edit.

```python
# python3 - <<'EOF'   (run from the worktree root)
import json, datetime
P = 'docs/roadmap/tech-tree.json'; t = json.load(open(P)); today = datetime.date.today().isoformat()
by = {n['id']: n for n in t['nodes']}
SPEC = 'docs/product/2026-09-06-grill-session-decisions.md'
def node(id, area, title, status, size, summary, depends, evidence, blocker=None):
    n = dict(id=id, area=area, title=title, status=status, size=size, summary=summary,
             depends=depends, evidence=evidence, updated=today)
    if blocker: n['blocker'] = blocker
    return n
NEW = [
 # ---- round one ----
 node('in-scoring-version','ingest','Formula version on every workout','designed','M',
  "Every workout_log row carries the version of the scoring formulas that scored it, from a ScoringVersion registry in IronroadCore; replay reads the stamped version, so tuning a constant touches only later sessions, and a deliberate re-score of history is a named, announced one-off. Decision 5.",
  ['in-ledger'], [SPEC+'#5-every-workout-is-stamped-with-its-formula-version']),
 node('in-projection','ingest','XP as a projection of the raw stream','designed','L',
  "The raw workout stream is the only authoritative state. XP, levels, peaks, the decay log, the muscle-memory ledger, fitness level and Move Points are deterministic projections replayed from it under each workout's stamped version; a Hevy correction re-runs the projection. World state (visited nodes, fights, gathers, purchases, sales, opened drops, pets won, region progress) never replays. Decision 4.",
  ['in-scoring-version','in-reconcile','pr-decay','pr-muscle-memory'], [SPEC+'#4-xp-and-levels-are-a-projection-of-the-raw-ledger']),
 node('nt-rollback','outcomes','Correction notifications','designed','M',
  "A replay fires one push per correction event, naming the cause (you changed Monday's bench press; chest is 58), never one per skill; the original outcome stays as history. The stone banner shows the largest level-up and counts the rest. Decisions 4 and 24.",
  ['in-projection','nt-outcomes'], [SPEC+'#24-corrections-are-a-second-kind-of-notification']),
 node('wd-move-points-projection','world','Move Points as a projection','designed','M',
  "The balance is the replayed award history minus the spend log plus recorded sales; after a correction it may go negative, and walking resumes only when training has brought it back above zero. Decision 4.",
  ['in-projection','wd-move-points'], [SPEC+'#4-xp-and-levels-are-a-projection-of-the-raw-ledger']),
 node('it-drop-reroll','items','Unopened drops re-roll','designed','S',
  "An unopened session drop is re-rolled at the corrected session size under the same seeded stream; an opened one never changes. Decision 4.",
  ['in-projection','it-drop-table'], [SPEC+'#4-xp-and-levels-are-a-projection-of-the-raw-ledger']),
 node('in-strength-term','ingest','Absolute-strength term','designed','M',
  "setXP gains × (e1RM / bodyMass)^0.5 under a new scoring version; body mass is snapshotted on the workout from the reading nearest its date, the configured value as fallback; a later weigh-in re-scores the sessions that used a stale figure. Decision 6. Assumption A1: the term is part of base XP, so Move Points and drop odds read it. Assumption A2: bodyweight exercises get no special case.",
  ['in-scoring-version','pr-weigh-ins'], [SPEC+'#6-lifting-xp-gains-an-absolute-strength-term']),
 node('in-backfill','ingest','One backfilled session','designed','S',
  "On connect, the most recent Hevy workout within fourteen days is fetched and scored as the first session; nothing older is imported. Decision 7.",
  ['in-hevy-client','in-scoring-version'], [SPEC+'#7-everyone-starts-at-level-1-with-a-prologue-and-one-backfilled-session']),
 node('sh-prologue','shell','The prologue','designed','M',
  "A scripted prologue on install day teaches the game; every string passes the vocabulary scan as strictly as any other surface. Decision 7.",
  ['sh-onboarding','qa-vocabulary-scan'], [SPEC+'#7-everyone-starts-at-level-1-with-a-prologue-and-one-backfilled-session']),
 node('wd-region-tiers','world','Regions tiered behind bosses','designed','L',
  "Defeating a region's boss opens the next terrain, with harder species and a higher Move Point cost per leg; bosses gate the next tier and nothing else; the current region never runs dry (dens respawn, the pedlar rotates daily, gathers roll again on arrival). Region progression is world state and never replays. Decision 9.",
  ['wd-move-points-projection','wd-nodes','fi-bosses'], [SPEC+'#9-regions-are-tiered-behind-bosses-and-the-current-region-never-runs-dry']),
 node('fi-open-encounter','fights','Open encounters','designed','M',
  "Issuing a seed opens an encounter; a second POST /fights answers 409 encounter_open while one is unresolved; GET /fights/open returns the same seed and board to resume; it closes only by a win, a death or a Flee. Decision 10.",
  ['fi-persistence','fi-routes','fi-client'], [SPEC+'#10-encounters-are-server-side-objects-open-until-resolved']),
 node('fi-flee','fights','Flee as an endurance gamble','designed','M',
  "CombatRules v3: each species carries a pursuit rating (about 20, 45, 70 by tier) and P(escape) = clamp(0.15, 0.90, 0.5 + (endurance − pursuit) × 0.01); a failed attempt gives the monster a free uncontested turn and costs Stamina; Flee is locked below an endurance threshold that is still Ollie's call (Assumption 20 until set). Decision 10a.",
  ['fi-core','fi-open-encounter'], [SPEC+'#10a-flee-is-an-endurance-gamble']),
 node('ch-realitykit','character','Live character in RealityKit','designed','L',
  "RealityKit renders the character in the app from the same geometry, garments and shape keys the bake consumes, so the journey camera is free and the world's weather and light rigs apply for nothing; the device floor is a current-generation iPhone. Decision 13.",
  ['ch-swift-port','ch-texcoords','ch-contract'], [SPEC+'#13-render-live-3d-on-the-phone-keep-the-bake-for-stills']),
 node('qa-vocabulary-scan','quality','The speech rule, enforced','designed','S',
  "The banned-vocabulary scan narrows from muscle groups and modalities to training actions (exercises, loads, rep counts, frequencies, sessions) and widens from fight copy to every display string, the prologue included; skill names and world requirements are allowed. Decision 1.",
  ['qa-fight-suite'], [SPEC+'#1-the-no-instruction-rule-is-split-in-two']),
 # ---- round two ----
 node('pr-cardio-attribution','progression','Cardio attributes to muscle groups','designed','M',
  "An authored modality map: running feeds endurance at 100 per cent and conditioning, calves, quads and hamstrings at 33; cycling quads and glutes; swimming back, shoulders and core; rowing back, hamstrings and core (walking and hiking: endurance 100, calves, quads and glutes 33, Assumption A4). The rate falls to about 20 XP per MyZone point; the ascent token goes. The derived-award route accepts attributed lifting XP from the four cardio sources only. Decision 17.",
  ['pr-cardio','in-scoring-version','pr-derived-awards'], [SPEC+'#17-cardio-attributes-to-muscle-groups-the-rate-drops']),
 node('fi-damage-skills','fights','Damage from the weapon\'s lifting skills','designed','M',
  "Each weapon names the lifting skills it reads (a maul back and shoulders, a bow back and forearms, a blade forearms and triceps, a shield core); max hit is the mean of the worn weapon's skills. The naked hand: Punch reads chest and triceps, Kick quads and glutes (Assumption A6). Decision 18.",
  ['fi-core','it-catalogue'], [SPEC+'#18-damage-comes-from-the-weapons-named-lifting-skills']),
 node('fi-hit-points','fights','Hit points from lifting and body mass','designed','S',
  "hitPoints = base + perLevel × mean(lifting) × (bodyMass / 80 kg)^0.5 (Assumption A7; base 20, perLevel 4, mass clamped 40 to 160 kg); fitness level reads nothing in combat. Understating body mass raises XP and lowers health. Decision 19.",
  ['fi-core','pr-weigh-ins'], [SPEC+'#19-hit-points-come-from-lifting-and-body-mass']),
 node('it-scroll-rules','items','Scrolls never expire','designed','S',
  "No expiry, no perished state, one scroll open at a time, no new scroll while one is live, a container of their own outside the 28-slot bag; sessions_in_window becomes sessions_since_issue. Decision 20.",
  ['it-quests'], [SPEC+'#20-clue-scrolls-never-expire']),
 node('it-movement-table','items','Curated movement table','designed','M',
  "About 200 authored canonical movements; each Hevy template maps to one movement and a variant mark (barbell, dumbbell, machine, Smith); bench press is one slot however performed; custom and unrecognised templates feed attribution and sit outside the log. The strength standards match through the same table. Decision 21.",
  ['it-collection-log-server'], [SPEC+'#21-the-collection-log-is-a-curated-movement-table']),
 node('wd-move-point-economy','world','Move Points are the one currency','designed','L',
  "Coins are deleted. Junk sells for fractional Move Points by rarity (Assumption A8: common 0.25, uncommon 0.5, rare 1.0; gear 2, 4, 8 by tier), buying costs four times selling, the death pile is priced in Move Points, and every figure is a fixed-point Int in thousandths, never a Double. Sales are world state and never replay. Decision 22.",
  ['wd-coins-shop','wd-move-points-projection','fi-death','it-catalogue'], [SPEC+'#22-coins-are-deleted-everything-is-priced-in-move-points']),
 node('sh-watch-live-cardio','shell','Live cardio XP on the Watch','designed','M',
  "During a Watch-recorded cardio workout the Watch shows XP accrued and the distance to the next level, updated on wrist-raise, no haptics, no audio; the figure is provisional and no level-up banner fires from it. The Watch gains a HealthKit read of heart rate and workouts for this alone; both privacy manifests change. Decision 25.",
  ['pr-cardio','sh-watch','pr-cardio-attribution'], [SPEC+'#25-the-watch-shows-live-cardio-xp']),
 node('pl-auth','platform','Authentication and registration','designed','L',
  "Accounts with sign-in, registration and a per-user API credential in place of the deployment-wide read and write keys; SingleOwnerUserResolver becomes a session resolver. Decision 26. Needs its own technical design before its plan.",
  ['pl-user-seams','pl-notification-scoping'], [SPEC+'#26-accounts-friends-see-the-grid-and-are-ranked-on-total-level']),
 node('pl-hevy-per-user','platform','Per-user Hevy credentials and webhook routing','designed','M',
  "Each account holds its own Hevy key and webhook secret; a delivery is routed to its user by the secret it carries; Hevy Pro is required, which sets the addressable population. Decision 26.",
  ['pl-auth','in-webhook'], [SPEC+'#26-accounts-friends-see-the-grid-and-are-ranked-on-total-level']),
 node('sh-friends','shell','Friends see the grid','designed','M',
  "A friend graph (invite, accept, remove) and a read of a friend's total level and fifteen-tile grid, nothing else. Decision 26.",
  ['pl-auth'], [SPEC+'#26-accounts-friends-see-the-grid-and-are-ranked-on-total-level']),
 node('sh-leaderboard','shell','Ranked on total level','designed','S',
  "Leaderboards among friends ranked on total level, which only ever rises. Accepted risk: thirteen of the fifteen inputs are self-reported. Decision 26.",
  ['sh-friends'], [SPEC+'#26-accounts-friends-see-the-grid-and-are-ranked-on-total-level']),
 node('pl-privacy-policy','platform','Privacy policy and distribution','designed','S',
  "A published privacy policy, the App Store Connect labels aligned, log retention audited, and a TestFlight path so a friend can install it; the six blockers the privacy audit lists become work. Decision 26.",
  ['pl-privacy','pl-data-deletion'], ['docs/product/2026-09-02-privacy-manifest-audit.md']),
 node('in-rolling-best-ceiling','ingest','Ten-per-cent ceiling on new bests','blocked','S',
  "A new rolling best may exceed the previous by at most ten per cent per session (a first best is unbounded). Implicated three times: a mistyped weight nobody notices, the leaderboard, the last unguarded lifting input. One line.",
  ['in-xp-engine'], [SPEC+'#consistency-findings-across-both-rounds'],
  blocker="Ollie: adopt the ten-per-cent ceiling on new rolling bests"),
]
for n in NEW:
    assert n['id'] not in by, n['id']
    for d in n['depends']: assert d in by, (n['id'], d)
    last = max(i for i, m in enumerate(t['nodes']) if m['area'] == n['area'])
    t['nodes'].insert(last + 1, n); by[n['id']] = n

def set_node(id, status=None, summary=None, title=None, blocker=None, depends_add=()):
    n = by[id]
    if status: n['status'] = status
    if blocker is None and status and status != 'blocked': n.pop('blocker', None)
    if blocker: n['blocker'] = blocker
    if summary: n['summary'] = summary
    if title: n['title'] = title
    for d in depends_add:
        assert d in by, d
        if d not in n['depends']: n['depends'].append(d)
    n['updated'] = today
# round one unblocks and rewrites
set_node('pr-bonus-events', 'designed', "Bonus weekends at 1.5× (never above 2×), roughly monthly, announced Friday. Every session multiplier (Fresh legs, comeback, muscle memory, weekend, gear) multiplies, uncapped. Decisions 1 and 2.")
set_node('pr-comeback-neglect', 'designed', "The comeback bonus (2× on the first session after seven idle days) and the neglect bonus (a skill more than ten levels below the lifting average earns at the average's P), both permitted by decision 1 and stacking multiplicatively by decision 2. Neglect needs P.", depends_add=['pr-level-multiplier'])
set_node('it-lamps', 'designed', "Lamps in four grades, spent from the bag one at a time; a batch-spend control applies several sequentially under one confirmation; lamps never merge. Decision 3.")
set_node('sh-onboarding', 'designed', "Everyone starts at level 1: capture body mass, connect Hevy, backfill one recent session, run the prologue. Total level leads Home and the widget; fitness level sits on the character and fight screens as a headline that reads nothing; aerobic efficiency lives inside the endurance detail. Decisions 7, 14 and 19.")
set_node('ch-style-anchor', 'designed', "Painterly over 3D-authored geometry (decision 11; AD-010 accepted): produce design/style/character.png through the concept stage; style lives in material and post, never in drawn frames.")
set_node('ch-bake-location', 'designed', "The bake runs on the Mac and ships still frames for the widget, the complication, notifications and share cards; no server bake. The live figure is ch-realitykit. Decision 13.", title='Bake for stills')
set_node('pr-flex-prayer', 'blocked', "Prayer under a credited-minute curve, on device: the first 60 minutes a day at full rate, the next 30 at half, none beyond 90, minutes overlapping a detected sleep interval excluded (Assumption A3: no exclusion when sleep recovery is off). The rate is the one open constant: 136 XP/min by decision 8 pays 1.7× hard intervals per minute after decision 17. Flexibility follows the same shape at a rate not yet set.",
  blocker="Ollie: the prayer rate against cardio (136 by decision 8; 40 to 60 recommended); the flexibility rate")
set_node('pr-aerobic-efficiency', summary="Power or pace per heartbeat as a trend line with HealthKit's VO2 max alongside: measured, never levelled, never decayed, and shown inside the endurance skill detail and nowhere else. Decision 14.")
set_node('ch-renderer', summary="Stills renderer: " + by['ch-renderer']['summary'])
set_node('ch-app-loader', summary="Stills consumer: the atlas loader feeds the widget, the complication and notification frames; journey placement and camp state move to ch-realitykit. Decision 13.")
set_node('in-xp-engine', summary="Set XP = reps × 100 × I^2.5 with rolling e1RM bests (21-day hold, 4 per cent a month decay, floor 15 per cent below peak), primary 100 per cent and secondary 33 per cent attribution, bodyweight loads from body mass. Unknown set types stay visible and score nothing. P is pr-level-multiplier; the strength term is in-strength-term; the ceiling on new bests is in-rolling-best-ceiling; replay is in-projection.")
set_node('in-ledger', summary="The immutable per-set workout trace is the raw stream every projection replays from (in-projection); XP rows are a projection of it, not a ledger of their own. The per-skill ledger and the workout detail reconcile to the set, and the Barbell modifier is applied before the Energy multiplier.")
set_node('wd-shortcuts', summary="A specific level opens a specific route, permanently; the gate may name the skill (Haul · Back 60) since decision 1. Deliberately late: it needs several regions before an unlock feels like anything.")
set_node('fi-bosses', summary="The region's boss at its furthest node, campfires kept far from it, the heaviest move's tell the turn before, the compendium revealing its meaning at killed-n-times. A weakness may name a skill since decision 1.")
set_node('pl-deploy-energy-push', blocker="Sequenced after in-projection, in-scoring-version, in-strength-term and the cardio rate decision (decision 15): one deploy, not two", depends_add=['in-projection','in-scoring-version','in-strength-term'])
set_node('nt-apple-setup', summary=by['nt-apple-setup']['summary'] + " Starts now, independent of the deploy (decision 15).")
# round two rewrites
set_node('pr-cardio', summary="Endurance and conditioning from MyZone bands over heart-rate minutes inside a recorded Health workout only, ambient heart rate never; the kilocalorie path is the fallback for a session without heart-rate data, not a second method; the median-heart-rate split stands. Computed on device. Decision 16.")
set_node('pr-derived-awards', summary="POST /awards/derived accepts an idempotent on-device award (v15): the four cardio and mindfulness sources, and, after pr-cardio-attribution, the lifting skills a cardio modality attributes to; lifting XP from lifting stays server-only. Raw Health data never leaves the phone. Decisions 16 and 17.")
set_node('nt-decay-warnings', summary="One push a week at most during a layoff, counting rather than naming (three skills drop a level in the next few days); tapping it shows which; tile markers and the inbox carry the detail. Decision 23.")
set_node('nt-outcomes', summary="One outcome per workout per scoring: frozen XP, level transitions, versioned copy, the unseen receipt. A correction is a second kind (nt-rollback), never a silent rewrite. Pending Energy is invisible by design. Decisions 4 and 24.")
set_node('nt-live-activities', 'out', "Lifting has no trustworthy start event, so no Live Activity for it. Cardio's live surface is sh-watch-live-cardio (decision 25).")
set_node('wd-coins-shop', summary="Built as a coin economy (GET /shop, sell, buy, daily rotation); superseded by wd-move-point-economy, which deletes coins and prices everything in Move Points. The routes and the rotation survive; the currency does not. Decision 22.")
set_node('wd-shop-ui', depends_add=['wd-move-point-economy'])
set_node('wd-reforge', summary="The shop's one service: reroll a modifier on gear the user already owns, a Move Point sink if it is wanted at all (decision 22). Waits on gear having modifiers to reroll.")
set_node('it-catalogue', summary=by['it-catalogue']['summary'] + " Coins leave the catalogue under decision 22.")
set_node('fi-death', summary=by['fi-death']['summary'] + " The pile is priced in Move Points under decision 22.")
set_node('pr-strength-standards', summary=by['pr-strength-standards']['summary'] + " Matching moves to the movement table (it-movement-table).")
set_node('pl-accounts', 'designed', "A second user sees a friend's total level and skill grid, ranked among friends on total level. The resolver is the data seam; authentication, per-user Hevy keys, webhook routing, push tokens per user, deletion and a privacy policy are the work: pl-auth, pl-hevy-per-user, sh-friends, sh-leaderboard, pl-privacy-policy, pl-data-deletion. Decision 26.", title='Accounts', depends_add=['pl-auth','pl-hevy-per-user'])
set_node('pl-data-deletion', summary="A user-facing export and deletion path for the ledger, the privacy audit's blocker; on the road since decision 26 put a second person on the server.")
# the third tier and its gate
gate3 = dict(id='go-friends', area='goal', title='A friend installs it', status='open', size='L', gate=True, tier=3,
  summary="An account, a Hevy key of their own, their grid on your phone and yours on theirs, ranked on total level; a privacy policy and a deletion path; TestFlight. Decision 26 (Assumption A9: this is part of production-ready).",
  depends=['pl-accounts','pl-auth','pl-hevy-per-user','sh-friends','sh-leaderboard','pl-privacy-policy','pl-data-deletion'],
  evidence=[], updated=today)
for d in gate3['depends']: assert d in by, d
i = next(i for i, m in enumerate(t['nodes']) if m['id'] == 'go-living-world')
t['nodes'].insert(i + 1, gate3); by[gate3['id']] = gate3
t['tiers']['3'] = {'name': 'Friends', 'gates': ['go-friends']}
def gate(gid, deps, summary=None):
    g = by[gid]
    for x in deps:
        assert x in by, x
        if x not in g['depends']: g['depends'].append(x)
    if summary: g['summary'] = summary
    g['updated'] = today
gate('go-progression', ['in-projection','in-scoring-version','in-strength-term','nt-rollback','pr-cardio-attribution'])
gate('go-game-loop', ['fi-open-encounter','fi-flee','fi-damage-skills','fi-hit-points','wd-move-points-projection','wd-region-tiers','wd-move-point-economy'])
gate('go-living-world', ['ch-realitykit','wd-region-tiers'])
gate('go-companions', ['sh-prologue','in-backfill','sh-watch-live-cardio'])
gate('go-collections', ['it-drop-reroll','it-scroll-rules','it-movement-table'])
gate('go-server-current', ['in-projection','in-scoring-version'])
gate('go-prod-ready', ['go-friends'], "All nine gates read true.")
json.dump(t, open(P,'w'), ensure_ascii=False, indent=2); open(P,'a').write('\n')
print('nodes', len(t['nodes']))
EOF
```

- [ ] **Step 2: Build and validate**

Run: `python3 tools/roadmap/build_tech_tree.py && python3 tools/roadmap/build_tech_tree.py --check`
Expected: the node count and `built pages are current`. The script refuses unknown ids, cycles, a blocked node without a blocker and a designed node without evidence; every new node above carries evidence.

- [ ] **Step 3: Verify the gates reach everything and the blocked list is the intended one**

```python
python3 - <<'EOF'
import json
t = json.load(open('docs/roadmap/tech-tree.json')); nodes = {n['id']: n for n in t['nodes']}
def closure(nid, seen=None):
    seen = seen if seen is not None else set()
    for d in nodes[nid]['depends']:
        if d not in seen: seen.add(d); closure(d, seen)
    return seen
up = closure('go-prod-ready')
print('off every road:', [n['id'] for n in t['nodes'] if n['id'] not in up and n['area']!='goal' and n['status']!='out'])
print('blocked:', [(n['id'], n['blocker']) for n in t['nodes'] if n['status']=='blocked'])
print('gates:', [(n['id'], n['tier']) for n in t['nodes'] if n['area']=='goal'])
EOF
```
Expected: off-every-road is the QA process nodes only; blocked is `nt-apple-setup`, `pl-physical-devices`, `pl-deploy-energy-push`, `pr-flex-prayer`, `in-rolling-best-ceiling`, `it-charged-items`, `wd-campfire-services`, `wd-region-lifecycle`, `wd-reforge`, `qa-branch-protection`; nine gates across three tiers.

- [ ] **Step 4: Update the three places that count gates, then commit, push the roadmap to master, republish the preview**

`tools/roadmap/build_tech_tree.py` (the meta description "eight gates"), `docs/roadmap/tech-tree.template.html` ("every area feeds eight gates"), `docs/roadmap/README.md` ("the eight gates") become nine. Rebuild after the template edit.

```bash
git add docs/roadmap tools/roadmap && git commit -m "Roadmap: both grill rounds on the tree" \
  -m "Twenty-six new nodes, a third tier with the friends gate, six blockers closed, two opened (prayer rate, rolling-best ceiling), gates widened." \
  -m "Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
bash tools/roadmap/push_roadmap_to_master.sh "grill rounds one and two: 26 nodes, tier 3"
```
Then publish `docs/roadmap/tech-tree.html` to the artifact at `meta.artifactUrl` with the Artifact tool.

---

### Task 2: Correct the documents

Claim a node before the first edit. Each bullet names the file, the passage, and the replacement. Quoted passages are verbatim from master at `ed9bca5`; find each with `grep -n` and assert the match is unique before replacing.

**Files:**
- Modify: `ironroad-app-spec.md`, `README.md`, `HANDOVER.md`, `docs/product/2026-09-06-ironroad-pitch.md`, `docs/product/2026-09-03-fights-monsters-and-loot.md`, `docs/product/2026-09-02-world-map-and-journey-progression.md`, `docs/product/2026-09-02-energy-and-sleep-recovery.md`, `docs/product/2026-09-02-privacy-manifest-audit.md`, `docs/character/character-contract.md`, `docs/art/decision-log.md`, `docs/roadmap/production-schematic.md`, `docs/lessons-learned.md`

- [ ] **Step 1: `ironroad-app-spec.md`**

1. The opening paragraph "**Serves one person today.** There are no accounts, no authentication and no sharing, and none are planned as a feature. But the possibility of friends trying it is now real enough …" becomes "**Serves one person today, and friends are decided (decision 26).** A second user sees a friend's total level and skill grid and is ranked among friends on total level. Rows, stores and routes are already scoped by a user identity; authentication, per-user Hevy keys, webhook routing, push tokens per user, deletion and a privacy policy are the work that remains, and Hevy Pro is required of every user."
2. The precedence table under *Related documents and precedence*: add a first row: "| `docs/product/2026-09-06-grill-session-decisions.md` | Twenty-six decisions from the two 6 September grill sessions. **Binding**; wins over every passage below it names as superseded, until that passage is corrected. |"
3. *Data sources* table, the HealthKit row's "Gives you" cell gains "recorded workouts only: heart-rate minutes inside a workout count, ambient heart rate never (decision 16)".
4. "Only Hevy's standard exercise templates are used, so muscle group attribution comes entirely from their data. No hand-maintained mapping table." becomes "Only Hevy's standard exercise templates are used for lifting, so lifting attribution comes entirely from their data. One authored table exists: the cardio modality map (decision 17), about ten modalities, each naming the skills a recorded workout feeds."
5. *The fifteen skills*, the Cardio paragraph: after "Walks and hikes are endurance by definition regardless of what their heart rate does." add "A cardio session also feeds muscle groups, like lifting does: running feeds endurance at 100 per cent and conditioning, calves, quads and hamstrings at 33; cycling quads and glutes; swimming back, shoulders and core; rowing back, hamstrings and core; walking and hiking endurance and calves, quads and glutes (decision 17; the walking row is an assumption)."
6. Both occurrences of the set-XP block become
   ```
   P     = 1 + 4 × (skillLevel / 99)²
   S     = (e1RM / bodyMass)^0.5
   setXP = reps × 100 × I^2.5 × P × S
   ```
   and after the first block add: "`S` is the absolute-strength term (decision 6): a lifter at twice bodyweight earns 2.6× a beginner at a third of bodyweight for the same set, and getting stronger finally earns something. Body mass is the reading nearest the workout's date, the configured value as fallback; a later weigh-in re-scores the sessions that used a stale figure. The square root keeps a hard cut worth about 2.7 per cent, which is noise."
7. Both sentences "`P` is evaluated at ingest against the level at that moment and written once, so XP remains appended and never recomputed." become "`P` is evaluated against the level at that moment, under the scoring version stamped on the workout; a replay reproduces it exactly (see *Architecture*)."
8. *Cardio XP*: "Multiply the raw MEP total by 60 to land cardio on the same scale as lifting (a hard 45-minute session ≈ 8–10k XP, comparable to a heavy leg day)." becomes "Multiply the raw MEP total by about 20 (decision 17; the constant is calibration) so that a session's total value, spread across the skills the modality feeds, stays comparable to a lifting session rather than beating it per skill." The *AFK path* subsection: "So score every cardio session both ways and take the higher:" becomes "The kilocalorie path is the fallback for a session that arrives without heart-rate data, never a second method (decision 16): with heart rate present it cannot win." The example table is deleted and replaced by one sentence: "Worked figures are recomputed in `CardioXPTests` under the new rate; the document no longer carries a table that a constant can stale." "Hikes with elevation also feed legs. Route 2% of the session XP to quads and 2% to calves per 100 m of ascent, capped at 30% total, taken as a bonus rather than deducted from endurance." is deleted; legs are fed by the modality map.
9. The Prayer paragraph becomes "**Prayer** is paid per credited minute under a curve: the first 60 minutes each day at full rate, the next 30 at half, nothing beyond 90, a ceiling of 75 credited minutes; minutes overlapping a detected sleep interval are not credited, computed on device (decision 8). The rate is open: decision 8 set 136 XP/min to reach level 66 in a year at ten minutes a day, and decision 17's cardio rate makes that 1.7× hard intervals per minute; 40 to 60 is recommended and lands level 55 to 60 at ten minutes a day. Flexibility follows the same shape at a rate not yet set."
10. *Weigh-ins*: "Body mass stays out of XP entirely. It's an input to two derived numbers and nothing else." becomes "Body mass is an input to lifting XP through the strength term (decision 6), to hit points (decision 19), to fitness level and to the strength standards. Understating it raises XP and lowers health, so neither can be optimised alone. A weigh-in that changes it re-scores the sessions that used a stale figure. The act of measuring is rewarded; the number never is."
11. *Notifications*: "- Rate limit hard — at most one warning per skill per week. A two-week holiday should not generate thirty notifications, because the fix for that is turning notifications off permanently." becomes "- At most one decay push a week, counting rather than naming: *three skills drop a level in the next few days*; tapping it shows which; tile markers and the inbox carry the detail (decision 23). A correction after a replay is a second kind: one push per correction event naming the cause, never one per skill (decision 24)."
12. *Collection log*: "Hevy's exercise template library is the item table. Every distinct template is a slot; logging it once fills it." becomes "A curated table of about 200 canonical movements is the item table (decision 21). Bench press is one slot however it was performed; barbell, dumbbell, machine and Smith are marks inside it. Custom and unrecognised templates feed attribution and sit outside the log. Hevy's library is 451 built-in templates on the owner's account, of which most are variants."
13. *Drops → What drops*, the Clue scroll entry: "A generated micro-challenge with a 7-day expiry — …" becomes "A generated micro-challenge with no clock (decision 20) — … Reward is cosmetic. One scroll is open at a time, and no new scroll drops while one is live."
14. *Freedom to combine*: "A lamp that expires can't be saved for the right moment. Clue scrolls keep their expiry, since they're a challenge rather than a resource." becomes "A lamp that expires can't be saved for the right moment. Clue scrolls have no expiry either (decision 20): a calendar deadline manufactured failures in the weeks the design promises to be silent." "**Open:** whether multipliers stack …" becomes the decision-2 text: "**Decided (decision 2):** multipliers stack multiplicatively, uncapped. Bonus weekends are 1.5× and may never exceed 2×; the one live combination, comeback against a weekend at 3.3×, is shipped deliberately because the only exploit it creates is taking a rest week."
15. *Bag*: "**Open:** how lamps stack …" becomes "**Decided (decision 3):** lamps never merge. A stack is distinct lamps applied one at a time; a batch-spend control applies several sequentially under one confirmation."
16. *Quests tab*: "Each shows its condition, days remaining, and partial progress where the condition is countable … Expired scrolls perish and are shown as perished rather than disappearing. You see what you missed." becomes "The one open scroll shows its condition and countable progress; scrolls live in their own container, never in the bag; there is no expiry and no perished state (decision 20). Completion is detected automatically from a qualifying workout and pushes like a level-up; the reward arrives as a casket you open."
17. *Screens*, after the Skill grid paragraph: "**Headline placement (decisions 14 and 19).** Total level leads the Home card and the widget, and only ever rises. Fitness level appears on the character and fight screens as a headline that no mechanic reads. Aerobic efficiency lives inside the endurance skill detail and nowhere else." *Watch complication* gains: "During a Watch-recorded cardio workout the Watch shows XP accrued and the distance to the next level, updated on wrist-raise, provisional, silent (decision 25)."
18. *Architecture*: replace the "**XP is appended, never recomputed.**" paragraph and the "**No coaching.**" paragraph with its blockquote as round one specified: the projection paragraph, the versioning paragraph, the speech rule and the withdrawn economy rule (text in the previous revision of this plan, unchanged, reproduced here): "**XP is a projection of the raw workout stream (decision 4).** The immutable per-set trace is the only authoritative state. XP, levels, peaks, the decay log, the muscle-memory ledger, fitness level and the Move Point balance are deterministic projections replayed from it. Correct a workout in Hevy and the projection replays; levels may roll back, with a correction notification. What never replays is the world: visited nodes, resolved fights, gathers, purchases, sales, opened drops, pets won, region progress. Unopened drops re-roll at the corrected size. The promise that survives: nothing is ever taken from training that actually happened. **Every workout is stamped with its scoring version (decision 5).** Replay uses the stamped version, so tuning a constant touches only later sessions; re-scoring history is a named, announced one-off. **The speech rule (decision 1).** No surface names a training action: no exercise, no load, no rep count, no frequency, no session, enforced by the vocabulary scan over every display string, the prologue included. **The economy rule is withdrawn (decision 1).** The app may shape training. The world may state requirements about itself; a requirement is a fact about the world, a prescription is a fact about your programme, and only the second is banned. The four designs the world-map document rejected on the old test are permitted again."
19. "**HealthKit XP is computed on-device** … Cardio, flexibility and prayer catch up when the app or a background task runs." gains "Cardio-attributed lifting XP (decision 17) takes the same route; it is the only lifting XP that does not come from Hevy."

- [ ] **Step 2: `README.md`**

1. Intro commitments sentence: "training is the only way to earn; the app never issues an instruction; … nothing is ever taken from a workout performed; …" becomes "training is the only way to earn; no screen ever names a training action; rest is designed in, not punished; the formulas follow physiology; nothing is ever taken from training that actually happened; nothing interlocks, so hoarding and combining are yours; and delight is unannounced."
2. "Today it serves one person: no accounts, no sharing, not shipping to the App Store. Rows, stores and routes are already scoped by a user id, so adding accounts later changes one resolver rather than the persistence layer." becomes "Today it serves one person. Friends are decided (decision 26): a second user will see a friend's grid and be ranked on total level, which needs accounts, per-user Hevy keys, a privacy policy, a deletion path and a TestFlight build; rows, stores and routes are already scoped by a user id."
3. *Settled*: the "XP is appended, never recomputed" and "No coaching" bullets become the two texts from the previous revision: "- **XP is a projection of the raw workout stream.** Every workout carries the scoring version that scored it; a correction in Hevy replays the projection under the stamped versions, so a constant tuned today touches only later sessions. Levels may roll back after a correction, with a notification naming the cause. Nothing is ever taken from training that actually happened." and "- **The speech rule.** No screen names a training action: no exercise, load, rep count, frequency or session. The world may state requirements about itself; the user draws the inference."
4. *Open*: items 1 to 4 become "Closed on 2026-09-06 by `docs/product/2026-09-06-grill-session-decisions.md`: multiplier stacking (multiplicative, uncapped, weekends 1.5× and never above 2×), lamp stacking (never merge), endurance-versus-conditioning (unchanged), onboarding (level 1, one backfilled session, a prologue; total level leads Home and the widget, fitness level a headline on the character and fight screens, aerobic efficiency inside the endurance detail). Still open: the prayer rate against cardio; the ten-per-cent ceiling on new bests; the endurance level at which Flee unlocks; the flexibility rate; the exact weekend figure under 2×; reforging as a Move Point sink."
5. *Architecture decisions taken here*: "The dominant maintenance risk is that XP is append-only: any drift … cannot be corrected afterwards." becomes "The dominant maintenance risk is that XP is a projection replayed on the server and read on two devices: two implementations of the level curve or the decay maths would disagree the moment one changed."
6. "`cardio` is deliberately unmapped too — endurance and conditioning are HealthKit's alone, and a cardio-tagged lift must not create lifting-sourced cardio XP." gains "The converse is now true by decision 17: a recorded cardio workout feeds the muscle groups its modality names, and that XP arrives as a derived award."
7. *Derived awards*: "a lifting skill is never accepted, since lifting XP is server-side only." becomes "a lifting skill is accepted only from the four cardio sources under the modality map (decision 17); lifting XP from lifting is server-side only."
8. *Coins and the shop*: prepend "**Superseded by decision 22.** Coins are deleted; everything is priced in Move Points in fixed-point thousandths; junk sells for fractional points by rarity; buying still costs four times selling; the death pile is priced in Move Points. The routes and the daily rotation survive. What follows describes the coin economy as built and still on master." 
9. *Clue scrolls*: "a generated micro-challenge with a seven-day expiry" becomes "a generated micro-challenge with no expiry (decision 20; the seven-day clock and the perished state below are as built and are being removed)"; add after the paragraph: "Under decision 20 one scroll is open at a time, no new scroll drops while one is live, and scrolls live in their own container."
10. *Collection log* (the `GET /collection-log` paragraph): prepend "**Superseded by decision 21.** The item table becomes a curated table of about 200 canonical movements with variant marks; what follows describes the per-template log as built."
11. "Live Activities and widgets — intentionally unimplemented" wherever it appears becomes "Live Activities for lifting — intentionally unimplemented; the Watch shows live cardio XP during a Watch-recorded workout (decision 25)".

- [ ] **Step 3: `HANDOVER.md`**

1. *Settled — do not relitigate*: replace the "XP is appended" and "No coaching" bullets with the README texts above.
2. *Still open — flag these, don't pick*: replace items 1 to 5 with the README *Open* text above.
3. *Multi-user seams*: "**Accounts themselves are an explicit non-goal.** … need a product design document that does not exist." becomes "**Accounts are decided (decision 26) and need a technical design.** Friends see the grid and are ranked on total level. Authentication, per-user Hevy keys, webhook routing by secret, push tokens per user, deletion and a privacy policy are the nodes `pl-auth`, `pl-hevy-per-user`, `sh-friends`, `sh-leaderboard`, `pl-privacy-policy`, `pl-data-deletion`. The resolver stays the only place that decides identity."
4. *Fights → Two words*: add "Flee is an endurance gamble against the species' pursuit rating with a free enemy turn on failure and a Stamina cost (decision 10a); a fight is a server-side encounter that stays open until a win, a death or a Flee, one at a time (decision 10); damage reads the weapon's named lifting skills and hit points read lifting and body mass (decisions 18 and 19). All unbuilt: `fi-flee`, `fi-open-encounter`, `fi-damage-skills`, `fi-hit-points`."
5. *Items → Clue scrolls*: add "Decision 20 removes the expiry, the perished state and the three-scroll cap: one open at a time, in its own container; `it-scroll-rules`."
6. *Coins and the shop*: prepend "Superseded by decision 22 (`wd-move-point-economy`): coins go, Move Points in thousandths are the currency, the pile is priced in them."
7. Add a section after *Multi-user seams*: "## The grill decisions (2026-09-06)" with the one-line summary of all twenty-six and the pointer to this plan, as the previous revision specified, extended: "cardio reads recorded workouts only and attributes to muscle groups at about 20 XP a point; damage comes from the weapon's lifting skills and hit points from lifting and body mass; scrolls never expire; the collection log is a curated movement table; coins are deleted and Move Points are the currency; decay warnings are a weekly digest; corrections are a second notification; the Watch shows live cardio XP; friends see the grid and are ranked on total level."

- [ ] **Step 4: `docs/product/2026-09-06-ironroad-pitch.md`**

1. Commitment 2 and Commitment 5 as the previous revision specified (speech rule; nothing taken from training that actually happened; the world never unplayed).
2. §0 *Users*: "One. The owner. No accounts, no sharing, not on the App Store." becomes "One. The owner. Friends are decided: a second user sees a friend's grid and is ranked on total level, which needs accounts and a TestFlight build; every table is already scoped by a user id." The machine cell gains "(the server; the app targets a current-generation iPhone)".
3. §5.1 "Cardio, flexibility and prayer formulas exist in the shared core …" gains "Cardio reads recorded workouts only and attributes to muscle groups by an authored modality map at about 20 XP a point (decisions 16, 17)."
4. §5.3: the clue scrolls bullet's "with a seven-day expiry" becomes "with no expiry, one open at a time, in its own container (decision 20)"; the collection log bullet's "Hevy's exercise library is the item table; every template is a slot" becomes "a curated table of about 200 canonical movements is the item table, with variant marks (decision 21)".
5. §5.4: "Coins come only from selling loot; buying costs four times selling." becomes "Coins are gone (decision 22): Move Points are the one currency, junk sells for fractional points, buying costs four times selling, and the death pile is priced in points. Leg cost rises by region tier; each boss defeated opens the next terrain, and the current region never runs dry (decision 9)."
6. §5.5: "Hit points come from your fitness level, Stamina from your cardio levels, Chi from prayer." (in §4) and the §5.5 statistics sentence become "Damage comes from the weapon's named lifting skills, hit points from lifting and body mass, Stamina and Flee from cardio, Chi from prayer (decisions 18, 19, 10a)."
7. §5.7: "at most one per skill per week" (in §4's fortnight paragraph) becomes "at most one digest a week, counting the skills at risk (decision 23)"; §5.7 gains "A correction after a replay is a second kind of notification, one per event, naming the cause (decision 24)."
8. §8.5: the four reversed rows and the body-mass row are replaced by the one paragraph the previous revision specified; the "Live Activities and active-workout tracking" row gains "Reversed for cardio on the Watch (decision 25); lifting has no start event and stays out."
9. §9 *Who it is for* gains "Friends are decided (decision 26): the grid and a total-level board among friends, on Hevy Pro accounts."
10. §10: the "refuse to coach" sentence as the previous revision specified; the "You have one user" answer gains "Accounts and a friends board are now decided; the technical design for authentication and per-user Hevy keys is the next document."
11. Appendix A: `setXP` gains `× (e1RM / bodyMass)^0.5`; the Cardio line becomes "Cardio = MEP × ~20, recorded workouts only, attributed by modality; kcal path as fallback (decisions 16, 17)"; add "Prayer = credited minutes (60 full, 30 half, none past 90; sleep-overlap excluded) × rate (open: 136 by decision 8; 40 to 60 recommended)"; add "hitPoints = base + perLevel × mean(lifting) × (bodyMass / 80)^0.5 (Assumption A7)"; add "P(escape) = clamp(0.15, 0.90, 0.5 + (endurance − pursuit) × 0.01)".
12. Appendix B: replace the table with "All nine closed on 6 September 2026 by `docs/product/2026-09-06-grill-session-decisions.md`." followed by that document's round-two *Still open* list and the plan's assumption table ids.

- [ ] **Step 5: product designs, contracts, audit, schematic, lessons**

1. `docs/product/2026-09-03-fights-monsters-and-loot.md`: prepend an amendment block: "> **Amended 2026-09-06 (grill decisions 10, 10a, 18, 19).** Encounters are server-side objects open until resolved; only one may be open; re-entering resumes the same seed. Run becomes Flee, an endurance gamble against a per-species pursuit rating with a free enemy turn on failure and a Stamina cost. Damage reads the weapon's named lifting skills; hit points read lifting and body mass; fitness level reads nothing. The *Run* and *statistics* sections below stand only until `fi-flee`, `fi-damage-skills` and `fi-hit-points` land."
2. `docs/product/2026-09-02-world-map-and-journey-progression.md`: prepend: "> **Amended 2026-09-06 (grill decisions 1, 4, 9, 22).** The four designs this document rejected as prescription are permitted again; the economy rule they failed was withdrawn. Move Points are a projection and may go negative after a correction. Regions are tiered behind bosses with a per-tier leg cost, and the current region never runs dry. Coins are deleted: Move Points in fixed-point thousandths are the one currency, junk sells for fractional points by rarity, buying costs four times selling, and the death pile is priced in points. *Coins and the shop* below describes what was built and is being replaced."
3. `docs/product/2026-09-02-energy-and-sleep-recovery.md`: wherever it states that the Watch has no HealthKit capability, add "(until decision 25, which gives the Watch a read of heart rate and workouts during a Watch-recorded cardio workout, and nothing else)".
4. `docs/product/2026-09-02-privacy-manifest-audit.md`: add a dated note: the Watch manifest gains Health (heart rate, workouts) as linked to the user for app functionality under decision 25; the six release blockers are live work under decision 26 (`pl-privacy-policy`, `pl-data-deletion`).
5. `docs/character/character-contract.md` §13: append §13.24 as the previous revision specified (painterly; live RealityKit; §13.2's rejection withdrawn; the bake keeps every still).
6. `docs/art/decision-log.md`: AD-010 accepted, USER, "C painterly", 2026-09-06; AD-011 USER accepted: live RealityKit render on the phone, bake for stills.
7. `docs/roadmap/production-schematic.md`: §1 gains a Tier 3 row "A friend installs it" and "eight gates, in two tiers" becomes "nine gates, in three tiers"; §5's table becomes: prayer rate against cardio → PR flexibility and prayer; the ten-per-cent ceiling → IN rolling-best ceiling; Flee unlock level → FI flee (20 until set); flexibility rate → PR; weekend figure under 2× → PR bonus events (1.5×); A1 to A9 as listed in this plan → their nodes; reforging as a Move Point sink → WD reforge. §6 gains a dated paragraph naming both rounds and this plan.
8. `docs/lessons-learned.md`: append two entries. "## The economy rule failed its own formula (2026-09-06)" as the previous revision specified. "## Two calibrations, each right alone (2026-09-06)\n\nRound one set prayer at 136 XP a minute to honour the spec's level-66 target. Round two cut cardio to about 20 XP a point so a walk stopped beating a leg day per skill. Each was argued from its own section and both were right there; together, sitting still paid 1.7× hard intervals per minute. The lesson is that a rate is only ever set relative to the other rates, so a calibration change must be checked against the per-minute table of every source before it is decided, not after."

- [ ] **Step 6: Commit, release, pull request**

```bash
git add ironroad-app-spec.md README.md HANDOVER.md docs
git commit -m "Docs: both grill rounds corrected in one pass" \
  -m "Spec, README, HANDOVER, pitch, three product designs, the privacy audit, the character contract, the decision log, the schematic and lessons-learned no longer contradict docs/product/2026-09-06-grill-session-decisions.md." \
  -m "Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
```
Release the claimed node to merged with the edited files as evidence, open the pull request, merge it, run `push_roadmap_to_master.sh`.

---

### Task 3: Commission the sub-plans

Fourteen plans, each written with `superpowers:writing-plans` from the decisions document and the brief below, each executed subagent-driven (Fable plans, Sonnet implements, Opus reviews against the plan). Waves follow decision 15. A plan is not finished until it names its QA affordance and its assumptions.

**Wave 0, now, no code:** Ollie starts the Apple developer setup (`nt-apple-setup`). Ollie decides the prayer rate (C1) and the rolling-best ceiling. Tasks 1 and 2 of this plan land.

**Wave 1, this week:** `qa-python-toolchain` (the character, world and art suites under a local gate). The avatar line is on master since PR #28; the fights line's remaining branch is superseded and is pruned.

**Wave 2, before any deploy:** S1 to S5.

**Wave 3:** `pl-deploy-energy-push` once, then `nt-closed-app-proof`.

**Wave 4, the game:** G1 to G8 and N1, in any order that respects `depends`.

**Wave 5, friends:** F1 after its technical design.

#### Plan S1: `2026-09-07-scoring-version-and-projection.md`

Nodes: `in-scoring-version`, `in-projection`, `nt-rollback`, `wd-move-points-projection`, `it-drop-reroll`, and `in-rolling-best-ceiling` if adopted. Size L.

Design points:
- `ScoringVersion` registry in `IronroadCore`: an enum of versions, each naming its `LiftingXP.Constants`, `MuscleGroupAttribution.Constants`, `CardioXP.Constants`, `MuscleMemory.Rules`, `SkillDecay` table and, once S2 lands, the strength term. `v1` is today's formula; S2 adds `v2`; G3 adds `v3`.
- Migration `v23-scoring-version`: `workout_log.scoring_version TEXT NOT NULL DEFAULT 'v1'`; a `projection_run` table (`id`, `started_at`, `finished_at`, `reason`, `from_workout_id`, `workouts_replayed`, `levels_changed_json`). No `ALTER TABLE … ADD COLUMN … CHECK`.
- The projection: a pure function in `IronroadCore`, `Projection.replay(stream: [ScoredWorkoutInput], versions: ScoringVersion.Registry) -> ProjectionState`, producing per-skill XP events, peaks, decay events, muscle-memory events, fitness level and the Move Point award list; deterministic and path-independent. The persistence layer materialises `ProjectionState` into `xp_event`, `skill_decay_event`, `muscle_memory_event` in one transaction, replacing rows from the first changed workout onward, never touching rows before it. Derived awards are part of the stream (they carry XP, a source and a date) and contribute Move Points at base XP over 1,000, which closes the pitch's "cardio contributes nothing" gap.
- Trigger: a recorded `edited` or `deleted` revision from `WorkoutReconciliationService` starts a replay from that workout's date; a body-mass reading dated before scored workouts (S2) does the same with reason `weigh_in`. Manual trigger: none in production; the QA server gets `POST /dev/projection/replay {fromWorkoutID}`.
- What never replays, pinned by tests: `journey_spend`, `journey_node_event`, `journey_gather`, `fight`, `bag_item`, `pile_item`, `shop_transaction`, `session_drop` rows with `opened_at`, `skill_pet`, `region_progress`.
- Unopened `session_drop` rows re-roll under the same `SeededStream` name at the corrected `baseWorkoutXP`; a win that becomes a loss is deleted, a loss that becomes a win inserted; opened rows untouched.
- Move Points: awards come from the projection; the balance may go negative; `POST /journey/spend` answers `409 insufficient_balance` while negative; `GET /journey` reports the negative figure.
- Correction notification (decision 24): when a replay changes any level, write one `game_event` of kind `correction`, content version 2, carrying the cause (`hevy_edit`, `hevy_delete`, `weigh_in`, `rescore`), the workout it names, and every skill that moved with old and new levels; one push per registration via the outbox; copy in the form "You changed Monday's bench press; Chest is 58." The iPhone stone banner for any outcome shows the largest level-up and counts the rest.
- Energy is an input, not a projection: the terminal Energy tier on each workout is a fact.
- If adopted: `LiftingXP.Constants.newBestCeiling = 1.10`; a set whose e1RM exceeds the rolling best by more than the ceiling records the best at the ceiling and scores the set at `I = 1.0`; a first best is unbounded.

Tests to name: `ScoringVersionTests.everyVersionResolvesConstants`; `ProjectionTests.replayIsDeterministic`; `ProjectionTests.replayIsPathIndependent`; `ProjectionTests.mistypedWeightCorrected` (after correcting 300 kg to 100 kg, `I` for the later sets returns to 0.679); `ProjectionTests.stampedVersionWins`; `ProjectionTests.derivedAwardsBankMovePoints`; `SQLiteProjectionTests.worldStateNeverReplays` (one assertion per table); `SQLiteProjectionTests.unopenedDropsReroll`; `SQLiteProjectionTests.openedDropsNever`; `JourneyTests.balanceMayGoNegative`; `JourneyRouteTests.spendRefusedWhileNegative`; `CorrectionOutcomeTests.onePushPerEventNamingTheCause`; `OutcomeBannerTests.largestLevelUpShownRestCounted`; `ProductionRouterDevRoutesTests.projectionReplayIs404InProduction`; if adopted, `LiftingXPTests.newBestCeilingHoldsAtTenPercent`.

QA affordance: `ironroad-qa projection replay --from <workout>`; `ironroad-qa send --edit <fixture> --set <n> --weight <kg>` to replay a captured session with one set altered.

Assumptions: the cause enum; content version 2's copy; a no-change replay still writes a `projection_run` row.

#### Plan S2: `2026-09-07-strength-term-and-body-mass.md`

Nodes: `pr-weigh-ins`, `in-strength-term`. Size M. Depends on S1.

Design points: `body_mass_reading` table (`v24-body-mass`: `user_id`, `measured_at`, `kilograms`, `source` in `configured|healthkit|manual`); `POST /body-mass` shaped like derived awards, idempotent on a client id; `bodyMassKilograms(for:at:)` becomes the nearest reading before `at`, else the configured value; `workout_log.body_mass_kg` snapshot; `ScoringVersion.v2` adds `strengthExponent = 0.5` and `S = (e1RM / bodyMass)^exponent` per set; bodyweight exercises fold body mass into the load so `S ≥ 1.0` for them, shown in a calibration table and flagged (A2); a new reading dated before scored workouts triggers S1's replay with reason `weigh_in`; strength standards read the readings table with the configured fallback; hit points (G1) read the latest reading.

Tests to name: `StrengthTermTests.twiceBodyweightEarns2_6xThirdBodyweight`; `StrengthTermTests.cutBuysNoise`; `StrengthTermTests.firstSessionLandsNearLevel12`; `StrengthTermTests.v1WorkoutsUnchanged`; `SQLiteBodyMassTests.nearestReadingBeforeWorkout`; `SQLiteBodyMassTests.weighInReplaysStaleSessions`; `BodyMassRouteTests.idempotentOnClientID`.

QA affordance: `ironroad-qa weigh-in <kg> --at <date>`.

#### Plan S3: `2026-09-07-prayer-credited-minutes.md`

Node: `pr-flex-prayer` (the prayer half). Size M. **Blocked on C1**; written now, executed when the rate is set.

Design points: `CardioXP.Constants.prayerXPPerMinute` (the open constant), `prayerFullRateMinutes = 60`, `prayerHalfRateMinutes = 30`; a pure `PrayerCredit.credited(minutes:sleep:day:)` that unions mindful intervals, subtracts sleep overlap, applies the curve per local day; sleep intervals from the anchored `sleepAnalysis` query only when sleep recovery is enabled (A3); one derived award per local day.

Tests to name: `PrayerCreditTests.ninetyMinutesCredits75`; `PrayerCreditTests.sleepOverlapExcluded`; `PrayerCreditTests.dayBoundaryIsLocal`; `PrayerCreditTests.tenMinutesADayLandsTheDecidedLevel` (the expected level is derived from the constant, not pinned); the existing test pinning level 57 at 60 XP/min is deleted with the constant it pinned.

QA affordance: a Simulator Health fixture of mindful minutes with an overlapping sleep interval.

#### Plan S4: `2026-09-07-vocabulary-scan.md`

Node: `qa-vocabulary-scan`. Size S.

Design points: `FightCopyPolicy` generalises to `DisplayCopyPolicy` in `Apps/Shared/Orchestration`; the banned list becomes training actions (exercise names from the cached Hevy library at build time, load words `kg`, `lb`, `plate`, rep and set counts as patterns, frequency words `daily`, `weekly`, `every day`, `session`, `workout`, `rest day`); muscle groups, skill names and modality words leave the list; every shipped string table (fight copy, outcome content, correction copy, digest copy, prologue, gate copy, Watch live copy) passes through it in one enumerating test; W-COPY-01 in the world contract narrows to match. FLEE stays FLEE by Ollie's choice.

Tests to name: `DisplayCopyPolicyTests.allowsSkillNamesAndRequirements`; `DisplayCopyPolicyTests.refusesTrainingActions`; `DisplayCopyPolicyTests.everyShippedStringPasses`.

#### Plan S5: `2026-09-07-cardio-on-device.md`

Nodes: `pr-cardio`, `pr-cardio-attribution`, `pr-derived-awards` (the widening). Size L. Depends on S1 (versions) and S4 (copy).

Design points:
- Recorded workouts only (decision 16): heart-rate samples are read through `HKWorkout` predicates, never an unscoped query; a session without heart-rate data scores on the kilocalorie path as fallback; the `max(…)` is removed and `CardioXPTests` re-derives the worked figures under `mepScale = 20` (**Assumption**: 20 is "roughly 20"; the constant is calibration).
- `CardioModalityMap` in `IronroadCore`: `HKWorkoutActivityType` → `[Skill: share]`, with running, cycling, swimming, rowing per decision 17 and walking and hiking per A4; every unlisted activity feeds endurance or conditioning only. The ascent constants are deleted.
- The derived-award route accepts lifting skills when `source` is one of the four cardio sources and the skill is in the modality map's range for that source; any other lifting award is refused as today. The award carries the modality so the Adventure Log can say "Run · Calves +410".
- Cardio-attributed lifting XP is earned XP: it counts toward that skill's pet, its neglect test and its atrophy grace, by design.
- Derived awards bank Move Points through S1.

Tests to name: `CardioXPTests.ambientHeartRateNeverScores`; `CardioXPTests.kcalPathOnlyWithoutHeartRate`; `CardioModalityMapTests.runningFeedsFiveSkillsAtDecidedShares`; `CardioModalityMapTests.everyActivityTypeResolves`; `DerivedAwardsTests.liftingAcceptedOnlyFromCardioSourcesWithinTheMap`; `DerivedAwardsTests.liftingFromOtherSourcesStillRefused`; `AdventureLogTests.attributedAwardNamesItsModality`.

QA affordance: a Simulator Health fixture with a recorded run (heart-rate series) and an ambient heart-rate series outside it; the run scores, the ambient series does not.

#### Plan G1: `2026-09-08-open-encounter-flee-damage-hitpoints.md`

Nodes: `fi-open-encounter`, `fi-flee`, `fi-damage-skills`, `fi-hit-points`. Size M + M + M + S. Depends on S2 (body mass reading).

Design points:
- Open encounters as the previous revision specified: `POST /fights` answers `409 encounter_open {fightID}` while a row has `submitted_at IS NULL`; `GET /fights/open` returns the seed, species and snapshot input; the client resumes.
- `CombatRules.v3`, one re-pin of the golden fingerprint in one commit that names every number: `pursuit` per species (bosses 20/45/70; lesser species per biome, **Assumption**), `fleeBaseChance = 0.5`, `fleePerEndurancePoint = 0.01`, `fleeFloor = 0.15`, `fleeCeiling = 0.90`, `fleeStaminaCost` (**Assumption** 2), `fleeUnlockEndurance` (**Assumption** 20); on a failed Flee the monster's chosen move resolves uncontested, then the turn continues; `escapeThreshold` and `character.escape` are retired.
- Damage (decision 18): `ItemDefinition` gains `damageSkills: [Skill]` for weapons (maul back and shoulders; bow back and forearms; blade forearms and triceps; shield core adds to Block); `maxHit = mean(levels of the worn weapon's skills)`; the naked hand per A6.
- Hit points (decision 19, A7): `hitPoints = base + perLevel × mean(lifting) × (bodyMass / 80)^0.5`, body mass from the latest reading; `hitPointsPerFitnessLevel` is deleted; fitness level leaves `CombatStatistics`.
- The Flee button reads "Flee · Endurance N" locked and the percentage unlocked; both pass the scan.

Tests to name: `FightRouteTests.secondOpenIs409`; `FightRouteTests.resumeReturnsSameSeed`; `FightPropertyTests.fleeFloorHoldsAgainstTier3`; `FightStateTests.failedFleeGivesFreeTurn`; `FightStateTests.fleeCostsStamina`; `CombatStatisticsTests.maxHitReadsTheWeaponsSkills`; `CombatStatisticsTests.hitPointsReadLiftingAndBodyMass`; `CombatStatisticsTests.fitnessLevelReadsNothing`; `FightPropertyTests.twoRoutesToEveryWin` (re-run under v3; content tuning is the only allowed answer to a failure); `FightEngineTests.golden` re-pinned once; `FightCopyTests.fleeStringsPassTheScan`.

QA affordance: `ironroad-qa fight replay --flee-at-turn n`; `ironroad-qa fight open`.

#### Plan G2: `2026-09-08-region-tiers.md`

Node: `wd-region-tiers`. Size L. Depends on S1 and `fi-bosses`. As the previous revision specified: `tier` and `movePointsPerLeg` on regions; a `region_progress` table (`v25`, world state); `409 region_locked`; a boss win opens the next region in the same transaction; respawn, rotation and gathers proved by test rather than rebuilt. Leg costs are in thousandths once G8 lands.

Tests to name: `JourneyTests.legCostByTier`; `JourneyRouteTests.nextRegionLockedUntilBoss`; `SQLiteFightStoreTests.bossWinOpensNextRegion`; `SQLiteProjectionTests.regionProgressNeverReplays`; `GatherTablesTests.arrivalRollsAgain`; `ShopTests.stockRotatesByDay`.

#### Plan G3: `2026-09-08-session-multipliers-and-lamps.md`

Nodes: `pr-level-multiplier`, `pr-bonus-events`, `pr-comeback-neglect`, `it-lamps`, `it-potions`. As the previous revision specified: `P` in the projection under `ScoringVersion.v3`; the product of Energy tier × comeback × muscle memory × weekend (with a `precondition(multiplier <= 2.0)`) × gear; the neglect substitution; a `bonus_weekend` table drawn monthly by a seeded stream and announced Friday; `POST /bag/lamps/spend` and `spend-batch` sequential in one transaction; `POST /bag/potions/drink` with a `skill_decay_pause` row and a `pending_multiplier` row.

Tests to name: `LevelMultiplierTests.quadraticShape`; `MultiplierStackTests.worstCaseIs6_93`; `MultiplierStackTests.weekendCeilingIsEnforced`; `ComebackTests.firesAtSevenIdleDays`; `NeglectTests.borrowsAveragesP`; `LampTests.batchSpendIsSequentialAndNeverWorthLess`; `LampTests.fiveStandardNeverMakeARadiant`; `PotionTests.preservationPausesDecayThreeDays`; `PotionTests.bonusDoublesNextSessionOnly`.

QA affordance: `ironroad-qa clock advance 7d` then `send`; `ironroad-qa weekend start` through a dev route.

#### Plan G4: `2026-09-08-onboarding-prologue-backfill.md`

Nodes: `sh-onboarding`, `in-backfill`, `sh-prologue`. As the previous revision specified, with decision 19's correction: fitness level on the character and fight screens is a headline only. Tests: `BackfillTests.mostRecentWithinFourteenDaysOnly`; `BackfillTests.idempotentOnWorkoutID`; `PrologueCopyTests.everyStringPassesTheScan`; `OnboardingTests.bodyMassRequiredBeforeBackfill`; UI smoke `testPrologueRunsOnceAndShowsThreeTilesMoving`.

#### Plan G5: `2026-09-08-realitykit-character.md`

Nodes: `ch-realitykit`, `ch-style-anchor`, `ch-bake-location`. As the previous revision specified: a RealityKit path in `Apps/Shared/Avatar` from build-time USDZ, shape keys from the Swift port, garments by socket, the follow camera at (0, 3.5, −5) m and 40°, a painterly material and post pass, the bake kept for stills, three painterly concept candidates through the concept stage. Tests: `AvatarChannelsTests.swiftMatchesPythonGoldenVectors`; `RealityKitAvatarTests.sameKeySameMesh`; `RealityKitAvatarTests.transmissionAtLeast0_35UnderPlate`; the art validator on the new concepts; a Simulator smoke test at 30 fps (**Assumption**: the simulator stands in for the device floor).

#### Plan G6: `2026-09-08-scrolls-and-movement-table.md`

Nodes: `it-scroll-rules`, `it-movement-table`. Size S + M.

Design points:
- Scrolls (decision 20): `ClueScrollRules.maximumActiveScrolls = 1`, `expiryDays` deleted; migration `v26-scroll-no-expiry` stops reading `expires_at` (the column stays, unused; no `CHECK`); the roll is skipped while a scroll is open; `sessions_in_window` becomes `sessions_since_issue`; `GET /quests` drops `perished`, `daysRemaining` and `expiresAt`; the Quests tab (`it-quests-ui`) shows the one open scroll in its own container.
- Movement table (decision 21): `MovementTable` in `IronroadCore`, an authored list of about 200 canonical movements, each with a `primarySkill`, and a `templateMap: [HevyTemplateID: (MovementID, Variant)]` covering the 451 built-in templates (**Assumption**: 200 is "roughly"; the count is whatever the authored table holds); `GET /collection-log` groups by movement with marks per variant; custom templates are excluded and counted; strength standards match by movement id instead of title rules.

Tests to name: `ClueScrollTests.noNewScrollWhileOneOpen`; `ClueScrollTests.neverExpires`; `ClueScrollTests.sessionsSinceIssueCompletesOnNth`; `MovementTableTests.everyBuiltInTemplateMapsToOneMovement` (asserted against `qa/fixtures/exercise-templates.json`); `MovementTableTests.benchPressIsOneSlotWithFourMarks`; `CollectionLogTests.customTemplatesCountedNotSlotted`; `StrengthStandardsTests.matchByMovement`.

QA affordance: `ironroad-qa send` with the captured fixtures fills the log; a fixture with a custom template proves the exclusion.

#### Plan G7: `2026-09-08-move-point-economy.md`

Node: `wd-move-point-economy`. Size L. Depends on S1 (Move Points as projection) and `fi-death`.

Design points:
- `MovePoints` becomes a fixed-point `Int` in thousandths throughout `Journey`, the spend log, the shop and the pile; `Journey.Constants.xpPerMovePoint` is unchanged (one point per 1,000 base XP, so one award is `round(baseXP × energy) × 1` in thousandths); no `Double` anywhere in the economy, pinned by a grep test the way the Hevy-isolation gate is.
- `ItemCatalog`: the coins item and `ItemKind.coin` are deleted; `sellPrice` becomes `sellPriceMilliPoints` under A8; lamps and fragments stay unsellable.
- Sales: `POST /shop/sell` credits thousandths to the Move Point balance as an append-only `journey_credit` row (`v27-journey-credit`; world state, never replays); `POST /shop/buy` spends through the spend log with a `kind` column (`walk`, `buy`, `recover`); buying costs four times selling.
- The death pile: `POST /pile/recover` costs the pile's price in thousandths; rot stays lowest value first in the new unit.
- The ratio guard the decisions call an accepted risk is cheap, so the plan adds it: `MovePointEconomyTests.lootIncomeBelowFivePercentOfTrainingOverASimulatedYear`, a property test over the QA fixtures replayed four times a week with every drop sold.

Tests to name: `MovePointsTests.fixedPointNeverDouble` (the grep); `ShopTests.sellCreditsThousandths`; `ShopTests.buyIsFourTimesSell`; `PileTests.recoveryPricedInPoints`; `SQLiteProjectionTests.creditsNeverReplay`; `MovePointEconomyTests.lootIncomeBelowFivePercentOfTrainingOverASimulatedYear`.

QA affordance: `ironroad-qa shop` prints stock and the balance in thousandths; sell and buy through the real routes.

#### Plan N1: `2026-09-08-decay-digest.md`

Node: `nt-decay-warnings`. Size M. Depends on `pr-decay` and `nt-outcomes`.

Design points: a nightly `DecayDigestService` beside `SkillDecayService` computes the skills whose grace lapses or whose level falls within the next seven days; at most one `game_event` of kind `decay_digest` per user per calendar week; copy counts ("Three skills drop a level in the next few days"); tapping opens the inbox entry that names them; tile markers unchanged. The old "one warning per skill per week" preference key is retired.

Tests to name: `DecayDigestTests.atMostOnePerWeek`; `DecayDigestTests.countsNotNames`; `DecayDigestTests.silentWhenNothingIsAtRisk`; `DecayDigestCopyTests.passesTheScan`.

QA affordance: `ironroad-qa clock advance 22d` then a restart; one digest appears in the outbox, not fifteen.

#### Plan G8: `2026-09-08-watch-live-cardio.md`

Node: `sh-watch-live-cardio`. Size M. Depends on S5.

Design points: the Watch target gains HealthKit (read: heart rate, workouts) and `HKWorkoutSession` observation of a workout the user started in any app (**Assumption**: Ironroad never starts a workout; it observes one); during the session the Watch computes provisional XP with the same `CardioXP` and `CardioModalityMap` code and shows XP accrued and the distance to the next level for the primary skill, updated on wrist-raise; no haptics, no audio, no level-up banner; the finalised score comes from the phone's derived award. Both privacy manifests change; the Energy design's Watch sentence is corrected in Task 2.

Tests to name: `WatchLiveCardioTests.provisionalNeverFiresABanner`; `WatchLiveCardioTests.updatesOnWristRaiseOnly`; `WatchLiveCardioTests.usesTheSameCardioMaths` (golden figures shared with `CardioXPTests`); a manifest test that the Watch declares Health as linked-to-user for app functionality.

QA affordance: a Simulator Watch workout with a scripted heart-rate series; the QA walkthrough gains the step.

#### Plan F1: `2026-09-1N-accounts-and-friends.md`

Nodes: `pl-auth`, `pl-hevy-per-user`, `sh-friends`, `sh-leaderboard`, `pl-privacy-policy`, `pl-data-deletion`, `pl-accounts`. Size L. **Needs a technical design document first** (`docs/superpowers/plans/2026-09-1N-accounts-design.md`), because the decisions fix the product shape and nothing else.

The design must settle: sign-in (Sign in with Apple is the default candidate); per-user credentials replacing the three deployment-wide keys; per-user Hevy key and webhook secret with routing by the secret a delivery carries; push registrations per user (the tables already carry `user_id`); the friend graph and what a friend can read (total level and the grid, nothing else); the leaderboard as a read model over friends' total levels; the deletion path (a user's rows across every scoped table, the raw stream included) and export; the privacy policy; TestFlight as the distribution path (C8). Ranking on total level is accepted with its risk recorded.

Tests to name in the eventual plan: `AuthTests.sessionResolverReplacesSingleOwner`; `WebhookRoutingTests.deliveryRoutesByItsSecret`; `FriendsTests.friendSeesGridAndNothingElse`; `LeaderboardTests.ranksOnTotalLevel`; `DeletionTests.everyScopedTableEmptiesForOneUser`; `MultiUserScopingTests` (existing) extended to two live users.

---

## Open decisions after this plan

| Decision | Blocks | Default until taken |
|---|---|---|
| Prayer rate against cardio (C1) | S3, `pr-flex-prayer`, the deploy | none; 40 to 60 recommended; level-66 target gives |
| The ten-per-cent ceiling on new bests | `in-rolling-best-ceiling` | not adopted |
| Flee unlock endurance level | `fi-flee` | 20 |
| Flexibility rate and curve | `pr-flex-prayer` | none; prayer ships first |
| Weekend figure under the 2× ceiling | `pr-bonus-events` | 1.5× |
| A1 strength term inside base XP | `in-strength-term` | inside |
| A2 bodyweight exercises under the term | `in-strength-term` | no special case |
| A3 sleep-overlap exclusion when sleep recovery is off | `pr-flex-prayer` | no exclusion |
| A4 walking and hiking in the modality map | `pr-cardio-attribution` | endurance 100; calves, quads, glutes 33 |
| A6 naked-hand skills | `fi-damage-skills` | Punch chest and triceps; Kick quads and glutes |
| A7 hit-point formula | `fi-hit-points` | base 20 + 4 × mean(lifting) × (mass/80)^0.5 |
| A8 rarity price table | `wd-move-point-economy` | 0.25 / 0.5 / 1.0; gear 2 / 4 / 8 |
| A9 friends inside production-ready | `go-friends` | inside |
| Reforging as a Move Point sink | `wd-reforge` | unchanged |
| Accounts technical design | F1 | to be written |

Not yet grilled, per the decisions document: the eighteen species and five prayers in detail, the equipment catalogue's per-skill requirements, the world generator's biome affinities and floors, diaries and weigh-ins, the compendium's four reveal states, and onboarding's HealthKit consent sequence. None of the plans above depends on their outcome; G1's species pursuit ratings and G4's consent sequence carry assumptions where a grill would have carried decisions.

---

## Self-review

**Spec coverage.** Decisions 1 to 15 as the previous revision mapped them (S1 to S4, G1 to G5, Task 2). Decision 16 → S5, Task 2 (spec *Data sources*, *Cardio XP*). Decision 17 → S5 (`pr-cardio-attribution`, the derived-award widening), S1 (Move Points from derived awards), Task 2 (spec skills paragraph, mapping sentence, README converse). Decision 18 → G1 (`fi-damage-skills`), Task 2 (fight doc, pitch §5.5). Decision 19 → G1 (`fi-hit-points`), C2, Task 2 (spec weigh-ins, headline placement). Decision 20 → G6 (`it-scroll-rules`), C5, Task 2 (spec drops, freedom to combine, Quests tab; README). Decision 21 → G6 (`it-movement-table`), Task 2 (spec collection log; README). Decision 22 → G7, C6, A8, Task 2 (world doc, README, HANDOVER, pitch §5.4). Decision 23 → N1, Task 2 (spec notifications). Decision 24 → S1's correction notification, Task 2 (spec, pitch §5.7). Decision 25 → G8, C7, Task 2 (Energy doc, privacy audit, spec Watch). Decision 26 → F1, tier 3, C8, A9, Task 2 (spec opening, README, HANDOVER seams, pitch §0, §9, §10). Consistency findings → C1 (blocks S3), `in-rolling-best-ceiling` (S1 optional), the 17-and-18 note (recorded in G1's design points). "New work created in round two" → every item is a node in Task 1. Both "Still open" lists → the table above.

**Placeholder scan.** No "TBD"; every sub-plan names its tests, routes, tables and constants; open numbers carry a default marked Assumption; F1 is honestly gated on a design document it names.

**Type consistency.** `ScoringVersion` (S1) is extended by S2 (`v2`) and G3 (`v3`); `Projection.replay` (S1) is what S2's weigh-in trigger, S5's derived awards and G2's region test exercise; `DisplayCopyPolicy` (S4) is what G4, G1, N1 and G8 copy tests call; `CombatRules.v3` (G1) is the only fight-rules change; `CardioModalityMap` (S5) is shared by G8; `MovePoints` in thousandths (G7) is what G2's per-tier cost and `fi-death`'s pile read; `body_mass_reading` (S2) is what G1's hit points read.
