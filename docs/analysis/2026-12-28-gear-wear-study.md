# What wear does to the climb

**Repairing costs Kinetics and no XP. Not repairing costs nearly everything.** Measured on 29 December 2026 for
`it-degradation`, with the rule Ollie set: a piece works in full for 20 workouts, breaks, comes off, and stays off until Kinetics
repair it.

A hard trainee who repairs each piece before the next workout reaches the first level 99 after 293 workouts, exactly as without
wear. The target is 260 to 365 (EP11), so no price or lifetime has to change. One who never repairs takes 1,346.

## The first level 99, in workouts

Fifty players of each kind. The middle one, with the luckiest and unluckiest tenth in brackets.

| Play style | No wear | Repaired when it breaks | Never repaired |
| --- | ---: | ---: | ---: |
| Hard hour-plus, most days | 293 (275–308) | 293 (275–308) | 1,346 (1,316–1,385) |
| An hour, three times a week | 282 (274–301) | 282 (274–301) | 1,290 (1,278–1,313) |
| Half an hour, four times a week | 478 (465–500) | 478 (465–500) | 2,453 (2,420–2,478) |
| Bench press specialist | 155 (142–168) | 155 (142–168) | 548 (529–562) |
| An hour, once every eight days | 232 (219–247) | 232 (219–247) | 998 (984–1,010) |

For every lifting skill at 99, somebody who never repairs is not there after 5,000 workouts in three of the five styles. With
repairs that takes what it took without wear: 1,689 workouts for the hard style.

The same holds for somebody who already has levels when wear arrives. From level 70 to the first 99 takes the hard style 248
workouts with repairs and 1,205 without.

## What a broken piece costs in XP

| One workout with one piece off | Leather | Ironbound | Plate | Blackiron |
| --- | ---: | ---: | ---: | ---: |
| Less lifting XP | 8% | 17% | 26% | 32% |

| Lifting XP earned, against the same player without wear | Repaired when it breaks | Never repaired |
| --- | ---: | ---: |
| A beginner's first 300 workouts | 100% | 18.5% |
| The next 300 from level 70 | 100% | 18.7% |
| The next 300 from level 99 | 100% | 20.8% |

A beginner who never repairs breaks 16 pieces in 300 workouts, and trains with four of the five places empty on average.

## What a week forges, and what an outfit costs

Kinetics in a week, while each metal is the best the player can wear.

| | Leather | Ironbound | Plate | Blackiron |
| --- | ---: | ---: | ---: | ---: |
| Hard hour-plus, most days | 14 | 37 | 149 | 635 |
| An hour, three times a week | 6 | 15 | 62 | 269 |
| Half an hour, four times a week | 4 | 11 | 46 | 159 |
| Bench press specialist | 6 | 16 | 56 | 336 |
| An hour, once every eight days | 3 | 5 | 21 | 101 |
| **Repairing a whole outfit from 0** | **15** | **40** | **100** | **240** |

So the price is a week's work for the hard trainee in Leather and Ironbound, and for three hours a week in Blackiron. **It is light
for the hard trainee in Blackiron:** 240 is under three days. Twice that price would make it five days. It is heavy for a slow
beginner: nearly four weeks' in Leather for half an hour four times a week.

## What repairs come to

Up to the first level 99, or over the workouts named.

| | Repairs | Kinetics spent | Share of all they forged |
| --- | ---: | ---: | ---: |
| Hard hour-plus, most days | 59 | 2,203 | 12% |
| An hour, three times a week | 57 | 2,148 | 14% |
| Half an hour, four times a week | 104 | 3,943 | 29% |
| Bench press specialist | 26 | 936 | 15% |
| An hour, once every eight days | 44 | 1,642 | 11% |
| Hard style, 100 workouts from level 70 | 14 | 387 | 10% |
| Hard style, 1,000 workouts from level 99 | 241 | 11,534 | 10% |

**Nobody was ever short of the price.** Pieces are found one by one, so they break on different days, and nothing else takes
Kinetics yet. The shop will. The bite today is in noticing: the workout that breaks a piece says so, and every one after it pays
less until the player acts.

## How it was measured

`tools/calibration/gear_wear.py` works the careers out again beside the server's own calculation, with the same players and the same
luck. `check` compares it with the [December report](2026-12-23-economy-rehearsal.md), player by player, and reads the lifetime and
the prices out of `GearWear.swift`. All 16 lines agree. `study` prints the tables above.

    python3 tools/calibration/gear_wear.py check
    python3 tools/calibration/gear_wear.py study

**Not in it:** the Prayer and Endurance gear, fights, the shop, and any player's own history. It starts with an empty purse, so
somebody with Kinetics put by finds repairs easier than this.
