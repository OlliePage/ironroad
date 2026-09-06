# Grill Session Pivots Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the fifteen decisions of the 6 September grill session into a tech tree that builds them, documents that no longer contradict them, and commissioned sub-plans for every piece of code they create, in the ship order decision 15 sets.

**Architecture:** This is a programme plan, not a code plan. Its own executable tasks are three: edit the tech tree (a script over `docs/roadmap/tech-tree.json`), correct the documents (named passages, exact replacement text), and write the sub-plans for the code. The code itself spans five subsystems (scoring, progression, fights, world, character) and each gets its own plan, because a plan that produced working software for all five at once would be several thousand lines and would rot before its second task. Every sub-plan is specified here to the level a plan author needs: the nodes it moves, the design points it must honour, the schema and route shapes, the tests it must name, the QA affordance it must ship with, and the assumptions it must flag.

**Tech Stack:** Swift 6.1 (IronroadCore, IronroadServer, IronroadPersistence on GRDB 7, Hummingbird 2), SwiftUI on iOS 18 and watchOS 11, RealityKit for the live character, Python 3.11 for the character and world tooling, `tools/roadmap/*.py` for the tree.

**Spec:** `docs/product/2026-09-06-grill-session-decisions.md` (the fifteen decisions, verbatim). It supersedes `ironroad-app-spec.md`, `README.md`, `HANDOVER.md`, the product designs and the pitch wherever they disagree, until Task 2 corrects them.

## Global Constraints

- The speech rule (decision 1): no display string names a training action: no exercise, no load, no rep count, no frequency, no session. Skill names, verbs and world requirements ("Haul · Back 60", "Flee · Endurance 30", "soft to blunt") are allowed. The scan enforces this; a string that fails the scan fails the build.
- Nothing is ever taken from training that actually happened (decision 4's replacement for "appended once, never recomputed").
- World state never replays: visited nodes, resolved fights, gathers, purchases, opened drops, pets won (decision 4).
- Every workout carries the scoring version that scored it; replay uses the stamped version (decision 5).
- `setXP = reps × 100 × I^2.5 × P × (e1RM / bodyMass)^0.5` (decision 6). Body mass is required at ingest.
- Session multipliers stack multiplicatively, uncapped; bonus weekends 1.5×, never above 2× (decision 2).
- Lamps never merge; batch spend is sequential under one confirmation (decision 3).
- Fights never write XP; a fight reads no session, day or Energy (unchanged from the fight design; decision 10a reads the endurance *level*, which is allowed).
- Every number a decision fixes lives in a named constant on a versioned rules struct; every number a decision leaves open is marked **Assumption** in the code, the commit message and the node summary (repository rule).
- Every new mechanic ships with the QA affordance it needs, decided in its plan, and no state pokes (repository rule).
- UK English; the roadmap contract: claim before editing, release with evidence, republish the preview, roadmap-only commits straight to master.
- The device floor for the app is a current-generation iPhone (decision 13). The server stays one 256 MB machine.

---

## What the code says about the two "checkable in the code" questions

Both were checked on master at `6ebc7fb` before this plan was written.

**Does the drop table's 1,250 XP cap neutralise XP inflation on drops?** Yes. Every entry in `SessionDropTable.default` reaches its `maximumChance` at exactly 1,250 base XP (0.50 × 2,500; 0.10 × 12,500; 0.20 × 6,250; 0.08 × 15,625; 0.03 × 41,667; 0.005 × 250,000), and the Ironbound Barbell caps at 0.25 × 5,000, the same point. Any session above 1,250 base XP already rolls at the cap, so a tenfold inflation changes nothing for it; inflation only lifts the odds of sessions that were below 1,250. Two things the cap does not touch: skill pets read peak earned XP (`F = x / 13,034,431`), so inflated XP raises pet odds proportionally, which decision 4's replay corrects; and Move Points are linear and uncapped, which decisions 4 and 9 handle.

**What does Flee do today, that decision 10a replaces?** `CombatRules.v2` has `escapeBasePercent`, `escapePerPointPercent`, `minimumEscapePercent`, `maximumEscapePercent`; each species has an `escapeThreshold` (30, 50, 70 across the boss tiers); `character.escape` is the mean of the two cardio levels; Run is locked below the threshold and otherwise rolls `base + (escape − threshold) × perPoint` clamped. No Stamina cost, no free enemy turn on failure. The fight row (`fight` table) has `opened_at`, `submitted_at`, `outcome`; nothing today refuses a second `POST /fights` while a row has `submitted_at` NULL. Prayer is `prayerXPPerMinute = 60`, `prayerDailyMinuteCap = 60` in `CardioXP.Constants`. Body mass is one `bodyMassKilograms` on `ServerComposition`.

**One ambiguity the decisions leave, flagged for Ollie (Assumption A1).** Decision 6 puts the strength term inside `setXP`, and Move Points and drops read "base XP before P after Energy". This plan assumes the strength term is part of base XP (it measures work done, like `I`), so Move Points and drop odds read it. If Ollie wants Move Points blind to absolute strength, the term moves to the same tier as `P` in the projection and one constant flips.

---

## File Structure

| Path | Responsibility |
|---|---|
| `docs/product/2026-09-06-grill-session-decisions.md` | The spec: Ollie's decisions verbatim, with a header naming precedence. Written. |
| `docs/roadmap/tech-tree.json` | The graph. Task 1 edits it by script; the built pages follow. |
| `docs/roadmap/production-schematic.md` | §5 decisions table and a dated note. Task 2. |
| `ironroad-app-spec.md` | Formula, prayer, weigh-ins, architecture, no-coaching, open items. Task 2. |
| `README.md` | Intro commitments, Settled, Open, architecture reasoning. Task 2. |
| `HANDOVER.md` | Settled, Still open, Fights section, a pointer to the decisions. Task 2. |
| `docs/product/2026-09-06-ironroad-pitch.md` | Commitments 2 and 5, §5.4, §8.5, §10, Appendix A and B, §0. Task 2. |
| `docs/product/2026-09-03-fights-monsters-and-loot.md` | Run becomes Flee (10a); open encounters (10). Task 2 adds an amendment block. |
| `docs/product/2026-09-02-world-map-and-journey-progression.md` | Tiers (9); Move Points as projection (4); reversed rejections (1). Task 2 adds an amendment block. |
| `docs/character/character-contract.md`, `docs/art/decision-log.md` | §13 amendment for live 3D (13); AD-010 accepted painterly (11). Task 2. |
| `docs/lessons-learned.md` | One entry: the economy rule failed its own formula. Task 2. |
| `docs/superpowers/plans/2026-09-0N-*.md` | The nine sub-plans Task 3 commissions. |

---

### Task 1: Edit the tech tree

**Files:**
- Modify: `docs/roadmap/tech-tree.json` (by the script below)
- Regenerate: `docs/roadmap/index.html`, `docs/roadmap/tech-tree.html` (by `build_tech_tree.py`)

**Interfaces:**
- Consumes: the node ids that exist on master at `6ebc7fb` (asserted by the script).
- Produces: thirteen new node ids that Task 3's sub-plans claim: `in-scoring-version`, `in-projection`, `nt-rollback`, `wd-move-points-projection`, `it-drop-reroll`, `in-strength-term`, `in-backfill`, `sh-prologue`, `wd-region-tiers`, `fi-open-encounter`, `fi-flee`, `ch-realitykit`, `qa-vocabulary-scan`.

- [ ] **Step 1: In a worktree on a fresh branch from master, run the script**

Roadmap files are exempt from the claim rule; the script is the whole edit.

```python
# tools: python3 - <<'EOF'  (run from the worktree root)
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
 node('in-scoring-version','ingest','Formula version on every workout','designed','M',
  "Every workout_log row carries the version of the scoring formulas that scored it, from a ScoringVersion registry in IronroadCore; replay reads the stamped version, so tuning a constant touches only later sessions, and a deliberate re-score of history is a named, announced one-off. Decision 5.",
  ['in-ledger'], [SPEC+'#5-every-workout-is-stamped-with-its-formula-version']),
 node('in-projection','ingest','XP as a projection of the raw stream','designed','L',
  "The raw workout stream is the only authoritative state. XP, levels, peaks, the decay log, the muscle-memory ledger, fitness level and Move Points are deterministic projections replayed from it under each workout's stamped version; a Hevy correction re-runs the projection. World state (visited nodes, fights, gathers, purchases, opened drops, pets won) never replays. Decision 4.",
  ['in-scoring-version','in-reconcile','pr-decay','pr-muscle-memory'], [SPEC+'#4-xp-and-levels-are-a-projection-of-the-raw-ledger']),
 node('nt-rollback','outcomes','Rollback notification','designed','M',
  "A replay that moves a level down produces a revision outcome and one notification saying what changed and why; the original outcome stays as history. Decision 4.",
  ['in-projection','nt-outcomes'], [SPEC+'#4-xp-and-levels-are-a-projection-of-the-raw-ledger']),
 node('wd-move-points-projection','world','Move Points as a projection','designed','M',
  "The balance is the replayed award history minus the spend log; after a correction it may go negative, and walking resumes only when training has brought it back above zero. Decision 4.",
  ['in-projection','wd-move-points'], [SPEC+'#4-xp-and-levels-are-a-projection-of-the-raw-ledger']),
 node('it-drop-reroll','items','Unopened drops re-roll','designed','S',
  "An unopened session drop is re-rolled at the corrected session size under the same seeded stream; an opened one never changes. Decision 4.",
  ['in-projection','it-drop-table'], [SPEC+'#4-xp-and-levels-are-a-projection-of-the-raw-ledger']),
 node('in-strength-term','ingest','Absolute-strength term','designed','M',
  "setXP gains × (e1RM / bodyMass)^0.5 under a new scoring version; body mass is snapshotted on the workout from the reading nearest its date, the configured value as fallback; a later weigh-in re-scores the sessions that used a stale figure. Decision 6. Assumption A1: the term is part of base XP, so Move Points and drop odds read it.",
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
  "CombatRules v3: each species carries a pursuit rating (about 20, 45, 70 by tier) and P(escape) = clamp(0.15, 0.90, 0.5 + (endurance − pursuit) × 0.01); a failed attempt gives the monster a free uncontested turn and costs Stamina; Flee is locked below an endurance threshold that is still Ollie's call (Assumption until set). Decision 10a.",
  ['fi-core','fi-open-encounter'], [SPEC+'#10a-flee-is-an-endurance-gamble']),
 node('ch-realitykit','character','Live character in RealityKit','designed','L',
  "RealityKit renders the character in the app from the same geometry, garments and shape keys the bake consumes, so the journey camera is free and the world's weather and light rigs apply for nothing; the device floor is a current-generation iPhone. Decision 13.",
  ['ch-swift-port','ch-texcoords','ch-contract'], [SPEC+'#13-render-live-3d-on-the-phone-keep-the-bake-for-stills']),
 node('qa-vocabulary-scan','quality','The speech rule, enforced','designed','S',
  "The banned-vocabulary scan narrows from muscle groups and modalities to training actions (exercises, loads, rep counts, frequencies, sessions) and widens from fight copy to every display string, the prologue included; skill names and world requirements are allowed. Decision 1.",
  ['qa-fight-suite'], [SPEC+'#1-the-no-instruction-rule-is-split-in-two']),
]
for n in NEW:
    assert n['id'] not in by, n['id']
    for d in n['depends']: assert d in by, (n['id'], d)
    last = max(i for i, m in enumerate(t['nodes']) if m['area'] == n['area'])
    t['nodes'].insert(last + 1, n); by[n['id']] = n

def unblock(id, status, summary, title=None, depends_add=()):
    n = by[id]; n['status'] = status; n.pop('blocker', None); n['summary'] = summary; n['updated'] = today
    if title: n['title'] = title
    for d in depends_add:
        assert d in by, d
        if d not in n['depends']: n['depends'].append(d)
unblock('pr-bonus-events', 'designed',
  "Bonus weekends at 1.5× (never above 2×), roughly monthly, announced Friday. Every session multiplier (Fresh legs, comeback, muscle memory, weekend, gear) multiplies, uncapped. Decisions 1 and 2.")
unblock('pr-comeback-neglect', 'designed',
  "The comeback bonus (2× on the first session after seven idle days) and the neglect bonus (a skill more than ten levels below the lifting average earns at the average's P), both permitted by decision 1 and stacking multiplicatively by decision 2. Neglect needs P.",
  depends_add=['pr-level-multiplier'])
unblock('it-lamps', 'designed',
  "Lamps in four grades, spent from the bag one at a time; a batch-spend control applies several sequentially under one confirmation; lamps never merge. Decision 3.")
unblock('sh-onboarding', 'designed',
  "Everyone starts at level 1: capture body mass, connect Hevy, backfill one recent session, run the prologue. Total level leads Home and the widget; fitness level sits on the character and fight screens; aerobic efficiency lives inside the endurance detail. Decisions 7 and 14.")
unblock('ch-style-anchor', 'designed',
  "Painterly over 3D-authored geometry (decision 11; AD-010 accepted): produce design/style/character.png through the concept stage; style lives in material and post, never in drawn frames.")
unblock('ch-bake-location', 'designed',
  "The bake runs on the Mac and ships still frames for the widget, the complication, notifications and share cards; no server bake. The live figure is ch-realitykit. Decision 13.",
  title='Bake for stills')
by['pr-flex-prayer']['summary'] = ("Prayer at 136 XP per credited minute, on device: the first 60 minutes a day at full rate, the next 30 at half, none beyond 90, and minutes overlapping a detected sleep interval excluded. Flexibility follows the same curve shape at a rate that is still Ollie's call. Decision 8."); by['pr-flex-prayer']['updated'] = today
by['pr-aerobic-efficiency']['summary'] = ("Power or pace per heartbeat as a trend line with HealthKit's VO2 max alongside: measured, never levelled, never decayed, and shown inside the endurance skill detail and nowhere else. Decision 14."); by['pr-aerobic-efficiency']['updated'] = today
by['ch-renderer']['summary'] = "Stills renderer: " + by['ch-renderer']['summary']; by['ch-renderer']['updated'] = today
by['ch-app-loader']['summary'] = ("Stills consumer: the atlas loader feeds the widget, the complication and notification frames; journey placement and camp state move to ch-realitykit. Decision 13."); by['ch-app-loader']['updated'] = today
by['in-xp-engine']['summary'] = ("Set XP = reps × 100 × I^2.5 with rolling e1RM bests (21-day hold, 4 per cent a month decay, floor 15 per cent below peak), primary 100 per cent and secondary 33 per cent attribution, bodyweight loads from body mass. Unknown set types stay visible and score nothing. P is pr-level-multiplier; the strength term is in-strength-term; replay is in-projection."); by['in-xp-engine']['updated'] = today
by['in-ledger']['summary'] = ("The immutable per-set workout trace is the raw stream every projection replays from (in-projection); XP rows are a projection of it, not a ledger of their own. The per-skill ledger and the workout detail reconcile to the set, and the Barbell modifier is applied before the Energy multiplier."); by['in-ledger']['updated'] = today
by['wd-shortcuts']['summary'] = ("A specific level opens a specific route, permanently; the gate may name the skill (Haul · Back 60) since decision 1. Deliberately late: it needs several regions before an unlock feels like anything."); by['wd-shortcuts']['updated'] = today
by['fi-bosses']['summary'] = ("The region's boss at its furthest node, campfires kept far from it, the heaviest move's tell the turn before, the compendium revealing its meaning at killed-n-times. A weakness may name a skill since decision 1."); by['fi-bosses']['updated'] = today
d = by['pl-deploy-energy-push']; d['blocker'] = "Sequenced after in-projection, in-scoring-version, in-strength-term and pr-flex-prayer land (decision 15): one deploy, not two"; d['updated'] = today
for x in ['in-projection','in-scoring-version','in-strength-term']:
    if x not in d['depends']: d['depends'].append(x)
a = by['nt-apple-setup']; a['summary'] += " Starts now, independent of the deploy (decision 15)."; a['updated'] = today
def gate(gid, deps):
    g = by[gid]
    for x in deps:
        assert x in by, x
        if x not in g['depends']: g['depends'].append(x)
    g['updated'] = today
gate('go-progression', ['in-projection','in-scoring-version','in-strength-term','nt-rollback'])
gate('go-game-loop', ['fi-open-encounter','fi-flee','wd-move-points-projection','wd-region-tiers'])
gate('go-living-world', ['ch-realitykit','wd-region-tiers'])
gate('go-companions', ['sh-prologue','in-backfill'])
gate('go-collections', ['it-drop-reroll'])
gate('go-server-current', ['in-projection','in-scoring-version'])
json.dump(t, open(P,'w'), ensure_ascii=False, indent=2); open(P,'a').write('\n')
print('nodes', len(t['nodes']))
EOF
```

- [ ] **Step 2: Build and validate**

Run: `python3 tools/roadmap/build_tech_tree.py && python3 tools/roadmap/build_tech_tree.py --check`
Expected: `… nodes, 12 areas …` then `built pages are current`. The script refuses unknown ids, cycles, a blocked node without a blocker and a designed node without evidence; every new node above carries evidence.

- [ ] **Step 3: Verify the gates still reach everything and the blocked list shrank**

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
EOF
```
Expected: off-every-road is the QA process nodes and `pl-data-deletion` only; blocked is `nt-apple-setup`, `pl-physical-devices`, `pl-deploy-energy-push`, `it-charged-items`, `wd-campfire-services`, `wd-region-lifecycle`, `wd-reforge`, `qa-branch-protection` and nothing that a grill decision closed.

- [ ] **Step 4: Commit and push the roadmap straight to master; republish the preview**

```bash
git add docs/roadmap && git commit -m "Roadmap: the grill decisions on the tree" \
  -m "Thirteen nodes for the work decisions 1 to 15 create; six blockers closed; gates widened." \
  -m "Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
bash tools/roadmap/push_roadmap_to_master.sh "grill decisions: 13 nodes, 6 unblocked"
```
Then publish `docs/roadmap/tech-tree.html` to the artifact at `meta.artifactUrl` with the Artifact tool.

---

### Task 2: Correct the documents

Claim `qa-grill-session-plan` or a successor node before the first edit. Each bullet names the file, the passage, and the replacement. Where the passage is quoted it is verbatim from master at `6ebc7fb`; find it with `grep -n`. Apply with `Edit`, one passage at a time, asserting the match is unique.

**Files:**
- Modify: `ironroad-app-spec.md`, `README.md`, `HANDOVER.md`, `docs/product/2026-09-06-ironroad-pitch.md`, `docs/product/2026-09-03-fights-monsters-and-loot.md`, `docs/product/2026-09-02-world-map-and-journey-progression.md`, `docs/character/character-contract.md`, `docs/art/decision-log.md`, `docs/roadmap/production-schematic.md`, `docs/lessons-learned.md`

- [ ] **Step 1: `ironroad-app-spec.md`**

1. The precedence table under *Related documents and precedence*: add a first row.
   ```
   | `docs/product/2026-09-06-grill-session-decisions.md` | Fifteen decisions from the 6 September grill. **Binding**; wins over every passage below it names as superseded, until that passage is corrected. |
   ```
2. Both occurrences of the set-XP block (under *Lifting XP* and under *Level-scaled set XP*):
   ```
   P     = 1 + 4 × (skillLevel / 99)²
   setXP = reps × 100 × I^2.5 × P
   ```
   become
   ```
   P     = 1 + 4 × (skillLevel / 99)²
   S     = (e1RM / bodyMass)^0.5
   setXP = reps × 100 × I^2.5 × P × S
   ```
   and after the first block add: "`S` is the absolute-strength term (decision 6): a lifter at twice bodyweight earns 2.6× a beginner at a third of bodyweight for the same set, and getting stronger finally earns something. Body mass is the reading nearest the workout's date, the configured value as fallback; a later weigh-in re-scores the sessions that used a stale figure. The square root keeps a hard cut worth about 2.7 per cent, which is noise."
3. Both sentences "`P` is evaluated at ingest against the level at that moment and written once, so XP remains appended and never recomputed." become "`P` is evaluated against the level at that moment, under the scoring version stamped on the workout; a replay reproduces it exactly (see *Architecture*)."
4. Under *Cardio XP*, the Prayer paragraph: "**Prayer** is 60 XP per mindful minute, capped at 60 minutes a day so you can't leave a timer running. Ten minutes daily is about 220k XP a year — level 66 or so, which feels right for a skill you train passively." becomes "**Prayer** is 136 XP per credited minute: the first 60 minutes each day at full rate, the next 30 at half, nothing beyond 90, a ceiling of 75 credited minutes; minutes overlapping a detected sleep interval are not credited, computed on device. Ten minutes a day reaches level 66 in year one and 89 over a decade. Prayer is the fastest-levelling skill in the game and that is accepted: the exposure is contained, because prayer XP flows nowhere else (decision 8). Flexibility's rate and curve are still open."
5. Under *Weigh-ins*: "Body mass stays out of XP entirely. It's an input to two derived numbers and nothing else." becomes "Body mass is an input to lifting XP through the strength term (decision 6), to fitness level and to the strength standards. A weigh-in that changes it re-scores the sessions that used a stale figure. The act of measuring is rewarded; the number never is."
6. Under *Freedom to combine*: "**Open:** whether multipliers stack multiplicatively or additively. Bonus weekend at 1.5× with an amplified lamp at 2× is either 3× or 2.5×, and that determines whether hoarding is worth doing." becomes "**Decided (decision 2):** multipliers stack multiplicatively, uncapped. Bonus weekends are 1.5× and may never exceed 2×; the one live combination, comeback against a weekend at 3.3×, is shipped deliberately because the only exploit it creates is taking a rest week."
7. Under *Bag*: "**Open:** how lamps stack, given each echo lamp carries the XP of the session that dropped them. A stack of three could be three distinct lamps you choose between, or one merged lamp." becomes "**Decided (decision 3):** lamps never merge. A stack is distinct lamps applied one at a time; a batch-spend control applies several sequentially under one confirmation, which is never worth less and is worth more across a level boundary."
8. Under *Architecture*, replace the paragraph beginning "**XP is appended, never recomputed.**" with:
   "**XP is a projection of the raw workout stream (decision 4).** The immutable per-set trace is the only authoritative state. XP, levels, peaks, the decay log, the muscle-memory ledger, fitness level and the Move Point balance are deterministic projections replayed from it. Correct a workout in Hevy and the projection replays; levels may roll back, with a notification. What never replays is the world: visited nodes, resolved fights, gathers, purchases, opened drops, pets won. Unopened drops re-roll at the corrected size. The promise that survives: nothing is ever taken from training that actually happened.
   **Every workout is stamped with its scoring version (decision 5).** Replay uses the stamped version, so tuning a constant touches only later sessions. Re-scoring history is permitted only as a named, announced one-off when a formula proves wrong rather than merely improvable."
9. Under *Architecture*, the "**No coaching.**" paragraph and its blockquote "Narrowed, deliberately." are replaced by:
   "**The speech rule (decision 1).** No surface names a training action: no exercise, no load, no rep count, no frequency, no session. This is machine-enforced by the vocabulary scan over every display string, the prologue included.
   **The economy rule is withdrawn (decision 1).** The app may shape training. The world may state requirements about itself: the causeway wants Haul · Back 60, this boss is soft to blunt, the shorter fork wants endurance. A requirement is a fact about the world; a prescription is a fact about your programme, and only the second is banned. The rule was already false: `P` pays an identical set in your strongest skill 2.8× one in your weakest. The four designs the world-map document rejected on the old test (route affinity, a cardio bonus on Move Points, hard skill gates, boss weaknesses naming a skill) are permitted again and recorded as reversed there."
10. Under *Screens → Settings*, "Body mass source" stays; add "captured at onboarding, read from Health thereafter (decision 6)". Under *Screens*, add after the Skill grid paragraph: "**Headline placement (decision 14).** Total level leads the Home card and the widget, and only ever rises. Fitness level appears on the character and fight screens, where it decides hit points. Aerobic efficiency lives inside the endurance skill detail and nowhere else."

- [ ] **Step 2: `README.md`**

1. Intro, the seven-commitments sentence: "training is the only way to earn; the app never issues an instruction; rest is designed in, not punished; the formulas follow physiology; nothing is ever taken from a workout performed; nothing interlocks, so hoarding and combining are yours; and delight is unannounced." becomes "training is the only way to earn; no screen ever names a training action; rest is designed in, not punished; the formulas follow physiology; nothing is ever taken from training that actually happened; nothing interlocks, so hoarding and combining are yours; and delight is unannounced."
2. *Settled*: "- **XP is appended, never recomputed.** Calculated once at ingest and written. Changing a constant later affects only future sessions. Levels never move retroactively." becomes "- **XP is a projection of the raw workout stream.** Every workout carries the scoring version that scored it; a correction in Hevy replays the projection under the stamped versions, so a constant tuned today touches only later sessions. Levels may roll back after a correction, with a notification. Nothing is ever taken from training that actually happened."
   "- **No coaching.** The app reports; it never says what to train." becomes "- **The speech rule.** No screen names a training action: no exercise, load, rep count, frequency or session. The world may state requirements about itself; the user draws the inference."
3. *Open*: replace items 1 to 4 with: "Closed on 2026-09-06 by `docs/product/2026-09-06-grill-session-decisions.md`: multiplier stacking (multiplicative, uncapped, weekends 1.5× and never above 2×), lamp stacking (never merge), endurance-versus-conditioning (unchanged; not grilled), onboarding (level 1, one backfilled session, a prologue; total level leads Home and the widget, fitness level on the character and fight screens, aerobic efficiency inside the endurance detail). Still open: the endurance level at which Flee unlocks; the flexibility rate and curve; the exact weekend figure under the 2× ceiling; reforging; accounts."
4. *Architecture decisions taken here*: "The dominant maintenance risk is that XP is append-only: any drift between two implementations of the level curve or the decay maths is permanently baked into training history and cannot be corrected afterwards. One language removes that risk" becomes "The dominant maintenance risk is that XP is a projection replayed on the server and read on two devices: two implementations of the level curve or the decay maths would disagree the moment one changed. One language removes that risk".

- [ ] **Step 3: `HANDOVER.md`**

1. Under *Settled — do not relitigate*: replace the "XP is appended, never recomputed" bullet and the "No coaching" bullet with the two README texts above, verbatim.
2. Under *Still open — flag these, don't pick*: replace items 1 to 5 with the README *Open* text above, then add "5. Prayer calibration: closed at 136 XP per credited minute (decision 8)."
3. Under *Fights, monsters and loot → Two words*: after "The fight bar is **Stamina**, never Energy" add "Flee is now an endurance gamble against the species' pursuit rating, with a free enemy turn on failure and a Stamina cost per attempt (decision 10a); a fight is a server-side encounter that stays open until a win, a death or a Flee, and only one may be open (decision 10). Both are unbuilt: `fi-flee`, `fi-open-encounter`."
4. Add a section after *Multi-user seams*: "## The grill decisions (2026-09-06)\n\n`docs/product/2026-09-06-grill-session-decisions.md` is binding and `docs/superpowers/plans/2026-09-06-grill-session-pivots.md` is the plan. Read both before touching scoring, fights, the world, the character or onboarding. In one line each: the speech rule replaces the no-coaching rule; multipliers stack multiplicatively; lamps never merge; XP is a projection with a version stamp per workout; setXP gains a strength term; everyone starts at level 1 with a prologue and one backfilled session; prayer is 136 XP per credited minute; regions tier behind bosses; encounters stay open; Flee is an endurance gamble; the character is painterly, follows current level, and renders live in RealityKit with the bake kept for stills; total level leads Home; architecture lands before one deploy."

- [ ] **Step 4: `docs/product/2026-09-06-ironroad-pitch.md`**

1. Commitment 2's paragraph beginning "**2. It never issues an instruction.**" becomes "**2. No screen names a training action.** No exercise, load, rep count, frequency or session ever appears on a surface, enforced by a scan over every display string. The world may state requirements about itself, and the user draws the inference: a requirement is a fact about the world; a prescription is a fact about your programme, and only the second is banned. An earlier version banned the economy from paying differently for different training; it was withdrawn on 6 September because the core formula already failed it."
2. Commitment 5's paragraph beginning "**5. Nothing is taken from a workout performed.**" becomes "**5. Nothing is ever taken from training that actually happened.** XP is a projection of the raw workout stream, replayed under the scoring version stamped on each workout, so a mistyped weight is corrected by correcting it in Hevy. The world, once played, is never unplayed. Atrophy has a floor so a layoff costs real levels but never your history."
3. §5.4, "Move Points are `round(baseSessionXP × energyMultiplier / 1,000)`, one per leg, never expiring, and movement is the only sink." add "Leg cost rises by region tier; each boss defeated opens the next terrain, and the current region never runs dry (decision 9)."
4. §8.5: delete the rows for route affinity, boss weaknesses naming a skill, body mass in XP, and replace the deleted route-affinity row with one row: "| Route affinity, a cardio bonus on Move Points, hard skill gates, boss weaknesses naming a skill, body mass in XP | Rejected under the economy rule, then reversed on 6 September when the rule was withdrawn: `P` already pays different training differently, and the strength term's cutting exposure is 2.7 per cent. See the grill decisions. |"
5. §10, the paragraph beginning "**"Is it a game or a fitness app?"**": its last sentence "the answer is that we deliberately refuse to coach, and that refusal is what makes the game safe to put in front of someone who trains hard." becomes "the answer is that no screen will ever prescribe a specific lift, load or rep count, and that refusal is what makes the game safe to put in front of someone who trains hard."
6. §0, the "one 256 MB machine" cell: add "(the server; the app targets a current-generation iPhone)".
7. Appendix A: `setXP` line gains `× (e1RM / bodyMass)^0.5` with "(decision 6)"; add "Prayer        = 136 XP per credited minute: 60 full, 30 half, none past 90; sleep-overlap excluded (decision 8)"; `P` line's note becomes "(binding; node pr-level-multiplier)".
8. Appendix B: replace the table with "All nine closed on 6 September 2026 by `docs/product/2026-09-06-grill-session-decisions.md`." followed by the *Still open* list from that document.

- [ ] **Step 5: product designs, contracts, schematic, lessons**

1. `docs/product/2026-09-03-fights-monsters-and-loot.md`: prepend, under the title, an amendment block: "> **Amended 2026-09-06 (grill decisions 10 and 10a).** Encounters are server-side objects open until resolved; only one may be open; re-entering resumes the same seed. Run becomes Flee, an endurance gamble against a per-species pursuit rating with a free enemy turn on failure and a Stamina cost per attempt. The *Run* mechanics below stand only until `fi-flee` lands."
2. `docs/product/2026-09-02-world-map-and-journey-progression.md`: prepend an amendment block: "> **Amended 2026-09-06 (grill decisions 1, 4 and 9).** The four designs this document rejected as prescription (route affinity, a cardio bonus on Move Points, hard skill gates, boss weaknesses naming a skill) are permitted again; the economy rule they failed was withdrawn. Move Points are a projection of the replayed award history and may go negative after a correction. Regions are tiered behind bosses with a per-tier leg cost, and the current region never runs dry."
3. `docs/character/character-contract.md`, §13: append "§13.24 (2026-09-06, grill decisions 11 and 13). Style is painterly over the 3D-authored geometry, applied through material and post. The app renders the character live in RealityKit from the same assets; §13.2's rejection of live 3D on device is withdrawn. The bake remains the source of every still frame (widget, complication, notifications, share cards). Nothing in §3 to §12 changes."
4. `docs/art/decision-log.md`: set AD-010's status to accepted with origin USER and value "C painterly", dated 2026-09-06; add AD-011 (USER, accepted): live RealityKit render on the phone, bake for stills.
5. `docs/roadmap/production-schematic.md`, §5: remove the rows for multiplier stacking, lamp stacking, style anchor, bake location, onboarding, and the deploy window; add rows: "Flee unlock endurance level → FI flee (Assumption until set)", "Flexibility rate and curve → PR flexibility", "Weekend figure under the 2× ceiling → PR bonus events (1.5× until changed)", "Whether the strength term is inside base XP for Move Points and drops (Assumption A1) → IN strength term". Add a dated paragraph at the end of §6 naming the grill and this plan.
6. `docs/lessons-learned.md`: append "## The economy rule failed its own formula (2026-09-06)\n\nFour world-map designs were rejected for 'paying differently for different training' while `P = 1 + 4(L/99)²` paid an identical set 2.8× more in a strong skill than a weak one. A rule that the core formula cannot pass is not a rule; it is a preference wearing one. The lesson is to compute the rule's own test against the existing numbers before rejecting anything on it. The replacement, the speech rule, is checkable by a scan, which is why it survived."

- [ ] **Step 6: Commit, release, pull request**

```bash
git add ironroad-app-spec.md README.md HANDOVER.md docs
git commit -m "Docs: the grill decisions corrected in one pass" \
  -m "Spec, README, HANDOVER, pitch, two product designs, the character contract, the decision log, the schematic and lessons-learned no longer contradict docs/product/2026-09-06-grill-session-decisions.md." \
  -m "Co-Authored-By: Claude Fable 5.1 <noreply@anthropic.com>"
python3 tools/roadmap/claim.py qa-grill-session-plan --release merged --evidence docs/product/2026-09-06-grill-session-decisions.md docs/superpowers/plans/2026-09-06-grill-session-pivots.md
```
Then the pull request, the merge, and `push_roadmap_to_master.sh`.

---

### Task 3: Commission the sub-plans

Nine plans, each written with `superpowers:writing-plans` from the decisions document and the brief below, each executed subagent-driven (Fable plans, Sonnet implements, Opus reviews against the plan). Waves follow decision 15. A plan is not finished until it names its QA affordance and its assumptions.

**Wave 0, now, no code:** Ollie starts the Apple developer setup (`nt-apple-setup`: App IDs, the APNs key, signed builds). Tasks 1 and 2 of this plan land.

**Wave 1, this week:** `qa-python-toolchain` (the character, world and art suites under `scripts/test.sh` or a sibling local gate; no hosted CI). The avatar line is on master since PR #28; the fights line's remaining branch (`worktree-fights-and-loot-wip`) is superseded by the fight-hand plan and is pruned, not merged.

**Wave 2, before any deploy:** plans S1 to S4.

**Wave 3:** `pl-deploy-energy-push` once, then `nt-closed-app-proof`.

**Wave 4, the game:** plans G1 to G5, in any order that respects `depends`.

#### Plan S1: `2026-09-07-scoring-version-and-projection.md`

Nodes: `in-scoring-version`, `in-projection`, `nt-rollback`, `wd-move-points-projection`, `it-drop-reroll`. Size L. Depends on nothing unbuilt.

Design points the plan must honour:
- `ScoringVersion` registry in `IronroadCore`: an enum of versions, each naming its `LiftingXP.Constants`, `MuscleGroupAttribution.Constants`, `MuscleMemory.Rules`, `SkillDecay` table and, once S2 lands, the strength term. `v1` is today's formula; S2 adds `v2`.
- Migration `v23-scoring-version`: `workout_log.scoring_version TEXT NOT NULL DEFAULT 'v1'`; a `projection_run` table (`id`, `started_at`, `finished_at`, `reason`, `from_workout_id`, `workouts_replayed`, `levels_changed_json`). No `ALTER TABLE … ADD COLUMN … CHECK` (`MigrationPortabilityTests` forbids it).
- The projection: a pure function in `IronroadCore`, `Projection.replay(stream: [ScoredWorkoutInput], versions: ScoringVersion.Registry) -> ProjectionState` producing per-skill XP events, peaks, decay events, muscle-memory events, fitness level and the Move Point award list, deterministic and order-independent for the same stream. The persistence layer materialises `ProjectionState` into the existing `xp_event`, `skill_decay_event`, `muscle_memory_event` tables inside one transaction, replacing rows from the first changed workout onward, never touching rows before it.
- Trigger: `WorkoutReconciliationService` already records `edited` and `deleted` revisions; S1 makes a recorded revision start a replay from that workout's date. Manual trigger: none in production; the QA server gets `POST /dev/projection/replay {fromWorkoutID}`.
- What never replays, pinned by tests: `journey_spend`, `journey_node_event`, `journey_gather`, `fight`, `bag_item`, `pile_item`, `shop_transaction`, `session_drop` rows with `opened_at`, `skill_pet`. A test that replays a stream where a pet's odds would fall to zero must still find the pet owned.
- Unopened `session_drop` rows re-roll: same `SeededStream` name, the corrected `baseWorkoutXP`; a row that was a win and becomes a loss is deleted; a loss that becomes a win is inserted. Opened rows untouched.
- Move Points: `Journey.balance` already folds awards minus spends; S1 makes the awards come from the projection and lets the result go negative. `POST /journey/spend` answers `409 insufficient_balance` while negative; `GET /journey` reports the negative figure.
- Rollback notification: when a replay lowers any level, write one `game_event` of kind `revision` with content version 2 carrying the skills that moved, the old and new levels and the reason (`hevy_edit`, `hevy_delete`, `weigh_in`, `rescore`); one push per registration via the existing outbox; the iPhone shows it in the inbox with its own copy. A replay that only raises levels writes an ordinary outcome for the corrected workout.
- Energy is an input, not a projection: the terminal Energy tier on each workout is read as a fact.

Tests to name: `ScoringVersionTests.everyVersionResolvesConstants`; `ProjectionTests.replayIsDeterministic` (two runs, identical state); `ProjectionTests.replayIsPathIndependent` (whole stream versus resume from workout k); `ProjectionTests.mistypedWeightCorrected` (the 300 kg case from decision 4: after correction, `I` for the later sets returns to 0.679 and XP to within one unit of the honest figure); `ProjectionTests.stampedVersionWins` (a constant change under `v2` leaves a `v1` workout's XP unchanged); `SQLiteProjectionTests.worldStateNeverReplays` (one assertion per table above); `SQLiteProjectionTests.unopenedDropsReroll`; `SQLiteProjectionTests.openedDropsNever`; `JourneyTests.balanceMayGoNegative`; `JourneyRouteTests.spendRefusedWhileNegative`; `RevisionOutcomeTests.levelDownWritesOneRevision`; `ProductionRouterDevRoutesTests.projectionReplayIs404InProduction`.

QA affordance: `ironroad-qa projection replay --from <workout>` wrapping the dev route, and `ironroad-qa send` gaining `--edit <fixture> --set <n> --weight <kg>` to replay a captured session with one set altered, so the mistyped-weight story is a two-command demo.

Assumptions to flag: the reasons enum; content version 2's copy; whether a replay that changes nothing writes a `projection_run` row (this plan says yes, for audit).

#### Plan S2: `2026-09-07-strength-term-and-body-mass.md`

Nodes: `pr-weigh-ins`, `in-strength-term`. Size M. Depends on S1 (`ScoringVersion.v2`).

Design points:
- `body_mass_reading` table (`v24-body-mass`): `user_id`, `measured_at`, `kilograms`, `source` (`configured`, `healthkit`, `manual`), unique on `(user_id, measured_at, source)`. The phone submits readings through a route shaped like derived awards: `POST /body-mass` with a client id, idempotent, `409` on a changed body.
- `bodyMassKilograms(for:at:)` becomes "the reading nearest before `at`, else the configured value"; every `workout_log` row stores `body_mass_kg` used (`v24`).
- `ScoringVersion.v2` adds `strengthExponent = 0.5` and the term `S = (e1RM / bodyMass)^exponent` applied per set, where `e1RM` is the set's Epley estimate. Bodyweight exercises already fold body mass into the load, so `S ≥ 1.0` for them; the plan must show the calibration table for pull-ups and dips and flag it (**Assumption A2**) rather than special-case silently.
- A new reading whose date precedes workouts scored with a different mass triggers a replay from the earliest such workout (S1's trigger, reason `weigh_in`).
- Strength standards already use "body mass on the day"; they switch to the readings table and keep the configured fallback.

Tests to name: `StrengthTermTests.twiceBodyweightEarns2_6xThirdBodyweight`; `StrengthTermTests.cutBuysNoise` (the 80 kg / 140 kg case: 1.323 → 1.359); `StrengthTermTests.firstSessionLandsNearLevel12` (decision 7's shape: I = 1.0, mass 0.4 × bodyweight, factor 0.63); `StrengthTermTests.v1WorkoutsUnchanged`; `SQLiteBodyMassTests.nearestReadingBeforeWorkout`; `SQLiteBodyMassTests.weighInReplaysStaleSessions`; `BodyMassRouteTests.idempotentOnClientID`.

QA affordance: `ironroad-qa weigh-in <kg> --at <date>` posting through the real route.

#### Plan S3: `2026-09-07-prayer-credited-minutes.md`

Node: `pr-flex-prayer` (the prayer half). Size M. On device; submits through `POST /awards/derived`, source `healthkit.mindful-minutes`.

Design points:
- `CardioXP.Constants`: `prayerXPPerMinute = 136`, `prayerFullRateMinutes = 60`, `prayerHalfRateMinutes = 30` (so 90 total, 75 credited); a pure `PrayerCredit.credited(minutes: [Interval], sleep: [Interval], day: Day) -> Double` that unions mindful intervals, subtracts sleep overlap, then applies the curve per local day.
- Sleep intervals come from the same anchored `sleepAnalysis` query the Energy feature already runs, only when sleep recovery is enabled; when it is off, no exclusion applies (**Assumption A3**, flag).
- One derived award per local day, id `derived-<uuid>` as today, `occurredAt` the day's last credited minute.

Tests to name: `PrayerCreditTests.tenMinutesADayIsLevel66InAYear` (136 × 10 × 365 ≥ 496,254); `PrayerCreditTests.ninetyMinutesCredits75`; `PrayerCreditTests.sleepOverlapExcluded`; `PrayerCreditTests.dayBoundaryIsLocal`; the `pr-flex-prayer` node's existing test pinning level 57 is deleted with the constant it pinned.

QA affordance: a Simulator Health fixture of mindful minutes plus a sleep interval overlapping it; the walkthrough in `docs/operations/qa-rig.md` gains the step.

#### Plan S4: `2026-09-07-vocabulary-scan.md`

Node: `qa-vocabulary-scan`. Size S.

Design points:
- `FightCopyPolicy` generalises to `DisplayCopyPolicy` in `Apps/Shared/Orchestration`: the banned list becomes training actions (exercise names from the Hevy template library cached at build time, load words `kg`, `lb`, `plate`, rep and set counts as patterns, frequency words `daily`, `weekly`, `every day`, `session`, `workout`, `rest day`); muscle groups, skill names and modality words leave the list.
- Every string table the app ships (fight copy, outcome content catalogue, prologue, gate copy, notifications) passes through it in a test that enumerates them; the world contract's W-COPY-01 list narrows to match.
- FLEE stays FLEE on the button by Ollie's choice, not by the scan.

Tests to name: `DisplayCopyPolicyTests.allowsSkillNamesAndRequirements` ("Haul · Back 60", "Flee · Endurance 30" pass); `DisplayCopyPolicyTests.refusesTrainingActions` ("do some calf raises", "three sets of eight", "train legs twice a week" fail); `DisplayCopyPolicyTests.everyShippedStringPasses`.

#### Plan G1: `2026-09-08-open-encounter-and-flee.md`

Nodes: `fi-open-encounter`, `fi-flee`. Size M + M. Depends on the fight line on master.

Design points:
- `fight` table gains nothing; "open" is `submitted_at IS NULL`. `POST /fights` answers `409 encounter_open {fightID}` when one exists for the user; `GET /fights/open` returns the open fight's seed, species and snapshot input so the phone rebuilds the identical board; the client resumes rather than reopens. A crash costs nothing; quitting achieves nothing.
- `CombatRules.v3`: `pursuit` on every species (bosses 20/45/70 by tier, lesser species per biome, **Assumption**), `fleeBaseChance = 0.5`, `fleePerEndurancePoint = 0.01`, `fleeFloor = 0.15`, `fleeCeiling = 0.90`, `fleeStaminaCost` (**Assumption**, 2), `fleeUnlockEndurance` (**Assumption**, 20, until Ollie sets it). Escape reads the endurance level only; `escapeThreshold` and `character.escape` are retired. On failure the monster's chosen move resolves uncontested, then the turn continues. The golden fingerprint moves once, in the commit that names these numbers.
- The fight screen's Flee button shows "Flee · Endurance N" when locked and the percentage when unlocked; both strings pass the scan.

Tests to name: `FightRouteTests.secondOpenIs409`; `FightRouteTests.resumeReturnsSameSeed`; `FightPropertyTests.fleeFloorHoldsAgainstTier3` (endurance 99 versus pursuit 70 → 0.79; endurance 1 → 0.15); `FightStateTests.failedFleeGivesFreeTurn`; `FightStateTests.fleeCostsStamina`; `FightEngineTests.golden` re-pinned once; `FightCopyTests.fleeStringsPassTheScan`.

QA affordance: `ironroad-qa fight replay` gains a `--flee-at-turn n` fixture; `ironroad-qa fight open` prints the open encounter.

#### Plan G2: `2026-09-08-region-tiers.md`

Node: `wd-region-tiers`. Size L. Depends on S1 (Move Points as projection) and `fi-bosses`.

Design points:
- `WorldMapRegion` gains `tier` and `movePointsPerLeg`; `Journey.Constants.regionLegCounts` becomes a table of `(regionID, tier, legs, costPerLeg)`; the Lowlands is tier 1 at cost 1. A second authored region at tier 2 (cost 2, **Assumption**) exists before the generator's Swift port; when `wd-generator-swift` lands, generated regions carry the same fields.
- `region_progress` table (`v25`): `user_id`, `region_id`, `boss_defeated_at`; world state, never replays. `POST /journey/spend` into a region whose predecessor's boss is undefeated answers `409 region_locked`. Defeating a boss (a `fight` row with `outcome = won` against a boss species) opens the next region in the same transaction.
- Respawn: dens already re-open; the pedlar already rotates by UTC day; gathers already roll per arrival. The plan proves all three with tests rather than building them again.

Tests to name: `JourneyTests.legCostByTier`; `JourneyRouteTests.nextRegionLockedUntilBoss`; `SQLiteFightStoreTests.bossWinOpensNextRegion`; `SQLiteProjectionTests.regionProgressNeverReplays`; `GatherTablesTests.arrivalRollsAgain`; `ShopTests.stockRotatesByDay`.

QA affordance: `ironroad-qa fight replay` with the boss fixture, then `ironroad-qa journey` printing the unlocked regions.

#### Plan G3: `2026-09-08-session-multipliers-and-lamps.md`

Nodes: `pr-level-multiplier`, `pr-bonus-events`, `pr-comeback-neglect`, `it-lamps`, `it-potions`. Size M + M + M + M + S. Depends on S1 (`ScoringVersion.v2` or `v3`).

Design points:
- `P` lands in the projection under the scoring version, evaluated against the level at that workout's position in the stream (S1 makes this replayable). Move Points keep reading base XP before `P` (`JourneyTests.baseSetXPIsUnscaledByLevel` stays).
- Multipliers compose as a product on the session: Energy tier × comeback (2× after seven idle days) × muscle memory (2× below a held level) × weekend (1.5×, constant `bonusWeekendMultiplier`, with a `precondition(multiplier <= 2.0)`) × gear (the Barbell's 105/100). The neglect bonus substitutes the lifting average's `P` for a skill more than ten levels below it. All in `ScoringVersion.v3` constants.
- Bonus weekends: a `bonus_weekend` table with `starts_at`, `ends_at`, `announced_at`; drawn monthly by a seeded stream keyed to the user and month; announced Friday through the outbox as a new content kind.
- Lamps: `POST /bag/lamps/spend {lampID, skill}` applies one lamp; `POST /bag/lamps/spend-batch {lampIDs, skill}` applies them sequentially in one transaction, each at the level cost after the previous one; the response lists each application. Lamp XP is granted XP (the second column); it never enters the pet curve or the neglect test.
- Potions: `POST /bag/potions/drink {itemID, skill?}`: Preservation pauses one skill's decay for three days (a `skill_decay_pause` row the decay projection reads); Bonus XP marks the next scored session 2× (a `pending_multiplier` row consumed by the next award).

Tests to name: `LevelMultiplierTests.quadraticShape` (1.0, 2.02, 5.0 at levels 1, 50, 99); `MultiplierStackTests.worstCaseIs6_93` (1.1 × 2 × 2 × 1.5 × 1.05); `MultiplierStackTests.weekendCeilingIsEnforced`; `ComebackTests.firesAtSevenIdleDays`; `NeglectTests.borrowsAveragesP`; `LampTests.batchSpendIsSequentialAndNeverWorthLess`; `LampTests.fiveStandardNeverMakeARadiant`; `PotionTests.preservationPausesDecayThreeDays`; `PotionTests.bonusDoublesNextSessionOnly`.

QA affordance: `ironroad-qa clock advance 7d` then `send` proves comeback; `ironroad-qa weekend start` opens a weekend on the QA server through a dev route; lamps and potions are spent through the real routes.

#### Plan G4: `2026-09-08-onboarding-prologue-backfill.md`

Nodes: `sh-onboarding`, `in-backfill`, `sh-prologue`. Size M + S + M. Depends on S2 (body mass capture) and S4 (the scan).

Design points:
- Onboarding: server URL and keys (today's connection screen), body mass (typed, or from Health with permission), Hevy connected, then `POST /onboarding/backfill` which lists the user's recent Hevy workouts (the client already pages `/v1/workouts`, size 10) and scores the most recent one dated within fourteen days through the ordinary ingest path, idempotent on workout id; older ones are ignored, by test.
- The prologue: a scripted sequence on install day (the map, the character at level 1, the first tile moving, the bag, the road) whose every string sits in a table the scan enumerates. It runs once; `UserDefaults` remembers.
- Headline placement (decision 14): Home and the widget lead with total level; fitness level moves to the character and fight screens; aerobic efficiency's home is the endurance detail (`pr-aerobic-efficiency` builds the number; this plan reserves the slot).

Tests to name: `BackfillTests.mostRecentWithinFourteenDaysOnly`; `BackfillTests.idempotentOnWorkoutID`; `PrologueCopyTests.everyStringPassesTheScan`; `OnboardingTests.bodyMassRequiredBeforeBackfill`; a UI smoke test `testPrologueRunsOnceAndShowsThreeTilesMoving`.

QA affordance: `ironroad-qa reset` then the onboarding walkthrough in the Simulator, with a captured fixture standing in for the backfilled workout.

#### Plan G5: `2026-09-08-realitykit-character.md`

Nodes: `ch-realitykit`, `ch-style-anchor` (the concept stage), `ch-bake-location` (stills). Size L + S + S. Depends on the avatar line (on master) and the art pipeline contract.

Design points:
- `Apps/Shared/Avatar` gains a RealityKit path: load the body glTF (converted to USDZ at build time by a script under `tools/character/`, deterministic, hashed in the manifest), apply the six display channels as shape-key weights from `IronroadCore`'s Swift port, attach garments and props by socket, drive the seventeen clips, light from the world's rig for the hour. The journey camera is the contract's follow camera at (0, 3.5, −5) m, 40° vertical field of view.
- Painterly style: a material and post pass (edge darkening, stepped shading, a paper grain) parameterised in one place; the critique rubric's "style fit" attribute judges it from the game camera at both profiles.
- The bake tooling keeps the stills job: the widget, complication and notification frames are rendered by the existing pipeline on the Mac and bundled; `ch-app-loader` becomes their consumer.
- Style anchor: three painterly candidates through the concept stage with `.prompt.txt` sidecars; Ollie chooses; the chosen file lands as `design/style/character.png`; the decision log gets its row.

Tests to name: `AvatarChannelsTests.swiftMatchesPythonGoldenVectors` (existing, stays); `RealityKitAvatarTests.sameKeySameMesh` (two loads of one appearance key produce identical vertex buffers); `RealityKitAvatarTests.transmissionAtLeast0_35UnderPlate`; the art validator `T-ART-01..05` on the new concept files; a Simulator smoke test that the journey view renders the character at level 1 and at the golden vector without a frame drop below 30 fps on the reference simulator (**Assumption**: the simulator stands in for the device floor until a signed build exists).

QA affordance: `IRONROAD_AVATAR_LEVELS=<15 ints>` launch argument to render any skill vector in the Simulator; no server state involved.

---

## Open decisions after this plan

| Decision | Blocks | Default until taken |
|---|---|---|
| Flee unlock endurance level | `fi-flee` | 20 (Assumption) |
| Flexibility rate and curve | the flexibility half of `pr-flex-prayer` | none; prayer ships first |
| Weekend figure under the 2× ceiling | `pr-bonus-events` | 1.5× |
| Strength term inside base XP for Move Points and drops (A1) | `in-strength-term` | inside |
| Bodyweight exercises under the strength term (A2) | `in-strength-term` | no special case; table shown |
| Sleep-overlap exclusion when sleep recovery is off (A3) | `pr-flex-prayer` | no exclusion |
| Reforging as the coin sink | `wd-reforge` | unchanged |
| Accounts and per-user Hevy keys | `pl-accounts` | out |

Not yet grilled, per the decisions document: the fight system in detail, the collection log and clue scrolls, the notification outbox, the shop economy, the Watch beyond push, the cardio calibration. None of the plans above depends on their outcome.

---

## Self-review

**Spec coverage.** Decision 1 → S4, Task 2 (spec §Architecture, pitch, world doc), tree summaries for shortcuts and bosses. Decision 2 → G3, Task 2 (spec *Freedom to combine*). Decision 3 → G3 lamps, Task 2 (spec *Bag*). Decision 4 → S1, Task 2 (spec *Architecture*, README, HANDOVER, pitch commitment 5). Decision 5 → S1 versions, Task 2. Decision 6 → S2, Task 2 (spec formula and weigh-ins, pitch §8.5). Decision 7 → G4 and `in-backfill`. Decision 8 → S3, Task 2 (spec prayer). Decision 9 → G2, Task 2 (world doc, pitch §5.4). Decision 10 and 10a → G1, Task 2 (fight doc, HANDOVER). Decision 11 → G5 anchor, Task 2 (decision log, contract §13.24). Decision 12 → no work; contract unchanged; Task 2's §13.24 says so. Decision 13 → G5, tree (`ch-realitykit`, `ch-bake-location`), Task 2 (contract, pitch §0). Decision 14 → G4, tree (`sh-onboarding`, `pr-aerobic-efficiency`), Task 2 (spec *Screens*). Decision 15 → wave order, tree (`pl-deploy-energy-push` blocker, `nt-apple-setup` note). "What is now false" table → every row has a Task 2 step. "New work created" list → every item is a node in Task 1. "Still open" → the table above.

**Placeholder scan.** No "TBD"; every sub-plan names its tests, routes, tables and constants; open numbers are marked Assumption with a default.

**Type consistency.** `ScoringVersion` (S1) is the registry S2 (`v2`) and G3 (`v3`) extend; `Projection.replay` (S1) is what S2's weigh-in trigger and G2's region progress test exercise; `DisplayCopyPolicy` (S4) is what G4's prologue test and G1's Flee strings call; `CombatRules.v3` (G1) supersedes `v2` and is the only fight-rules change in this plan.
