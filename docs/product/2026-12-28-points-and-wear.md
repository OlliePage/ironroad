# What achievement points are for, and how gear wears out

**Date:** 28 December 2026. **Status:** decided by Claude the same evening, on Ollie's word ("you can decide and ship").
**Ollie has not seen the choice about points, and can overrule it. Ollie decided wear on 29 December 2026.**

| | Decided | To change it |
|---|---|---|
| 1. Points | A score and six ranks | The points and the ranks are one table each in `AchievementScore.swift` |
| 2. What wears gear | The work it does | The rule is one file, `GearWear.swift` |
| 3. How it wears out | Down to 0, then it breaks and comes off (Ollie) | The two lifetimes, in the same file |
| 4. What a repair costs | Kinetics and nothing else (Ollie) | One table of prices in the same file |

Points come out switched on. So does wear: it starts from the day it runs, and repair is on each piece's own page.

The ranks are named Greenboot (95 points), Dustfoot (240), Packbearer (570), Hillbreaker (1,140), Roadwright (1,900) and
Legend of the Road (2,860). Claude chose the names, and they need no new drawing. A new name needs only a server release.
A new rank is shown once. If the app closes first, it is shown at the next opening. A player who had already ticked enough sees
their rank the first time they open the app with points in it.

**A rank can be lost.** It is read from the score and nothing else. Delete a ticked workout and the score falls, and the rank
falls with it. The page then says so: "Back to Dustfoot", 560 points, 10 to Packbearer. A rank won back is not announced again.

The rest of this page is the proposal as it was put, with its options and figures. Ollie had said yes to both ideas
([answers 12 and 14](2026-12-28-owner-answers-train.md)): each achievement is worth points towards a score, and gear loses
strength with use and is repaired at a campfire once the world opens. What was left was one question about points and three
about wear. The part on wear is now the rule as Ollie set it and as it is built.

## The week used in the examples

Four hard gym hours and one 5 km run in 30 minutes, by a player at level 45 in the lifting skills and 35 in Endurance, wearing
all five Ironbound pieces. This is an example, not what Ollie wears today.

| | XP | Kinetics |
|---|---:|---:|
| One gym workout | 36,600 | 9 |
| The run | 20,600 | 5 |
| **The week** | **167,000** | **42** |

The same gym workout with nothing on pays 14,700. The figures are worked out by hand from the game's own rules, with neutral
Energy and no potions or bonuses. The gym figures match the December gear study; the run was not in it.

---

## A. Achievement points

### What exists now

- Eight diaries with 167 tasks, from Easy to Elite. Cycling and Prayer, 33 more, are built and wait to be published.
- **One ticked task pays nothing by itself.** The lamp comes when every task in a tier is done. It gives 2, 5, 10 or 25% of
  the XP a skill needs for its next level. In seven of the eight diaries the Elite tier also gives something to wear.
- The Achievements page shows how many tasks are done and the last three finished. The Log counts items found, separately.

So points can fill a real gap: something for each task, on the day it is done.

### What a task is worth

| | Easy | Medium | Hard | Elite | All |
|---|---:|---:|---:|---:|---:|
| Points for one task | 5 | 10 | 25 | 50 | |
| Tasks today | 39 | 47 | 43 | 38 | 167 |
| Tasks worth nothing | 16 | 2 | 0 | 0 | 18 |
| Points to be had | 115 | 440 | 1,062 | 1,850 | 3,467 |

**Nothing for turning up** (29 December 2026). At first every task paid by its tier. Some tasks only ask the player to turn up, and
those now pay nothing. They stay in the diary, and still count towards the lamp of their tier.

| Task | Points before | Now |
|---|---|---|
| Doing a lift once ("Log a working set of the barbell back squat", "Log a pull-up or a chin-up"): 9 tasks | 5 | 0 |
| Doing an activity once ("Go for a hike", "Log some yoga", "Log a ride", "Log yoga, Pilates and stretching"): 5 tasks | 5 or 10 | 0 |
| "Log five different barbell lifts", and the four like it | 5 or 10 | 0 |
| The same thing two or four weeks in a row: 3 tasks | 5 or 10 | 0 |
| The same thing for six weeks in a row or more: 10 tasks | 10, 25 or 50 | 5, 12 or 25 |

The muscle-up keeps its 25 points: doing it once is the feat. The counts include the Cycling and Prayer diaries, which wait to be
published. The ranks keep their proportions of the new total:

| Rank | Mark before | Mark now |
|---|---:|---:|
| Greenboot | 100 | 95 |
| Dustfoot | 250 | 240 |
| Packbearer | 600 | 570 |
| Hillbreaker | 1,200 | 1,140 |
| Roadwright | 2,000 | 1,900 |
| Legend of the Road | 3,000 | 2,860 |
| Every task ticked | 3,640 | 3,467 |

Everything already ticked counts from the first day. New diaries, and fight tasks one day, add to the total.

### Question 1: what are the points for?

Take a player on 200 points. This week they bench their body weight for two reps on Tuesday, pass 100,000 kg on the bar in all
on Thursday, and run 5 km in 29:30 on Saturday. Those are three Medium tasks, 30 points.

| Option | What the player sees | After that week |
|---|---|---|
| **1. Just a score** | A number on the Achievements page, and "+10 points" beside each new tick | "230 points" |
| **2. A score and a rank** (recommended) | The same, and six ranks, at the marks above. A new rank gets its own moment after the workout | "230 points", first rank, 10 to go to the second |
| **3. A score that opens keepsakes** | The same, and a chest at each of those marks with something to wear, for looks only | "230 points", 10 to go to the next chest |

If nothing ticks the week after, the score stays at 230. Many weeks will be like that, because these are lasting feats.

**Why option 2.** A bare number soon means nothing. A rank says how far you have come, and gives a next step that is close. The
third rank is about where every Easy and Medium task is done; the last needs many Elite ones. Option 3 needs a new drawing for
every chest, and 13 of the 14 looks-only items already in the game still have no picture. It can be added to option 2 later. The
names and the look of the ranks were to come to Ollie first; since "decide and ship" they go out, and Ollie can change them.

### What points can never do

- **Pay twice.** They never become XP, levels, lamps, Kinetics, finds or strength in a fight. The lamp stays the only pay.
- **Fade.** A tick is for a thing done, so weeks off cost nothing. There are no points for training on a given day.
- **Replace Power level**, which still leads every main screen.

---

## B. Gear that wears out

> "items should degrade to 0. They should disappear like Barrow's armor does on RuneScape. And you would need kinetics to repair
> them, let's say."
>
> Ollie, 29 December 2026

This replaces the proposal that stood here, in which gear lost a quarter of its bonus at most and never broke.

### The rule

1. **A piece reads 100, 75, 50, 25, then 0.** The number stands on it in the bag, where it is worn and in its page's title. It
   turns amber at 25. There is no other warning.
2. **It gives everything it has until 0.** The workout that takes it to 0 is paid in full too.
3. **At 0 it breaks and comes off, there and then.** It is gone from the traveller on Home, the bag's figure and the Watch, and so
   is its bonus. It lies in the bag at 0, grey, and cannot be worn. It is not destroyed.
4. **The workout that broke it says so,** in a panel of its own under the level cards: "Your Ironbound Harness broke."
5. **Kinetics repair it, and nothing else does.** Repair is on the piece's own page, on iPhone and iPad. Without enough Kinetics it
   stays broken: the button is grey, and the page says the price, what the player holds and how many are missing. The Watch says to
   repair it on the iPhone.
6. **It stays off until the player puts it on again.**

| | Reads 0 after | Which gear |
|---|---:|---|
| Gear that raises XP | 20 workouts or sessions that it adds XP to | The four outfits, the Prayer and Endurance gear, the Ironbound Barbell |
| Gear that only matters in a fight | 40 fights | Every other weapon and piece of armour |

### What a repair costs

Kinetics for one piece. The last column is all five pieces of an outfit.

| Outfit, from level | At 75 | At 50 | At 25 | At 0 | Five from 0 |
|---|---:|---:|---:|---:|---:|
| Leather, 1 | 2 | 3 | 5 | 6 | 30 |
| Ironbound, 20 | 4 | 8 | 12 | 16 | 80 |
| Plate, 50 | 10 | 20 | 30 | 40 | 200 |
| Blackiron, 75 | 24 | 48 | 72 | 96 | 480 |

These are the prices on the day a piece first shows that number. Between two numbers the price goes on rising with each workout.
Other gear costs what its own level says.

### At the shop

Decided by Claude on 29 December 2026, on the hard side. The shop is still shut. Ollie has not seen this and can overrule it.

- **It does not take a broken piece.** The stall lists it in grey, and says so with the price of the repair.
- **A worn piece sells for the part that is left:** three quarters of its price at 75, half at 50, a quarter at 25.
- **What is bought is whole,** and its wear starts from nothing.
- **It is never a cheap repair.** Wear belongs to the piece by name, so buying one makes every copy of it whole. A piece the player has
  worn down therefore costs at least what a whole one sells for and the repair together. The stall says how much of the price that is.

| Sold worn and bought back | Sells for at 25 | Usual price | Price now, the repair first due at 25 | The same, broken |
|---|---:|---:|---:|---:|
| Leather | 0.5 | 8 | 8 | 8 |
| Ironbound | 1 | 16 | 16 | 20 |
| Plate | 2 | 32 | 38 | 48 |

At the usual price alone, Plate one workout from breaking would have come back whole for 30, and its repair costs 38. Blackiron has no
price, so the shop neither takes nor sells it. To change this: `KineticsPrices.sell(_:after:)` and `buy(_:after:rules:)`, four lines.

### What it does to a player

From the [study with wear](../analysis/2026-12-28-gear-wear-study.md), for somebody who trains hard six times a week:

- **Every break repaired before the next workout:** no XP lost. By arithmetic from the study, not measured, it takes about a quarter
  of the Kinetics they forge on the way to the first level 99, and 58% from somebody who trains four half hours a week.
- **One workout with a piece still broken** pays 8% less without a Leather piece, 17% Ironbound, 26% Plate and 32% Blackiron.
- **Never repaired:** the first level 99 takes 1,346 workouts instead of 293. Over the first 300, they earn a fifth of the XP.

### What Claude chose, for Ollie to overrule

- **20 workouts and 40 fights.** Forty is a guess until fights are open and can be measured.
- **The four prices, doubled on 29 December.** At half of them the study found nobody ever short, so paying was not felt. To somebody
  who trains hard six times a week, a whole outfit is now about two weeks' Kinetics in Leather and Ironbound, nine days' in Plate and
  five in Blackiron. At three hours a week it is about five weeks', three weeks' and under two. The study has not been run again.
- **Another copy is no way round.** Wear belongs to the piece by name, so a second Leather Hood is broken too.
- **A second copy buys nothing.** Three finds in four are second copies, and they still do nothing.
- **Deleting a workout gives its wear back,** because its XP goes too. A piece that has come off stays off.
- **Any session that a piece raises counts as one,** a ten-minute sitting as much as an hour under the bar.
- **The number on the price is the price.** If a workout arrives between the page and the button, the repair is refused and the page
  shows the new price.

### What wear leaves alone

- **XP already earned.** No figure of any past workout changes.
- **Workouts from before.** Everything owned reads 100 on the day this first runs.
- **Rest.** It counts sessions, never days.

### The way to stop it

One setting on the server, `IRONROAD_GEAR_WEAR`, on as shipped. Off, nothing wears and no repair can be paid, and the app says so.
What is worn, broken or paid for stays as it is, and wear goes on from there when it is on again. The production runbook has the
steps, in section 7.

---

## The first tasks after the answers

As they stood in the proposal. None needs another decision.

1. **Points:** work out the score from the ticks the server already has, and show it on the Achievements page.
2. **Wear:** built on 29 December 2026, with repair, on the branch `claude/it-degradation`.
3. **The December study with wear in it:** [done](../analysis/2026-12-28-gear-wear-study.md).
4. **The campfire repairs as well:** built on 29 December 2026, with the same prices. It is closed until the world opens.

**Figures from:** the [December economy study](../analysis/2026-12-23-economy-rehearsal.md), the
[gear study](../analysis/2026-12-22-gear-grade-options.md), the [gear rules](../superpowers/specs/2026-12-22-gear-engine-design.md),
the [prices agreed on 22 December](2026-12-22-owner-answers.md) and the task list in `content/ironroad-content.sqlite`.
