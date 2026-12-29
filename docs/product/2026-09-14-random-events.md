# Random events — visitors with a level-scaled challenge

**Date:** 2026-09-14. **Status:** accepted by Ollie 2026-09-24, with changes —
see "Ollie's answers, 2026-09-24" below. The pure rules are built and tested in
`IronroadCore`; the two lifting visitors are drawn, judged and paid on the
server behind `LIFTING_VISITORS_ENABLED` (on with the release that carries their
paintings; see "Names and paintings"). The Roadwarden's phone
encounter is merged (`it-roadwarden-native`), with its production switch enabled on 27 September 2026. Other visitor
switches remain off; this phone-board implementation does not activate them or
change historical awards.
**Roadmap:** `it-random-events` (rules, ladders, copy), `it-random-events-server`
(server judging), `it-visitor-rework` (this amendment: farewell on departure,
the Quarryman's strength goal). Follow-ups: `it-random-events-health`,
`it-random-events-ui`.
**Spec:** amends `ironroad-app-spec.md`, *Drops*, beside *Clue scroll*; every
number below is an **Assumption** unless it quotes an existing rule.

## Phone navigation amendment — 5 October 2026

Ollie's 5 October decision supersedes the 30 September temporary-tab direction:
Challenges keeps **Achievements** and **Visitors** as permanent destinations.
Between visits the Visitors board stands bare, with the quiet-road line. The
Challenges marker still appears only while an encounter is available. An arrival
never takes over an achievement page; accepting its challenge opens Visitors.

A granted reward remains available until its presentation finishes, even after
the original deadline. An unfinished departure shows the visitor's existing
farewell line once and what was missed, without a departure push. Returning leaves
the permanent board bare. A later authoritative completion still opens its
reward: a farewell acknowledgement never consumes a reward receipt. The phone
remembers recent departure ids per server/account, for seven days after departure
and at most 64 ids. Older departures stay silent after reinstall; late grants do
not expire with this presentation-only window.

Achievement detail paths survive visitor changes. Tapping Achievements in the
permanent switch returns to its list. Proof collection, deadlines, grants,
arrival interruption gates and production visitor switches keep their rules.
The Watch glance and five missing visitor paintings remain separate acceptance
gates. The generic board uses neutral parchment until each approved scene ships;
it never portrays a different visitor with the Roadwarden's character.

## Names and paintings — 28 December 2026

Ollie saw the first two paintings and said "you can decide and ship". The lead chose:

| Was | Now | Keepsake | Painting |
|---|---|---|---|
| The Quarryman | **The Drystone Waller** | Waller's Ring | `VisitorQuarrymanBackdrop` |
| The Ironbelly | **The Gatepost** | Gatepost Sash | `VisitorIronbellyBackdrop` |
| The Willow | **The Withy** | Withy Wreath | `VisitorWillowBackdrop` |
| The Floating Llama | the same | Llama Wool Scarf | `VisitorFloatingLlamaBackdrop` |
| The Stoker | the same | Stoker's Gauntlets | `VisitorStokerBackdrop` |

Only what is shown changed. The stored ids are still `quarryman`, `ironbelly`,
`willow`, `quarryman_ring`, `ironbelly_sash` and `willow_wreath`, so a visit or a keepsake from before keeps
its place. Older parts of this page, and code, still use the old words for them.
The Roadwarden keeps the name.

- **One painting each.** The same painting serves the arrival, the board and the
  farewell. It is held by its top edge, so a wide frame cuts the road and never
  the visitor's head.
- **The notice.** An arrival is not a workout result. A tap on its notice opens
  the visitors' board on the iPhone, and Challenges on the Watch, which says who is
  here and what they ask. Rewards are still opened on the iPhone.
- **The other three.** The Floating Llama, the Stoker and the Withy are judged from
  Apple Health (`it-random-events-health`) and share one switch, `HEALTH_VISITORS_ENABLED`.
- **Apple's terms** were read on 29 December 2026 (macOS 27 licence, clause 6E). By our
  reading they allow these pictures in a free game among friends. Selling the game
  stays open, for Ollie. Each file says inside it that an image model made it;
  `PROVENANCE.md` beside the pictures says more.

## No soft landings — 28 December 2026

Ollie: "this whole soft parenting thing where you win participation trophies and
you can never lose is just so pathetic. If you're weaker than you were 90 days ago,
then you should be shown that". So a visitor who leaves unmet says so plainly. What
the server keeps is under "Departure" below; this is what the player sees.

- **On the farewell page,** iPhone and iPad: "Challenge failed", what was asked, how far
  it got and "You lost: Greater lamp". A keepsake is named only if this visit would have
  given it. Then the visitor crows (`failureLine`), and then come its last words
  (`farewellLine`), which Ollie asked for in September.
- **On the Watch:** the same facts in Challenges, for three days or until a device has
  shown them.
- **On the visitors' board:** every visit that has ended, met or failed, and how often
  each visitor's challenge was met. The server keeps and counts them; the board only
  shows what it is sent (`records` in `GET /events`, `RandomEventRecordPage`).
- **Unchanged:** nothing already earned is taken, and a departure sends no push.
- **No figure is made up.** Where nobody knows how far a visit got, it says only "Failed".

## Ollie's answers, 2026-09-24

- **(a) Accept the design as written?** Yes, with the changes below.
- **(b) Departure.** A visitor still leaves after 14 days with no completion,
  but no longer silently: it says a short farewell, in its own voice, once.
  A challenge that was not met is a loss, kept and shown (29 December 2026).
  See "Departure" below. No push notification for a departure
  [ASSUMPTION]: the arrival gets one because it is the one moment the player
  needs to be told to go and look; a departure is discovered wherever the
  visit already lives.
- **(c) Cadence.** Keep 8 % and the five-day gap, about seventeen visits a
  year — "one every 3 weeks is good."
- **(d) The ladders.** Keep the Roadwarden's 5 km times, i.e. "these times",
  as published.
- **(e) The Quarryman's goal.** "Move a total weight for one muscle group in
  one sitting" is "dumb and hard to deliberately do." Replaced with
  `strength_goal`: one working set of a target weight for a target number of
  reps, on whichever exercise for the muscle group the player chooses — the
  way a lifter actually plans a top set. See "The Quarryman's strength goal"
  below. The other Quarryman kind, an efforts count (`efforts_on_skill`,
  `efforts_across_group`), is unchanged.
- **(f) The one-outing targets.** Keep them: the Roadwarden's, Stoker's and
  Willow's minute/distance ladders are unchanged.
- **(g) The set-count and hold targets.** Keep them: the Ironbelly's and the
  Quarryman's efforts-count ladders, and the core-hold ladder, are unchanged.
- **(h) Stretch.** "One in four": keep the one-in-four stretch chance, ten
  levels, one lamp grade up; keep the lamp-grade odds and the cosmetic chance
  unchanged too.
- **(i) Names.** The Floating Llama is Ollie's and stays. The other five —
  Roadwarden, Stoker, Quarryman, Ironbelly, Willow — are still placeholders:
  "rename them with new art that is in-keeping with the design texture of
  the rest of the app and protagonist and scenes." That rename and its art
  are a later batch, tracked on `it-random-events-ui` (the node that owns
  the visitors' presentation), not `it-cosmetics` (fragment sets, tile
  frames and palettes — a different catalogue); nothing in this amendment
  renames a visitor or touches its art.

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
   leaves, and the challenge is **failed**. The visit is kept and shown as
   failed, with what was asked and the best that was done, and each visitor has
   a tally: "Met 2 of 5" (29 December 2026). An earlier edition said "no failure
   notice, no record against the player"; that was an agent's reading. Ollie said
   only that the visitor leaves after 14 days and bids farewell till next time.
   The goodbye stays, and says what was missed: "You swam 600 m of 1,500."
   `GET /events` answers with the tally in `records`, worked out from the visits
   already kept: nothing new is stored. The best attempt is the best single one
   inside the visit. It is 0 only when nothing was done, and left out when
   something was done and its size was never sent. A visit that is met late (see
   below) moves from failed to met. The farewell is short, in the visitor's own
   voice, and said once
   — `RandomEventVisitor.farewellLine`, the arrival line's counterpart,
   e.g. "The roadwarden moves on. Till next time." Before it the visitor
   crows, one line each in `RandomEventVisitor.failureLine`: "Ha! The road won,
   and my lamp goes on down it with me." It is about the challenge and the lamp
   it keeps, never about the player's body or weight. A visit past `departsAt`
   with no completion is exposed wherever a visit is exposed: the departure
   rule (`RandomEventRecord.hasDeparted(at:)` on the generator's own model,
   mirrored as `RandomEventPayload.hasDeparted(at:)` on the wire shape the
   store and the API both read) is the one place that decides it, and
   `RandomEventsPayload.departed` is the API's own bucket for it, alongside
   `active` and `completed`, filtered by the same path/capability gate
   `active` already applies — a visit hidden behind a switched-off flag never
   surfaces later as a farewell either. The bucket is listed on every
   `GET /events` read for as long as the visit stays departed-and-unfinished,
   and each visit's `seenAt` says whether the player has seen its reward or
   heard its farewell on any device, so a player with two devices is shown
   each once. A device reports what it has shown with
   `POST /events/{id}/seen`. No push notification marks the
   departure itself: the arrival gets one because it is the moment the
   player needs telling to go and look; a departure is found wherever the
   visit already lives, the same way a scroll's own state is found rather
   than announced. The field still accepts `nil` for never, and a visit that
   never departs never has a farewell to give.

   **Two cases `it-random-events-ui` must handle, flagged by the PR #168
   review, 2026-09-24, not previously written down.** First, a visit can
   still complete *after* `departsAt`: a delayed Roadwarden proof or a
   late-synced Hevy workout that happened inside the original window is
   accepted whenever the server hears of it (see "A sitting counts for a
   visit" above), so a visit the client already showed a farewell for can go
   on to pay out — the board must not treat "departed" as a dead end it can
   stop polling. The server clears `seenAt` when that happens, so a farewell
   already said never hides the reward. Second, a reinstall, a new device or a
   cleared local cache has no record of its own of what was shown. Since
   December 2026 the server keeps one: a visit with `seenAt` is never shown
   again. An app or server from before that, or a visit whose farewell was
   never reported, has only the client's own "seen" set, so the client still
   bounds a farewell to a grace window after `departsAt`.

## The six visitors

| Visitor | Skill(s) | Challenge shapes | Judged from | Signature cosmetic |
|---|---|---|---|---|
| **The Floating Llama** | Prayer | Sit with the llama for *n* minutes in one sitting | phone, mindful session | Llama Wool Scarf (neck) |
| **The Roadwarden** | Endurance | Cover *d* km in one outing; from level 20, cover 5 km inside *m* minutes | phone, Health workout | Roadwarden's Boots (feet) |
| **The Stoker** | Conditioning | Give the stoker *n* minutes of Conditioning in one outing | phone, Health workout | Stoker's Gauntlets (hands) |
| **The Drystone Waller** (was the Quarryman) | Push (chest, shoulders, triceps), Pull (back, biceps, forearms) or Lower (quads, hamstrings, glutes, calves) | Lift *w* kg for *r* reps in one set on a *skill* exercise (2026-09-24, replaces the total-weight goal — see below); log *n* scored efforts for *skill* in one sitting; log *n* scored efforts across the whole group in one sitting | server, set trace | Waller's Ring (ring) |
| **The Gatepost** (was the Ironbelly) | Core | Log *n* scored efforts for Core in one sitting; hold for *s* seconds in total across Core efforts in one sitting | server, set trace | Gatepost Sash (cape) |
| **The Withy** (was the Willow) | Flexibility | Give the withy *n* minutes of Flexibility in one outing | phone, Health workout | Withy Wreath (head) |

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
| Strength goal, e1RM ratio (large skill) | 0.40 | 0.60 | 0.79 | 1.00 | 1.15 | 1.30 | 1.50 | × body mass; see below |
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

The template id itself was renamed too: `volume_on_skill` became
`strength_goal`, with no decode alias for the old id. That rename is safe
only because `LIFTING_VISITORS_ENABLED` has never been switched on in any
deployment or QA configuration — no stored `random_event` row anywhere
carries the old id — and the PR #168 review flagged that this safety
condition was written down nowhere until now (2026-09-24). If the flag is
ever turned on before this document is revisited, check for stored
`volume_on_skill` rows before relying on this again.

The weight reuses the body-mass-ratio idea `StrengthStandards` already
verifies strength standards against: the ladder above is an **e1RM-equivalent
multiple of body mass**, converted to the target rep count with the Epley
formula (`weight = e1RM ÷ (1 + reps ÷ 30)`) `LiftingXP.estimatedOneRepMax`
already uses, then rounded to a loadable **2.5 kg** plate step. A small skill
reads `strengthGoalSmallSkillShare` (**0.6**) of the large ratio before that
conversion, on top of its own higher rep count.

**Deriving the ladder.** The `strengthGoalBodyMassRatio` ladder above **is**
the e1RM ratio: `EventStrengthGoalTemplate.parameters` converts it to the
actual working-set weight exactly once, with the same Epley inversion
`LiftingXP.estimatedOneRepMax` uses. (PR #168 review, 2026-09-24 caught a real
bug here: an earlier draft of this ladder stored a value already converted to
a 5-rep weight fraction, so the code converted it a *second* time and a
level-50 challenge asked roughly 0.84× body mass while this document claimed
1.0×. The ladder values above are the fix — do not pre-convert a ladder entry
before storing it.) **Level 50** is now anchored exactly to the app's own
`StrengthStandardsRegistry` "Bodyweight bench" and "Bodyweight overhead
press" (each 1.0× body mass e1RM): a level-50 Quarryman challenge on Chest or
Shoulders reproduces that existing standard as a 5-rep top set precisely,
rather than approximately. Level 1 (0.40) is a bar an untrained adult can put
a real plate on.

**Level 99 is ambitious, not sourced to a percentile.** The design's own
calibration target is "someone training hard and consistently is in the top
few per cent inside five years." Commonly cited strength-standard tables put
an "advanced" e1RM on a main compound lift near 1.5× body mass; 1.50 here
reads that as the level-99 anchor directly, with no discount. Nobody has
checked "advanced" against "top few per cent after five years" as percentiles
— treat 99 as a reasonable, ambitious reading of the brief's phrase, not a
verified match to it.

**Open question for Ollie, not yet settled by (e) or by anything above,
corrected by the PR #168 second review (2026-09-24) — the paragraph this
replaces used the deadlift as a Back example, which the fix below no longer
matches.** One ratio is used for every large skill, but
`StrengthStandardsRegistry` sets a *different* ratio per lift: 1.5× body mass
for the squat (Quads), 2.0× for the deadlift, 1.0× for the bench and the
overhead press (Chest, Shoulders). The registry keys that 2.0× standard to
Back — a deadlift is the conventional Back test in most strength-standard
tables — but the strength_goal judge keys to the exercise's own Hevy tag, and
Hevy tags `Deadlift (Barbell)`, `Deadlift (Dumbbell)` and every `Hip Thrust`
variant glutes-primary (`qa/fixtures/exercise-templates.json`;
`StrengthStandardsRegistry`'s own "deadlift" entry notes the same and has to
list `glutes` among its accepted primary muscle groups to be awarded at all).
So a deadlift or hip thrust now counts toward **Glutes**, never Back — Glutes,
not Back, is the skill the single generic ratio under-asks against the
registry's 2.0× figure. Back's own strength_goal can only be met by a row, a
pulldown, a `Rack Pull` (`upper_back`-primary) or any `Shrug` variant
(`traps`-primary — `MuscleGroupAttribution.skill(for:)` collapses both onto
Back): lifts the registry has no deadlift-sized standard for. Copying the
registry's 2.0× deadlift figure onto Back regardless would ask a 160 kg
one-rep max (at 80 kg body mass) on a shrug or rack pull — unlike Glutes,
where that figure is roughly what the underlying lift can already produce.
Quads is under-asked the same way Glutes is: a `Leg Press` (`quadriceps`-primary)
clears the generic ratio far short of the 1.5× squat standard it is meant to
gate. Shoulders is over-asked in the other direction, since only a press or a
raise is `shoulders`-primary, and PR #168's fix means a bench press no longer
counts toward a Shoulders goal at all — only a real overhead press does — so
a level-99 Shoulders goal (102.5 kg × 5 at 80 kg body mass) converts to
roughly a 120 kg overhead-press e1RM, beyond what the registry's own 1.0×
standard calls "advanced" for that lift. The fix, if this matters to Ollie,
is not simply copying the registry's per-lift ratios onto each skill: the
registry is keyed by *lift* (its matcher requires specific exercise titles,
excluding variants like "romanian" or "sumo"), while the judge is keyed by
whichever exercise's own Hevy tag the player happens to log for the muscle
group. A per-skill ratio would have to be set from which exercises the judge
actually credits to that skill (Glutes via deadlifts and hip thrusts, Back via
rows and shrugs, and so on), not read off the registry's per-lift numbers
unchanged.

Worked at a body mass of 80 kg (the design's own convention), in kilograms
for the target rep count, rounded to 2.5 kg:

| Level | 1 | 20 | 35 | 50 | 65 | 80 | 99 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Large skill, 5 reps | 27.5 | 40 | 55 | 67.5 | 80 | 90 | 102.5 |
| Small skill, 8 reps | 15 | 22.5 | 30 | 37.5 | 42.5 | 50 | 57.5 |

So a level-50 Quarryman asks "67.5 kg for 5 reps" on a large Push, Pull or
Lower skill, or "37.5 kg for 8 reps" on Biceps, Triceps or Calves — a single
set a lifter can look at the day before and plan to hit, which is exactly
what (e) asked for. The judge reads the heaviest qualifying set whose
*exercise* is tagged for the target skill and that also met the rep count; a
heavy single that falls short on reps, a long light set, or a set whose
exercise is tagged for a different muscle but merely also credits the target
skill as a secondary (a heavy bench press crediting Triceps, say), never
qualifies — the weight and the rep count must land together, on a set the
skill's own exercise actually leads, in the one set
(`RandomEventSession.bestWeightKilograms(for:atLeastReps:)`, reading
`WorkoutExercisePayload.primarySkill` and `.isWeightAndReps`). The other
Quarryman kind, an efforts count, is unchanged.

**Second PR #168 review, 2026-09-24, found and fixed a real bug in "the
skill's own exercise actually leads".** The first round read the *scored* XP
share instead of the exercise's own tag: `ScoringWorkoutProcessor` multiplies
each skill's share by that skill's own level multiplier (1× at level 1 to
10× at level 99, `ScoringVersion.levelMultiplierCoefficient`), so the
"biggest" share on a set is a property of the *lifter's own levels*, not of
the exercise. A Romanian deadlift (Hevy tags it Hamstrings-primary, Back and
Glutes secondary) could score more Back xp than Hamstrings xp for a
back-heavy player, so it would count toward Back, never Hamstrings; a
Deadlift (Glutes-primary) could flip between Glutes and Back set to set
depending who was lifting; a heavy bench press could count toward Triceps
instead of Chest. All three are the opposite of "intuitive" (e) asked for,
and no test used unequal xp shares to catch it. The fix reads
`WorkoutExercisePayload.primarySkill`, computed once at scoring time from the
exercise template's own tagged primary muscle group (never recomputed from a
set's XP), so which skill a set counts for is a property of the exercise
alone. The same round found that an *assisted* set was counted as its logged
weight lifted: Hevy's `weight_kg` on a `bodyweight_assisted` template (an
assisted pull-up or dip) is the *counterweight* subtracted from body mass, so
logging more of it is an easier set, not a heavier one — a beginner's
30 kg-assisted pull-up could otherwise complete a Back goal by looking
"heavy". `WorkoutExercisePayload.isWeightAndReps` is now `true` only for a
`weight_reps` (or `short_distance_weight`) template, so an assisted,
bodyweight or weighted-bodyweight set is excluded outright, never merely
under-counted (see the next paragraph).

A dumbbell exercise is entered the way Ollie logs it in Hevy: as the pair, not
one side — "68 kg dumbbell press" means two 34 kg dumbbells, so the trace's
`weightKilograms` is already the number this challenge compares against, with
no halving or doubling needed. Only a `weight_reps` exercise counts at all
(PR #168 review, 2026-09-24, above): a plain bodyweight set, a
weighted-bodyweight set (a weighted pull-up or dip, which logs only the added
weight, not total load) and an assisted set are all excluded outright, so a
challenge on a skill trained exclusively through calisthenics can go
permanently unmet at levels this ladder expects a plate on — the same
limitation `StrengthStandardsRegistry`'s ratio standards already have, now
made explicit rather than silently under-counted.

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
   in a later batch on `it-random-events-ui`. Nothing here renames a visitor.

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
  an attested completion route, after `pr-cardio` and `pr-flex-prayer`. *The
  Roadwarden came first. The Floating Llama, the Stoker and the Willow were built
  on 29 December 2026 behind `HEALTH_VISITORS_ENABLED`, off until their names and
  pictures are approved.* What was settled in building them:
  - Each needs the phone to say it can judge them, visitor by visitor: Mindful
    Minutes for the Llama, recorded workouts for the other two.
  - Any session of the four's own skills may bring one of them, and who may come
    is whoever's skill was trained inside the history window. With only the
    Roadwarden to send, the draw is the same as before, number for number.
  - A challenge in minutes is answered by **one** sitting, begun after the arrival
    and over before the departure. The server judges it again from its own record,
    so the phone's word alone never pays. One sitting answers one visit.
  - An outing counts for the one skill of Endurance, Conditioning and Flexibility
    that it paid most. A long run is never the Stoker's; Pilates is the Willow's.
  - Mindful minutes past the day's ninety earn no award, so they answer nobody.
  - Their arrival sends no push, as the Roadwarden's does not.
  - What a visitor is called is one line in `RandomEventVisitorNames`. Every text
    is built from it.
- The Watch shows whoever is here as one plain notice on Challenges: the name,
  what they ask, the lamp and how long they stay (29 December 2026). The page
  itself, and opening the casket, stay on the iPhone.
- `it-random-events-ui`: the arrival cutscene, the themed notice board and the
  casket on the phone, and a Watch glance of the live board. Now also owes the
  farewell board (`RandomEventsPayload.departed`) and the strength-goal
  challenge's "weight for reps" rendering.
- `it-visitor-rework` (2026-09-24, this amendment): the Quarryman's
  `strength_goal` template replacing `volume_on_skill`, judged only against a
  set's primary muscle attribution (`RandomEventSession.Effort.primarySkill`)
  (`Sources/IronroadCore/RandomEvents.swift`); `RandomEventVisitor.farewellLine`
  and the departure rule (`RandomEventRecord.hasDeparted(at:)`, mirrored as
  `RandomEventPayload.hasDeparted(at:)`), `RandomEventsPayload.departed`
  (`Sources/IronroadCore/RandomEventPayloads.swift`,
  `Sources/IronroadPersistence/SQLiteRandomEventStore.swift`), and their tests.
  PR #168 review, 2026-09-24 also fixed a decoding gap (`RandomEventsPayload`
  and `RandomEventParameters` now default their new fields when a legacy
  document or row lacks them, rather than throwing) and a double-conversion
  bug in the strength-goal ladder (see "Deriving the ladder" above).
  **A second PR #168 review, 2026-09-24, found the primary-muscle judge
  itself was reading scored (level-scaled) XP shares rather than the
  exercise's own tag, and that an assisted set's logged weight (the
  counterweight) was being read as load lifted — both fixed by giving
  `WorkoutExercisePayload` its own `primarySkill` and `isWeightAndReps`,
  computed once in `ScoringWorkoutProcessor.makeWorkoutHistory` from the
  already-fetched exercise template, and read by `RandomEventSession.from
  (workout:)` and `Effort.primarySkill`/`.isWeightAndReps`
  (`Sources/IronroadCore/WorkoutPayloads.swift`,
  `Sources/IronroadCore/RandomEvents.swift`,
  `Sources/IronroadServer/ScoringWorkoutProcessor.swift`), plus the
  departure and `volume_on_skill`-rename notes above. See the "Second PR #168
  review, 2026-09-24" paragraph under "The Quarryman's strength goal" for the
  worked examples.**
  `LIFTING_VISITORS_ENABLED` stays off; nothing here changes what a device
  shows, only what the rules and the API are ready to show once
  `it-random-events-ui` reads them.
