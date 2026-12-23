# Does the climb hold with every bonus on?

**Yes.** Measured on 23 December 2026 for `qa-economy-balance`. With everything in the
release after December's switched on, a hard trainee reaches their first level 99 after
315 workouts. The luckiest tenth take 302 and the unluckiest 330. The target is 260 to
365 (EP11), so no number needs to change before the release goes out.

| A hard trainee, in workouts | Today | The release |
|---|---:|---:|
| First level 99 | 236 | 315 |
| Every lifting skill at 99 | 1,791 | 1,842 |

The target is written for that hard style. An hour three times a week takes 306 workouts
(226 today), half an hour four times a week 521 (399), and a bench press specialist 166
(109).

## What each bonus is worth

- **Bonus weekends** add 1.6% to a player's lifting XP over the years. Training on both
  days of every one adds 1.9% for someone who trains most days, and 3.8% at three times
  a week.
- **The neglect bonus** does its job. Someone with legs at 15 and the rest at 70 closes
  the gap in 120 workouts instead of 612.
- **Creatine shakes** add 0.3%, because Creatine Salts drop once in 40 workouts.
- **The comeback bonus** makes no measurable difference to someone who has one break. For
  someone who only ever trains every eight days it adds 22%, now that it pays at most once
  every four weeks: see below.
- **All at once**, the biggest jump of the four players tried is a leg day for someone
  with legs at 15 and the rest at 90, in full Blackiron, on a bonus weekend, back after
  a week, with a shake and fresh legs: from 15 to 55. The same session today takes them
  to 33. Someone level all round gains two levels at most.

## What existing players will notice

Everyone starts with nothing on (Ollie, 22 December), so lifting pays far less at first.
This is one session in the release against the same session today:

| Lifting level now | First workout | 10th | 25th | 50th | 100th |
|---|---:|---:|---:|---:|---:|
| 20 | 21% | 14% | 17% | 28% | 47% |
| 45 | 16% | 15% | 21% | 34% | 50% |
| 70 | 14% | 17% | 30% | 42% | 67% |
| 99 | 13% | 22% | 40% | 59% | 87% |

The first piece is on by about the fifth workout; at 99, one player in ten waits until the
tenth or later. A full Blackiron outfit takes a level-99 player about 63 workouts, and then
a session pays 87 to 88% of today's, which is the most it reaches. The Kinetics a session forges fall in
step, because they are made from XP. Move Points don't change.

What's new now says that lifting without an outfit earns *far* less.

## Fixed because of this

**Every outfit piece can now be found, whatever a player's level.** Weaker finds used to
come only from the grade just below the player's own. So Leather stopped dropping at level
50 and Ironbound at 75, though the Log keeps a place for each. Now those finds, still 15%
of the total, come from every lower grade evenly. In 1,000 workouts a maxed player finds
about four of the five Leather pieces and four of the five Ironbound, where they found
none. A beginner's first 99 comes no later for it, and a level-70 player gets there after
269 workouts instead of 266.

**The comeback bonus now pays at most once every four weeks.** It pays after seven days
without a session, so someone who trains every eighth day would have been paid double
every time: 75% more XP a month than training every seventh day. With the limit it is
about 6% more. The two bonuses that were still off, this one and creatine shakes, then
went on for the same release (`pr-comeback-shakes-on`).

Claude made these calls; Ollie can undo them before the release goes out.

## What looks wrong

Neither of these holds up the release. Both are on the shop's roadmap card, for Ollie to
decide.

1. **Most finds are repeats, and a repeat does nothing.** By the first 99, 47 of a
   beginner's 64 finds are pieces they already own. For a maxed player it is nine in ten.
   *Suggestion:* give a second copy a use, such as selling it, when the shop opens
   (`wd-move-point-economy`).
2. **The shop's prices look low for what workouts forge.** Gear is to cost 8, 16 or 32
   Kinetics. All seven outfit pieces on the merchant's list would cost 128 together. A
   level-70 player forges that in 13 workouts, and about 3,300 in their first 100. Buying
   them brings the first 99 forward only from 315 workouts to 305, so the climb is safe,
   but Kinetics would soon have nothing left to buy. *Suggestion:* look at the prices
   again before the shop opens (`wd-move-point-economy`).

## What was not measured

Fights, deaths and regions, which players can't see yet; Energy, lamps, pets and cardio;
and any real phone. The second half of `qa-economy-balance` asks the same questions on
a signed phone once those are visible, so its card stays open.

## How it was measured

`ironroad-gear-calibrate --economy` runs the server's own rules over simulated players:
the scoring versions, the outfits and their drops, the weekends as the server draws them,
the comeback bonus's gap and its limit, Kinetics and the merchant's stock. It counts in workouts, and each
figure is the middle of 50 players, or of ten for every skill at 99. With nothing switched
on it gives exactly the careers the gear study measured. Every table and assumption is in
[the report](../../qa/calibration/economy/report.md). A test checks the parts of it that are
quick to work out, and fails when they no longer match the rules.
