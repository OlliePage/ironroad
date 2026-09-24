# Random events — visitors with a level-scaled challenge

**Date:** 2026-09-14. **Status:** accepted by Ollie 2026-09-24, with changes —
see "Ollie's answers, 2026-09-24" below. The pure rules are built and tested in
`IronroadCore`; the two lifting visitors are drawn, judged and paid on the
server behind `LIFTING_VISITORS_ENABLED` (still off). Nothing is on a device
yet, and no live number or historical award changes.
**Roadmap:** `it-random-events` (rules, ladders, copy), `it-random-events-server`
(server judging), `it-visitor-rework` (this amendment: farewell on departure,
the Quarryman's strength goal). Follow-ups: `it-random-events-health`,
`it-random-events-ui`.
**Spec:** amends `ironroad-app-spec.md`, *Drops*, beside *Clue scroll*; every
number below is an **Assumption** unless it quotes an existing rule.

## Ollie's answers, 2026-09-24

Design accepted, with two changes and the rest kept as written:

- **(b) Departure.** A visitor still leaves after 14 days with no completion,
  but no longer silently: it says a short farewell, in its own voice, once.
  "No failure notice, no streak" (decision 20's reasoning for scrolls) still
  holds — nothing here scores a loss — but *invisible* was one silence too
  many. See "Departure" below. No push notification for a departure
  [ASSUMPTION]: the arrival gets one because it is the one moment the player
  needs to be told to go and look; a departure is discovered wherever the
  visit already lives.
- **(c) Cadence.** Keep 8 % and the five-day gap, about seventeen visits a
  year — "one every 3 weeks is good."
- **(d) The ladders.** Keep the Roadwarden's 5 km times and every other
  ladder as published, except the Quarryman's volume ladder, replaced below.
- **(e) The Quarryman's goal.** "Move a total weight for one muscle group in
  one sitting" is "dumb and hard to deliberately do." Replaced with
  `strength_goal`: one working set of a target weight for a target number of
  reps, on whichever exercise for the muscle group the player chooses — the
  way a lifter actually plans a top set. See "The Quarryman's strength goal"
  below. The other Quarryman kind, an efforts count (`efforts_on_skill`,
  `efforts_across_group`), is unchanged.
- **(f), (g) Stretch and rewards.** Keep the one-in-four stretch, ten levels,
  one lamp grade up; keep the lamp-grade odds and the cosmetic chance.
- **(h) One at a time.** Keep it: one live visit, five-day gap, counted on
  its own.
- **(i) Names.** The Floating Llama is Ollie's and stays. The other five —
  Roadwarden, Stoker, Quarryman, Ironbelly, Willow — are still placeholders:
  "rename them with new art that is in-keeping with the design texture of
  the rest of the app and protagonist and scenes." That rename and its art
  are a later batch, tracked with the six cosmetics under `it-cosmetics`;
  nothing in this amendment renames a visitor or touches its art.

Old-school RuneScape interrupts a long grind with a random event: a stranger
appears, sets a small test, and pays you for passing it. Ironroad's version is a
**visitor**. A visitor is themed on one skill or a small group of skills, sets one
challenge whose target is read from the player's *real* level in that skill, is
judged automatically from what the player later actually does, and pays a graded
lamp with a chance of its own cosmetic. Nothing is ticked by hand.

## What Ollie asked for

| ID | Direction | What the design does with it |
|---|---|---|
| RE1 | Events themed on different skills: a prayer one, cardio ones (5 km, 5 km inside a time, 10 km), strength ones, core ones. | Six visitors, one per skill family; each has one to three challenge shapes. |
| RE2 | Difficulty scales to the player's real skill levels; a level-50 Core challenge suits a level-50 player and a level-20 player will really struggle. | Every target is a **ladder** from level to a physical quantity. The level used is the player's current level in the themed skill (a group uses its mean). |
| RE3 | Choose the level to theme the event at first, then set the challenge from real levels. | A visitor arrives with a **pitch**: three in four are *at your level*; one in four is a *stretch*, themed ten levels above, and pays one lamp grade higher. |
| RE4 | Rewards: XP lamps, maybe cosmetic clothing. Fun. | Always a lamp, in one of the four existing grades; a chance of the visitor's signature cosmetic, once. |
| RE5 | The event is a gatekeeper on the reward. | The lamp is only paid when the trace proves the challenge; a lamp pays a share of the *next level* of whichever skill it is spent on, so a level-50 challenge guards a level-50-sized reward. |

## How an event runs

1. **Arrival.** Every scored session, from Hevy or a Health-derived award, draws
   once from a seeded stream named after the session. With
   `arrivalChancePercent` **8**, no other event live, and at least
   `minimumDaysBetweenArrivals` **5** since the last arrival, a visitor appears.
   Four sessions a week gives one visitor roughly every three weeks, about
   seventeen a year. That is the number to tune first if it feels sparse.
2. **Theme.** The stream picks a visitor, equal odds among those *eligible*: the
   themed skill was trained inside the last `historyDays` **90** days (the
   same window clue scrolls read), and the judging path for that visitor exists
   (see *What can be judged today*). The Quarryman also picks one of three
   lifting groups, and within it either one skill or the whole group.
3. **Pitch and target level.** The target level is the player's current level in
   the skill, or the floor of the mean across a group. One draw in four makes
   the visit a stretch: `stretchLevels` **10** are added, capped at 99.
4. **Challenge.** The visitor's template reads its ladder at the target level,
   rounds to a sensible unit, and renders one sentence of condition text.
5. **Judging.** Lifting visitors are judged inside each later workout's score
   commit from the immutable set trace, exactly where clue scrolls are judged.
   Health-fed visitors (Prayer, Endurance, Conditioning, Flexibility) are judged
   on the phone from the Health workout or mindful session that the derived
   award already reads, and the completion is submitted as an attested claim
   through the same idempotent shape `POST /awards/derived` uses. Raw Health
   data never leaves the phone.
6. **Reward.** On completion the lamp (and the cosmetic, if rolled) is granted
   to the bag through the completing session's drop bundle, the same casket a
   clue scroll pays into. The lamp's XP is *granted* XP on the earned/granted
   ledger when spent, so the neglect bonus and pet curve stay honest.
7. **Departure.** After `windowDays` **14** with no completion the visitor
   leaves. Decision 20 removed clue scrolls' expiry because a calendar
   deadline manufactured small failures; a visitor is different in kind, an
   opportunity rather than a resource, and that reasoning still holds — no
   failure notice, no record against the player, no streak broken. Ollie,
   2026-09-24: what changes is the *silence*, not the forgiveness. A visitor
   that leaves unfinished now says a short farewell, in its own voice, once
   — `RandomEventVisitor.farewellLine`, the arrival line's counterpart,
   e.g. "The Roadwarden moves on. Till next time." A visit past `departsAt`
   with no completion is exposed once wherever a visit is exposed:
   `RandomEventRecord.hasDeparted(at:)` is the core rule, and
   `RandomEventsPayload.departed` is the API's own bucket for it, alongside
   `active` and `completed`. No push notification marks it: the arrival gets
   one because it is the moment the player needs telling to go and look; a
   departure is found wherever the visit already lives, the same way a
   scroll's own state is found rather than announced. The field still
   accepts `nil` for never, and a visit that never departs never has a
   farewell to give.

## The six visitors

| Visitor | Skill(s) | Challenge shapes | Judged from | Signature cosmetic |
|---|---|---|---|---|
| **The Floating Llama** | Prayer | Sit with the llama for *n* minutes in one sitting | phone, mindful session | Llama Wool Scarf (neck) |
| **The Roadwarden** | Endurance | Cover *d* km in one outing; from level 20, cover 5 km inside *m* minutes | phone, Health workout | Roadwarden's Boots (feet) |
| **The Stoker** | Conditioning | Give the stoker *n* minutes of Conditioning in one outing | phone, Health workout | Stoker's Gauntlets (hands) |
| **The Quarryman** | Push (chest, shoulders, triceps), Pull (back, biceps, forearms) or Lower (quads, hamstrings, glutes, calves) | Move *w* kg for *r* reps for *skill* in one sitting (2026-09-24, replaces the total-weight goal — see below); log *n* scored efforts for *skill* in one sitting; log *n* scored efforts across the whole group in one sitting | server, set trace | Quarryman's Ring (ring) |
| **The Ironbelly** | Core | Log *n* scored efforts for Core in one sitting; hold for *s* seconds in total across Core efforts in one sitting | server, set trace | Ironbelly Sash (cape) |
| **The Willow** | Flexibility | Give the willow *n* minutes of Flexibility in one outing | phone, Health workout | Willow Wreath (head) |

Ollie's "try a new type of meditation" is not here: Health records a mindful
session's minutes and source app, not its kind, so it cannot be judged without a
manual tick, which the spec rules out. A 10 km outing is simply the distance
ladder at level 61 and above.

## The ladders

A ladder is five anchors, at levels 1, 25, 50, 75 and 99, joined by straight
lines. Level 1 is an untrained adult; level 99 is the spec's own calibration
target, "someone training hard and consistently is in the top few per cent
inside five years". The anchors between are eyeballed against ordinary
recreational figures and are the numbers Ollie will most want to move. Every one
is a field on `RandomEventRules`, never inlined.

| Ladder | 1 | 20 | 35 | 50 | 65 | 80 | 99 | Unit and rounding |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| Prayer, one sitting | 5 | 11 | 15 | 20 | 26 | 33 | 45 | minutes, whole |
| Endurance, one outing | 3.0 | 4.5 | 6.0 | 8.0 | 10.5 | 13.5 | 18.0 | km, nearest 0.5 |
| Endurance, 5 km inside | — | 34 | 31 | 28 | 26 | 23 | 20 | minutes, whole; from level 20 |
| Conditioning, one outing | 6 | 11 | 15 | 20 | 26 | 32 | 40 | minutes, whole |
| Flexibility, one outing | 10 | 18 | 24 | 30 | 39 | 48 | 60 | minutes, whole |
| Strength goal, e1RM ratio (large skill) | 0.35 | 0.51 | 0.67 | 0.85 | 0.97 | 1.10 | 1.30 | × body mass; see below |
| Efforts on one skill, large | 6 | 9 | 12 | 14 | 16 | 19 | 22 | scored sets, whole |
| Efforts on one skill, small | 4 | 6 | 8 | 10 | 12 | 14 | 16 | scored sets, whole |
| Efforts across a group | 10 | 15 | 18 | 22 | 26 | 29 | 34 | distinct scored sets, whole |
| Core hold, one sitting | 60 | 135 | 180 | 240 | 315 | 390 | 480 | seconds, nearest 15 |

Halves round up throughout, and no target is ever below one unit.

Large skills are chest, back, shoulders, quads, hamstrings and glutes; small are
biceps, triceps, forearms, calves and core. Core and forearms never receive a
strength goal: their work is often unloaded, so the trace would read no
qualifying weighted set.

### The Quarryman's strength goal (Ollie, 2026-09-24)

The design's own total-weight goal — "move *v* kg for a muscle group in one
sitting" — is replaced. Ollie: "total weight is dumb and hard to deliberately
do. change the goal to something the user can find intuitive and set out to
do." The new `strength_goal` challenge is one working set: a target weight for
a target number of reps, on whichever exercise for the muscle group the
player picks — "Bench press 70 kg for 5 reps" is the shape, though the app
never names the movement (quest-tier copy stays skill-only). A large skill
asks **5 reps**; a small skill asks **8** at a lighter multiple, so an
isolation movement's ask stays sane.

The weight reuses the body-mass-ratio idea `StrengthStandards` already
verifies strength standards against: the ladder above is an **e1RM-equivalent
multiple of body mass**, converted to the target rep count with the Epley
formula (`weight = e1RM ÷ (1 + reps ÷ 30)`) `LiftingXP.estimatedOneRepMax`
already uses, then rounded to a loadable **2.5 kg** plate step. A small skill
reads `strengthGoalSmallSkillShare` (**0.6**) of the large ratio before that
conversion, on top of its own higher rep count.

**Deriving level 99 honestly.** The design's own calibration target is
"someone training hard and consistently is in the top few per cent inside
five years." Commonly cited strength-standard tables put an "advanced" e1RM
on a main compound lift near 1.5× body mass; 1.30 here is a deliberately
modest reading of it, because this challenge is honest about applying to
*any* exercise for the muscle group, not just the best-leveraged one a namer
could pick. **Level 50** is anchored to the app's own `StrengthStandardsRegistry`
"Bodyweight bench" (1.0× body mass e1RM): run through the same Epley
conversion for 5 reps, that is 0.857× body mass, rounded here to 0.85 — so a
level-50 Quarryman challenge on Chest reproduces that existing standard as a
5-rep top set almost exactly, rather than inventing an unrelated number.
Level 1 (0.35) is a bar an untrained adult can put a real plate on.

Worked at a body mass of 80 kg (the design's own convention), in kilograms
for the target rep count, rounded to 2.5 kg:

| Level | 1 | 20 | 35 | 50 | 65 | 80 | 99 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Large skill, 5 reps | 25 | 35 | 45 | 57.5 | 67.5 | 75 | 90 |
| Small skill, 8 reps | 12.5 | 20 | 25 | 32.5 | 37.5 | 42.5 | 50 |

So a level-50 Quarryman asks "57.5 kg for 5 reps" on a large Push, Pull or
Lower skill, or "32.5 kg for 8 reps" on Biceps, Triceps or Calves — a single
set a lifter can look at the day before and plan to hit, which is exactly
what (e) asked for. The judge reads the heaviest scored set that also met the
rep count; a heavy single that falls short on reps, or a long light set, never
qualifies — both the weight and the rep count must land together, in the one
set (`RandomEventSession.bestWeightKilograms(for:atLeastReps:)`). The other
Quarryman kind, an efforts count, is unchanged.

This is a deliberate simplification, flagged here rather than buried in code:
the same ratio applies whichever exercise the player logs for the muscle
group, so a naturally lighter-loaded isolation movement and a naturally
heavier compound one are held to the same bar. That is the same simplification
the total-weight ladder it replaces already made, and it is Ollie's own call
to open — RE2's "any exercise for the muscle group" was never going to be
exercise-specific inside this generator.

Two worked examples, both at a body mass of 80 kg:

- **Core at 20 against Core at 50.** The Ironbelly asks a level-20 player for
  six scored Core efforts, or 135 seconds of holds, in one sitting; it asks a
  level-50 player for ten efforts, or four minutes of holds. The level-50
  version is an ordinary hard core day for someone who has earned level 50 and
  a wall for someone who has not, which is RE2's gatekeeper.
- **A stretch Roadwarden at Endurance 45.** Themed at 55, the ladder says 8.8 km,
  rounded to 9.0 km, or 5 km inside 27 minutes; the lamp comes one grade higher
  than the draw gave. The same visit at level 45 would ask 7.5 km or 5 km inside
  29 minutes.

## Rewards

A completed visit always pays one lamp. The grade is drawn once at arrival and
shown with the challenge, so the player knows what is on offer before deciding
whether to chase it. The odds are shaped like the session drop table's own lamp
rows, only compressed, because a visit is already rare and already earned:

| Grade | Pays, per *Lamp grades* | Draw |
|---|---|---:|
| Lesser | 2 % of the next level | 60 % |
| Standard | 5 % | 27 % |
| Greater | 10 % | 10 % |
| Radiant | 25 % | 3 % |

A stretch visit moves the drawn grade up one; Radiant stays Radiant. The
expected value of a visit at these odds is about **4.3 %** of a level, before
the stretch bonus; seventeen visits a year is therefore under one free level a
year in the skill of the player's choosing. That is deliberately small next to
training and next to the Kinetics economy, because RE5 wants the *challenge* to
be the event, not the payout.

Each visitor carries one signature cosmetic, drawn at `cosmeticChancePercent`
**15** on arrival and paid on completion, once: a visitor whose cosmetic the
player already owns rolls nothing extra. The six items are catalogue cosmetics
with no requirement, no defence and a nominal sell price, in slots no armour
uses (neck, feet, hands, ring, cape) except the Willow Wreath, which is a head
piece and displaces a helm only cosmetically. Their art is owed to the
cosmetics node (`it-cosmetics`), as every catalogue item's is.

No visit pays XP directly, no visit pays Kinetics, and no multiplier is
involved. The session that completes a visit earns its ordinary XP.

## Presentation (Ollie, 2026-09-14)

Ollie's steer, recorded for the UI node: an arrival should play like one of
*Dave the Diver*'s short cutscenes, and the live visit should then sit as a
static notice board.

- **The arrival.** A few seconds, skippable, comic rather than grand: the
  visitor's art against a backdrop themed to its skill family, the arrival
  line, the visitor's name. It plays once, when the app is next opened after
  the arrival push, and never again for that visit.
- **The notice board.** After the cutscene the visit lives as a pinned board
  on the same themed backdrop: the challenge sentence, its target and
  countable progress, the lamp grade and cosmetic on offer, and the days before
  the visitor leaves. A board is a list by nature, so if a visitor ever sets
  more than one task the shape already holds it; today a visit is one task.
- **Backdrops, one per visitor.** A mountain shrine for the Floating Llama, an
  open road for the Roadwarden, a furnace room for the Stoker, a quarry face
  for the Quarryman, a sparring yard for the Ironbelly, a riverbank for the
  Willow. Six paintings in the game's painterly treatment, owed to the art
  pipeline with the six cosmetics.
- **Completion.** The board stamps itself done and the casket opens from it,
  the same reveal a clue scroll gets; the cosmetic, when it comes, is shown
  worn on the character.

This is `it-random-events-ui`'s brief; nothing here changes the rules.

## The speech rule

Visitor copy is a generated quest and registers under the `randomEvents`
context at the `quest` tier of `DisplayCopyPolicy`: it may name a skill and a
numeric target, and it may never name a movement, a schedule or a session. So
the Ironbelly says *hold*, never the banned word for the exercise; the
Quarryman says *efforts*, the word clue scrolls already chose; lifting
challenges happen in a *sitting* and Health challenges in an *outing*, because
"session" and "workout" are banned even at the quest tier. Visitor names and
their arrival lines will also appear on notifications, an instruction-tier
surface, so the test scans them at the strict tier too. Every string passes
today.

## What can be judged today

| Path | Exists | Visitors |
|---|---|---|
| Server, from `workout_set` and `workout_set_xp` inside the score commit | yes, since `it-quests` | Quarryman, Ironbelly |
| Phone, from a Health workout's distance and duration, and from a mindful session's minutes | not yet: `pr-cardio` and `pr-flex-prayer` are designed, and the derived-award route carries XP only | Floating Llama, Roadwarden, Stoker, Willow |

The generator takes the set of available paths as an input and never picks a
visitor it cannot judge, so the server node can ship the two lifting visitors
first and the other four switch on when the phone can judge them. The core
module already carries the Health templates and their judge, so that switch is
wiring, not design.

## Relation to existing rules

- **Clue scrolls** stay as they are. A scroll is earned from a session's roll and
  never expires; a visitor arrives on its own and may leave. Both are quests
  and both pay through the casket. Ollie decided on 2026-09-14 that the scroll
  lives in the bag and opens from there ([amendment](2026-09-14-clue-scrolls-in-the-bag.md)),
  so the Quests panel is the visitor's alone.
- **One open at a time** applies to visitors on their own count, not shared
  with the scroll, so a live scroll never blocks a visit.
- **Freedom to combine** holds: a visit lamp is an ordinary lamp in the bag,
  hoardable and spendable on any skill.
- **The projection.** A visit's arrival, its target and its reward are world
  state, decided from a seed and never replayed; if the session that completed
  a visit is later corrected away in Hevy, the completion stands, as opened
  drops do (decision 4).
- **Levels read** are the current level after decay, not the peak. The
  challenge is set by what the player is now, which is what "real skill
  levels" means; muscle memory will carry them back quickly if it stings.

## Open for Ollie

Settled 2026-09-24 — see "Ollie's answers" above for the full text:

1. **Departure.** ~~Fourteen days and silent, or never?~~ Fourteen days,
   and a farewell rather than silence.
2. **Cadence.** Kept: eight per cent a session, a five-day gap.
3. **The ladders.** Kept, except the Quarryman's, replaced by the strength
   goal above.
4. **Stretch.** Kept: one in four, ten levels, one grade up.
5. **Names.** Still open: the five placeholders are renamed, with new art,
   in a later batch (`it-cosmetics`). Nothing here renames a visitor.

## Implementation road

- `it-random-events` (this node): `Sources/IronroadCore/RandomEvents.swift`,
  the six cosmetics in `ItemCatalog`, the `randomEvents` copy context, and
  `Tests/IronroadCoreTests/RandomEventsTests.swift`.
- `it-random-events-server`: a `random_event` table and store; the arrival draw
  in the score commit and the derived-award commit; judging of the two lifting
  visitors beside the clue-scroll judge; grants through `session_drop`; an
  arrival push through the outbox; `GET /events`. *Built 2026-09-23 behind
  `LIFTING_VISITORS_ENABLED`, off until the UI node ships, with two deviations
  recorded in [its plan](../superpowers/plans/2026-09-23-it-random-events-server.md):
  rewards go through the Roadwarden's `random_event_reward` ledger straight
  into the bag rather than `session_drop`, and lifting visitors arrive only
  after a Hevy workout while the derived-award draw stays the Roadwarden's.*
  **Decision, Ollie, 2026-09-23:** "keep random events off if it cant be
  shown". `LIFTING_VISITORS_ENABLED` stays off until `it-random-events-ui`
  ships and the phone can show lifting visitors; nobody enables it before
  then. The visitor step also runs in its own savepoint
  (`it-random-events-guard`), so a visit the server cannot read is logged and
  skipped rather than costing the workout its XP.
- `it-random-events-health`: on-device judging of the four Health visitors and
  an attested completion route, after `pr-cardio` and `pr-flex-prayer`.
- `it-random-events-ui`: the arrival cutscene, the themed notice board and the
  casket on the phone, and a Watch glance of the live board. Now also owes the
  farewell board (`RandomEventsPayload.departed`) and the strength-goal
  challenge's "weight for reps" rendering.
- `it-visitor-rework` (2026-09-24, this amendment): the Quarryman's
  `strength_goal` template replacing `volume_on_skill`
  (`Sources/IronroadCore/RandomEvents.swift`), `RandomEventVisitor.farewellLine`
  and `RandomEventRecord.hasDeparted(at:)`, `RandomEventsPayload.departed`
  (`Sources/IronroadCore/RandomEventPayloads.swift`,
  `Sources/IronroadPersistence/SQLiteRandomEventStore.swift`), and their tests.
  `LIFTING_VISITORS_ENABLED` stays off; nothing here changes what a device
  shows, only what the rules and the API are ready to show once
  `it-random-events-ui` reads them.
