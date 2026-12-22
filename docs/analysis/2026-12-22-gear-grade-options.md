# How far should gear carry the climb?

**Waiting for Ollie to pick A, B or C.** Measured offline on 22 December 2026 for
`pr-gear-grade-options`. Nothing in the game has changed.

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

**Recommended: B.** It is the one that does what decision 40 says. Gear is the
engine, and it closes the late gaps: the slowest level takes 18 workouts with gear
and 126 without. Levels still count for something on their own.

- **A** is the smallest change and keeps the strengths approved on 14 October.
  Gear stays a helper: it saves about two workouts in five.
- **C** makes one end-grade piece nearly double a lifter's XP, and anyone without
  gear more or less stops.

If luck should matter more, say "rarer" as well: see point 6.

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

## Whichever is picked

- **People who already have levels will feel the drop.** Under B a level-70 lifter
  earns 14% of today's XP until they find gear. A full late outfit brings that to
  61%, so existing players should start with the outfit their level allows.
- **Lifting needs four outfits.** Only the mid and end ones have been designed.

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
[the report](../../qa/calibration/gear-grades/report.md).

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
