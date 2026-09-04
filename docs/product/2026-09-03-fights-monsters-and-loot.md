# Fights, Monsters and Loot — Product Design

**Date:** 2026-09-03

**Status:** Proposed. Not binding. Extends
`docs/product/2026-09-02-world-map-and-journey-progression.md` and
`docs/product/2026-09-03-journey-view-and-living-world.md`, both themselves
proposed, so this sits three proposals deep. Where it contradicts either it says
so and records why. Nothing here overrides `ironroad-app-spec.md` or
`docs/product/2026-09-02-energy-and-sleep-recovery.md`, and no constant here has
been calibrated against real training data.

**Related product authority:** `ironroad-app-spec.md`, especially the
no-coaching boundary, the fifteen skills, Headline numbers, Drops and the Bag;
the Energy document for what Energy is and is not; the world contract
(`docs/world/world-contract.md`, on branch `worktree-character-contract`) for
the node kinds, stages and boss registry this document amends; the QA rig design
(`docs/superpowers/plans/2026-09-02-qa-rig-design.md`) for the rule that every
mechanic ships with its own dev affordance and no state pokes.

**Reference games:** Pokémon on the Game Boy for the fight's shape; Old School
RuneScape for drops, equip requirements, prayers, food, death and the grind;
Baldur's Gate 3 for the model card; Slay the Spire for the spoils overlay and
the region as a scene.

## Summary

Ironroad gains something to *play*. Standing at a den, a wild encounter or the
region's boss, the user presses Fight and plays a turn-based battle in the
Pokémon shape: their character's back, the enemy's face, two health bars and a
four-way menu of Fight, Bag, Pray and Run. The fight is free to start and costs
no real-world effort. What the character brings to it — max hit, accuracy,
defence, hit points, prayers and the ability to run — is read from skill levels,
gear and the prayer level, all of which come only from training.

Fighting never earns XP and never levels anything. It earns loot: gear, coins,
food, potions and cosmetics, rolled RuneScape-style with no pity timer. Every
weapon and armour piece names a skill and a level to equip, so what a character
can wield is bounded by real life, and within that bound a well-geared character
has a large advantage. There are always two routes to a win: level up, or farm
and get lucky.

Losing costs travel. The character keeps its three most valuable items, four
with the Protect Item prayer, drops the rest where it fell, and respawns at the
last campfire, which the world now guarantees is far from the boss. Walking back
is Move Points, and Move Points are sessions.

Two rules govern everything here. **One step removed:** no session, no day and
no Energy balance ever enters a fight. **The rest-day player:** the app is played
the day after training, and nothing about that day may put that person at a
disadvantage.

## What changed, and why

The world map document resolved a boss encounter as one committed workout: the
user opted in before training, the session's XP became the damage, and a boss
took four to six sessions. That was the right shape when the map had no play in
it. It is the wrong shape once the fight is something the user does with their
thumbs, for three reasons.

- A session term drags a budget and a commitment back into a fight that is
  supposed to be recreation.
- Levels cannot be spiked; sessions can. If today's run powered today's damage,
  the play before a boss would be the biggest session you can manage, which is
  the peak-effort incentive the spec spends a section refusing.
- Immediacy is already paid for. The run moves the character along the road the
  moment it lands. The fight need not pay for the same session twice.

So the fight reads levels, gear and prayer, and nothing else. Energy, which the
world map document proposed as the fight's hit points, leaves combat entirely,
because the person most likely to be playing trained yesterday and would
otherwise open every fight half-full.

Lesser monsters are added because a region lasts weeks and one fight a month is
not a loop. Equip requirements are added because a free grind is a loot source
the spec never anticipated, and the requirement is what keeps that source bounded
by training. Fleeing, food, potions and Protect Item are added because they are
the RuneScape verbs that make a death a miscalculation rather than a coin flip.

## The two loops

```text
real world   workout → XP → levels → max hit, accuracy, defence, HP, escape, prayers
                     → Energy → XP multiplier → Move Points
                     → session drops (anything, gear included)

in-app       Move Points → travel → dens, encounters, shops, the boss
             fight → spoils (gear, coins, food, potions, cosmetics; never XP)
             loot → sell → coins → gear
```

The left loop is the only one that writes the ledger. The right loop reads it and
writes only the bag, the spend log and the fight log.

### One step removed

Nothing that happened today reaches a fight. Not the session, not the Energy
balance, not the multiplier. The fight reads three things: skill levels, which
are the smoothed sum of months; gear, which is bounded by those levels; and the
prayer level. A player who wants to be stronger in the game gets stronger in
real life, or gets lucky within the bound real life sets.

### The rest-day player

The person opening a fight is most often the one who trained yesterday. Any rule
that would disadvantage them on that day, a half-full health bar, a tired
debuff, a lower hit chance, is wrong by construction, and it is the reason Energy
left the fight. It is also the reason hit points are full at the start of every
fight rather than carried over from the last.

## The fight

### The screen

The journey camera, held. The character's back at the character mark, from the
same bake the journey view uses. The enemy front-facing at its stage mark, one
painting, since this camera is the only one that ever sees it. Two bars, the
enemy's above and the character's below, with numbers. Beneath them a four-way
menu.

| Menu | What it holds |
|---|---|
| **Fight** | The weapon's two attacks, and Parry |
| **Bag** | Food and potions from the 28-slot bag |
| **Pray** | The prayers the prayer level has unlocked, and the pool |
| **Run** | Flee, when the escape level allows it |

This is the Pokémon menu with Pray in the slot Pokémon gives to switching. Every
choice takes the turn.

### The turn

The character acts first, then the enemy, and the round repeats until one side
has no hit points or the character has fled. There is no speed statistic and no
initiative. The player always leads, which is the simpler rule and the one that
makes Parry readable.

### Fight: weapon moves and Parry

A weapon carries two attacks. Each has a **damage type**, crush, pierce, slash or
fire, and a **base power**. A maul might carry Heavy Blow and Stagger, both
crush. A spear carries Thrust and Lunge, both pierce. The attacks are the
weapon's, so choosing what to carry is the preparation the bestiary tells you to
do, and no skill name ever appears on the fight screen.

**Parry** is always present. It costs the turn, and against the enemy's next
attack it reduces damage by a factor from defence and gives a chance, also from
defence, of a full block that staggers the enemy for a round. Its value is in
reading the tell: parrying the drawn-back blow is the play, parrying a feint is
a wasted turn.

### Bag: food and potions

The bag the spec already specifies is opened inside the fight. **Food** restores
hit points. **Potions** apply a short-term buff for two or three rounds, a better
hit roll, a higher max hit, a heavier Parry, in the manner of RuneScape's combat
potions and Baldur's Gate 3's elixirs. Using either takes the turn. Both come
from fight drops, the shop and session drops, and both stack.

They are *fight-side* consumables. None of them touches XP, and the spec's Bonus
XP and Preservation potions are *ledger-side* and do nothing in a fight. The two
families share a word and nothing else.

### Pray: prayers and the pool

The prayer level unlocks prayers one at a time, at levels this document leaves
to calibration. Casting one costs points from a **prayer pool** sized by the
prayer level, full at the start of every fight and never restored during it.
That is RuneScape's drain and Pokémon's PP in one number. Prayers to author
first, in rough unlock order:

| Prayer | Effect |
|---|---|
| Protect Item | Keep a fourth item on death (see Death). Lasts the fight |
| Ward | Reduce damage taken for three rounds |
| Strength | Raise max hit for three rounds |
| Eagle Eye | Raise hit chance and crit for three rounds |
| Redemption | Restore hit points once when they fall below a quarter |

The world map document's one-blessing-per-region boost folds into these and
goes.

### Run: fleeing

Run is gated on the **escape** statistic, from endurance and conditioning, the
two cardio skills. Below a threshold that rises with the enemy's tier, Run is
shown locked with the level it wants, the same aspirational copy as a locked
shortcut. At or above it, Run is a roll whose success rises with escape and
falls with tier. A failed Run costs the turn and the enemy attacks. A successful
one ends the fight: no death, no pile, the enemy resets to full, and the
character is still at the node.

Fleeing never gains ground. It only avoids the pile. That is enough to make it
worth having and not enough to exploit: fight, flee low, fight again is a loop
that leaves the enemy exactly where it started.

### Statistics

All derived, all read-only, none trained directly. The first three are the world
map document's, kept.

| Statistic | Derived from | Effect in the fight |
|---|---|---|
| **Max hit** | Mean of the eleven lifting levels | Scales attack damage |
| **Accuracy** | Core, forearms, conditioning | Hit chance, crit chance |
| **Defence** | Endurance, flexibility | Damage taken, Parry strength and block chance |
| **Hit points** | Fitness level | Maximum hit points, full at every start |
| **Escape** | Endurance, conditioning | Whether Run is available and how often it works |
| **Prayer** | Prayer level | Which prayers are unlocked, pool size |

Fitness level is the spec's own composite, already weighted so balance matters
and the worst lifting skill drags. It is the right shape for the one number that
says how big the character is, and the three legible statistics do the
explaining.

### The type chart

The living world document's weakness table is the type chart. Every attack has
a type; every species has one **weakness** and a set of **resistances** among
crush, pierce, slash and fire. An attack of the weakness type is *super
effective*; a resisted one is *not very effective*; the rest are neutral. The
multipliers are calibration. The card reveals the weakness on first encounter,
so the second fight is the one where reading it pays.

### The enemy's turn

A species has its own moves, two or three, and a **lean** toward max hit,
accuracy or defence, exactly as bosses already do. Its attacks test the
statistic it leans on: a max-hit species hits hard and rarely, an accuracy
species hits often and crits, a defence species shrugs off weak attacks and
outlasts.

**Intent is telegraphed through behaviour, never through a number.** The engine
chooses the enemy's next move at the start of the round, before the player
acts, and a move may carry a **tell**: the sprite's animation and one line of
flavour. *The Anvil draws back.* A tell is authored per species as part of its
pattern; a boss's heaviest move always has one, and a lesser species may have
none, so the grind stays quick and the boss is a puzzle. Nothing on screen says
what the tell means or how hard the move hits. That is RuneScape's Jad rather
than Slay the Spire's intent icon: the tell is visible from the first fight to
anyone who looks, and it is the compendium that later says what it meant. Parry
is therefore a read of the species, and the first fight is where you learn to
read it.

**The hit splash is hidden until it lands.** What the telegraphed move does is
a roll: the dice, the species' attacking statistics, and the character's
defence, armour, Parry and any ward, resolved on the enemy's turn and shown only
then. Knowing what is coming never tells you what it will cost.

### Ending

A fight ends in one of three ways. **Win:** the enemy is at zero, the spoils
overlay opens, and for a boss the region ends. **Knocked out:** the character is
at zero and Death applies. **Fled:** as above. There is no draw and no round
limit.

### Luck

Randomness is the point. Hits miss, crits land, drops come early or take an
age, and streaks run in both directions. This document deliberately adds **no
smoothing on the fight route**: no pity timer on drops, no bad-luck protection on
hits, no mercy on a boss. The spec's pet curve, whose conditional form is a pity
counter, stays exactly as it is, because it belongs to the effort route where a
guarantee is owed. Nothing is owed in a fight. That asymmetry is most of what
made RuneScape's drops worth talking about.

## Monsters

### Dens

A new node kind, **den**, hosting one species chosen at generation from those
eligible for the band's biome at the region's tier or below. Walk up and
something is on the road. Engage or walk past; it is still there when you come
back, and it can be fought as many times as you like. Dens are where the grind
lives. They are optional in the sense every reward node is optional: the road
goes past them, never through them.

### Wild encounters

Woods, forests, fells and causeways are all places to stumble on something. On
each leg spent, the world rolls once per encounter window against a rate set by
the leg's biome, and if it lands a species from the same registry steps onto the
road during the walk. Engage or pass; passing is free and the encounter is gone.
The roll is keyed to the spend log entry (region seed, leg id, spend ordinal) so
replay reproduces every encounter and the app's projection rule holds.

### The species registry

Bosses already live in a registry with tier, lean, weakness, stage radius, art
id and drop table. Lesser species live in the same shape at lower stakes, with
three additions: **biome eligibility**, **moves**, and a **pattern** that says
how the species chooses among them and which moves carry a tell. A species is
one entry, and the card, the fight and the compendium all render from it. There
is no second copy to drift.

```text
species: id, name, tier, biomes, lean, weakness, resistances,
         hit_points, moves[2..3] (each with an optional tell), pattern,
         escape_threshold, art, drops, boss: bool
```

Names, moves and flavour text are display strings and fall under the world
contract's banned-vocabulary test: no muscle group, no modality, no session,
ever.

### Bosses

One per region, at its end, as the world map document has it and as Slay the
Spire ends an act. Killing it ends the region. A boss is a species with `boss:
true`, a bigger pool, a higher escape threshold and the best drop table in the
region. It cannot be grinded, because it is dead. The regeneration-between-
attempts rule goes, since a fight is a single sitting; a boss the character flees
from or dies to simply resets.

### The compendium

The living world document's four reveal states apply to every species.
*Undiscovered* is a silhouette. *Encountered* shows art, name, lean and
weakness. *Killed* shows the drops seen. *Killed n times* shows the full drop
table with rates and, for every move that has one, what its tell means: *draws
back before Slam.* The compendium counts species, and dens make the kill counts
real numbers. The tell reveal is what turns a fight you lost blind into a fight
you can read, which is the die, learn, return loop the compendium was built
for.

What a species card shows, mapped from the model cards of Baldur's Gate 3:

| Card element | Ironroad |
|---|---|
| Portrait and hit points | Art; current over maximum during a fight |
| Armour class shield | Defence rating |
| Type line | Biome and kind, for example *Fell — Wight* |
| Level line | Tier and name |
| Ability scores | Max hit, accuracy, defence, hit points |
| Conditions | Staggered, warded, and so on, during a fight |
| Resistances | Weakness, then resistances, by damage type |
| Notable features | Its moves, and their tells once revealed |
| Attributes | Escape threshold, size |
| Saving throws | Not carried over |
| Drops | Gated by reveal state |
| Record | Times fought, times killed, times it has killed you |

Layout is a design task and is not decided here.

## Loot and gear

### Two routes, one asymmetry

Workouts keep rolling the spec's drop table, and that table may hold anything:
lamps and XP potions as now, and also gear, food and fight potions. Fights roll
species drop tables, which hold gear, coins, food, fight potions and cosmetics
and **never anything that touches the ledger**. No lamp, no XP potion, no
Barbell-style boost, no pet, ever, from a fight. The free source is restricted;
the effort-priced source is not. That is the same guarantee the spec built with
session-scaled rolls, restated for a source that has no session.

### Gear stats

The world map document separated appearance, boss damage and XP boost so
appearance could never perturb the ledger. This document keeps the separation
and widens the middle:

| Stat | Applies to | Touches the ledger? |
|---|---|---|
| Appearance | The character | No |
| Damage, with a type | Weapons, in every fight | No |
| Defence | Armour, in every fight | No |
| XP boost | Scoring, as today | Yes, and only ever from the workout route |

An item may carry any combination. "Boss damage" becomes fight damage, since
there are now things to fight that are not bosses.

### Equip requirements

Every weapon and every piece of armour names **one skill and a level**,
RuneScape-style. Below it the item can be held, sold and admired, and not worn.
The requirement shows on the item and on its compendium entry, locked or not,
which is aspirational the way a locked gate showing its level is.

Two authoring rules. **An item names a skill that feeds the statistic it
affects**, which is RuneScape's own mapping: a weapon feeds max hit and names a
lifting skill; armour feeds defence and names endurance or flexibility.
**Requirements spread across skills**, the way boss leans spread across
statistics: no single skill is the gear skill, and a set's pieces do not all ask
for the same one. Which skill a given item names is content; the mapping and the
spread are what get tested.

### Gear moves the needle

A player with an optimised set and a mega-rare drop has a **distinct**
advantage, as in RuneScape. Armour is not only fashionscape. This document
explicitly rejects the softer rule, considered and dropped during design, that
gear should only tilt outcomes while levels carry them.

The reconciliation with *one step removed* is the equip requirement. Real life
sets the ceiling on what can be worn; play and luck fill the space beneath it. A
player three months from the level a boss seems to want has another way in:
farm the dens, sell what is not wanted, buy what is, and hope for the drop that
tips the fight. Both routes are real, and the guarantee is that neither is ever
closed:

> **Two routes to every win.** For every species there is a level, every skill
> held equal at it, at which a naked character beats it, and a lower level at
> which a character wearing the best gear that level allows beats it. Neither
> route is closed by any other rule.

This is a property test, not a sentiment (see Testing).

### Consumables

Food and fight potions are items in the bag with the same 28-slot limit and the
same stacking rule as lamps. They drop from fights, sell and buy at the shop,
and drop from sessions too. They never expire, per the spec's rule that a
resource which cannot be saved for the right moment is a worse resource.

### Spoils

Winning opens an overlay in the Slay the Spire shape: a banner, the bag's
contents as rows, coins first, each row taken with a tap and the whole thing
skippable. A boss's bag is opened rather than revealed, as the world map document
already has it. What the overlay shows is what the drop table rolled, and a
skipped row is gone.

### The shop

Unchanged. Small rotating stock, sell for coins, one reforge service. Stock may
now include food, potions, and gear at or above the local tier, since the equip
requirement, not the shop, is what stops a character buying its way past its
level.

## Death

### What is kept

On a knock-out the character keeps its **three most valuable items**, valued at
the shop's sell price, and **four** if Protect Item was cast in that fight.
Everything else in the bag drops as a pile at the fight's stage. The weapon is
not exempt; if it is not in the top three it is on the ground. That is
RuneScape's rule, and it is the one that makes Protect Item worth a prayer and a
valuable weapon worth being nervous about.

### The pile and the walk back

Respawn is the last campfire stood on, or the entrance. The pile is at the stage
where the fight was, or at the road position of a wild encounter, reachable
without re-engaging: collection and the next fight are separate decisions. The
walk is priced in Move Points, which are sessions. The pile **rots on elapsed
days**, lowest value first, and the pause toggle suspends rot on the same terms
as decay. All of this is the world map document's design, kept. Only the Energy
term in death risk is removed, since death is now a fight the user played and
lost rather than a probability.

### Campfires are far from bosses

The world generator gains a **minimum gap** between the region's boss and the
nearest campfire on any path to it, in legs, alongside the existing maximum gap
that keeps recovery from being hopeless. A death at the boss must cost real
ground, which means real sessions, which is the sense of loss this design wants.
Teach through failure. The lesson is legible because the card, the Run gate and
the equip requirements all say what would have changed the outcome, and none of
them says what to train.

### Risk before the fight

Invariant 9, risk shown before committing, is met by the encounter card. Before
Fight, the species card sits beside the character's own statistics, the carried
weapon's type against the weakness, and Run's lock state. That is the estimate;
the fight is the roll.

## Interface

The fight is the journey view at the encounter stage, so it is not a third
surface. The four-way menu and the bars overlay it. The bag opens inside the
fight as the same overlay it is elsewhere, restricted to food and potions. The
compendium's species page is the card. Apple Watch gets none of it, per the
world map document's settled line.

Accessibility carries the world map document's invariants: no state by colour
alone (a super-effective hit is labelled, not only tinted; Run's lock is a glyph
and a level, not a grey), overlays legible under Reduce Transparency, and the
fight's animation honouring Reduce Motion.

## Architecture

### The engine

The fight engine is a **pure function** in the shared core library, alongside
the Move Point and Energy read-models:

```text
fight(character, gear, prayers_unlocked, bag, species, seed, choices) → log
```

`character` is the six statistics projected from levels; `choices` is the
ordered list of menu selections. The log is every roll, every hit, every item
used and the outcome. Both the app and the server run the same Swift, so there
is one implementation and no parity problem.

### Seed and verification

The phone asks the server to open a fight and receives a **seed**. The phone
plays, offline from that point, and submits the seed and the choices. The server
replays through the same engine, accepts the log if it matches, and records the
outcome: kills, drops into the bag, a death and its pile. Drops are therefore
server-authoritative without the server being in the loop per turn. The seed is
issued by the server rather than chosen by the phone so that luck cannot be
rerolled. A fight needs connectivity to open and nothing else.

### The fight log

The one new persisted structure is an **append-only fight log**: seed, species,
choices, outcome, timestamp. Kill counts, compendium reveal states, the pile, the
respawn point and the drop record are all projections over it, the spend log and
the bag, the same discipline the world map document set for the spend log.
Deleting the log loses fights and drops and not one point of XP.

### The dev affordance

The standing rule from the QA rig is that each mechanic ships with the dev
affordance it needs, decided when it is designed, and that there are no state
pokes. This mechanic's affordance is **replay**: a QA fixture is a seed and a
move list, run through the real engine by the QA CLI against a species fixture.
There is no kill route, no grant-item route and no drop-table override. A
fixture that beats the Anvil is a fixture that beats the Anvil.

## Testing

- **Golden fight logs.** A fixed seed, statistics, gear and choices produce a
  byte-identical log, committed and recomputed in CI.
- **Type chart.** Every attack type against every weakness and resistance set
  yields the multiplier the table says.
- **Two routes to every win.** For every species in the registry, with every
  skill held equal, search levels upward with no gear until a fight is won over
  a majority of seeds, then search downward wearing the best gear each level's
  requirements allow; assert the second level is strictly lower and both exist.
  This is the test that fails if gear is nerfed into fashionscape or buffed into
  a level substitute.
- **Requirement mapping and spread.** Over the item registry, every item names a
  skill that feeds the statistic it affects, no skill carries more than a
  configurable share of requirements, and no set's pieces all name one skill.
- **Route disjointness.** No species drop table contains an item with an XP
  boost stat or a ledger-side consumable.
- **Escape gate.** Run is locked below the species threshold and its success
  rate is monotone in escape.
- **Tells.** In every fight log a move that carries a tell is preceded by that
  tell in the round it was chosen, every boss's heaviest move carries one, and
  no tell string contains a digit.
- **Rest-day player.** The engine's inputs contain no Energy, session or date
  field. This is a type-level test: the function signature is the invariant.
- **Copy.** Species names, move names, prayer names, item names and death copy
  pass the banned-vocabulary scan.
- **Replay.** A wild encounter is a function of the spend log entry; the same
  log yields the same encounters.

## Conformance with the binding documents

### Deliberate amendments

**Attempts are no longer sessions.** The world map document's "attempts are
opt-in, per session," its damage formula with a session XP term, its
four-to-six-attempt pacing and its regeneration-between-attempts rule are
replaced by a played fight. The prospective commitment survives as pressing
Fight; invariant 8 (death only on a committed attempt) and invariant 9 (risk
shown first) hold in their new form.

**Energy leaves combat.** The world map document's "Hitpoints is Energy" and
"attempting at a low Energy balance raises [death risk]" are removed, for the
rest-day player reason. Energy remains exactly what the Energy document binds it
to be.

**Gear is not only cosmetic.** The world map document's "visible gear is
cosmetic" holds for appearance; the boss-damage stat it already proposed becomes
fight damage, and armour gains defence. Invariant 13 survives as written, since
none of it perturbs the ledger.

**Movement remains Move Points' only sink.** Invariant 11 is untouched. The
fight is free.

**Boss weaknesses,** reinstated by the living world document, extend to every
species and become the type chart. The living world document's moves table
(parry and evade, precise strike, heavy blow, the blessing) is superseded by
weapon-carried attacks, Parry and prayers.

### Amendments to the world contract

The contract lives on an unmerged branch and is not edited here. When it is next
revised it should take:

- §2.1 node kinds, which read "extended by nothing," gain **den** with a
  `stage_den` carrying a `monster_mark` facing the character and a `pile_mark`.
- §2.8's boss table becomes a species registry with the fields above; bosses
  keep their ids and their tiers.
- §4 generation gains den placement, a per-biome encounter rate, and
  `boss_camp_gap_min` beside `camp_gap_max`.
- §13.11 stands: the encounter is the journey camera. The
  regeneration-between-attempts assumption goes.
- Whether a species' art id names a mesh or a drawing is the rendering
  document's call, not this one's.

### This document stands on unapproved ground

It extends two proposals. The spec's precedence table gains a row for it with
that said plainly. Nothing here should be built before the documents it rests on
are settled.

### Changes to the binding spec this implies

- **The drop table widens.** The spec's session table gains gear, food and fight
  potions. Its existing entries are untouched.
- **The bag gains fight-side items** and is opened inside a fight. Its 28 slots
  and stacking rule are unchanged.
- **Potion means two things.** Ledger-side (Bonus XP, Preservation) and
  fight-side (Strength, and so on). The spec's are unaffected; the word is
  shared.
- **Prayer gains a fight role.** The spec trains it from mindful minutes and
  gives it nothing to do beyond the halo; this document gives it prayers and a
  pool, still never trained by fighting.

## Product invariants

Numbered on from the world map document's twenty-one.

22. No session, day or Energy balance is an input to a fight. The engine's
    signature enforces it.
23. Fighting never earns XP, a level, a collection log entry, a pet or a
    strength standard.
24. No item that touches the ledger is ever dropped by a fight.
25. Every weapon and armour piece names one skill and a level to equip; the
    skill feeds the statistic the item affects, and requirements spread across
    skills.
26. For every species there is a naked route and a geared route to a win, and
    the geared route's level is lower.
27. Fights are free to start and cost no resource but the outcome.
28. Run is available at some escape level for every species, and fleeing costs
    nothing but the fight.
29. On death the three most valuable items are kept, four with Protect Item, and
    the rest drop where the character fell.
30. The nearest campfire to a boss is at least the minimum gap away on every
    path.
31. No smoothing on the fight route: drop rates and hit rolls are what the table
    says, with no pity and no protection.
32. Species names, moves, prayers, items and death copy never name a skill,
    muscle group, modality or session.
33. A wild encounter is a deterministic function of the spend log entry that
    produced it.
34. Intent is telegraphed by behaviour only. A tell never shows a number, and
    the hit splash of any move is hidden until it resolves.

## Open calibration decisions

None of these has evidence behind it and all must be configurable.

- Hit points per fitness level, and the curves from each source skill to max
  hit, accuracy, defence and escape.
- Base power per weapon, the crit multiplier, and the miss and crit rates at
  equal levels.
- Type multipliers for super effective, not very effective and neutral.
- Prayer unlock levels, pool size per level, and each prayer's cost and
  duration.
- Food and potion values, and potion durations.
- Escape thresholds per tier and the success curve.
- Den density per region, encounter rate per biome, and the encounter window in
  Move Points.
- Species hit points and move powers per tier; boss multiples.
- Drop rates per species, and the rare tail.
- `boss_camp_gap_min`, in legs.
- Which skill each item names, subject to the mapping and spread rules.
- Sell prices, and therefore what "most valuable" means on death.
- Each species' pattern and tells, and which lesser species carry any.

## Open questions

- Whether a wild encounter interrupts the walk animation or waits at the next
  node. Interrupting is truer to the tall grass; waiting is easier on a
  projection that must be replayable.
- Whether dens ever deplete or respawn on a timer. This document says never, on
  the grind precedent; a timer would be a clock in a design that has avoided
  them.
- Whether Redemption and similar reactive prayers resolve on the character's
  turn or the enemy's, and whether that ordering is visible.
- How the session drop table weights gear against its existing entries, since a
  table that drops a rare weapon on a light session undercuts the dens.
- Whether armour's defence stat and the defence statistic add or multiply. The
  property test constrains the answer without picking it.
- Whether a fight can be opened without connectivity by pre-issuing seeds, and
  what that costs in reroll resistance.

## Acceptance criteria

- A fight can be opened at a den, a wild encounter or the boss, played to a
  win, a knock-out or a flight, and the same seed and choices replay to the
  same log on the server.
- A knock-out keeps three items, four with Protect Item, drops the rest at the
  stage, moves the character to the last campfire and starts rot.
- No fight writes XP. Deleting the fight log leaves every level where it was.
- Every species in the registry passes the two-routes property test.
- Every item in the registry names a skill and a level, and the mapping and
  spread tests pass.
- No species drop table contains a ledger-side item.
- Run is locked below threshold with the level shown, and succeeds at a rate
  monotone in escape above it.
- The compendium reveals lean and weakness on first encounter and the drop
  table after n kills, from the registry with no second copy.
- Every generated region places its boss at least `boss_camp_gap_min` legs from
  any campfire on every path.
- All fight copy passes the banned-vocabulary scan.
- Every boss's heaviest move shows its tell the round before it lands, the
  damage is shown only when it resolves, and the tell's meaning appears on the
  card only at the killed-n-times state.
- The QA CLI replays a fixture of seed plus choices through the real engine, and
  no dev route grants an item, a kill or a drop.
