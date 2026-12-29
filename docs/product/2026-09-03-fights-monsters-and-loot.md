# Fights, Monsters and Loot — Product Design

**Date:** 2026-09-03. **Revised** 2026-09-04, evening: the four-way menu became a
hand of cards on a Stamina budget, and gathering nodes joined the road. See
"What changed, and why."

**Status:** Proposed. Not binding. Extends
`docs/product/2026-09-02-world-map-and-journey-progression.md` and
`docs/product/2026-09-03-journey-view-and-living-world.md`, both themselves
proposed, so this sits three proposals deep. Where it contradicts either it says
so and records why. Nothing here overrides `ironroad-app-spec.md` or
`docs/product/2026-09-02-energy-and-sleep-recovery.md`, and no constant here has
been calibrated against real training data.

> **Amended 2026-09-06 (grill decisions 10, 10a, 18, 19, 31, 36).** Encounters
> are server-side objects open until resolved; only one may be open;
> re-entering resumes the same seed. Run becomes Flee, an endurance gamble
> against a per-species pursuit rating with a free enemy turn on failure and a
> Stamina cost. Damage reads the weapon's named lifting skills; hit points
> read lifting and body mass; fitness level reads nothing. The five prayers
> change kind and timing, never magnitude — Stone Skin, Iron Grip, Second
> Wind, Quickening and a Stamina-Chi converter, none of which multiplies a
> number (decision 31), built on 22 December 2026 as cards under fight rules
> v6 (see *Prayers*). Creatures use shunt-forward motion rather than attack
> animations — translate to strike, jolt when hit, fade rather than play a
> death animation — with the telegraph stated three ways, always: the
> wound-up pose, an intent icon and the exact stated damage (decision 36).
> `research/art/ironroad-art-brief.md` is the current fight-screen layout and
> language. The *Run* and *statistics* sections below stand only until
> `fi-flee`, `fi-damage-skills`, `fi-hit-points` and `fi-telegraph` land.

> **Amended 2026-12-28 (`fi-progression-loot-sources`).** Ollie, 24 September
> 2026, asked whether monsters and bosses may drop gear that raises real-workout
> XP: *"monsters & bosses as well as from workouts."* They may: a win can leave a
> piece of the four lifting outfits, once for each creature a walk meets. Fights
> still pay no XP themselves, and lamps, XP potions, pets, the Barbells and the
> Prayer and Endurance gear still never come from one. How it works, and the
> proposed odds with a worked example:
> `docs/superpowers/specs/2026-12-28-fight-gear-design.md`.

> **Amended 2026-12-29 (`fi-open-fight-kept`).** The server keeps every play of
> an open fight as it is made, so no other device and no new install begins it
> again from turn one: whoever is losing goes on losing from where they were. A
> fight still open seven days after it was opened is lost in full. The card of
> an open fight says when that is; no pause puts it off.

**Related product authority:** `ironroad-app-spec.md`, especially the
no-coaching boundary, the fifteen skills, Headline numbers, Drops and the Bag;
the Energy document for what Energy is and is not; the world contract
(`docs/world/world-contract.md`, on branch `worktree-character-contract`) for
the node kinds, stages and boss registry this document amends; the QA rig design
(`docs/superpowers/plans/2026-09-02-qa-rig-design.md`) for the rule that every
mechanic ships with its own dev affordance and no state pokes.

**Reference games:** Pokémon on the Game Boy for the fight's staging; Old
School RuneScape for drops, equip requirements, prayers, food, death and the
grind; Slay the Spire for the turn, the spoils overlay and the region as a
scene; Dark Souls for stamina as the cost of every swing; Baldur's Gate 3 for
the model card.

## Summary

Ironroad gains something to *play*. Standing at a den, a wild encounter or the
region's boss, the user presses Fight and plays a turn-based battle: their
character's back, the enemy's face, two health bars and a hand of cards. The
cards are the weapon's attacks, Block, Catch Breath, the prayers the character
has unlocked and whatever food and potions the bag holds. Prayers are paid for
in Chi, everything else in Stamina. Each turn the player plays what the two
afford, ends the turn, and the enemy swings once. The fight is
free to start and costs no real-world effort. What the character brings to it —
max hit, accuracy, defence, hit points, Stamina, Chi and the ability to run — is
read from skill levels, gear and the prayer level, all of which come only from
training.

The shape is a synthesis: Old School RuneScape's progression, where gear is the
collection and levels gate it, with Slay the Spire's turn, where several plays
on a budget end in a deliberate End Turn. **Gear is the deck.** There is no
second collection, no card drop and no draw pile.

Fighting never earns XP and never levels anything. It earns loot: gear, coins,
food, potions and cosmetics, rolled RuneScape-style with no pity timer. Every
weapon and armour piece names a skill and a level to equip, so what a character
can wield is bounded by real life, and within that bound a well-geared character
has a large advantage. There are always two routes to a win: level up, or farm
and get lucky.

Losing costs travel. The character keeps its three most valuable items, four
at the Protect Item prayer level, drops the rest where it fell, and respawns at the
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

**Revised 2026-09-04, evening.** The first version of this document gave the
fight Pokémon's four-way menu and one choice a round. Ollie asked for something
closer to Slay the Spire's turn, and the resolution is a synthesis rather than a
swap. Pure deck-building was rejected because it is engaging for reasons
Ironroad cannot supply, a metagame and a constant supply of new cards, and
because a persistent deck converges on one best build while a character lasts
for months. Pure RuneScape combat was rejected because click-and-wait is thin on
a phone on a rest day. So: gear is the deck, a turn has a Stamina budget, and
the three things that touch a fight each own a different dimension, levels the
amounts, gear the kinds, play the timing. Nothing about what a fight *reads*
changed. What changed is that a turn has texture, and that the fight can show
the body's growth as three bars rather than one. Gathering nodes were added in
the same revision so that food has a place in the world and not only in a drop
table.

## The two loops

```text
real world   workout → XP → levels → max hit, accuracy, defence, HP, Stamina, Chi, escape
                     → Energy → XP multiplier → Move Points
                     → session drops (anything, gear included)

in-app       Move Points → travel → dens, gathering, encounters, shops, the boss
             fight → spoils (gear, coins, food, potions, cosmetics; never XP)
             gather → food, potions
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
left the fight. It is also the reason hit points, Stamina and Chi are full at
the start of every fight rather than carried over from the last.

## The fight

### The screen

The fight uses the approved orthographic battle treatment: the same equipped
traveller viewed from behind at bottom-left, with the enemy further away
towards the upper-right. Use `design/style/fight.png` and the current visual
standard for composition, with controls below the arena. The screen reads
top to bottom:

| Band | What it holds |
|---|---|
| **Enemy plate** | Name, tier, hit points with numbers, and a trait line: lean, then weakness and resistances as the compendium or aura sight reveals them |
| **Turn counter** | Which turn this is |
| **Stage** | The two figures, and the enemy's tell as animation |
| **Intent panel** | The tell's line of prose. What it means fills in only once the compendium has revealed it, or from Prayer 80 (aura sight) |
| **Your plate** | Hit points, Stamina and Chi, each a number over a maximum |
| **The hand** | Every card you can play, as large cards showing cost, kind and one line of effect |
| **End Turn and Run** | End Turn always; Run locked with the level it wants below the escape threshold |
| **The loadout strip** | What is worn, so the player learns where the attacks come from; and a row of seals headed CHI, one for each prayer, showing the Chi its card costs or, while it is locked, the level it wants. Tapping a seal plays its card, except Temper's, which has two. A seal stays lit while its prayer waits to be spent |
| **The Bag tile** | Takes the Map tile's place in the bottom row for the fight. Opens the bag over the stage, its food and potion stacks as cards to play |

The bag is the one thing behind a tap, as it is everywhere else in the app.
Everything else playable is on the screen at once.

The current reference frame is `design/style/fight.png`, governed by
`docs/art/visual-standard.md` (AD-027) and
`docs/product/2026-09-08-intent-only-combat.md` (AD-028). The traveller is
bottom-left and the opponent further away towards the upper-right. The
September 4 frame was retired; do not use historical scenes as design inputs.
Example numbers in the approved image are illustrative; mechanics come from
the current product amendments and code.

### The turn

A fight is a sequence of turns. At the start of each turn the engine chooses
the enemy's move, its tell shows, and Stamina regenerates. The player then
plays any cards Stamina and Chi afford, in any order, and presses End Turn. The
enemy's move resolves against Block, then defence and armour, then hit points.
Buffs tick, and the next turn begins. Only Quickening changes that order: it
puts one more turn of the player's before the enemy's move. The player always
leads; there is no speed statistic and no initiative. The fight runs until one
side has no hit points or the character has fled.

Several plays a turn is the change from the first version of this design, where
every choice was the whole round. It is what gives the read of the tell some
texture: hit twice and take the blow, hit once and Block, or catch your breath
because the tell says the next hit is small.

### Three bars

The character has three bars, each fed by a different part of training, each
full at the start of every fight.

| Bar | Means | Fed by | Spent by |
|---|---|---|---|
| **Hit points** | How much you can take | Fitness level | The enemy's hits |
| **Stamina** | How much you can do | Endurance and conditioning | Playing cards |
| **Chi** | What you can call on from the mind | Prayer level | Playing a prayer's card |

**Stamina** is a pool for the whole fight, not a per-turn allowance. It has a
maximum and a regeneration per turn, both from the two cardio levels. Cards
cost Stamina; the pool starts full and refills by the regeneration at each
turn's start, never above the maximum. A character with more Stamina swings
more often and for longer, which is what endurance is. Pacing is the fight's
core skill, and the name is the plain one because it is the word a real fight
burns. The bar is not called Energy, because Energy is the app's sleep and
recovery balance and the fight was deliberately walled off from it.

**Chi** is the first version's prayer pool, renamed: sized by the prayer level,
and full at the start of every fight. A prayer's card takes its Chi once, when
it is played, and nothing drains from turn to turn. Only Temper puts any back,
out of Stamina. The name was chosen for its flavour and for its real-world root
in the mindful minutes that train the prayer level.

Neither bar reads the session, the day or the Energy balance. The rest-day
player opens every fight with all three full.

### The hand

The hand is the cards the character can play, and it is a pure function of what
the character is wearing, the prayers their level has unlocked and what the bag
holds. **A card is never an item.** Nothing drops as a card, nothing is
collected as a card, and there is no deck to build apart from the gear the
player already collects. Gear is the deck.

| Source | Cards |
|---|---|
| **Nobody** | Punch, Kick, Block, Catch Breath. Every character has these, naked or not |
| **The weapon** | Its two attacks, which replace Punch and Kick while it is worn |
| **Armour** | No cards of its own. Raises Block's value and carries passives such as a defence rating |
| **Prayers** | One card for each unlocked prayer, after Catch Breath, and two for Temper. Paid for in Chi; see Prayers |
| **The bag** | One card per stack of food or potion, shown when the Bag tile is tapped, with the count. The card exists only while the stack does, and a play takes one |

There is no draw pile and no discard. The hand is fixed for the fight, so the
player always sees every option, and variety comes from the dice, the tell and
the species' pattern. A drawn deck is a lever this design keeps in its back
pocket: if fights ever feel samey, a deck built from the same sources adds hand
variance, and dilution becomes the natural cap on stacking, since more armour
would mean more Block cards and fewer attacks drawn.

Every card shows a cost, a kind (attack, guard, skill, Chi, food, potion) and
one line of effect. No skill name ever appears on a card, which is why a
prayer's kind reads Chi.

### Attacks: Punch, Kick and the weapon's two

Punch and Kick are crush attacks at unarmed power. Kick costs more Stamina and
carries a stagger chance. A weapon carries two attacks, each with a **damage
type**, crush, pierce, slash or fire, a **base power** and a **Stamina cost**.
A maul might carry Heavy Blow and Stagger, both crush and both dear; a spear
carries Thrust and Lunge, both pierce. The attacks are the weapon's, so
choosing what to carry is the preparation the bestiary tells you to do. Heavier
weapons hit harder and cost more Stamina, which is a trade the naked route and
the geared route make differently.

### Block and Catch Breath

**Block** is always in the hand. It costs Stamina and gives Block points for
this turn: a value from defence, raised by worn armour. When the enemy's move
resolves, Block absorbs damage first and is then gone. A Block that absorbs the
whole hit is a full block, and a full block has a chance from defence of
staggering the enemy for a turn. A staggered enemy makes no move on its next
turn: the engine chooses nothing, the intent panel reads Staggered, and the
stage shows it reeling. Block is the successor of the first version's
Parry, and its value is the same: reading the tell. Blocking the drawn-back
blow is the play; Blocking a feint is Stamina spent on nothing.

**Catch Breath** restores Stamina beyond the turn's regeneration, and it costs
the turn: it can only be the first play of a turn, and playing it ends the
turn, so the enemy gets its swing while you breathe. Breathe when the tell says
the next hit is small, never when it says big.

### Prayers

A prayer is a card, paid for in Chi once, when it is played. None of the five
changes a number: they change what happens and when (decision 31). The prayer
level unlocks them one at a time and sizes the pool.

| Prayer | Level | Chi | What it does |
|---|---|---|---|
| Stone Skin | 20 | 6 | The heavy move now wound up does nothing |
| Iron Grip | 35 | 2 | The next attack, hit or miss, reads the highest lifting level in place of the two its weapon names |
| Second Wind | 50 | Up to 10 | That many hit points back |
| Quickening | 60 | 8 | One more turn before the wound-up move lands. The move stays as shown. Once for each enemy move |
| Temper | 70 | Up to 2 | Two cards, Chi into Stamina and Stamina into Chi. One of them, once a turn |

The levels, the Chi and the limits are Claude's choices for Ollie (22 December
2026) and live in one table in the code, `PrayerRegistry`.

A prayer that is locked, that Chi cannot cover, or that would do nothing is
refused, never wasted: Stone Skin against any other move, Iron Grip where no
attack would gain, Second Wind at full hit points. No prayer draws a random
number, and none counts as a play for Catch Breath. Stone Skin and Iron Grip
wait until they are spent. A Stone Skin is lost if the enemy staggers first, and
a Quickening if a Flee fails. A quickened turn is a whole turn: Stamina comes
back, and Block and potions run down. It puts a heavy move off and never skips
it.

A fight opened under rules v5 or earlier, by a phone that has not updated, keeps
the five older prayers: Ward, Strength, Eagle Eye, Steady and Redemption, which
are switches that drain Chi every turn they stay lit.

**Protect Item is no longer a fight prayer.** Lighting it before the blow you
die to made no sense in a turn you can read, so it becomes a **perk of the
prayer level**: at and above a threshold this document leaves to calibration,
around 30, the character keeps a fourth item on death, always, with nothing to
press. It shows in the row of seals, never as a card, and on the death copy.

**Aura sight is another perk of the prayer level.** From Prayer 40 a creature's
weakness shows before the first fight, from 60 its resistances, and from 80 what
its moves mean. Whichever shows more wins, the prayer level or the compendium,
and neither ever says how hard a move will hit.

Only Temper restores Chi, and only out of Stamina. The world map document's
one-blessing-per-region boost folds into these and goes.

### Food and potions

**Food** restores hit points. **Potions** apply a short-term buff for two or
three turns, a better hit roll, a higher max hit, a heavier Block, in the manner
of RuneScape's combat potions and Baldur's Gate 3's elixirs. Each is a card in
the hand while its stack is in the bag, costs a little Stamina to play, and a
play takes one from the stack. They come from fight drops, gathering nodes, the
shop and session drops, and they stack.

They are *fight-side* consumables. None of them touches XP, and the spec's Bonus
XP and Preservation potions are *ledger-side* and do nothing in a fight. The two
families share a word and nothing else.

Food is a **floor, not a swing**: fixed heals, cheap in the shop, common from
dens and gathering. If food were what won a boss and food scaled with session
size, the play before a boss would be the biggest session you can manage, which
the spec refuses. Three sources, none of them binding, keeps that shut.

### Run: fleeing

Run is gated on the **escape** statistic, from endurance and conditioning, the
two cardio skills. Below a threshold that rises with the enemy's tier, Run is
shown locked with the level it wants, the same aspirational copy as a locked
shortcut. At or above it, Run is a roll whose success rises with escape and
falls with tier. A failed Run ends the turn and the enemy attacks. A successful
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
| **Defence** | Endurance, flexibility | Damage taken, Block value and full-block stagger chance |
| **Hit points** | Fitness level | Maximum hit points, full at every start |
| **Stamina** | Endurance, conditioning | Maximum Stamina and its regeneration per turn, full at every start |
| **Escape** | Endurance, conditioning | Whether Run is available and how often it works |
| **Chi** | Prayer level | Which prayers are unlocked, and the pool's size, full at every start |

Fitness level is the spec's own composite, already weighted so balance matters
and the worst lifting skill drags. It is the right shape for the one number that
says how big the character is, and the three legible statistics do the
explaining.

### Three axes, one purpose

Levels, gear and play all touch a fight, and the combinatorics stay under
control because each owns a different dimension.

| Axis | Owns | For example |
|---|---|---|
| **Levels** | Amounts | Hit points, Stamina and its regeneration, Chi, base accuracy and defence |
| **Gear** | Kinds | Which cards, their type, base power, Block value and Stamina cost |
| **Play** | Timing | Order, when to Block, when to Catch Breath, which prayers to spend Chi on |

Damage is card power times the type multiplier times the hit roll, reduced by
Block and then by defence and armour. Only levels and gear multiply, and the
two-routes property test already constrains them against each other. Play
chooses a card; it never multiplies a number. The play-gap test (see Testing)
proves play matters and cannot stand in for the body.

### The type chart

The living world document's weakness table is the type chart. Every attack has
a type; every species has one **weakness** and a set of **resistances** among
crush, pierce, slash and fire. An attack of the weakness type is *super
effective*; a resisted one is *not very effective*; the rest are neutral. The
multipliers are calibration. The card reveals the weakness on first encounter,
so the second fight is the one where reading it pays. From Prayer 40, aura
sight shows it before the first.

### The enemy's turn

A species has its own moves, two or three, and a **lean** toward max hit,
accuracy or defence, exactly as bosses already do. Its attacks test the
statistic it leans on: a max-hit species hits hard and rarely, an accuracy
species hits often and crits, a defence species shrugs off weak attacks and
outlasts.

**Intent is telegraphed through behaviour, never through a number.** The engine
chooses the enemy's next move at the start of the turn, before the player
acts, and a move may carry a **tell**: the sprite's animation and one line of
flavour. *The Anvil draws back.* A tell is authored per species as part of its
pattern; a boss's heaviest move always has one, and a lesser species may have
none, so the grind stays quick and the boss is a puzzle. The intent panel shows
the tell's prose and, for its meaning, a question mark. Nothing on screen says
what the tell means until the compendium has revealed that move at the
killed-n-times state, or the prayer level is 80 (aura sight). The panel then
names it and glosses it: *Heavy Blow. Big damage, unless blocked.* It never
predicts how hard the move will hit. That is RuneScape's Jad
rather than Slay the Spire's intent icon: the tell is visible from the first
fight to anyone who looks, and it is the compendium that later says what it
meant. Block is therefore a read of the species, and the first fight is where
you learn to read it.

**The hit splash is hidden until it lands.** What the telegraphed move does is
a roll: the dice, the species' attacking statistics, and the character's Block,
defence, armour and any ward, resolved on the enemy's turn and shown only then.
Knowing what is coming never tells you what it will cost, even once the panel
names it.

### Ending

A fight ends in one of three ways. **Win:** the enemy is at zero, the spoils
overlay opens, and for a boss the region ends. **Knocked out:** the character is
at zero and Death applies. **Fled:** as above. There is no draw and no turn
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

**As built (28 December 2026).** One window is one leg: every leg walked rolls
once, except the road to a den or a boss, where something already waits. The
encounter interrupts the walk, and comes before whatever the stop itself holds.
A leg walked again after a knock-out is a new spend, so it rolls again.

**Your former self.** The last leg before a region's boss that does not end at a
den holds the traveller as they were 90 days ago instead of its own roll, once
a region until it is beaten, whether the player has grown since or not. Losing
to it costs what losing to any boss does. It pays the margin and nothing else
(`docs/superpowers/specs/2026-12-28-former-self-design.md`).

### Gathering nodes

A second new node kind, **gather**: an orchard, a spring, a herb patch, a
warren, placed by the generator per biome the way dens are. Walk up and gather.
The yield is rolled from the node's table, keyed to the spend log entry (region
seed, node id, arrival ordinal), so replay reproduces it and the projection
rule holds. The yield goes to the bag: food, potions, and the odd thing worth
selling. **One gather per arrival**, so gathering again means leaving and
coming back, which is legs, which are Move Points, which are sessions. That is
the effort in gathering, and it is one step removed like everything else here.

A bigger workout gathers more through two channels without either being read
in a fight: more Move Points reach more nodes, and the session drop table, which
already scales with session size, keeps dropping food. No gather node ever
yields anything that touches the ledger, and gather tables fall under the same
route-disjointness test as species drop tables.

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

**A beaten boss stays dead** (Ollie, 2026-12-22). The server opens no new fight
with it for that player in that region, and its node is then only somewhere to
stand or walk past. If another region ends at the same boss, that one still has
to be beaten.

### The compendium

The living world document's four reveal states apply to every species.
*Undiscovered* is a silhouette. *Encountered* shows art, name, lean and
weakness. *Killed* shows the drops seen. *Killed n times* shows the full drop
table with rates and, for every move that has one, what its tell means: *draws
back before Slam.* A boss skips the steps between: it dies once, so one kill
shows everything about it (Ollie, 2026-12-22). The compendium counts species,
and dens make the kill counts real numbers. The tell reveal is what turns a
fight you lost blind into a fight you can read, which is the die, learn, return
loop the compendium was built for.

**As built (28 December 2026).** It is called the bestiary, and it is the last
part of the Log's Collections, under the pets. While the world is closed it is
not there at all. Below the creatures are the kinds of land walked so far, each
with the skills it follows ("Follows Quads, Calves and Hamstrings."), or a line
saying that it follows none. The server sends a land only once a leg of it has
been walked, and nothing says that there are others.

**The score (29 December 2026).** Every card counts the fights won, lost and fled,
and how often the creature was met in the wild and walked past, all four in one
row. Walking past stays free. It teaches nothing, so a creature never fought is
still a dark shape, but the count stands under it. The server writes one down as
the next walk sets off, while it could still have been fought before that. A den
or a boss is not counted: it waits where it is.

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
| Attributes | Not carried over: Flee stopped using the escape threshold in rules v4, and no creature has a size |
| Saving throws | Not carried over |
| Drops | Gated by reveal state |
| Record | Won, lost, fled and walked past |

Layout is a design task and is not decided here.

## Loot and gear

### Two routes, one asymmetry

Workouts keep rolling the spec's drop table, and that table may hold anything:
lamps and XP potions as now, and also gear, food and fight potions. Fights roll
species drop tables, which hold gear, coins, food, fight potions and cosmetics
and **never anything that pays XP by itself**. No lamp, no XP potion, no
Barbell, no pet, ever, from a fight. The free source is restricted;
the effort-priced source is not. That is the same guarantee the spec built with
session-scaled rolls, restated for a source that has no session.

Since 28 December 2026 a win may also leave a **lifting outfit piece**, which
raises the XP of workouts done afterwards in it. That is not free either: only a
creature the road put there counts, once for each walk, and walks are paid for
with Move Points, which are training. The server rolls for it apart from the
species table, from `FightGearOdds`. The Leather and Plate pieces that some
species tables have named since 4 September are from before outfits raised XP;
where outfits count, the server holds those back, so there is one set of odds.

### Gear stats

The world map document separated appearance, boss damage and XP boost so
appearance could never perturb the ledger. This document keeps the separation
and widens the middle:

| Stat | Applies to | Touches the ledger? |
|---|---|---|
| Appearance | The character | No |
| Damage, with a type | Weapons, in every fight | No |
| Defence | Armour, in every fight | No |
| XP boost | Scoring, as today | Yes. Lifting outfits come from workouts and fights, everything else only from workouts |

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
same stacking rule as lamps. They drop from fights, are gathered on the road,
sell and buy at the shop, and drop from sessions too. They never expire, per
the spec's rule that a resource which cannot be saved for the right moment is a
worse resource. Inside a fight each stack is a card in the hand (see The hand),
so a bag with no food has no Eat card, and the 28 slots become a real choice
between food to bring and room for loot.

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
the shop's sell price, and **four** once the prayer level has reached the
Protect Item threshold (see Prayers). Everything else, worn or carried, drops as
a pile at the fight's stage. The weapon is not exempt, and since 29 December 2026
neither is the lifting outfit; what is not in the top three is on the ground. That is RuneScape's rule, and it is the one that
makes Protect Item worth a prayer level and a valuable weapon worth being
nervous about.

### The pile and the walk back

Respawn is the last campfire stood on, or the entrance. The pile is at the stage
where the fight was, or at the road position of a wild encounter, reachable
without re-engaging: collection and the next fight are separate decisions. The
walk is priced in Move Points, which are sessions. The pile **rots on elapsed
days**, the dearest first, and the pause toggle suspends rot on the same terms
as decay. Knocked out again before the pile is fetched, the character loses it
for good: there is one pile at a time (both 29 December 2026). All of this is the world map document's design, kept. Only the Energy
term in death risk is removed, since death is now a fight the user played and
lost rather than a probability.

**As built (28 December 2026).** A pile can be picked up once the traveller has
come as far as the leg it lies on. The road only runs forward, so a pile that
ends up behind them (they woke at a campfire past it, or walked by) stays in
reach.

**As built (29 December 2026).** The outfit falls too, there is one pile, the
dearest thing in it goes first, and the pause holds it. A fight still open is the
first thing on the road at the next opening, at the turn it was left, and nobody
walks on until it is won, lost or fled. `POST /fights` opens a fight only with
what the last walk met on that leg, or with the creature of a den or a boss the
traveller has walked to. Beating the region's boss closes its road, and a pile still
on it is lost with it; the pile's card says so beforehand (decided by Claude, because
losses are to bite in full; Ollie may overrule).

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
surface. It takes the map well. While a fight is on, the shell's top row of
tiles folds away, and in the bottom row the Map tile becomes the **Bag** tile,
since there is nowhere to go mid-fight and the bag is the one thing the player
reaches for; Home, Log and Settings stay. The fleeing button reads **Flee**,
since *run* is a banned display word under the world contract's vocabulary;
the mechanic keeps the name Run. Tapping Bag opens the bag over the
stage as it opens everywhere else in the app, with its food and potion stacks
shown as cards; tapping one plays it and closes the bag. The plates, the intent
panel, the hand, End Turn, Run and the loadout strip overlay the stage. The
compendium's species page is the card. Apple Watch gets none of it, per the
world map document's settled line.

Accessibility carries the world map document's invariants: no state by colour
alone (a super-effective hit is labelled, not only tinted; Run's lock is a glyph
and a level, not a grey; a card's cost and kind are text as well as tint),
overlays legible under Reduce Transparency, and the fight's animation honouring
Reduce Motion.

## Architecture

### The engine

The fight engine is a **pure function** in the shared core library, alongside
the Move Point and Energy read-models:

```text
hand(gear, prayers_unlocked, bag) → cards
prayers(prayer_level) → prayers_unlocked
fight(character, gear, prayers_unlocked, bag, species, seed, plays) → log
```

`character` is the statistics projected from levels, Stamina and Chi among
them; `plays` is the ordered list of card plays and End Turns, and of prayer
switches in a fight from before rules v6. The hand is derived, never stored, so
there is no card table and nothing to drift from the item and prayer
registries. The log is every play, every roll, every hit, every item used and
the outcome. Both the app and the server run the same Swift, so there is one
implementation and no parity problem.

### Seed and verification

The phone asks the server to open a fight and receives a **seed**. The phone
plays, offline from that point, and submits the seed and the plays. The server
replays through the same engine, accepts the log if it matches, and records the
outcome: kills, drops into the bag, a death and its pile. Drops are therefore
server-authoritative without the server being in the loop per turn. The seed is
issued by the server rather than chosen by the phone so that luck cannot be
rerolled. A fight needs connectivity to open and nothing else.

### The fight log

The one new persisted structure is an **append-only fight log**: seed, species,
plays, outcome, timestamp. Kill counts, compendium reveal states, the pile, the
respawn point and the drop record are all projections over it, the spend log and
the bag, the same discipline the world map document set for the spend log.
Deleting the log loses fights and drops and not one point of XP.

### The dev affordance

The standing rule from the QA rig is that each mechanic ships with the dev
affordance it needs, decided when it is designed, and that there are no state
pokes. This mechanic's affordance is **replay**: a QA fixture is a seed and a
play list, run through the real engine by the QA CLI against a species fixture.
Until the QA CLI lands on master, the route `POST /dev/fights/replay` is that
affordance, and the CLI will call it. There is no kill route, no grant-item
route and no drop-table override. A
fixture that beats the Anvil is a fixture that beats the Anvil.

## Testing

- **Golden fight logs.** A fixed seed, statistics, gear and plays produce a
  byte-identical log, committed and recomputed in CI.
- **Hand derivation.** The hand is a pure function of gear, the unlocked
  prayers and the bag: the same inputs give the same cards, a weapon the
  character cannot equip contributes nothing, a naked character with no prayers
  holds exactly Punch, Kick, Block and Catch Breath, and a stack at zero has no
  card.
- **Prayers change no number.** Under random play with every prayer, against
  every species, each hit is the plain arithmetic for one of the body's own two
  figures, hit points, Stamina and Chi stay within their limits, the enemy moves
  after two turns at most, and no heavy move is skipped. The older switches keep
  their drain tests, under rules v5.
- **Play gap.** For every species, a competent policy (Block the telegraphed
  heavy, attack otherwise, Catch Breath when low and the tell is small) beats a
  random policy over a majority of seeds, and the naked level at which the
  competent policy first wins is below the random policy's by no more than a
  configurable number of levels. The same limit holds with Prayer 99 and the
  prayers that pay best. Play matters; play cannot stand in for the body.
- **Stamina and Chi inputs.** Maximum Stamina and its regeneration are
  projected from endurance and conditioning only, Chi from the prayer level
  only, and every bar starts full. Type-level where the projection's signature
  allows it, property-tested otherwise.
- **Catch Breath.** In every fight log a Catch Breath is both the first and the
  last play of its turn.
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
- **Route disjointness.** No creature leaves a ledger-side item or a piece of
  Prayer or Endurance gear, and the only pieces that raise XP are the outfits in
  `FightGearOdds` (`FightGearTests`).
- **Escape gate.** Run is locked below the species threshold and its success
  rate is monotone in escape.
- **Tells.** In every fight log a move that carries a tell is preceded by that
  tell in the turn it was chosen, every boss's heaviest move carries one, and
  no tell string contains a digit.
- **Rest-day player.** The engine's inputs contain no Energy, session or date
  field. This is a type-level test: the function signature is the invariant.
- **Copy.** Species names, move names, prayer names, item names and death copy
  pass the banned-vocabulary scan.
- **Replay.** A wild encounter and a gather yield are functions of the spend
  log entry; the same log yields the same encounters and the same yields.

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
weapon-carried attacks, Block and prayers.

**The four-way menu becomes a hand.** This document's own first version
(2026-09-03) had Pokémon's Fight, Bag, Pray and Run menu and one choice a
round. The revision of 2026-09-04 replaces it with the hand, the Stamina budget
and End Turn. Everything the menu held is still on the screen; it is no longer
behind a submenu, and a turn holds more than one of it.

### Amendments to the world contract

The contract (`docs/world/world-contract.md`, on master) took these on 2026-09-23; placement and `boss_camp_gap_min` are pending there for generator 1.1.0 (§4.10). What it was asked to take:

- §2.1 node kinds, which read "extended by nothing," gain **den** with a
  `stage_den` carrying a `monster_mark` facing the character and a `pile_mark`,
  and **gather** with a `stage_gather` carrying a `yield_mark` the character
  reaches for.
- §2.8's boss table becomes a species registry with the fields above; bosses
  keep their ids and their tiers.
- §4 generation gains den and gather placement, a per-biome encounter rate, a
  per-biome gather table, and `boss_camp_gap_min` beside `camp_gap_max`.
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
- **The bag gains fight-side items,** and inside a fight its stacks are cards
  in the hand. Its 28 slots and stacking rule are unchanged.
- **Potion means two things.** Ledger-side (Bonus XP, Preservation) and
  fight-side (Strength, and so on). The spec's are unaffected; the word is
  shared.
- **Prayer gains a fight role.** The spec trains it from mindful minutes and
  gives it nothing to do beyond the halo; this document gives it prayers, a
  pool and the Protect Item perk, still never trained by fighting.

## Product invariants

Numbered on from the world map document's twenty-one.

22. No session, day or Energy balance is an input to a fight. The engine's
    signature enforces it.
23. Fighting never earns XP, a level, a collection log entry, a pet or a
    strength standard.
24. No item that pays XP by itself is ever dropped by a fight. A lifting outfit
    piece may be, and raises only the workouts done in it afterwards (amended
    2026-12-28).
25. Every weapon and armour piece names one skill and a level to equip; the
    skill feeds the statistic the item affects, and requirements spread across
    skills.
26. For every species there is a naked route and a geared route to a win, and
    the geared route's level is lower.
27. Fights are free to start and cost no resource but the outcome.
28. Run is available at some escape level for every species, and fleeing costs
    nothing but the fight.
29. On death the three most valuable items are kept, four at or above the
    Protect Item prayer level, and the rest, outfit included, drop where the
    character fell. A second knock-out takes a pile not yet fetched for good.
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
35. A card is never an item. The hand is a pure function of worn gear, the
    prayers the level has unlocked and the bag's stacks, plus the four cards
    every character holds. Nothing drops, sells or is collected as a card.
36. Stamina and Chi are projected from levels only, and hit points, Stamina and
    Chi are full at the start of every fight.
37. A food or potion card exists only while its stack is in the bag, and a play
    takes one from the stack.
38. A gather yield is a deterministic function of the spend log entry that
    produced it, one gather per arrival, and never touches the ledger.

## Open calibration decisions

None of these has evidence behind it and all must be configurable.

- Hit points per fitness level, and the curves from each source skill to max
  hit, accuracy, defence and escape.
- Base power per weapon, the crit multiplier, and the miss and crit rates at
  equal levels.
- Type multipliers for super effective, not very effective and neutral.
- Prayer unlock levels, Chi per prayer level, each prayer's Chi and limit (fight
  rules v6 set these; different ones need a new version), and the Protect Item
  threshold.
- Maximum Stamina and regeneration per turn from the cardio levels; the
  Stamina cost of Punch, Kick, Block, each weapon attack and each consumable;
  Kick's stagger chance; and how much Catch Breath restores.
- Block's value from defence and how much each armour piece adds.
- The play-gap bound, in levels.
- Food and potion values, and potion durations.
- Gather tables per biome, gather placement per region, and yields per arrival.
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

- Whether dens ever deplete or respawn on a timer. This document says never, on
  the grind precedent; a timer would be a clock in a design that has avoided
  them.
- How the session drop table weights gear against its existing entries, since a
  table that drops a rare weapon on a light session undercuts the dens.
- Whether armour's defence stat and the defence statistic add or multiply. The
  property test constrains the answer without picking it.
- Whether a fight can be opened without connectivity by pre-issuing seeds, and
  what that costs in reroll resistance.
- Whether Block may be played more than once in a turn, stacking its value, or
  once only. Once only is simpler and keeps the choice sharp.
- Whether boss fights alone should draw from a deck, as the lever the hand
  section keeps in reserve.
- Whether a gather node's table should carry a rare tail worth selling, or only
  consumables, given that the shop is where coins come from.

## Acceptance criteria

- A fight can be opened at a den, a wild encounter or the boss, played with
  several cards a turn to a win, a knock-out or a flight, and the same seed and
  plays replay to the same log on the server.
- The hand on screen is derived from the worn gear, the prayer level and the
  bag, with no card table; the hand-derivation, prayer, play-gap, Stamina and
  Chi input and Catch Breath tests pass.
- A gather node yields into the bag once per arrival, replays from the spend
  log, and never yields a ledger-side item.
- A knock-out keeps three items, four at the Protect Item prayer level, drops
  the rest at the stage, worn or carried, moves the character to the last campfire and starts
  rot.
- No fight writes XP. Deleting the fight log leaves every level where it was.
- Every species in the registry passes the two-routes property test.
- Every item in the registry names a skill and a level, and the mapping and
  spread tests pass.
- No species drop table contains a ledger-side item.
- Run is locked below threshold with the level shown, and succeeds at a rate
  monotone in escape above it.
- The compendium reveals lean and weakness on first encounter and the drop
  table after n kills, or one for a boss, from the registry with no second copy.
- A boss that has been beaten cannot be fought again in that region, and the
  journey says it is beaten.
- Every generated region places its boss at least `boss_camp_gap_min` legs from
  any campfire on every path.
- All fight copy passes the banned-vocabulary scan.
- Every boss's heaviest move shows its tell the turn before it lands, the
  damage is shown only when it resolves, and the tell's meaning appears on the
  card once that boss has been beaten (`fi-bosses`) or from Prayer 80.
- The QA CLI replays a fixture of seed plus plays through the real engine, and
  no dev route grants an item, a kill or a drop. Until the QA CLI lands on
  master, the route `POST /dev/fights/replay` is that affordance, and the CLI
  will call it.
