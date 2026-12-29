# How far should gear carry the climb?

**Ollie picked B on 22 December 2026.** It is built and on by default, and
reaches players when it is merged and deployed:
[how it works](../superpowers/specs/2026-12-22-gear-engine-design.md). The options
were measured offline the same day for `pr-gear-grade-options`.

## The choice

Wearing what drops, all three bring a hard trainee to their first level 99 inside
the 260 to 365 workouts asked for (EP11). The difference is what happens without gear.

| | Today | A: Levels lead | **B: Shared** | C: Gear leads |
|---|---:|---:|---:|---:|
| XP for the same sets | 100% | 40% | 25% | 25% |
| Automatic bonus at level 99 | ×10 | ×10 | ×5 | none |
| Full end-grade outfit | – | ×1.94 | ×7 | ×30 |
| Hard workouts to the first 99 | 236 | 326 | 323 | 344 |
| The same, never wearing gear | 236 | 554 | 1,637 | over 5,000 |
| XP that comes from gear | 0% | 45% | 83% | 95% |
| Level-70 lifter's next workout, no gear yet | 100% | 40% | 14% | 5% |

**Why B.** It is the one that does what decision 40 says. Gear is the engine, and
it closes the late gaps: the slowest level takes 18 workouts with gear and 126
without. Levels still count for something on their own.

- **A** is the smallest change and keeps the strengths approved on 14 October.
  Gear stays a helper: it saves about two workouts in five.
- **C** makes one end-grade piece nearly double a lifter's XP, and anyone without
  gear more or less stops.

## What B sets

| | Today | B |
|---|---:|---:|
| XP for the same sets | 100% | 25% |
| Automatic level bonus | 1 + 9 × (level ÷ 99)² | 1 + 4 × (level ÷ 99)² |
| Full early outfit, levels 1 to 10 | – | ×1.5 |
| Full mid outfit, levels 20 to 40 | – | ×2.5 |
| Full late outfit, levels 50 to 60 | – | ×4.5 |
| Full end outfit, levels 75 to 85 | – | ×7 |

- An outfit is five equally strong pieces. Each asks for the player's best-ever
  level in any lifting skill.
- Each workout rolls once for a piece, at the Ironbound Barbell's odds: 15% at
  20,000 XP, rising to 20% at 40,000. Nothing is guaranteed.
- That XP is counted at today's rate, so the lower rate does not thin the drops.
  It includes gear but not the automatic level bonus.
- Four drops in five come from the best grade the player's level allows, 15% from
  the grade below and 5% from the grade above. Any of a grade's five pieces is
  equally likely, owned or not.

## What the numbers show

1. **Today is already faster than the target, before any gear.** A hard trainee
   needs 236 workouts, or 203 with the approved gear on. XP has to come down before
   gear has a job to do.
2. **Lifters cannot wear the approved lifting outfits.** Ironbound and Blackiron
   ask for Endurance and Flexibility, up to level 85. Whichever option is picked,
   they need to ask for lifting levels.
3. **The approved odds are too long for outfits.** At 1 in 400 and 1 in 1,000 a
   piece, only 7 hard trainees in 100 fill every slot at mid grade or better by
   their first 99, and 1 at end grade. That is for someone who can wear it all.
4. **An early lifting outfit would hardly be worn.** A hard trainee passes level 20
   in their first workout today, and in three under B. Half-hour visits take five.
5. **One hard set already gets full odds on the current gear table.** Its scale
   stops at 1,250 XP, about one set of ten. A full workout earns around 30,000 and a
   half-hour visit 14,000. EP3 wants harder workouts to roll better. The Barbell's
   own scale, 20,000 to 40,000, fits real workouts, so A to C use that.
6. **At the Barbell's odds, luck evens out.** Under B the luckiest tenth finish by
   311 workouts and the unluckiest by 336. At a quarter of the odds that widens to
   374 and 479. Rarer, stronger pieces are the way to make luck matter more (EP7).

## Settled since

- **What existing players start with: nothing on** (Ollie, 22 December). Under B a
  level-70 lifter earns 14% of today's XP until they wear gear, and 61% in a full
  late outfit.
- **The lifting outfits:** Leather, Ironbound, Plate and Blackiron, each piece
  asking for any lifting level. Their levels differ slightly from the ones measured
  here, and the pace stays within 2%.
- **Weaker finds** come from every lower grade evenly, not only the one just below
  (23 December). Otherwise Leather could not be found past level 50, nor Ironbound past
  75. The first 99 moves by one workout at most.
- **Cardio** pays leg, back and core skills at the same quarter rate as sets, so it
  keeps today's worth beside lifting.

Still open: gear for Endurance, Conditioning, Flexibility and Prayer. They score
exactly as today, and only lifting was measured (`in-equipment-xp-loot`).

## September's figures, in workouts

EP12 asks for the September report's days to be restated. It assumed five chest
sets every five days, so these are chest sessions, not whole workouts.

| September experiment | Days to Chest 99 | Chest sessions |
|---|---:|---:|
| Today's rules, no gear | 1,665 | 333 |
| Today's rules with the Barbell | 1,595 | 319 |
| Fastest candidate | 315 | 63 |
| Slowest candidate | 2,275 | 455 |

## How it was measured

`ironroad-gear-calibrate` runs the game's own scoring code over 100 simulated
lifters for each result. Every table and assumption is in
[the report](../../tools/qa/calibration/gear-grades/report.md).

The lifters all do sets of ten. Someone who only trains in heavy fives needs about
40% more workouts, today and under every option, because scoring pays by the
repetition. That shifts the pace, not the choice.

Three checks on it:

- A separate calculation written without the game's code gave 239, 557 and 1,641
  workouts for today, A and B without gear. The tool gave 236, 554 and 1,637.
- The modelled hard workout earns 32,100 XP under today's rules. A real 74-minute
  workout in the test data earns 31,800.
- Training three times a week or every ten days gives the same count. Beyond three
  weeks apart it takes slightly fewer, as muscle memory repays a little more than
  fading takes.
