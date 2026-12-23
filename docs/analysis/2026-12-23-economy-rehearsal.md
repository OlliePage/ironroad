# Does the climb hold with every bonus on?

**Yes.** Measured on 23 December 2026 for `qa-economy-balance`. With everything in the
release after December's switched on, a hard trainee reaches their first level 99 after
317 workouts. The luckiest tenth take 303 and the unluckiest 332. The target is 260 to
365 (EP11), so no number needs to change before the release goes out.

| A hard trainee, in workouts | Today | The release | With the comeback bonus and shakes as well |
|---|---:|---:|---:|
| First level 99 | 236 | 317 | 315 |
| Every lifting skill at 99 | 1,791 | 1,842 | 1,842 |

The target is written for that hard style. An hour three times a week takes 306 workouts
(226 today), half an hour four times a week 522 (399), and a bench press specialist 166
(109).

## What each bonus is worth

- **Bonus weekends** add 1.6% to a player's lifting XP over the years. Training on both
  days of every one adds 1.9% for someone who trains most days, and 3.8% at three times
  a week.
- **The neglect bonus** does its job. Someone with legs at 15 and the rest at 70 closes
  the gap in 117 workouts instead of 609.
- **Creatine shakes** (still off) add 0.3%, because Creatine Salts drop once in 40
  workouts.
- **The comeback bonus** (still off) makes no measurable difference to someone who has
  one break. For someone who only ever trains every eight days it doubles everything:
  see below.
- **All at once**, the biggest jump of the four players tried is a leg day for someone
  with legs at 15 and the rest at 90, in full Blackiron, on a bonus weekend, back after
  a week, with a shake and fresh legs: from 15 to 55. The same session today takes them
  to 33. Someone level all round gains two levels at most.

## What existing players will notice

Everyone starts with nothing on (Ollie, 22 December), so lifting pays far less at first.
This is one session in the release against the same session today:

| Lifting level now | First workout | 10th | 25th | 50th | 100th |
|---|---:|---:|---:|---:|---:|
| 20 | 21% | 14% | 17% | 29% | 47% |
| 45 | 16% | 15% | 21% | 35% | 52% |
| 70 | 14% | 17% | 30% | 43% | 68% |
| 99 | 13% | 25% | 40% | 59% | 87% |

The first piece is on by about the fifth workout; at 99, one player in ten waits until the
tenth or later. A full Blackiron outfit takes a level-99 player about 63 workouts, and then
a session pays 87% of today's, which is the most it reaches. The Kinetics a session forges fall in
step, because they are made from XP. Move Points don't change.

What's new now says that lifting without an outfit earns *far* less.

## What looks wrong

None of these holds up the release. Each is written on its roadmap card.

1. **The Log keeps places that many players can never fill.** Drops come from the grade a
   player has reached and the ones next to it. So Leather stops dropping at level 50 and
   Ironbound at 75. By their first 99 a beginner has found one of the five Leather pieces
   and four of the five Ironbound, and a player already past those levels can never find
   any. *Suggestion:* let the 15% that comes from "the grade below" pick any lower grade
   (`it-equipment-ladder`).
2. **Most finds are repeats, and a repeat does nothing.** By the first 99, 50 of a
   beginner's 64 finds are pieces they already own. For a maxed player it is 19 in 20.
   *Suggestion:* give a second copy a use, such as selling it, when the shop opens
   (`wd-move-point-economy`).
3. **The shop's prices look low for what workouts forge.** Gear is to cost 8, 16 or 32
   Kinetics. All seven outfit pieces on the merchant's list would cost 128 together. A
   level-70 player forges that in 13 workouts, and about 3,500 in their first 100. Buying
   them brings the first 99 forward only from 317 workouts to 305, so the climb is safe,
   but Kinetics would soon have nothing left to buy. *Suggestion:* look at the prices
   again before the shop opens (`wd-move-point-economy`).
4. **The comeback bonus rewards training less often.** It pays after seven days without
   a session, so someone who trains every eighth day is paid double every time. That is
   75% more XP a month than training every seventh day. *Suggestion:* pay it at most
   once every four weeks before it is switched on (`pr-comeback-neglect`).

## What was not measured

Fights, deaths and regions, which players can't see yet; Energy, lamps, pets and cardio;
and any real phone. The second half of `qa-economy-balance` asks the same questions on
a signed phone once those are visible, so its card stays open.

## How it was measured

`ironroad-gear-calibrate --economy` runs the server's own rules over simulated players:
the scoring versions, the outfits and their drops, the weekends as the server draws them,
the seven-day gap, Kinetics and the merchant's stock. It counts in workouts, and each
figure is the middle of 50 players, or of ten for every skill at 99. With nothing switched
on it gives exactly the careers the gear study measured. Every table and assumption is in
[the report](../../qa/calibration/economy/report.md). A test checks the parts of it that are
quick to work out, and fails when they no longer match the rules.
