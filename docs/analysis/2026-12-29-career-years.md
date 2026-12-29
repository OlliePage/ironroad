# What does a whole player have after years of weeks?

Written on 29 December 2026 for `qa-economy-balance`. The [earlier rehearsal](2026-12-23-economy-rehearsal.md) counts a
lifter's workouts. This one lives whole weeks: six made-up people who lift, run, stretch and sit, for ten years, under
the server's own rules.

**The program has not run yet.** It is written and waits for the compile queue. The figures below were worked out by hand
from the same constants, without lamps, bonus weekends, breaks or fading, so read them as "about". To make the real ones:

    swift run -c release ironroad-gear-calibrate --years
    swift run -c release ironroad-gear-calibrate --years --output qa/calibration/economy/years.md

It prints, for each person after one, three, five and ten years: every kind of level, Kinetics, Move Points, lamps, pets,
gear and second copies, scrolls and visits. Then weeks to level 99 for each skill, what the Prayer and Endurance gear and
the lamps are worth, what fades at each speed, and how soon the whole shop could be bought.

## What stands out

Everybody here misses about one session in six.

1. **Running reaches 99 about three times as fast as lifting.** Four runs a week, three and a half hours, takes Endurance to
   99 in about 36 weeks. Three hours of lifting a week takes the first lifting skill there in about 115. Lifting was slowed
   in December so that outfits could carry it; running was not.
2. **The Endurance outfits come far too late to matter.** Each Tidewalker piece is 1 in 400, so all five take about 910
   sessions. That is more than five years of four runs a week, and Endurance is 99 in the first.
   For Prayer it fits better: about three years of daily sittings, where ten minutes a day takes about four to reach 99.
3. **Ten quiet minutes find as much as an hour of lifting.** Finds stop growing at 1,250 XP before bonuses, which is nine
   minutes of sitting or six of running. Someone who sits every day gets about 95 lamps a year; someone who lifts three times
   a week about 40. Lifting outfits are apart from this. Three sittings of ten minutes used to find three times as much as
   one of thirty; `it-finds-by-the-day` ended that, and the program follows it. Outings are as they were: five runs of six
   minutes still find five times as much as one of thirty.
4. **The whole shop is cheap.** One of each of the 35 things it would sell costs 420 Kinetics. A hard lifter forges about
   2,100 in their first 100 workouts. The shop is shut, so nobody has met this yet.

## Proposed

| | Proposal | What it would do |
|---|---|---|
| 1 | Pay Endurance about half as much, in a new scoring version, so that nothing already earned moves | Four runs a week reach 99 in about 70 weeks |
| 2 | Make each Fellrunner and Tidewalker piece 1 in 100 | All five in about 230 sessions, a little over a year of four runs a week |
| 3 | Let the sittings of a day share the finds of one. **Done on 29 December (`it-finds-by-the-day`)** | Splitting a sitting into short ones stops paying more. Someone who sits once a day notices nothing |
| 4 | Raise the prices before the shop opens, or give Kinetics more to buy | Ollie set 2, 4 and 8 and "four times" on 22 December, so this is Ollie's to say |

Only 3 has been changed. If 1 is not wanted, 2 still is: without it the outfits are for people who are already 99.
