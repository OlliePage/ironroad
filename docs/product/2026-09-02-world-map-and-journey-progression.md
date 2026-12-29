# World Map and Journey Progression — Product Design

**Date:** 2026-09-02

**Status:** Proposed. Not binding. Nothing in this document overrides
`ironroad-app-spec.md` or `docs/product/2026-09-02-energy-and-sleep-recovery.md`,
and no constant here has been calibrated against real training data.

**Related product authority:** `ironroad-app-spec.md`, especially the
no-coaching boundary, Bonus XP Events, Drops, Rewards and Screens;
`docs/product/2026-09-02-energy-and-sleep-recovery.md` for the Energy resource.

**Concept art:** `design/world/` (see its README for what each plate
establishes and what is wrong with it).

> **Amended 2026-09-06 (grill decisions 1, 4, 9, 22, 32, 33, 34).** The four
> designs this document rejected as prescription are permitted again; the
> economy rule they failed was withdrawn. Move Points are a projection and
> may go negative after a correction. Regions are tiered behind bosses with a
> per-tier leg cost, and the current region never runs dry. Coins are
> deleted: Move Points in fixed-point thousandths are the one currency, junk
> sells for fractional points by rarity, buying costs four times selling, and
> the death pile is priced in points. *Coins and the shop* below describes
> what was built and is being replaced. The equipment catalogue expands to a
> full tier ladder authored one tier per region, sixty to seventy pieces on
> the five heavy slots plus a smaller set of distinctive light-slot pieces;
> reforging is removed, its job replaced by catalogue depth (decision 32).
> The world generator reads the last ninety days of XP by skill rather than
> lifetime totals, so a maxed grid still has shape (decision 33). A biome
> simply appears the first time; afterwards the compendium may say what it
> follows, never before (decision 34).

## Summary

Ironroad gains a travelled world. A completed workout earns **Move Points**, a
small banked countable resource. The user opens the app and spends Move Points
to walk an avatar along a branching route through an authored region. Campfires,
merchants, treasure and events sit on that route. At the end of the region a
boss stands with a health bar that successive workouts chip down.

Skill levels drive three combat statistics, so training makes the user hit
harder and die less. A boss can kill them. Death costs no XP and no levels, but
it drops their items where they fell, sends them back to the last campfire, and
starts the pile rotting until they cover the ground to reclaim it.

The map becomes the app's base layer. The skill grid, workout log, bag and
settings become overlays drawn over it.

The map never tells the user what to train. Distance is unfiltered session XP.
Route choice selects a destination and its rewards, never a training modality.
No surface instructs the user to perform any skill, muscle group, modality or
session.

## Product rationale

Three problems this solves, in order of importance.

**It answers "why level up?"** Today a level buys cosmetics and moves you along
a pet curve. This design gives levels two jobs, matching the two OSRS uses.

Levels buy **access**: at 70 quads the scarp is climbable and a three-leg detour
becomes one. Access is the only reward class that compounds without inflating
anything, because it opens a door rather than multiplying a number. It sits
inside the existing prohibition on permanent XP multipliers rather than against
it.

Levels also buy **capability**: a higher max hit, better accuracy, and a lower
chance of dying to a boss. This is the answer OSRS actually gives — you train
because it makes you able to kill the thing that killed you. Neither job
requires the app to tell anyone what to train.

**It solves the late-game flatline.** The RuneScape curve is exponential by
design and the spec is right to keep it — level 92 being halfway to 99 is the
property that makes the late game an achievement. But `setXP = reps × 100 ×
I^2.5` is *intensity-relative*: `I = weight / e1RM_best` stays roughly constant
as the user gets stronger, and the MyZone bands are percentages of the user's
own max heart rate. Session XP is therefore approximately **scale-free** — a
hard session pays about the same at level 40 and at level 90.

Distance travelled per session is consequently constant for the user's entire
training life, while the grid slows to a crawl by design. The map is the number
that still moves at level 85. This is the strongest argument for the feature and
it costs nothing to obtain: it falls out of a formula already shipped.

That property now has to be defended rather than assumed. The spec has since
made `P` binding, which deliberately breaks scale-freeness for XP in order to
make the late game playable. Move Points are computed before `P` precisely so
the map keeps the property that XP has given up.

**It creates a reason to open the app after training.** Banked Move Points wait
to be spent. This is the same instinct the spec already expresses in "drops are
opened, not revealed" — the reward is held until the user comes to collect it.

A fourth, smaller benefit: a visible avatar whose gear changes gives equipment a
purpose that cannot perturb the append-only XP ledger, which resolves a
long-standing discomfort about `EquipmentXPBoost` writing into awards.

## The no-coaching boundary

`ironroad-app-spec.md` states that the app reports and does not tell the user
what to train. A map is the kind of feature that erodes that quietly, so the
rejected designs are recorded here alongside the accepted ones.

**Rejected — route affinity.** An earlier model had each leg favour certain
skills: matching XP at full rate, other XP at half. Rejected because it makes
the app pay differently for different training, which is prescription however
it is dressed. It would also actively take the user off a training plan they had
chosen for reasons the app knows nothing about.

**Rejected — boss weaknesses.** "Armoured against cardio, brittle to sets above
85%" is the same objection in a costume. Rejected for the same reason.

> **Reversed on 2026-09-03** by
> `docs/product/2026-09-03-journey-view-and-living-world.md`, which reinstates
> boss weaknesses on two layers: gear matchups, which cost no invariant, and a
> lean toward one combat statistic, which is the prospective part and is traded
> deliberately. The reasoning and the four constraints placed on it are recorded
> there. This paragraph is kept rather than deleted so the original objection
> stays legible.

**Rejected — a cardio bonus on Move Points.** The intent was that a 10 km run
should move the user further than an isolated arms session. It already does: a
50-minute run in zones 3–4 is roughly `175 MEPs × 60 = 10,500 XP` against
roughly `2,700 XP` for four working sets of curls, so the run already pays about
four times as much. The `× 60` scaling in the spec did this deliberately. An
additional multiplier would double-count a calibrated constant *and* declare
cardio worth more than lifting.

**Rejected — hard skill requirements.** A gate that blocks a route is a
requirement. A gate that shortens one is an option. Only the second is
acceptable.

**Accepted — retrospective capability.** What the user has already trained
changes what is available to them and what they are capable of. Nothing changes
what a session is worth in XP, and nothing addresses them about the future. This
is the same direction of influence the collection log and strength standards
already use.

Skill-gated shortcuts and combat statistics both sit here, and both make
specific skills mechanically useful — prayer opens water crossings, endurance
lowers death risk. That is a deliberate loosening of the original position that
no skill should ever be singled out. The boundary that remains absolute is
narrower and firmer: **the app never issues an instruction.** It may build a
world in which a level is useful. It may never tell the user to go and get one.

## Canonical terminology

| Term | Meaning |
|---|---|
| **Move Points** | Banked, countable movement resource derived from session XP |
| **Leg** | A stretch of route between two nodes, priced in Move Points |
| **Node** | A landmark the avatar lands on — campfire, merchant, treasure, event, boss |
| **Region** | A bounded map with one boss at its end |
| **Shortcut** | A skill-gated leg that saves distance and is always optional |
| **Avatar** | The user's figure on the map, with visible equipped gear |

Prefer an unambiguous code name such as `MovePoints` so the resource is never
confused with `RecoveryEnergy` or with HealthKit's move ring.

## Behavioural model

### Move Points

```text
movePoints = round( baseSessionXP / 1,000 )
```

`baseSessionXP` is `reps × 100 × I^2.5` summed over the session, **before the
level multiplier `P`**, and after the Energy multiplier — so Fresh Legs and
Exhausted flow through to movement without a separate rule.

**Excluding `P` is load-bearing, not an implementation detail.** The spec's
binding `P = 1 + 4(skillLevel/99)²` makes a level-99 session earn five times the
XP of a level-1 one, which would make a late-game session travel five times
further and destroy the property this whole feature rests on. Distance must stay
scale-free, so it is measured on the work done rather than on what that work is
worth to a skill.

The scoring pass therefore persists both figures per set: `baseSetXP` and the
`P`-multiplied `setXP` that reaches the ledger. One extra column on the immutable
set trace, and the map reads the base one.

This makes Move Points inherit the two-phase finalisation already defined for
Energy-aware XP. A workout whose Energy outcome is still pending has **no** Move
Point value yet: it grants nothing, not a provisional amount to be corrected
later. Once the outcome is terminal — an applied tier or the neutral `1.00x`
fallback — the workout's Move Points appear exactly once. The same rule governs
boss damage. Showing a provisional figure and revising it downward would be the
one way this feature could make a hard session feel retracted.

| Session | XP | MP |
|---|---:|---:|
| Isolated arms | 2,700 | 3 |
| Heavy leg day | 9,200 | 9 |
| 10 km run | 10,500 | 11 |
| Four-hour hike | 18,000 | 18 |
| Gentle 30-minute walk | 600 | 1 |

Move Points never expire and are never capped. The spec is explicit that a
resource which cannot be saved for the right moment is a worse resource.

Movement is the **only** sink. Spending Move Points to force a locked gate is
specifically excluded, because it would undercut skill shortcuts, which are the
better mechanic.

### Movement

Legs cost Move Points. The user spends when they open the app; there is no
pre-committed heading and no route declared in advance. An earlier iteration
required the user to set a course before training, which added an append-only
heading log and an attribution rule at `startedAt`; banked points remove both.

The camera follows the avatar, so there is always travelled ground behind and
unrevealed route ahead.

Route reveals progressively, in the manner of a Duolingo path: the boss is not
visible on day one, but monsters, shops and forks appear as the user approaches.

**The reveal radius must exceed the largest plausible single spend.** If a
four-hour hike banks 18 Move Points and a leg costs 10–15, then revealing one
leg makes the choice fake — the user would be spending into darkness. Reveal at
least three legs and every branch inside them.

### Route choice

Branches differ by destination, boss, landmarks and loot. They never differ by
required training. Taking one branch forecloses the other for that region, which
is what makes the choice real.

There is no affinity, no filtering, and no penalty for training something the
current branch does not thematically care about — because the branch does not
care about anything the user trains.

### Shortcuts

A shortcut is a leg gated behind a skill level. It is always optional, and a
longer route always exists.

Shortcuts skip **travel**, never reward nodes and never a boss. This protects
the loot economy and stops a strong user outrunning the content.

Once unlocked a shortcut stays unlocked, and the unlock is a property of the
user rather than of the map: it carries to every future region. This preserves
the feeling three regions later of walking through a scarp that would once have
cost a fortnight.

Proposed traversal verbs, one per skill:

| Skill | Verb |
|---|---|
| Quads, Calves | Climb — rock faces, high ledges |
| Back, Biceps | Haul — ropes, ledge pulls, dragging an obstacle aside |
| Chest, Triceps | Force — jammed doors, boulders |
| Shoulders | Lift overhead — a portcullis, a raised gate |
| Glutes, Hamstrings | Leap — gaps and chasms |
| Core | Balance — a beam, a collapsed bridge |
| Forearms | Grip — a chain descent, a hand-over-hand traverse |
| Endurance | Cross — a moor or waste with nowhere to stop |
| Conditioning | Sprint — a timed gate, something outrun |
| Flexibility | Squeeze — grates, crawlspaces |
| Prayer | Walk on water; cross consecrated ground |

**Gate distribution matters more than it appears.** The ten lifting skills are
heavily correlated — one leg session raises quads, hamstrings and glutes
together — so a map gated mostly on lifting unlocks in clumps. The skills that
move independently are prayer, flexibility, conditioning and core. Weighting the
interesting doors toward those produces a map that opens gradually and legibly.

This is not coaching; it is where the doors happen to be. But it is a deliberate
choice and it should be recorded as one.

A locked gate displays the level it wants. That is aspirational information of
the same kind as a locked door in OSRS, not an instruction.

### Combat statistics

Levels must matter in combat, for the same reason they do in OSRS: a higher
level means a higher max hit, better accuracy and less damage taken, and that is
the reason to train at all. Without this a level 90 athlete and a level 30 one
hit a boss identically, which makes the entire skill grid decorative.

Two of the four OSRS combat concepts already exist in Ironroad and must not be
duplicated.

~~**Hitpoints is Energy.** A `0...100` pool spent by workouts and restored by
sleep is already a hitpoints-and-run-energy analogue. Do not build a second
pool.~~ **Amended 2026-09-03** by
`docs/product/2026-09-03-fights-monsters-and-loot.md`: Energy leaves combat.
Hit points are a level statistic from fitness level, full at the start of every
fight, so the person who trained yesterday is never disadvantaged on their rest
day. Energy itself is unchanged.

**Prayer keeps its OSRS role.** Prayer is not a combat statistic there; it is a
resource that temporarily buffs the others. Here the prayer level unlocks and
extends a **blessing**: one per region, boosting max hit for a single attempt.
**Amended 2026-09-03** by the same document: the blessing folds into a set of
prayers, unlocked by prayer level and cast from a pool during a fight.

That leaves three derived statistics. All are read-only projections of skill
levels; none is trained directly.

| Statistic | Derived from | Effect |
|---|---|---|
| **Max hit** | Mean of the eleven lifting levels | Damage multiplier on every attempt |
| **Accuracy** | Core, forearms, conditioning | Reduces damage variance; drives critical hits |
| **Defence** | Endurance, flexibility | Reduces the chance of death on an attempt |

A simpler alternative was considered and rejected: deriving max hit from the
existing **fitness level**, which is already the combat-level analogue and
already drags on the user's worst lifting skill via `min(lifting levels)`. It is
more honest to the spec and cannot be gamed, but it hides *why* the number moved.
Three visible statistics answer "why level up?" legibly, which is the point of
the exercise. If the three-statistic version proves gameable, the fitness-level
version is the fallback and requires no new data.

**This amends the earlier boundary.** Invariant 3 previously read that levels
change reachability only and never earning; combat statistics break that. The
line that actually survives, and that must be held absolutely, is invariant 18:
the app never issues an instruction. Skill-gated shortcuts already established
that a specific skill may be mechanically useful. What remains forbidden is any
surface telling the user what to train.

### Bosses

> **Amended 2026-09-03** by `docs/product/2026-09-03-fights-monsters-and-loot.md`:
> a boss is fought in a played, turn-based encounter that is free to start and
> reads only levels, gear and prayer. The session term in the formula below, the
> opt-in-per-session commitment, the four-to-six-attempt pacing and regeneration
> between attempts are all replaced. Killing the boss still ends the region, and
> its bag is still opened rather than revealed.

A boss has hit points. A committed attempt deals damage:

```text
damage = sessionXP × maxHit × gearDamage × accuracyRoll
```

There is no weakness table and no modality term anywhere in that calculation. A
boss is never resistant to cardio or brittle to heavy lifting, because that
would pay differently for different training.

A boss should take four to six attempts, so it is an encounter rather than a
single test.

**Attempts are opt-in, per session.** The user commits to the fight in the app
*before* training. A session with no commitment carries no risk at all and
simply moves the avatar as normal. This is the one prospective moment in the
product and it is chosen every time.

Between attempts a boss regenerates after a grace period, floored at a fraction
of damage already dealt, so time away costs ground but never the whole fight.
This is deliberately the same shape as the atrophy model — grace period, decay,
floor — and inherits an argument the spec has already settled.

Killing a boss ends the region. The boss drops a bag that is opened rather than
revealed, consistent with the existing drop treatment. The region archives and
the next one begins.

**The road runs one way** (Ollie, 2026-09-06). This is a forward-only game in
the Slay the Spire shape: you do not walk back. Checkpoints are what move the
save forward, and there are two — resting at a campfire, and killing a boss.
Everything behind the last checkpoint **archives**: it is kept as a record of
where you have been, and it is never regenerated or re-walked. A region whose
checkpoint you have not yet reached **persists** instead, and a death returns
you to its beginning, because the save has not moved. So archiving is not a
property of finishing a region; it is a property of passing a checkpoint, and
a killed boss is simply the checkpoint that also ends a region.

### Death

> **Amended 2026-09-03** by `docs/product/2026-09-03-fights-monsters-and-loot.md`:
> death is a fight played and lost rather than a probability, and Energy is not
> an input to it. Risk is shown as the enemy's card beside the character's own
> statistics. On death the three most valuable items are kept, four with the
> Protect Item prayer, and the rest drop where the character fell. The world
> guarantees a minimum gap between a boss and the nearest campfire. The rest of
> this section stands.

A boss can kill you. Removing the fail state removes the reason a boss matters:
the nervousness before an attempt, and the satisfaction of returning properly
equipped to something that has beaten you.

**Death costs no XP and no levels. Not one point.** A workout the user actually
performed can never be made retroactively worthless. Skills, levels, the
collection log, pets, strength standards and the append-only award ledger are
untouchable by any outcome on the map. This single line is what makes a fail
state acceptable in a training app, and nothing may erode it.

**Death is caused by preparation, never by inactivity.** It can only occur on a
committed attempt. Not attempting is safe forever, at no cost. A death rule
triggered by absence would be a streak mechanic in armour, punishing exactly the
rest days the atrophy design already handles honestly.

**The risk is always shown before committing.** Death is then the user's own
miscalculation rather than a surprise, which is the difference between OSRS
tension and arbitrary punishment. The commitment screen shows max hit, accuracy,
defence, current Energy, any blessing held, and the resulting estimated risk.

Death probability falls with Defence and rises with the boss's tier. Attempting
at a low Energy balance raises it, consistent with the Exhausted tier the Energy
model already applies — but every user-facing string stays game language. No
surface may imply that training while tired is medically dangerous, per the
existing prohibition on injury-risk claims.

A boss that has killed the user says so: *"The Anvil has killed you twice."*

> **Corrected 2026-12-29.** This section used to end by ruling out any loss that
> could not be recovered, because the user would delete the app "rather than
> face it". Ollie: "I don't like how you're making these soft parenting
> decisions for me... this whole soft parenting thing where you win participation
> trophies and you can never lose is just so pathetic."
> So things can be lost for good. Knocked out again before the pile is fetched,
> the traveller loses that pile for ever, and the page says so before the fight.
> XP, levels and everything named above are still never touched.

There is no permadeath and no hardcore mode: the character lives on, with every
level it has earned.

### Loot recovery

Death is also the economy's **sink**, and the design needs one. Drops currently
accumulate in a 28-slot bag forever, which means that within a year or two every
new drop is worthless and the loot table stops meaning anything. OSRS sinks gear
through death, alching and degradation. This design sinks it through death
alone, which has the advantage of paying for itself in tension.

On death:

- the avatar respawns at **the last campfire rested at**, not at the start of
  the region;
- the boss resets to full hit points;
- the user's items drop as a pile at the death site;
- the pile is reachable **without re-engaging the boss**. Collection and the
  next attempt are separate decisions.

**Recovery is a journey, not a countdown.** The pile is a distance away, priced
in Move Points, and Move Points are session XP. A harder session therefore
closes the distance faster. One more set, a longer run, an extra session in the
week — all of it is literally ground covered. The incentive the mechanic is
designed to create arrives without any clock running.

**One pile at a time.** A second knock-out before the first pile is fetched takes
that pile for good (2026-12-29). The encounter card names what is in it and says
that it goes if the traveller falls.

**The pile rots on elapsed days.** Every few days it sheds an item, **the dearest
first** (corrected 2026-12-29; it was the lowest value first, so that nobody lost
the best thing at once). What is worth fetching is what goes, so the walk back
starts today.

Illustratively: a pile forty Move Points away shedding one item every three
days. A hard week recovers it having lost its two best things. A slack fortnight
recovers almost nothing.

The existing **pause toggle** — injury, illness or planned deload, capped at four
weeks a year — suspends rot exactly as it suspends decay. This is not a
softening; it is an existing, already-capped rule applied consistently.

**The recovery incentive must reward volume and duration, never peak
intensity.** The spec is explicit that no mechanic should reward attempting a
true max single, because a badge that causes a one-rep max caused the injury. A
countdown combined with "push harder" is the classic overtraining incentive, so
this constraint is load-bearing.

It is already satisfied by the scoring formula, which needs no modification:

```text
1RM single    1 rep  × 100 × 1.00^2.5  =    100 XP  →  0 MP
5×5 at 85%   25 reps × 100 × 0.67^2.5  =  1,665 XP  →  2 MP
```

A maximal single is worth almost nothing; sixteen times more comes from the
volume session. The mechanic therefore pushes toward another set and a longer
run, and actively away from a heavier single, as a direct consequence of
`I^2.5` being intensity-relative. Any future change to that exponent must be
re-checked against this section.

### What this changes about the product

Recorded deliberately rather than discovered later: a rotting loot pile is
Ironroad's first **prospective** mechanic. Every other surface in the product is
retrospective by design — the app observes, scores, and holds no opinion about
tomorrow. Once something of the user's is out in the world getting worse, the
app has a stake in their next session.

This is still not coaching. No surface names a skill, a muscle group, a
modality or a session to perform. But it is a different product from the one
`ironroad-app-spec.md` describes, and adopting it is a choice rather than an
accident.

### Nodes

| Node | What happens |
|---|---|
| Campfire | **Set the respawn point**, show the food carried, and repair worn gear for Kinetics |
| Merchant | Sell unwanted loot for Move Points; buy gear |
| Treasure | A guaranteed drop |
| Event | A clue scroll or a lamp |
| Boss | The region's encounter |

The campfire is load-bearing, and doubly so once death exists. The spec
currently says rest days cost nothing and earn nothing, which makes rest
mechanically invisible. On a map a rest is a node the user lands on — a
legitimate move rather than an absence — without awarding any XP for not
training. Making it the respawn point goes further: resting now decides how far
back a death throws you.

**A campfire does not restore Energy** (Ollie, 2026-09-06). Energy is a
cooldown in the real world — elapsed rest and sleep restore it — and the world
does not get to write recovery. An earlier draft of the table above said a
campfire restores Energy and upgrades equipment; both are withdrawn. What it
does instead is repair worn gear.

**Repair is paid in Kinetics** (29 December 2026). The first draft said Move
Points, from before Kinetics became the one currency. Gear wears to 0 and comes
off the body, and only Kinetics repair it
([points and wear](2026-12-28-points-and-wear.md)). It can be repaired on its
own page in the inventory from the first day, so a campfire is a second place
for the same repair at the same price: no discount, and nothing free.

A campfire gives back no hit points either, because there are none to give:
every fight starts with all of them. Food is eaten in a fight, so the page at a
campfire counts what is carried and heals nobody.

The map therefore makes rest strategically valuable without awarding a single
point of XP for it, and without any surface mentioning recovery. That is the
correct way for this product to say something about rest.

### Coins and the shop

```text
workout  →  XP  →  move points
                →  drops  →  sell  →  coins  →  gear
```

Coins come from selling loot and never from training directly. One earning path
stays one earning path; the shop converts luck the user did not want into luck
they did, which reduces total dependence on drop RNG for gear.

Stock is small, fixed per visit and rotating. A shop containing everything is
not a choice.

The shop also carries exactly one **service**: reforging, which rerolls a
modifier on gear the user already owns. A reroll is a coin sink that cannot
inflate, because it swaps a modifier rather than adding one.

### Avatar and visible gear

The avatar is drawn back-facing at the map's bird's-eye angle, at a target size
around 48 pixels.

**Gear must be identifiable by silhouette at that size** — shoulder width,
cloak, helmet shape, weapon length — rather than by detail. This constrains the
paper doll to be shallow and bold: head, body, back, weapon. Fifteen fiddly
slots that all read identically from above would defeat the purpose.

An obtained pet trails one step behind.

Visible gear is cosmetic. The recommendation is to keep three stats formally
separate so appearance can never perturb the ledger:

| Stat | Applies to | Touches XP ledger? |
|---|---|---|
| Appearance | The avatar sprite | No |
| Boss damage | Boss encounters only | No |
| XP boost | Scoring, as today | Yes |

An item may carry any combination. A weapon that looks magnificent, hits hard
and grants no XP at all is a legitimate and interesting item.

### Interface

The map is the base layer and is never navigated away from. Tabs present as
overlays drawn over it.

- **Overlays do not reach the top.** A strip of map always shows, so the overlay
  reads as covering rather than replacing. That strip is also live: a workout
  landing while the user is in the bag advances the avatar behind them.
- **The tab is a toggle, not a destination.** A second press dismisses from any
  depth, as does a downward swipe.
- **Overlays keep their state.** Leaving the collection log scrolled to Back and
  returning later restores that position.
- **Overlays are one level deep.** Drilling further pushes full-screen with a
  conventional back button, accepting the loss of the map for those screens.

Translucency over dense terrain is a contrast hazard. Overlays need a real scrim
and a Reduce Transparency path, consistent with the accessibility line already
held in the Energy work.

**Apple Watch does not get the map at all.** Not a reduced map, not a node
strip — none of it. The Watch keeps its existing honeycomb launcher and its
inventory, gear and stats surfaces exactly as they are.

This is a settled decision rather than a deferral. A map is a spatial,
pan-and-choose surface, and the wrist is the wrong place to make a spending
decision the user cannot see the consequences of. Move Points bank and wait; the
user spends them on iPhone, or on iPad if that is ever supported. Nothing is
lost by waiting, because Move Points never expire.

The Watch may eventually surface the Move Point *balance* as a complication,
since a number is a legitimate glance. It never surfaces the map.

## Architecture

**The map is a projection over the existing ledger and never a source of
truth.** Move Points derive from finalised awards. Position derives from spends.
Boss health derives from damage applied. Nothing on the map writes XP, and
removing the feature entirely would leave every level exactly where it was.

The only genuinely new persisted state is an **append-only spend log**: what was
spent, when, and on which leg. Everything else replays from it plus the existing
award history, so a late webhook, a corrected workout or a reprocessed session
reconciles the way the Energy ledger already does.

Suggested placement, following the precedent set by `RecoveryEnergy`: the map
read-model belongs in `IronroadCore` as a dependency-free pure function over
awards and the spend log, so both server and app can evaluate it and it is
testable without a database.

Base workout XP is already server-authoritative and finalised exactly once, so
Move Points inherit that guarantee without a second finalisation protocol. The
spend log is user intent rather than scoring and can be phone-owned.

## Product invariants

These must survive implementation.

1. Distance is unfiltered session XP. No skill affinity, ever.
2. Route choice selects a destination and its rewards, never a training
   modality.
3. Skill levels influence reachability and combat capability. They never change
   how much XP a session earns, and no combat statistic is trained directly.
4. Every shortcut is optional and a longer route always exists.
5. Shortcuts skip travel, never a reward node and never a boss.
6. ~~Boss damage contains no modality term. No boss is resistant or vulnerable to
   a kind of training.~~ **Amended 2026-09-03** by
   `docs/product/2026-09-03-journey-view-and-living-world.md`: a boss may be
   vulnerable to a weapon type, and may lean toward one of the three combat
   statistics. The lean never gates an encounter, stays modest in magnitude, is
   spread across all three statistics over a region's roster, and is never
   described to the user in terms of skills, muscle groups or modalities.
7. **No map outcome — death included — costs XP, a level, a collection log
   entry, a pet or a strength standard. Ever.**
8. Death occurs only on a committed attempt. Inactivity can never kill, and
   declining an attempt is free and always available. **Amended 2026-09-03** by
   `docs/product/2026-09-03-fights-monsters-and-loot.md`: the committed attempt
   is pressing Fight; declining, walking past and fleeing are all free.
9. Estimated death risk is shown before the user commits, never after.
   **Amended 2026-09-03** by the same document: shown as the enemy's card beside
   the character's own statistics, the carried weapon's type against the
   weakness, and Run's lock state.
10. There is no permadeath. **Corrected 2026-12-29:** this said "and no
    unrecoverable loss of any kind". Things can be lost for good: a pile rots,
    the dearest first, and a second knock-out takes the pile not yet fetched.
    Ollie's words stand under "Death" above. Nothing invariant 7 names is ever
    lost.
11. Move Points never expire, are never capped, and have movement as their only
    sink.
12. Coins come from selling loot, never from training directly.
13. Visible gear is cosmetic and cannot perturb the append-only XP ledger.
    **Amended 2026-09-03** by `docs/product/2026-09-03-fights-monsters-and-loot.md`:
    gear also carries fight damage and defence, neither of which touches the
    ledger, and every piece names a skill and a level to equip.
14. The map is a projection; it never writes XP, and deleting it loses no level.
15. The reveal radius always exceeds the largest plausible single spend.
16. Loot recovery rewards volume and duration, never peak intensity. No mechanic
    may make a maximal single the efficient play.
17. The pause toggle suspends loot rot on the same terms and the same annual
    budget as it suspends decay.
18. No surface instructs the user what to train, including locked-gate copy,
    node descriptions, commitment screens, death copy and boss flavour text.
19. No surface implies that training while tired is dangerous, predicts injury,
    or makes any medical claim. Death copy is game language.
20. State is never communicated by colour alone, and overlays remain legible
    with Reduce Transparency enabled.
21. Apple Watch never renders the map or any spending decision. Move Points are
    spent on iPhone, and the Watch's existing surfaces are unchanged by this
    system.

## MVP sequence

**Phase 1 — Movement.** Move Point derivation, the spend log, one authored
region, the avatar, camera follow, progressive reveal, the map screen.

**Phase 2 — Nodes.** Campfire, treasure and event nodes. Drops surfaced on the
map. Campfires set the respawn point from the start, even before death exists,
so the mechanic is not retrofitted.

**Phase 3 — Combat and the first boss.** The three derived statistics, the
commitment screen with visible risk, boss hit points, damage and floored
regeneration. Death, respawn, the dropped pile and its rot. The prayer blessing.

**Phase 4 — Economy and gear.** Coins, the shop, reforging, visible gear tiers,
the trailing pet. Deliberately after death, because death is the sink that makes
an economy necessary.

**Phase 5 — Shell.** The overlay interface on iPhone. No Watch work: the Watch
is out of scope for this system entirely.

**Phase 6 — Shortcuts.** Skill gates and their permanent unlocks. Deliberately
late: they need several regions to exist before an unlock feels like anything.

**Phase 7 — Procedural regions.** The generator emits the same structure the
authored regions are hand-written instances of, so this is a data-source change
rather than a rewrite. Get that seam right in Phase 1.

## Open calibration decisions

The shape above is the proposal; these constants have no evidence behind them
and must be configurable rather than inlined.

- the `sessionXP / 1,000` conversion;
- leg cost, and whether all legs cost the same;
- boss hit points, regeneration rate, grace period and floor;
- how max hit, accuracy and defence scale from their source levels, and whether
  the three-statistic model survives contact or falls back to fitness level;
- death probability as a function of defence, boss tier and Energy, and the
  ceiling on it — a first attempt at a region's boss should be frightening, not
  a coin flip;
- distance from the respawn campfire to a dropped pile;
- rot interval, and whether rot sheds one item or a proportion of value;
- whether the blessing is one per region or one per boss, and what prayer level
  extends it;
- reveal radius, expressed in legs rather than pixels;
- region length, and therefore how long a region takes in weeks;
- shop stock size, sale prices, and reforge cost;
- ~~whether regions archive or the world persists and is revisited~~ — settled
  2026-09-06: the road runs one way, and everything behind the last checkpoint
  archives. See *The road runs one way* above;
- how many equipment slots are visible on the avatar;
- whether a region's boss must be killed to progress, or can be walked past;
- gate distribution across the fifteen skills.

## Acceptance criteria for the finished feature

- A completed workout increases the Move Point balance exactly once, and
  reprocessing that workout leaves the balance unchanged.
- A workout whose Energy outcome is pending grants no Move Points and no boss
  damage; both appear once, on its terminal outcome, and are never shown
  provisionally and then revised.
- Two sessions of identical XP produce identical Move Points regardless of which
  skills they fed.
- Spending Move Points advances the avatar and appends exactly one spend entry.
- A late or corrected workout replays into the correct balance and position
  without duplicating either.
- At least three legs and every branch inside them are visible whenever the user
  holds a spendable balance.
- A locked shortcut displays its requirement, is bypassable by a longer route,
  and becomes permanently available once the level is reached.
- A shortcut never bypasses a treasure, event or boss node.
- Boss damage contains no modality term: two sessions of identical XP deal
  identical damage regardless of which skills they fed.
- Raising a lifting level raises max hit; raising endurance or flexibility
  lowers death probability; no combat statistic can be trained except by
  training the skills beneath it.
- A boss left undamaged past its grace period regenerates toward, but never
  above, its floor, and never to full health.
- A session performed without committing to a boss carries no death risk and
  changes no boss state.
- The commitment screen shows an estimated death risk before the user commits,
  and the resolved outcome matches the statistics shown.
- On death: the avatar is at the last campfire rested at, the boss is at full
  health, the pile exists at the death site, and every skill level, award,
  collection log entry, pet and strength standard is byte-identical to the
  instant before.
- The dropped pile is reachable without committing to the boss again.
- A second knock-out before the pile is fetched takes it for good, and the
  encounter card says so first, naming what is in it. A thing is in the bag, on
  the body, in the pile or gone, and never in two of them, whatever is sent
  twice or arrives late.
- A pile sheds its dearest item first, on the configured interval, and a
  pile reclaimed before the first interval is complete.
- With the pause toggle active, rot does not advance, and the annual budget it
  consumes is the same budget decay pause uses.
- A session consisting of one maximal single yields fewer Move Points toward
  loot recovery than a normal volume session, at every level.
- No configuration of levels, gear, Energy or blessing makes death certain, and
  none makes it impossible where the risk display says otherwise.
- Selling loot is the only route by which coins enter the ledger.
- Equipping cosmetic gear changes the avatar and changes no XP, level or award.
- Deleting all map state leaves every skill level and every award byte-identical.
- Pressing an open tab returns to the map from any depth, and reopening that tab
  restores its prior state.
- VoiceOver conveys position, balance, the next reachable nodes and any locked
  requirement without relying on the map illustration.
- No user-facing string on any map surface instructs the user which skill,
  muscle group or modality to train.
