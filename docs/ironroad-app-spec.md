# Ironroad — spec

> **Current visual authority (2026-09-08):** `docs/art/visual-standard.md`
> and `design/style/approved-visuals.json` record the approved character/fight
> look and Closer map framing. `docs/product/2026-09-08-intent-only-combat.md`
> makes intent-only binding. These supersede conflicting presentation guidance
> below, not mesh/generator schemas or combat balance. Read them before visual
> work; run `python3 tools/art/validate_art.py` before handing it off.

An iOS + watchOS app that turns logged training into RuneScape-style skill levels.

**Serves one person today, and friends are decided (decision 26).** A second
user sees a friend's total level and skill grid and is ranked among friends on
total level. Rows, stores and routes are already scoped by a user identity;
authentication, per-user Hevy keys, webhook routing, push tokens per user,
deletion and a privacy policy are the work that remains, and Hevy Pro is
required of every user.

## Related documents and precedence

This file is the authority on **mechanics, formulas and constants**. The Claude
Design bundle in `design/` is the authority on **appearance**. Where they
disagree, the spec wins on behaviour and the design wins on appearance.

The grill decisions record is binding except where a later accepted amendment
explicitly supersedes a named decision. The product records below extend this
spec and declare their own scope and status. Proposed records do not become
binding merely by appearing in this table:

| Document | Extends |
|---|---|
| `docs/product/2026-09-08-intent-only-combat.md` | **Binding.** Amends decision 36: no predicted enemy damage, actual splats after resolution, true Max Hit in the bestiary; no RNG or balance change. |
| `docs/product/2026-09-10-kinetics-forging.md` | Accepted next-version rate: **4,000 eligible workout XP per Kinetic**, pooled across skills, skill XP retained and remainder carried forward. Fixed over progression; earning and forging join the tighter workout loop. Supersedes illustrative forge rates and older conversion proposals for this design; runtime implementation remains pending. |
| `docs/product/2026-09-10-equipment-led-progression-and-loot.md` | Accepted next-version direction: lower early XP, substantial equipment-led growth, real random workout loot with gear feedback, skill equip requirements, no guaranteed pets/upgrades, and later fight/boss loot. Explicitly supersedes the conflicting portions of decisions 27/32 and the small-boost/pre-gear-only/guaranteed-drop passages. Numerical tuning and runtime changes are not shipped; registered v1/v2 and existing progress are preserved. |
| `docs/product/2026-09-10-personal-record-xp-bonus.md` | Requested personal-best XP bump, supported Hevy API investigation and proposed detection/bonus work. Public API has no documented PR marker; local computation needs an independent history baseline. Amount, metric contract and implementation remain open. |
| `docs/product/2026-09-08-workout-only-first-slice.md` | Incremental workout loop in the existing app: immediate neutral Energy when explicitly selected, shared Stats/history, independent Watch use, preserved progress and historical policy; lifting S1/S2 still gates release. Supersedes only the Energy latency and broader ship-order requirements for this slice. |
| `docs/product/2026-09-06-grill-session-decisions.md` | Thirty-seven decisions from the three 6 September grill sessions. **Binding**; wins over every passage below it names as superseded, until that passage is corrected. |
| `docs/product/2026-09-02-energy-and-sleep-recovery.md` | The Energy resource, sleep restoration, and the pre-workout multiplier applied to completed-workout XP. Approved and implemented. |
| `docs/product/2026-09-02-world-map-and-journey-progression.md` | The world map, Move Points, bosses, death, combat statistics and skill-gated shortcuts. **Proposed, not binding.** |
| `docs/product/2026-09-03-journey-view-and-living-world.md` | The journey view and the consulted route map, character growth driven by training, the equipment wardrobe and moulded armour, the world generated from the skill vector, boss weaknesses, and the compendium. Amends the world map document's Interface section and its product invariant 6. **Proposed, not binding — and it extends a document that is itself not binding, so it sits two proposals deep.** |
| `docs/product/2026-09-03-fights-monsters-and-loot.md` | Played, turn-based fights in the Pokémon shape, free to start and reading only levels, gear and prayer; lesser monsters at dens and as wild encounters; loot from fights that never pays XP by itself (lifting outfit pieces since 28 December 2026); per-skill equip requirements; fleeing, food, potions and prayers; death keeping three items. Amends the world map document's combat statistics, bosses and death sections and its invariants 8, 9 and 13, and the living world document's moves table. Widens this spec's drop table and bag. **Proposed, not binding — three proposals deep.** |

Sections below that those documents amend carry a note saying so. Nothing here
has been silently overwritten.

## Data sources

| Source | Gives you | Used for |
|---|---|---|
| Hevy public API | Sets, reps, weight, set type, exercise template with primary/secondary muscle groups | All lifting XP |
| Apple HealthKit | Workouts, heart rate samples, mindful minutes; recorded workouts only: heart-rate minutes inside a workout count, ambient heart rate never (decision 16) | Cardio, flexibility, meditation, power level |

Hevy API notes: key from `hevy.com/settings?developer`, requires Pro. Endpoints under `/v1/workouts` (list + detail) and `/v1/exercise_templates`. Webhooks are required, not optional — they're what makes a level-up push arrive while you're still in the gym. See Architecture.

Only Hevy's standard exercise templates are used for lifting, so lifting attribution comes entirely from their data. One authored table exists: the cardio modality map (decision 17).

**Ruling, 12 October 2026 (Ollie, TestFlight feedback on build 3584): superseded for lifting.** Lifting attribution moves to an authored, evidence-based exercise table in which every row cites its source. Hevy's tags remain the fallback only for exercises the table does not yet cover, and even then each skill is counted once per exercise, so Hevy's four back areas no longer add up to four secondary shares. Past workouts are rescored under the new table, not only new ones; this is a deliberate exception to grill decision 5 ("tuning never reaches back"). Plan: `docs/superpowers/plans/2026-10-12-tf-exercise-xp-audit.md`.

## The fifteen skills

**Lifting (11):** chest, back, shoulders, biceps, triceps, forearms,
quads, hamstrings, glutes, calves, core. Forearms is a first-class skill because
Hevy exposes it as a standard muscle group; folding it into Back or Biceps would
make the server silently disagree with the source attribution.

Attribution comes from the Hevy exercise template's muscle group fields. Primary muscle gets 100% of the set's XP; secondary gets 33%. A set can therefore feed two skills. (Until the 12 October 2026 ruling above ships. Under these rules a barbell deadlift, which Hevy tags glutes primary with lower back, upper back, lats and traps among its secondaries, pays Back 132% against Hamstrings' 33%.)

**Cardio (2):** endurance (steady state) and conditioning (high intensity). Fed from any recorded activity, Hevy or Health, by measured performance first (distance and time, or power) and heart rate only as a fallback when no performance measure exists; a duration-only session earns half of an activity-specific estimate (v6, stage 5 — see `docs/product/2026-09-22-activity-scoring-amendment.md`, applied 28 September 2026). Split by activity and length: 10 active minutes or less, intervals and stop-start sports credit Conditioning; longer continuous efforts credit Endurance; walks and hikes are always Endurance regardless of length or heart rate. Under the superseded heart-rate-only versions (v1–v4), the split was instead the duration-weighted median heart-rate band (band 3 on percentage of maximum under v1–v3; band 2 on reserve under v4). A cardio session also feeds muscle groups: running feeds endurance at 100 per cent and conditioning, calves, quads and hamstrings at 33; cycling quads and glutes; swimming back, shoulders and core; rowing (since version 10) quads, back and glutes most, then hamstrings, biceps, core and calves, for the same total; walking and hiking endurance and calves, quads and glutes (decision 17; the walking row is an assumption).

**Flexibility (1):** yoga, mobility, stretching and cool-down workouts from Health. Scored on minutes.

**Prayer (1):** mindful minutes from Health. Trains slowly and passively, like the original.

One skill per useful attributable group is the right granularity. More skills
can be added later if the split turns out wrong; the schema and wire payloads
must not assume a fixed count.

Anything beyond level 99 is out of scope. Skills cap there and stay there.

## The character

**This is what the game is for** (Ollie, 29 December 2026): "your avatar gets physically stronger and bigger in
proportion to how you get physically bigger in real life. Your avatar grows as you grow."

- Each of the eleven lifting skills sets the size of its own muscle, at today's level: high Quads give big quads, a low
  Chest gives a small chest. A level that fades takes the size with it.
- The character wears what the player has equipped, and nothing else.
- It is one character everywhere. It is to replace the stand-in figure on the running, cardio, lifting and rest screens
  as well as stand in the World and its fights (`ch-train-own-body`).

None of this is in a released app. The body and its growth are approved and the face is not (AD-046). The hidden 3D
character grows as two halves, upper and lower; growth for each muscle is `ch-muscle-growth`.

On the training screens everything but the pictures is ready: the levels and gear choose them, and they go in
`design/assets/own-body` as `docs/art/own-body-brief.md` says. Until then those screens show the stand-in.

## Lifting XP

> The formulas below are the unchanged registered v2 behavior. The
> [equipment-led progression amendment](product/2026-09-10-equipment-led-progression-and-loot.md)
> defines the next calibration task; it does not rewrite historical awards.

Estimated 1RM per exercise, Epley:

```
e1RM = weight × (1 + reps / 30)
```

Keep a rolling best per exercise. Hold it for 21 days with no data, then decay it 4% a month, floored at 15% below peak — see Atrophy for the evidence behind those numbers.

Intensity fraction for a set:

```
I = weight / e1RM_best
```

XP for a working set:

```
P     = 1 + 9 × (skillLevel / 99)²
S     = (e1RM / bodyMass)^0.5
setXP = reps × 250 × I^2.5 × P × S
```

The 2.5 exponent is what stops light-weight farming: a set at 90% of max pays roughly 5.6× per rep what a set at 50% pays. Adjust the exponent if it feels too punishing in practice — 2.0 is gentler, 3.0 is brutal.

`P` scales set XP by the level of the skill receiving it: 1.0 at level 1, 3.3 at
level 50, 10.0 at level 99 (decision 27). `S` is the absolute-strength term
(decision 6): a lifter at twice bodyweight earns 2.6× a beginner at a third of
bodyweight for the same set. Body mass is the seven-day rolling average of
readings (decision 35).

**The shape is quadratic on purpose.** A linear `P` cannot serve both ends of
the curve: enough help at level 95 means far too much at level 50, and enough at
level 50 leaves the late game a wall. A quadratic is nearly flat early and rises
steeply late, which is where the problem is. The coefficient is 9, not 4
(decision 27). Its historical pacing estimates were 80 at 1.1 years, 90 at 2.5,
95 at 3.6 and 99 at 5.0 for a five-day lifter. On September 9, Ollie
[accepted the current formula and deferred pacing calibration](operations/2026-09-09-xp-calibration-deferred.md).
Those estimates are not slice acceptance targets; the formula above is unchanged.

`P` is evaluated against the level at that moment, under the scoring version
stamped on the workout; a replay reproduces it exactly (see *Architecture*).

The property worth preserving survives: measured in elapsed time rather than XP,
level 92 still lands 57% of the way to 99. The late game is still the hard part.

**Warm-up sets** score at a fixed `I = 0.5`, capped at 3 warm-up sets per exercise per session. Enough that warming up is never a cost, not enough to farm.

**Drop sets** score normally on their actual load. They're hard; the formula shouldn't punish the lighter weight.

**Failure sets** get a 1.15× multiplier.

**Timed holds** (Hevy `duration` templates whose muscle groups map: plank, side
and reverse plank, hollow rock, L-sit, dead hang, wall sit) score as bodyweight
sets from scoring version 3: the load is body mass and the repetitions are the
hold's seconds divided by three, so the rolling best, intensity, warm-up cap,
failure multiplier, `P` and `S` all apply unchanged. A 41-second plank pays
about what 14 push-ups pay. Distance, step and floor work logged in Hevy is
never lifting XP; it is cardio's, from Health. Versions 1 and 2 skip holds, so
their stamped workouts replay as before
([design](superpowers/specs/2026-09-14-timed-holds-design.md)).

**A set far beyond the best** counts as only so many repetitions from scoring
version 8. Version 9, which new workouts take from the release after December's
(Ollie, 22 December 2026), has the same limit. Since version 7 a
set is measured against the best from before the session, so without a limit one
freak set could pay tens of thousands. A working set in an exercise with history
counts as at most 30 repetitions (a 90-second hold), or as many as the best ever
already predicted at that load, `30 × (best / weight − 1)`, whichever is more. A
warm-up counts as at most 30. A working set in an exercise with no history is its
own best and counts in full. The limit applies to `reps` and to the `e1RM` inside
`S`. The rolling best still records the set as it was done and is the yardstick
from the next session, so going past the limit pays nothing more that day and less
in the sessions after it.

Session XP for a muscle group is the sum of its attributed set XP.

> **One multiplier is applied after this, and it is shipped.** The Energy
> balance immediately before the workout's `startedAt` finalises its base XP:
> exactly `100` is Fresh legs `1.10x`, `30...99` is Normal `1.00x`, `10...29` is
> Low Energy `0.75x`, and `0...9` is Exhausted `0.25x`. Missing, stale or
> incomplete evidence finalises at the neutral `1.00x` and can never produce a
> penalty. `docs/product/2026-09-02-energy-and-sleep-recovery.md` is binding on
> those tiers and on the two-phase finalisation protocol that makes them exactly
> once.

## Cardio XP (MyZone bands)

**v6 (stage 5, applied 28 September 2026):** the performance method scores first — a fixed reference pace per activity, an intensity-priced reference minute (rowing and swimming 140 base XP, running and outdoor cycling 210, walking and hiking 70), a speed factor of 0.4–1.5 above or below the reference pace, and power scored by its cube root for cycling. Heart rate scores only an activity with no performance measure; a session with only a duration earns half of an activity-specific estimate. The two methods are never combined. The bands table below stands unchanged, both as the heart-rate method's own scale and as the pricing scale the performance method's reference minute is set against (a reference minute pays what the heart-rate path pays at that activity's published intensity, per decision 39 below).

Points per minute by heart rate on the scoring version's scale. Under versions 1 to 3 the scale is percentage of maximum heart rate and the table is MyZone's:

| Band | % of max HR | Points/min |
|---|---|---|
| 1 | 50–59 | 1 |
| 2 | 60–69 | 2 |
| 3 | 70–79 | 3 |
| 4 | 80–89 | 4 |
| 5 | 90+ | 4 |

Under version 4 (decision 38) the scale is heart-rate reserve, `(HR − resting) ÷ (max − resting)`, the scale Fitness measures its zones on; bands two to five are Fitness's zones two to five, band one's floor is where MyZone's grey band starts for a typical resting and maximum rate, and the points are MyZone's read off at the heart rates each reserve band covers, rising through the top two bands:

| Band | % of reserve | Points/min | MyZone at the same heart rate |
|---|---|---|---|
| 1 | 30–59 | 2 | grey to green, 1–3 |
| 2 | 60–69 | 3 | green, 3 |
| 3 | 70–79 | 4 | yellow, 4 |
| 4 | 80–89 | 5 | yellow to red, 4 |
| 5 | 90+ | 6 | red, 4 |

Fractional minutes pay their fraction (MyZone credits whole minutes only). Decisions 38 and 39 settle this version's table, rate and level multiplier; future tuning requires another version.

Max HR: the highest rate *held* for thirty seconds inside a workout recorded in HealthKit over the trailing 12 months (pr-cardio-maximum-heart-rate), not a single spike and not `220 − age`. Fall back to the age formula only if there's no data; a hand-set figure in Settings comes first. Resting HR, for the reserve scale: the median of Health's daily figures over the trailing fortnight; a hand-set figure first; an assumed 60 when Health has none, written beside the award so the assumption is visible.

Under versions 2 and 3, multiply the raw point total by 50 with no level multiplier (decision 28). Under version 4, multiply by 35 and apply the level multiplier `P` at the cardio skill's own level, as every other skill does (decision 39): the phone submits the base figure and the server applies `P`. Decision 28's arc-parity test is retired; decision 39 pins session parity instead, ten hard minutes worth about 1.2 of a working set at equal levels, and records what the arcs become. The endurance/conditioning split is the band the duration-weighted median falls in: band 3 on percentage of maximum (70 per cent), band 2 on reserve (60 per cent, the nearest boundary to the same heart rate).

### The AFK path — low-intensity volume

MEPs are zero below 50% of max HR, so a gentle walk earns nothing, which is wrong. Real aerobic base is built substantially by low-intensity volume, and the RuneScape parallel is exact: slow, cheap, high-hours training that gets you there eventually.

The kilocalorie path is the fallback for a session without heart-rate data, never a second method (decision 16); with heart rate present it cannot win.

```
MET-min path  = 480 × (activeEnergy_kcal / bodyMass_kg)
```

The MET-minute path works because MET-minutes fall straight out of HealthKit: one MET is roughly 1 kcal per kg per hour, so MET-minutes equal 60 × kcal ÷ body mass. It captures pace, gradient and your own mass without needing heart rate at all, which is exactly what you want when heart rate is uninformative. Take it at 8 XP per MET-minute.

**Daily steps** outside recorded workouts: optional, and if you want it, count only steps above a 6,000/day baseline, at half the MET-minute rate, capped at 2,000 XP/day. Passive step data is noisy and uncapped it becomes the dominant XP source, which defeats the point.

**Prayer** is 136 XP per credited minute (decision 8): the first 60 minutes each day at full rate, the next 30 at half, nothing beyond 90; minutes overlapping a detected sleep interval are not credited, computed on device. Prayer takes the full level multiplier `P` (decision 29): ten minutes a day reaches 83 in year one and 99 in 3.3 years, the fastest skill in the game, balanced by its decay (below). **Flexibility** takes the same curve and `P` at 68 base XP a credited minute (v6, stage 5, decision 8's daily curve): yoga feeds Flexibility, Pilates splits 50/50 with Core; no duration discount.

Low-intensity sessions also reset the endurance grace clock in full. That's not a concession, it's accurate: easy volume genuinely maintains an aerobic base.

## The level curve

Straight RuneScape formula:

```
XP(L) = floor( (1/4) × Σ[n=1..L-1] floor(n + 300 × 2^(n/7)) )
```

| Level | Cumulative XP |
|---|---|
| 10 | 1,154 |
| 20 | 4,470 |
| 30 | 13,363 |
| 40 | 37,224 |
| 50 | 101,333 |
| 60 | 273,742 |
| 70 | 737,627 |
| 80 | 1,986,068 |
| 92 | 6,517,253 |
| 99 | 13,034,431 |

Level 92 being the halfway point to 99 is the property worth preserving — it's why the late game feels like an achievement rather than a formality.

Calibration target: a five-day lifter maxes in five years; someone training hard and consistently is in the top few per cent inside five years, and the curve should say so (decision 27). If early testing overshoots, scale the `× 250` constant in `setXP` down rather than touching the curve.

## Headline numbers

**Total level** — sum of all fifteen skill levels. Max 1,485.

**Power level** — 70% of the primary skills' average plus 30% of the ancillary
skills' average, rounded once to the nearest integer. Range 1–99. Ollie's approved
September 19 split supersedes the old Fitness formula and the initial equal-mean draft.

- Primary: Chest, Back, Quads, Hamstrings, Glutes, Endurance, Conditioning.
- Ancillary: Shoulders, Biceps, Triceps, Forearms, Calves, Core, Flexibility, Prayer.

```
power = round(0.70 × mean(primary levels) + 0.30 × mean(ancillary levels))
      = round((8 × sum(primary levels) + 3 × sum(ancillary levels)) / 80)
```

The supplied total-280 profile gives Power 21 (primary sum 173, ancillary sum 107).
Total level alone no longer determines Power. Missing skills count as 1; inputs
are clamped to 1–99 before arithmetic. This changes the headline and its future
congratulations, not XP, Kinetics, decay, or combat balance. Combat v1 retains its
existing weighted input under `HeadlineNumbers.legacyCombatLevel`. Existing
`fitness` storage and notification identifiers remain stable. See
[the amendment](product/2026-09-19-power-and-workout-rewards.md).

**Scope amendment, 28 September 2026.** Ollie removed the aerobic-efficiency
card, its trend lines and the accompanying VO2 max display from product scope.
They are not deferred work or requirements of the Endurance skill detail.
This supersedes the aerobic-efficiency portion of decision 14 and the earlier
product pitch. Endurance itself and existing cardio scoring remain in scope.

## Bonus XP events

- **Comeback bonus.** First session back after 7+ days of no training: 2× XP. Kills the "streak's broken, why bother" spiral. Gym sessions and recorded activities count as training; mindful minutes don't (Ollie, 22 December 2026). The gap runs from the end of the last session to the start of the new one, to the second, so exactly seven days is a gap. The first session ever is not a return, one gap pays once, and a gym workout and its cardio rows are one session. It pays at most once every four weeks, from the start of one doubled session to the start of the next, or training every eighth day would be doubled every time (Claude, 23 December 2026). What a session earned is recorded when it is first scored and never changes. On from the release after December's (`IRONROAD_COMEBACK_BONUS` in `fly.toml`).
- **Neglect bonus.** Any muscle group more than 10 levels below your lifting
  average earns at the `P` of that average rather than its own, until it closes
  the gap.

  Read exactly, inside a session as well as between sessions. The average and
  the muscle's own level are taken as they stood before the session. The gap is
  closed at the first level no longer more than 10 below that average. XP that
  takes the muscle up to that level earns at the average's `P`; the rest of the
  session earns at the muscle's own `P`. What counts is the XP credited, with
  Energy and any bonus multiplier in it. The bonus never pays less than the
  muscle's own `P` would. A workout and the cardio logged in it are graded one
  after the other, each from the levels it finds.

  This replaces a flat 1.5×, which `P` broke outright. Under a quadratic `P`
  (coefficient 9) a skill at level 40 earns 3.4× slower than one at 90, so a
  flat 1.5× left it at a net 0.44× — still falling further behind, which is the
  exact opposite of the bonus's purpose. Borrowing the average's `P` self-scales
  with the size of the gap: against an average of 90, 3.42× catch-up at a
  50-level deficit, 1.96× at 30, 5.36× at 65.

  Built in scoring version 8 and carried by version 9, which new workouts and
  activities take from the release after December's (Ollie, 22 December 2026).
  Version 9's smaller level bonus makes this one smaller too: at a 50-level
  deficit against an average of 90 it is 2.60×, not 3.42×. The average is the
  plain mean of the eleven lifting skills' earned levels, never rounded. While
  the bonus would pay, the muscle's skill page says how much more it earns and
  when that stops. An activity earns it when it is scored under version 8 or 9.
  Only with the lifting outfits switched off does an Apple Health activity keep
  the version the phone sends, 7, and earn none.

  It is also the more honest mechanic. Your body is systemically trained; the
  lagging muscle is the only thing that has not caught up, which is the same
  reasoning behind muscle memory paying 2× toward levels you have held before.
- **Bonus weekend.** Six shared surprise weekends a year, randomly drawn at least 28 days apart across year boundaries. Each runs Saturday 00:00 to Monday 00:00 UTC and multiplies all workout/cardio training XP by 1.5, excluding lamps. One optional start notification uses Bonus events; no advance announcement or future calendar. The banner and the notification give the end in the player's own time. The original factor is saved with each source and composes after level/muscle-memory grading, before Energy. On in production from the release after December's (Ollie, 22 December 2026).

Rest days cost nothing but earn nothing. No XP for recovery — that gamifies not training.

> **Still true, and now visible.** Rest earns no XP and never will. But it is no
> longer mechanically invisible: Energy restores over rest and sleep, and the
> world map proposal makes campfires both a node you land on and the point you
> respawn at after dying to a boss. Rest therefore becomes strategically
> valuable without a single point of XP being awarded for it, and without any
> surface mentioning recovery. That is the only way this product should ever say
> something about resting.

## Atrophy

Unlike RuneScape, levels fall. Standing still requires work, which is the whole point.

**The wait is the player's choice since 27 December 2026.** One wait covers every skill: Easy 14 days, Normal 7 (what
everyone starts on), Hard 7 with half the half-life and a floor 3 levels deeper. The half-lives and floors in the table
below still hold on Easy and Normal; its grace column and the 21-day argument under it describe only the days before
the change. A speed is dated and never works out past days again. The rules are in
`docs/superpowers/specs/2026-12-27-fading-redesign-design.md`.

The rates have to differ by system, because detraining does. Aerobic capacity goes first and fast: Coyle's 1984 detraining study saw VO2 max drop about 7% in the first 12 days, and Mujika and Padilla's reviews put losses at roughly 4–14% after four weeks in trained athletes, much of it plasma volume. Strength is far stickier — most studies find the majority retained across 4–12 weeks of complete inactivity, with losses in the region of 7–12%. A single decay rate across all fifteen skills would be physiologically wrong and would feel wrong.

| Skill group | Grace period | Decay half-life | Floor |
|---|---|---|---|
| Lifting (11) | 21 days | 4 weeks | peak − 12 levels |
| Endurance, conditioning | 7 days | 4 weeks | peak − 25 levels |
| Flexibility | 7 days | 3 weeks | peak − 30 levels |
| Prayer | 7 days | 3 weeks | peak − 30 levels |

Prayer and flexibility decay steeply (decision 30): a fast-earning skill that must be held daily is honest; the level means *I meditate*, present tense; muscle memory makes the return quick.

The lifting numbers are calibrated to land on the evidence rather than chosen for feel. Reviews put max strength as retained for about 3 weeks — hence the 21-day grace — then falling 7–12% across 8 to 12 weeks of inactivity, and generally staying above untrained levels indefinitely.

Converting a strength loss into a level loss uses the fact that strength grows roughly with the log of accumulated training, so a 7% drop rolls you back about 8 levels and a 12% drop about 13, near enough regardless of where you start. A 21-day grace, 4-week half-life and a floor of 12 levels below peak reproduces that: 5 levels down at 4 weeks past grace, 8 at 8 weeks, 10 at 12 weeks, bottoming out at 12 and staying there however long you're away. Same shape at level 50 and level 90.

Grace is per skill and resets on any session that feeds it. After grace expires, evaluated nightly:

```
XP(t) = floor + (XP_at_grace_end − floor) × 0.5^(days_past_grace / half_life)
```

The floor matters. Without one, six months off takes you to zero, which is both false and demoralising enough that you'd delete the app rather than face it. With it, a long layoff costs you real levels but never your history.

**Rolling 1RM decay.** Same evidence, same shape: hold the recorded best for 21 days, then decay it about 4% a month, floored at 15% below peak. Too slow and a stale PR permanently suppresses your intensity fraction so everything scores low; too fast and old sets inflate.

**Muscle memory.** XP earned toward a level you've previously held pays 2× until you're back at peak. This isn't a sop — retained myonuclei mean regaining lost mass and strength genuinely is faster than building it the first time, and the mechanic should reflect that.

**Pause.** A manual toggle for injury, illness or a planned deload that suspends decay. Cap it at four weeks a year so it stays honest.

Power level needs no separate decay logic: it is recalculated from the displayed skill levels.

### Notifications

Level-ups fire in three places: a push notification while the app is closed, a banner if it's open, and an in-app level-up card waiting the next time you open it. Unopened level-ups queue rather than being missed. Same for drops and pets.

Decay warnings come before the drop, not after. A message saying endurance drops to 58 in two days is actionable; one saying it already dropped is just a telling-off.

- 48 hours before a level-down: warning, naming the skill(s) at stake and the level, definite ("drops to 4 by Friday"), never hedged ("may drop") — `nt-decay-warning-ux`, decisions D1 and D2, 24 September 2026, reversing decision 23's "counting rather than naming" below. The tile's own marker and the push appear within the hour of each other (answer g), after that day's 03:00 UTC decay run — not literally at the same instant, and subject to the at-most-once-a-week push limit, so a push can lag the arrow by longer, or not arrive that week at all (spec's D5). That "within the hour" figure is this branch's own claim and does not account for `nt-quiet-hours` (PR #165, answers a and b): once quiet hours ship, a digest made just after the 03:00 UTC run sits inside the 22:00–06:00 UK blackout and is held until 06:00, so the push routinely trails the arrow by two to three hours rather than one (fourth review, nit).
- On level-down: a page of its own at the first opening afterwards, once each on iPhone, iPad and Watch, naming every level that fell, the worst first: the old and the new number, why, what wins it back and what the total level fell by. Ollie, 29 December 2026: "Yes, losing a level should get its own page", in place of answer (e) of 24 September 2026, "not built". There is no push for it.
- At most one decay push a week, naming the skill(s) at risk rather than only counting them (decision 23, reversed 24 September 2026 — see above): *Prayer is fading*, *Prayer and Chest are fading*, *Prayer, Chest and 2 more are fading*; tapping it shows which; tile markers and the inbox carry the detail. A correction after a replay is a second kind: one push per correction event naming the cause, never one per skill (decision 24).

## Collection log and achievements

Retrospective, not prescriptive. Everything below auto-detects from Hevy or HealthKit — no manual "mark complete" checkbox, because with one user that's just a to-do list you'll stop ticking.

### Collection log

> **Amendment, 2026-09-22:** the collection log now holds items, grouped by
> where they came from, as in OSRS. The per-movement record below moves into
> each skill's page, and strength standards move to achievements. The
> [collections record](product/2026-09-22-collections-achievements-and-quests.md)
> is binding on the split; the movement table and per-entry fields below still
> describe the per-skill records.

A curated table of about 200 canonical movements is the item table (decision 21). Bench press is one slot however it was performed; barbell, dumbbell, machine and Smith are marks inside it. Custom and unrecognised templates feed attribution and sit outside the log. Hevy's library is 451 built-in templates on the owner's account, of which most are variants (the owner's captured fixture; **Assumption** that the shape generalises to other accounts). Grouped by muscle group so it mirrors the skill grid — "Back: 23/61", "Calves: 3/9".

Each filled entry stores sessions logged, best e1RM, lifetime volume, first-logged date. That makes the log double as your PR book. The empty slots do the work RuneScape's do: they quietly point out that you've trained hamstrings with nothing but a leg curl for two years.

Tiered per entry, like kill counts: logged once, 10 sessions, 100 sessions.

### Strength standards

Auto-detected from Hevy e1RM against HealthKit body mass. The ones lifters actually recognise:

| Standard | Threshold |
|---|---|
| Bodyweight bench | 1.0 × BW |
| Bodyweight overhead press | 1.0 × BW |
| 1.5× squat | 1.5 × BW |
| 2× deadlift | 2.0 × BW |
| Ten strict pull-ups | 10 reps, bodyweight |

Award on estimated 1RM from a real working set. Do **not** create achievements that reward attempting a true max single — if a badge is the reason you go for a one-rep max, the badge caused the injury.

Lock each standard to your body mass on the day of the qualifying lift. Never re-evaluate historic lifts against a newer, lower weight — otherwise losing weight unlocks badges without you lifting anything, and the app starts quietly rewarding cutting.

### Weigh-ins

Body mass is an input to lifting XP through the strength term, to hit points and to the strength standards, as a seven-day rolling average (decisions 6, 19, 35). The reward-the-act framing and the cutting objection are withdrawn: a 2.7 per cent effect is not a driver of behaviour.

**Stale data greys out derived stats.** Body mass older than 14 days marks strength standards as unverified — still shown, not awarded, until you re-weigh. No XP either way.

**Consistency is a collection log entry.** "Weighed in weekly for 12 consecutive weeks", cosmetic reward, indifferent to which direction the number moved.


### Diaries

> **Fleshed out 2026-09-22.** `docs/product/2026-09-22-diaries.md` gives the
> 125 tasks, how each is judged from Hevy and Health, the tier rewards and the
> Achievements tab inside Quests; the first seven domains and the
> examples below are unchanged.

Grouped by domain rather than region, Easy through Elite:

- **Barbell** — the big lifts, progressive thresholds
- **Dumbbell** — unilateral work, imbalance closing
- **Calisthenics** — pull-ups, dips, pistol squats, handstand holds
- **Road** — 5k, 10k, half, sub-thresholds on pace
- **Hills** — cumulative ascent, single-hike ascent
- **Water** — swim, row, paddle
- **Mobility** — flexibility streak weeks, session length
- **Core** — planks, holds and hanging leg raises (added 28 September 2026)
- **Cycling** — distance, pace and climbing on a bike (added 22 December 2026)
- **Prayer** — mindful minutes and weeks in a row (added 22 December 2026)

Example Easy: log a swim, a row and a paddle. Example Elite: row 2k under 7:30.

### Rewards

Cosmetic rewards — tile frames, log completion percentages — remain the default
and the majority.

> **No skill-grid border** (Ollie, 29 December 2026). This section used to give
> one at 100% of a diary. It was drawn, and Ollie turned it down: "I don't want a permanent guild border, no. That changes the user interface of the game itself. No, and finishing achievements and whatnot, you get currency or lamps or cosmetics or whatever. Gear, like you do in RuneScape, but you shouldn't change the border of the entire skill thing."
> Diaries give what they give today: a lamp for each tier, and the diary's own
> piece of gear at Elite.

> **The blanket ban on XP multipliers is withdrawn.** It read "No permanent XP
> multipliers — they compound, and they'd wreck a calibration you haven't done
> yet." The compounding concern is still real and is handled below, but the rule
> as written left the late game unplayable.

### The late-game wall

The RuneScape curve is exponential by design, and that property is worth
keeping — level 92 being halfway to 99 in XP terms is what makes the late game
an achievement. But RuneScape solves its own curve with something Ironroad does
not have.

Session XP here is **intensity-relative**, before `P` is applied: `I = weight
/ e1RM_best` stays roughly constant as you get stronger, and the MyZone bands
are percentages of your own max heart rate. A hard session pays about
25,000 XP at level 40 and about 25,000 XP at level 90, before `P`. Session XP
is scale-free in intensity terms for life — which is exactly why `P` exists:
to scale that level-independent base by the level receiving it (below).

In RuneScape it is not. Normal logs are 25 XP, yews 175, magic logs 250 — a
**tenfold throughput increase** unlocked by levelling. That, not multipliers, is
how the curve is beaten. RS3's skilling outfits add roughly 5% on top and are
garnish.

**Measure this per muscle group, not per session.** A level belongs to one
skill, and a five-day lifter's session under decision 27 pays roughly 20,000
to 25,000 XP split across every muscle group it touched. At today's base of
250, a realistic figure for one muscle group on a day it is trained is five
working sets near 85%, which is `5 × 10 × 250 × 0.85^2.5 ≈ 8,330 XP`, and a
given group is trained about 1.4 times a week. That worked example omits the
strength term `S`; reconciled against the arc below, it implies an `S` of
about 0.55 — the constant that reconciles the worked example with the
published arc, not a figure with a settled physical reading, and an
inference from decision 27's own published figures rather than a decision
itself (assumption A1 territory; Ollie may want to set it directly).

Before decision 27, at the old base of 100 and coefficient 4, the real arc
for a five-day lifter reached level 80 in 5.1 years, 90 in 11.4 and 99 in
23.8 — a dead number, not an achievement, and not to be confused with the
three-times-a-week specialist's 2.3 years to 99 (*Level-scaled set XP*,
below). It was round one's own original table, modelling that specialist
case and presenting it as the general arc, that understated the real
five-day-lifter timeline by roughly a factor of five; recomputing it
correctly is what produced this dead arc, which decision 27 then estimated at
1.1, 2.5 and 5.0 years. The base constant and `P`'s coefficient were
recalibrated for exactly this reason.

A flat multiplier cannot fix a problem this size, and it is worth being
precise about why. A constant factor shifts an exponential sideways without
changing its shape: a modest percentage bonus barely dents a multi-year gap.
Copying RS3's ~5% skilling outfits without RuneScape's tenfold content
scaling would have bought weeks against years.

### Level-scaled set XP

**Binding.** Retain the current formula for this slice. Pacing calibration is
deferred by the [September 9 owner decision](operations/2026-09-09-xp-calibration-deferred.md);
later tuning must follow the scoring-version contract.

Apply one multiplier to set XP, scaled by the level of the skill receiving it:

```text
P     = 1 + 9 × (skillLevel / 99)²
S     = (e1RM / bodyMass)^0.5
setXP = reps × 250 × I^2.5 × P × S
```

`P` is 1.0 at level 1, 3.3 at level 50 and 10.0 at level 99 (decision 27). `P`
is evaluated against the level at that moment, under the scoring version
stamped on the workout; a replay reproduces it exactly (see *Architecture*).

Historical decision-27 estimates for a five-day lifter hitting each muscle
1.4 times a week, retained for comparison rather than as current release targets:

| Level | Years |
|---:|---:|
| 80 | 1.1 |
| 90 | 2.5 |
| 95 | 3.6 |
| 99 | 5.0 |

The historical specialist estimate was 99 in 2.3 years at three sessions per
week. The linked September 9 decision records the actual current-formula fixture
outputs and the earlier failed estimate; it does not claim these estimates were met.

**Why quadratic and not linear.** A linear `P` cannot serve both ends of the
curve. Tuned to fix the late game it inflates the early game; tuned for the
early game it leaves the late game a wall. A quadratic is nearly flat at low
levels and rises steeply where the wall actually is:

| Shape | `P` at 50 | `P` at 99 |
|---|---:|---:|
| Linear `1 + L/99` | 1.51 | 2.00 |
| Linear `1 + 3L/99` | 2.52 | 4.00 |
| **Quadratic `1 + 9(L/99)²` (decision 27)** | **3.3** | **10.0** |

See the table above for the arc this produces. The coefficient — 9, not the
earlier 4 — is the constant to tune; the shape is not.

**The property worth keeping survives.** Measured in elapsed time rather than
XP, level 92 lands 57% of the way to 99. Still past halfway, still the hard part.

**Why level rather than lift progress.** An earlier version of this proposal
scaled on `currentPeak / firstPeak` for each exercise, on the reasoning that a
140 kg bench is genuinely more work than a 60 kg one and the intensity-relative
formula discards that. It is more physiologically honest and it was rejected
anyway, for two reasons. It rewards starting weak — someone going 20 kg to
100 kg gets 5x while someone going 80 kg to 140 kg gets 1.75x, so it penalises
arriving already strong. And the baseline is fragile: one light exploratory
session at the beginning inflates the multiplier permanently. Level is
accumulated progress with the gaming removed.

**Known side effect.** A higher-level skill earns XP faster, which mildly
favours your strongest skills. It cannot run away, because cost grows about
10.4% per level while reward grows about 1%, and the neglect bonus (any muscle
group more than 10 levels below your lifting average earns at that average's
`P`) pushes the other way. Watch it rather than pre-emptively correcting it.

### Lamp grades

**Binding.** The percentages remain open to calibration; the mechanism does not.

Lamps originally paid a multiple of the session that dropped them. Whether
that still breaks down the same way at high level is unresolved, and the
figures below have not been recalibrated to settle it. At level 94, `P` is
9.11, so one muscle group's worked-example session (above, 8,330 XP before
`P` and `S`) is roughly **5 to 9 per cent** of the 826,944-XP level cost,
depending on whether the inferred `S ≈ 0.55` is applied: `8,330 × 9.11 ≈
75,900 XP` without it (9.2%), or `8,330 × 0.55 × 9.11 ≈ 41,750 XP` with it
(5.0%). Decision 27's own lamp check, though, quotes "the session term's
4,315" at level 94 — about **0.5 per cent**. These three do not reconcile,
and it is a gap in decision 27's own arithmetic rather than something this
pass can close by choosing one. RuneScape has the same problem with
fixed-XP quest rewards, and it is not a property worth inheriting whichever
figure is right: a session-sized reward is at the mercy of whatever that
particular session happened to be worth, where a grade guarantees a fixed
share of a level. The crossover level, the sessions-saved table and the
confetti framing below were all computed at the pre-decision-27 base and
have not been recalibrated against decision 27 (open item, end of this
subsection).

**Decided (Ollie, 2026-09-23): the session term is withdrawn.** "Okay not
based on a session, but the current level. That's how OSRS works." A lamp
pays only its grade's share of the next level of the skill it is spent on,
priced at that skill's current level when the lamp is rubbed:

```text
lampXP = ceil( grade × nextLevelCost(current level) )
```

The earlier formula, `max(grade × nextLevelCost, gradeMultiplier ×
sessionXP)`, and its crossover at about level 74 no longer apply. At low
levels a level is cheap, so a lamp pays little there: a Lesser lamp at
level 10 pays 5 XP and a Radiant at level 50 pays 2,653. Each lamp is
rounded up to whole XP, so four Radiant lamps are always at least a whole
level, and a batch is rubbed one lamp at a time (decision 3), each priced
at the level it lands on. Built as `LampSpend` (`it-lamps`).

Every figure below — the sessions-saved counts in
the table, and the two sentences after it — was computed at the
pre-decision-27 base and awaits recalibration against decision 27 (open
item, end of this subsection). Of the figures in this subsection, the grade
percentages (2/5/10/25) are the design's own; the rest are illustrations —
and, per the head of this subsection, the percentages themselves remain
open to calibration too.

| Grade | % of next level | Rarity | Sessions of that skill saved at 94 | at 98 |
|---|---:|---|---:|---:|
| Lesser | 2% | common | 1.1 | 1.5 |
| Standard | 5% | uncommon | 2.7 | 3.8 |
| Greater | 10% | rare | 5.4 | 7.5 |
| Radiant | 25% | ultra rare | 13.5 | 18.8 |

The top grade is deliberately above the 10% ceiling first considered: at the
old base, 10% saved five sessions at level 94 (pleasant but forgettable) and
25% saved nearly three weeks of training (an event) — the shape the ceiling
is meant to produce, an ultra-rare drop feeling like an event, though those
specific counts await recalibration.

**Hoarding is allowed and expected.** Lamps do not expire and are not capped,
per the freedom-to-combine principle below, so four Radiant lamps saved and spent
together are a free level. That took four ultra-rare drops to assemble and the
app has no opinion about it.

**The skill is the player's choice**, as with the existing focused lamp. Spending
a lamp on a high-level skill is worth more than spending it on a low one, which
makes the choice a real one. The neglect bonus pushes the other way, and neither
is the app telling anyone what to train.

**Open, Ollie's:** re-base the *Lamp grades* figures above — the level-74
crossover, the sessions-saved table, the confetti framing, and the matching
figures elsewhere (the superseded *Lamps* blockquote's 2%-of-a-level and
level-79 crossover; the pitch's 1.5 per cent and its Radiant-lamp "nearly
three weeks" count) — against decision 27, and reconcile decision 27's own
lamp check, which quotes "the session term's 4,315" at level 94, with this
section's worked example, which gives roughly 5 to 9 per cent of a level
for the same case depending on whether `S` is applied. The three do not
currently agree. (The session term and its crossover were withdrawn on
2026-09-23, above; the percentages remain open.)

### The Whetstone is the late-game carrot

Built on 28 December 2026 (`it-charged-items`); the rulings that settled the open points are in
`docs/superpowers/plans/2026-12-22-next-features/whetstone.md`.

Equipment is not garnish. An earlier draft of this section said it was, and
bounded XP boosts to "small, single-skill and few". That was too weak, for a
reason the arithmetic above makes obvious: between 93 and 94 the XP bar barely
moves, and something has to be worth showing up for. A rare drop that shrinks
the remaining gap is a better answer than a bar that creeps.

The chase is the mechanic. People run a boss five thousand times for a
one-in-five-thousand drop, and the dice are why they show up. That transfers to
training directly and it is the strongest carrot this design has.

**Denominate the charge in levels, not XP.** A charged doubler holding half a
level of bonus XP halves the remaining grind at every level, forever, with no
rebalancing:

| Level | Sessions to next | With one charged doubler |
|---:|---:|---:|
| 70 | 4 | 2 |
| 85 | 18 | 9 |
| 90 | 29 | 15 |
| 94 | 42 | 21 |
| 98 | 62 | 31 |

**Charges rather than permanence, for one reason.** A permanent doubler is not
the imbalance risk it looks like — modelled from level 90 it opens only a
four-level gap after a year and the 99 cap closes it entirely by year two. The
objection is that a permanent drop *ends the chase it created*. You win it once
and the dice stop mattering. A charged item is re-winnable, so the carrot
survives being caught, and it adds a decision worth making: burn it now, or hold
it for the 97 push.

This is also the more RuneScape-authentic shape. Charged and degrading items are
everywhere in OSRS precisely because they let an item be powerful without being
final.

**Which skill it applies to is the player's choice**, as with a focused lamp,
consistent with the freedom-to-combine principle below. The app does not aim the
prize at the skill it thinks you should train.

**Rarity should rise with the grind.** The pet curve already solves this exactly,
and the same construction applies:

```text
F(x) = min(1, peakXP_for_skill / 13,034,431)
P(drop this session) = (F(b) - F(a)) / (1 - F(a))
```

The carrot appears when it is needed, gets no more likely for someone farming
easy sessions, and needs no pity counter.

**Settled 2026-09-06 (Ollie).** The item is the **Whetstone**: you take it to
the blade and it wears down, so the mechanic reads without a word of
explanation.

- **It doubles earned XP only.** Granted XP — lamps, potions, bonus events —
  passes through untouched and burns no charge. The Whetstone is a reward for
  showing up, and there is no lamp-and-doubler combination to optimise. The
  earned/granted ledger below already tracks the two separately, so this rule
  costs nothing to enforce.
- **One charge size: half a level.** Every Whetstone holds half a level of
  bonus XP whatever its rarity, halving the remaining grind once, at any level
  — the table above is the whole calibration. Rarity governs how often one
  appears, never how much it holds.
- **A doubler only.** No rarer 3x tier. One item to find and understand, and
  the rarity curve already makes it scarce exactly when the grind starts to
  bite.

Where it sits in the drop table is settled too: one roll of its own beside a session's
other loot, at that session's earned XP ÷ 13,034,431, and never guaranteed.

### Permanent boosts stay small

> **Future-design restriction superseded on 2026-09-10.** The
> [equipment-led amendment](product/2026-09-10-equipment-led-progression-and-loot.md)
> makes substantial permanent equipment progression part of the next version.
> The Barbell description below remains a record of shipped behavior.

Permanent, always-on XP boosts remain the *minor* case. The shipped Ironbound
Barbell grants **+5% Chest XP** on barbell chest exercises while equipped,
applied to the immutable per-set trace before the Energy multiplier so every
total still reconciles.

The original compounding concern survives here as a bound: permanent boosts stay
small and single-skill. The heavy lifting is done by charged items, which cannot
compound indefinitely because they are spent.

`docs/product/2026-09-02-world-map-and-journey-progression.md` proposes
separating equipment into three formally distinct stats — appearance, boss damage
and XP boost — so an item can be desirable without touching the XP ledger at
all. That remains the preferred direction for gear whose appeal is power rather
than progression.

No consecutive-day streaks. A streak mechanic is an anti-rest-day mechanic, and it contradicts the decay design, which already handles "keep showing up" properly.

## Drops

> **Next-version amendment, 2026-09-10:** equipment may improve subsequent
> workout loot odds; pet and Whetstone guarantee constructions are superseded.
> The [new mechanics record](product/2026-09-10-equipment-led-progression-and-loot.md)
> names the exact changes and open calibration decisions. The rules below
> remain the historical/live implementation until a versioned replacement ships.

Every logged session rolls a loot table. The roll's quality scales with session XP, which is the mechanic that makes the whole thing safe: a junk session rolls a junk table, so there's no way to farm drops by logging fifteen trivial workouts a day. Ten quiet minutes reach the cap on their own, so all of a London day's mindful sittings share one set of finds (29 December 2026): a later sitting draws only for what the day's total adds beyond what was already drawn for, up to the cap. Under decision 27 every real session clears the 1,250 XP cap, so the odds are effectively flat; re-basing the cap is open.

### What drops

**Cosmetic fragments** (common). Tile frames, alternative skill icons, grid colour palettes. Collect enough of a set to unlock it. Pure prestige, exactly as it should be.

**Ironbound Barbell** (common, unique weapon; first implemented vertical
slice). Each newly scored workout rolls
`min(25%, unmodifiedWorkoutXP / 5,000)`. The roll and ownership record are
server-authoritative, audited and atomic with the workout award, and only
become visible after that workout's Energy XP result is terminal. Retries never
reroll or duplicate it. Once picked up and equipped, it adds 5% to Chest XP
from a standard non-custom Hevy template whose primary group is Chest, whose
type is weighted repetitions and whose title contains `barbell`. Apply this to
the immutable per-set trace before the Energy multiplier. It does not boost
drop chance, other Chest implements, custom exercises or other skills.

**Preservation potion** (retired). It no longer drops, because nothing pauses decay except the pause in Settings ([Ollie's answers](product/2026-12-22-owner-answers.md), answer 6). Any already in a bag stay there and do nothing.

**Clue scroll** (uncommon). A generated micro-challenge with no expiry (decision 20) — "three sets above 85% on any horizontal push", "a hike with 400 m of ascent", "a session touching four muscle groups you haven't trained this month". Reward is cosmetic. One scroll is open at a time, and no new scroll drops while one is live. This is the quest system, but earned rather than prescribed, so the app never nags.

**Random events** (designed 2026-09-14, not shipped). Old-school RuneScape's random events, as visitors: a stranger themed on one skill or a small group of them arrives on its own, roughly every three weeks, sets one challenge whose target is read from your *current* level in that skill, is judged from what you then actually do, and pays a graded lamp with a chance of its own cosmetic. Six visitors: the Floating Llama (Prayer, one long sitting), the Roadwarden (Endurance, a distance or 5 km inside a time), the Stoker (Conditioning), the Quarryman (a lifting group's volume or efforts), the Ironbelly (Core efforts or holds) and the Willow (Flexibility). A level-50 challenge suits a level-50 player and walls a level-20 one; that is the point, since the lamp it guards pays a share of the next level. One live at a time, on its own count; it leaves silently after fourteen days. Every figure is an assumption in [the amendment](product/2026-09-14-random-events.md), which is binding on the shape; the ladders, cadence, departure and names are Ollie's to move. The pure rules live in `IronroadCore` (`RandomEvents.swift`); the server path, on-device Health judging and the phone card are separate roadmap nodes.

**Skill pet** (ultra rare). One per skill, fifteen total. The chance goes with the XP a session earns in the skill, and it is the same for the same XP at any level. No level makes a pet certain, 99 included, and a player already at 99 still has a chance in every session (EP2, [equipment-led progression](product/2026-09-10-equipment-led-progression-and-loot.md): "Reaching level 99 does not force a pet").

Per session, if you don't already have the pet and the skill went from XP `a` to XP `b`:

```
P(pet this session) = 1 − e^(−(b − a) / 13,034,431)
```

13,034,431 is the XP of level 99, so a player finds a skill's pet once in about that much XP. Cutting a session in two changes nothing. The running chance of having found it by peak XP `x` is `1 − e^(−x / 13,034,431)`:

| Level reached | Chance you have the pet |
|---|---|
| 50 | 0.8% |
| 70 | 5.5% |
| 80 | 14% |
| 90 | 34% |
| 92 | 39% |
| 97 | 56% |
| 99 | 63% |

This is rule 2 (`SkillPetRules.v2`, 28 December 2026). Rule 1 was a straight line to certainty at 99, `F(x) = min(1, x / 13,034,431)`. Every pet found under it stays, and no session recorded under it is rolled again. The first sessions of a skill have the same odds under both. Ollie has ruled out certainty; the number itself is still his to move.

Use *peak* XP for the skill, not current, so atrophy never rolls back your progress toward the pet or causes a second roll over ground you've already covered. Pets are never lost to decay either.

Pets have no mechanical effect at all: they sit on the skill tile and on the watch complication. Nothing promises all fifteen, so finding them all is a lifetime's luck and work together.

**Lamps** (uncommon). All lamps pay out in XP based on the session that dropped them, so the reward is set by the work you actually did — an easy session yields a small lamp, a hard one a large lamp. There is no separate size tier; the session is the size.

> **Superseded by *Lamp grades* in Rewards, which is binding.** Session-sized
> lamps decay into confetti at high level — at 94 a lamp is 2% of a level. A
> lamp now pays its grade's share of the next level at the skill's current
> level; the session term was withdrawn on 2026-09-23 (see *Lamp grades*), so
> the session-scaled values below describe no current lamp.

Several distinct lamp types, each with a different pull:

| Lamp | Value | Skill | Banked? |
|---|---|---|---|
| Echo | 1× that session's XP | Same split as the session | No — applies on drop |
| Banked echo | 1× whatever session you cash it on | Same split as that session | Yes |
| Focused | 1× that session's XP | You choose the skill | Yes |
| Amplified | 2× that session's XP | Same split as the session | No |

Two further variants worth considering, orthogonal to the session that dropped them:

- repeats your best-ever session in a skill
- pays your average session in a skill over the last month, rewarding consistency rather than a single peak

Rarity is the tuning knob rather than the values: echo common, focused uncommon, amplified rare.

**Bonus XP potion** (uncommon). Doubles XP on your next session, banked until you use it. Timing it against a big leg day is the whole appeal. As built (Claude, 23 December 2026): drinking one from the bag doubles the lifting XP of the next workout with lifting in it, and one drink waits at a time, a creatine shake included. A potion waits out a session the comeback bonus already doubles. On from the release after December's (`IRONROAD_ITEM_MIXING` in `fly.toml`).

### Freedom to combine

Nothing interlocks. Every item is independently applicable, and if you want to sit on three echo lamps through a bonus weekend and dump them all into calves, the app has no opinion about that. The good RuneScape strategies are ones the developers didn't plan for, and interlocks are what prevent them.

Two consequences of that principle:

- **No per-item hold caps.** Nothing caps how many lamps or potions you may hold. The intended bag limit is 28 slots and lamps stack; the current server does not enforce capacity on grants, drops or purchases. A clue scroll is a bag item and takes one slot (Ollie, 2026-09-14; [the clue-scroll amendment](product/2026-09-14-clue-scrolls-in-the-bag.md)).
- **No expiry on resources.** A lamp that expires can't be saved for the right moment. Clue scrolls have no expiry either (decision 20).

The freedom is close to free, because the two mechanics that need honest numbers — the pet curve and the neglect bonus — both read earned XP, which lamps never touch. A potion's extra does count as earned: see the note below.

**Decided (decision 2):** multipliers stack multiplicatively, uncapped. Bonus weekends are 1.5× and may never exceed 2×; the one live combination, comeback against a weekend at 3.3×, is shipped deliberately because the only exploit it creates is taking a rest week. A creatine shake multiplies lifting XP by a further 1.1×, which makes that 3.63×. A Bonus XP potion never joins the comeback bonus, because the pair on a weekend would make 6.6×, where skipping training pays (Claude, 23 December 2026).

### The earned / granted ledger

Every skill tracks two totals: **earned XP** from training and **granted XP** from lamps, potions and bonus events. Level is the sum, and the level is what the game runs on.

> **Bonuses on a session's own XP count as earned (22 December 2026).** A bonus weekend, the
> comeback bonus, a creatine shake and a Bonus XP potion multiply what training paid, and the result is earned XP. The
> weekend was built that way in October; the rest follow it (D47 in
> `docs/product/2026-12-22-decisions-made-for-ollie.md`).

The second column serves the founding goal — spotting that your legs are twelve levels behind your chest — so the neglect bonus reads earned XP only, as does the pet curve. One extra integer per skill; changes nothing about how the game plays.

Skill detail shows both. Decay applies to the total — atrophy doesn't care where the XP came from.

## Screens

**Skill grid (main).** Total level and power level at the top. Below, a fixed 15-tile grid — order never changes, so muscle memory works the way the RuneScape skill panel does. Each tile: icon, level, thin progress ring to next level. Keep the original ungrouped layout and tile order; Primary/Ancillary roles are not shown on the Skills tab.

Vertical scroll if the grid doesn't fit, never horizontal. Fixed order is the point, and horizontal paging would hide skills behind a gesture.

No imbalance tint. OSRS doesn't colour-code your weak skills and neither does this — the numbers say it. Actively decaying skills still get a downward marker, since that's state rather than judgement.

Icons should be approximate, characterful and fun rather than anatomically correct. Fifteen skills as tiny glyphs won't read literally at any size, so don't try.

**Headline placement (decisions 14 and 19, amended 4 October 2026).** Power level leads every headline surface: the phone Home, the Watch Home, the iPhone Skills widget and the Power Watch complication. Total level sits beneath it on the Watch Home and the widget, and leads both Skills tabs; the phone Home shows no Total. The Watch's configurable "Skill" complication lets the player show Total level, the lowest skill or any one skill (Ollie, 4 Oct 2026). Total level can fall, when a skill fades after a long break or a workout is corrected. Power also appears on the character and fight screens as a headline that no mechanic reads.

**Skill detail.** Tap a tile: XP over time, current level and XP to next, earned vs granted XP split, and which exercises have fed it, ranked by contribution.

**Workout log.** Reverse-chronological sessions, each with total XP earned. Expand for the per-skill breakdown and any multiplier that applied.

Drops are opened, not revealed. A session's drop sits unopened on its row until you tap it — that's the thing that gets you to open the app after training, rather than a result already sitting there waiting to be read.

**Bag.** 28 slots, like OSRS. Everything you hold lives here: lamps, potions, cosmetic fragments. Lamps stack rather than taking a slot each. Items are used from the bag and nowhere else — spending a lamp means opening the bag, tapping it, and choosing a skill, rather than triggering it from the skill detail screen.

The intended capacity rule is that a full bag blocks new drops and something must be dropped to make room, with nothing held in escrow. This capacity check is not implemented yet; the current server accepts grants, drops and purchases without a bag-capacity limit. A clue scroll is an item in the bag like any other and takes one slot; tapping it opens the clue on screen (Ollie, 2026-09-14, as in OSRS).

**Decided (decision 3):** lamps never merge. A stack is distinct lamps applied one at a time; a batch-spend control applies several sequentially under one confirmation.

**Owner correction, 30 September 2026:** Inventory is the inventory only, with no
Bag/Pets/Log subsection tabs. Pet records and the item collection log belong in
the main Log destination. The implementation groups these under Log → Collections;
Workouts and Lifts remain the other Log sections. Quests keep their existing
separate destination; this correction does not move them into Inventory.

**Quests tab (renamed Notice Board, 27 Sep 2026).** The random-event visitor's notice board (see *Random events* under *Drops*), and nothing else. The clue scroll lives in the bag and opens from there (Ollie, 2026-09-14, [amendment](product/2026-09-14-clue-scrolls-in-the-bag.md)); decision 20's no-expiry and one-open-at-a-time rules stand, its container clause is withdrawn. Completion of a scroll or a visit is detected automatically from a qualifying workout and pushes like a level-up; the reward arrives as a casket you open.

**Pets (Log → Collections).** Fifteen slots, obtained and unobtained. An obtained pet is a piece of art with a border, presented like a Pokémon card — its own creature, not a reskinned skill icon. One can be set active and appears in the header, and optionally on the complication.

**Diaries tab.** Ten domains, four tiers each, every tier a checklist that ticks automatically. All tiers visible and completable in any order — nothing gates behind a lower tier. Completing a tier unlocks a cosmetic; completing all four in a domain unlocks something better.

**Collection log (Log → Collections).** Records obtainable items and pet discoveries, grouped by source, with obtained/total counts and missing entries shown as silhouettes. Obtained entries show their discovery record. Per-lift history remains under Log → Lifts; pet selection remains on the Pets screen.

**Settings.** Max heart rate — observed value from Health, with manual override. Body mass source. Decay pause toggle and its four-week annual budget. Notification preferences per type. Complication picker. Hevy connection status and key re-entry. Units.

**iPhone widget.** Medium size: 6-tile subset — total level plus the five lowest skills.

**Watch complication.** Customisable — pick which skill it shows, or total level, or lowest skill. Not fixed to lowest, which would flicker between skills week to week as you train them. During a Watch-recorded cardio workout the Watch shows XP accrued and the distance to the next level, updated on wrist-raise, provisional, silent (decision 25; since 28 December 2026 it counts live, with one tap on the wrist as you pass the ghost, and still no sound).

**September 13 first release:** Ollie requested independently selectable **Fitness**,
**Energy** and **Kinetics** complications. Their current facts, supported slots,
refresh and setup contract is in [the complication amendment](product/2026-09-13-watch-complications.md).
The selected-skill/total-level/lowest-skill picker above followed on September 23 as
the configurable **Skills** complication, described in the same amendment.

## Build order

1. Hevy API client, reading muscle group attribution from Hevy's standard exercise templates.
2. XP engine as a pure function (sets in, per-skill XP out).
3. HealthKit reads for cardio, mindfulness, flexibility.
4. Server-authoritative SQLite store and authenticated read API, then the shared iPhone/Watch skill grid.
5. Collection log — it's mostly a view over data step 1 already gives you.
6. Widgets last.

## Architecture

**XP is a projection of the raw workout stream (decision 4).** The immutable per-set trace is the only authoritative state. XP, levels, peaks, the decay log, the muscle-memory ledger, power level and the Move Point balance are deterministic projections replayed from it. Correct a workout in Hevy and the projection replays; levels may roll back, with a correction notification. What never replays is the world: visited nodes, resolved fights, gathers, purchases, sales, opened drops, pets won, region progress. Unopened drops re-roll at the corrected size. The promise that survives: nothing is ever taken from training that actually happened.

**Every workout is stamped with its scoring version (decision 5).** Replay uses the stamped version, so tuning a constant touches only later sessions; re-scoring history is a named, announced one-off.

**Lifting XP is computed server-side, triggered by Hevy webhooks.** You finish a workout in Hevy at the gym with this app closed; Hevy fires a webhook, the server ingests the session, computes XP, and pushes a level-up notification to your phone. Nothing about that works with on-device polling, because there's nothing running to poll. The server also holds the Hevy key, so it isn't on the device.

Webhook mechanics, confirmed:

- Fires on workout completion. Configured at `hevy.com/settings?developer`, or created via the API with an auth token and endpoint URL.
- Payload carries only the workout ID. The server fetches the full workout and its sets from `/v1/workouts/{id}`.
- Hevy expects an HTTP 200 within 5 seconds or it resends. So acknowledge immediately and process asynchronously — otherwise a slow response produces a retry and, without protection, double XP.
- Ingest must be idempotent on workout ID, because retries are expected behaviour rather than an edge case.

Two gaps to design around. Completion-only firing means no mid-workout XP, so the push lands when you hit finish, not per set. And edits made to a workout after completion may not re-fire the webhook — until reconciliation catches it, the projection has not replayed and the original figure stands. `/v1/workout-events` exposes update and delete events, so a periodic reconciliation pass against it is the fallback if editing turns out to matter.

**HealthKit XP is computed on-device.** Raw heart-rate readings, sleep samples and date of birth never leave the phone. A summary of each workout, weigh-ins, mindful XP and an Energy balance do, when the app or a background task runs. The Watch may send the summary of an outing too, if it has a distance; it reads no heart rate, sleep or date of birth. Those skills won't push instantly the way lifting does — acceptable, since the gym is the case that needs to feel alive. Awards carry base XP; the projection applies `P` where a skill takes it (decision 29).

**Sync through the server's SQLite authority.** The Fly-hosted server owns
the projected XP and the raw workout trace it is replayed from, drop
ownership and the current loadout. iPhone
and Watch read the same authenticated API instead of independently computing
progression. The iPhone owns the privacy-bounded Energy/sleep ledger and sends
only derived Energy evidence to a narrowly authenticated finalisation route;
the Watch receives a bounded monotonic replica through WatchConnectivity. Any
future HealthKit-sourced XP follows the same pattern: compute on-device, retain
raw Health data on-device, and submit an idempotent derived award to the server.

**The speech rule (decision 1).** No surface names a training action: no exercise, no load, no rep count, no frequency, no session, enforced by the vocabulary scan over every display string, the prologue included.

**The economy rule is withdrawn (decision 1).** The app may shape training. The world may state requirements about itself; a requirement is a fact about the world, a prescription is a fact about your programme, and only the second is banned. The four designs the world-map document rejected on the old test are permitted again.

**Fail loudly.** If the Hevy API is down or the key has expired, the app throws an error. Silent failure means levels quietly stop moving and you don't notice for a fortnight.


---

## Prompt for Claude Design Studio

> Design a high-fidelity iOS app called **Ironroad** — a personal training tracker that converts gym workouts into RuneScape-style skill levels.
>
> **Aesthetic:** dark mode primary. Not a fantasy pastiche and not a generic fitness app — think the density and legibility of a good stat screen crossed with modern iOS. Deep near-black background, one saturated accent for progress, restrained use of colour. Typography should feel numeric and confident: large tabular figures for levels, tight tracking. Avoid gradients-on-everything and avoid glassmorphism.
>
> **Screen 1 — Skill Grid.** Header showing Total Level (large) and Power Level (secondary). Below it, a fixed grid of 15 skill tiles: chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, core, endurance, conditioning, flexibility, prayer. Each tile shows an icon, the level as a large numeral, and a thin circular or linear progress indicator toward the next level. Tile order is fixed and never re-sorts; if the grid overflows it scrolls vertically, never horizontally. Icons should be approximate, characterful and fun rather than anatomically correct — design all fifteen. No colour-coding of weak skills; skills currently decaying show a downward marker and a backwards-running progress ring. Show a realistic state: most skills between 40 and 70, one actively decaying. Keep the original ungrouped layout and tile order; Primary/Ancillary roles are not shown on the Skills tab.
>
> **Screen 2 — Skill Detail (quads).** XP-over-time chart, current level with XP remaining to next level, an earned-vs-granted XP split shown as a subtle two-tone bar, and a ranked list of exercises contributing XP with their share. Also design a lamp allocation sheet: the player holds a focused lamp worth one session's XP and picks which of the fifteen skills to spend it on, with each option previewing the resulting level gain.
>
> **Screen 3 — Workout Log.** Reverse-chronological list of sessions with date, name, and total XP earned. One row expanded showing the per-muscle-group XP split as small bars, plus a "2× comeback bonus" badge. Also design the drop-opening flow: an unopened drop sitting on a workout row, the act of opening it, and the result — with distinct treatments for a common cosmetic fragment, a preservation potion, and an ultra-rare skill pet. The pet reveal should feel like an event without being obnoxious.
>
> **Screen 4a — Bag.** A 28-slot OSRS-style inventory grid holding lamps, potions and cosmetic fragments, with stacked items showing a count. Tabs across the top for bag, pets, collection log and quests. Show the flow for using a lamp: tap the item, then pick which of the fifteen skills it goes to, with the resulting level gain previewed.
>
> **Screen 4b — Collection Log.** The RuneScape collection log reimagined for training. Left rail or top segmented control of muscle-group categories, each showing a filled/total count (e.g. "Back 23/61"). Main area is a grid of exercise slots: filled entries show the exercise name and a small tier indicator (1 / 10 / 100 sessions); unfilled entries are greyed placeholders. Include an overall completion percentage. One entry shown in detail: sessions logged, best estimated 1RM, lifetime volume, date first logged. Also show a small strength-standards strip with earned and unearned badges (bodyweight bench, 1.5× squat, 2× deadlift). Filter control: all / obtained / missing.
>
> **Screen 4c — Pets, Quests, Diaries.** Three sibling tabs. Pets: a fifteen-slot grid where each obtained pet is an illustrated creature presented like a Pokémon card — art inside a decorative border, with the skill it belongs to named; unobtained slots are silhouettes. Design two example creatures fully. Quests: the one open clue scroll with its condition and countable progress, plus a completed scroll and its casket. There is no expiry or perished state. Diaries: seven domains with four tiers each, all tiers visible and unlocked, tasks ticking automatically.
>
> **Screen 5 — Widgets and notifications.** An iPhone medium widget (total level + five lowest skills) and a watchOS circular complication showing a single skill icon and level, with a picker for which skill it tracks. Also design the level-up moment in three places: the push notification on the lock screen, the banner if the app is open, and the in-app level-up card shown next time you open the app.
>
> **Screen 6 — Settings.** Max heart rate with observed value and manual override, body mass source, decay pause toggle showing remaining annual budget, per-type notification preferences, complication picker, Hevy connection status, units.
>
> Deliver as annotated high-fidelity mockups with a small design token set: colours, type scale, spacing, tile component states (normal, decaying, level-up, level-down). Also design the 48-hour decay warning and the level-down alert.
