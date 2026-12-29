# What achievement points are for, and how gear wears out

**Date:** 28 December 2026. **Status:** decided by Claude the same evening, on Ollie's word ("you can decide and ship").
**Ollie has not seen these four choices, and can overrule any of them.**

| | Decided | To change it |
|---|---|---|
| 1. Points | A score and six ranks | The points and the ranks are one table each in `AchievementScore.swift` |
| 2. What wears gear | The work it does | The rule is one file, `GearWear.swift` |
| 3. How it loses strength | In two steps, after 20 and 40 workouts | One table in the same file |
| 4. What a repair costs | Kinetics, or a spare copy | One table in the same file |

Points come out switched on. Wear stays off with the closed world: nothing may wear while no campfire can mend.

The ranks are named Greenboot (95 points), Dustfoot (240), Packbearer (570), Hillbreaker (1,140), Roadwright (1,900) and
Legend of the Road (2,860). Claude chose the names, and they need no new drawing. A new name needs only a server release.
A new rank is shown once. If the app closes first, it is shown at the next opening. A player who had already ticked enough sees
their rank the first time they open the app with points in it.

**A rank can be lost.** It is read from the score and nothing else. Delete a ticked workout and the score falls, and the rank
falls with it. The page then says so: "Back to Dustfoot", 560 points, 10 to Packbearer. A rank won back is not announced again.

The rest of this page is the proposal as it was put, with its options and figures. Ollie had said yes to both ideas
([answers 12 and 14](2026-12-28-owner-answers-train.md)): each achievement is worth points towards a score, and gear loses
strength with use and is repaired at a campfire once the world opens. What was left was one question about points and three
about wear.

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

### What exists now

- **Outfits carry the climb.** Five pieces together multiply lifting XP by 1.5 (Leather), 2.5 (Ironbound), 4.5 (Plate) or 7
  (Blackiron). They do nothing for a run; running and Prayer clothes are being built now. Other gear matters only in fights.
- **Nothing wears yet.** The server already keeps which gear was on, and when.
- **Kinetics have no use yet.** When the shop opens, the seven outfit pieces it can stock would cost 128 together, about three of
  these weeks.
- **Three finds in four are second copies**, which do nothing.
- **Campfires are built but closed with the world.** They set where you wake after a lost fight. The first region has two, at
  stops 2 and 9 of its road, and you can only walk forwards.

### Question 2: what wears gear out?

| Option | What the player sees | In the example week |
|---|---|---|
| **1. The work it does** (recommended) | A piece that pays XP wears in the workouts it pays in. Weapons and armour that only matter in fights wear in fights | The outfit wears by four workouts. The run does not touch it |
| **2. Fights only** | Nothing changes in the gym, ever | Nothing wears |

**Why option 1.** The outfits are the gear that matters most, and their work is in the gym. With option 2 their XP would never
wear, and someone who does not fight would never see wear at all. Option 2 is the safer one: training could never lose XP by it.

How many fights a weapon lasts is left until fights are open and can be measured.

### Question 3: how does it lose strength?

| Option | What the player sees | In the example week |
|---|---|---|
| **1. In two steps** (recommended) | *Good* for 20 workouts. Then *Worn*: it gives nine tenths of its bonus. After 40, *Battered*: three quarters, and never less. The page shows "12 of 20" | Nothing changes until the fifth week ends. Then a gym workout pays 33,700 instead of 36,600 until the gear is mended |
| **2. A little every workout** | The bonus shrinks by a hundredth with each workout, down to three quarters after 25 | The first gym workout pays 36,600, and the first of the next week 35,400 |
| **3. All at once** | Full strength for 40 workouts, then it adds nothing until it is mended | Nothing for ten weeks. Then each broken piece takes a sixth off a workout, and all five take it to 14,700 |

**Why option 1.** The figures on every page stay still for weeks, and a glance says when to act. It can look like the rust and
cracks that a fading skill already has. Option 2 changes the promised XP every day. Option 3 is a trap for anyone who misses the
day.

### Question 4: what does a repair cost?

| Option | What the player sees | In the example week |
|---|---|---|
| **1. Kinetics, or a spare copy** (recommended) | One piece costs what it sells for: Leather 2, Ironbound 4, Plate 8, Blackiron 16. A second copy of the piece pays instead | Four of the week's 42 Kinetics, on average |
| **2. Move Points** | The same points that walk the road, so mending is ground not covered | Hardly felt: the gym alone banks about 130, and the whole first region takes 11 |
| **3. Nothing** | Reaching the campfire is the price | Free |

**Why option 1.** It gives Kinetics and second copies a lasting use, and mending always costs a quarter of buying new. The first
three prices are the selling prices Ollie agreed on 22 December. Blackiron's 16 is new.

The older design said Move Points. It dates from before Kinetics became the one currency.

### The figures, if all three recommendations are taken

Four gym workouts and one run a week. An outfit lasts 20 workouts, or five weeks, before it loses anything, and ten weeks before
it is at its weakest.

| Outfit, at level | A gym workout, Good | Worn | Battered | Mend all five | Share of the Kinetics from those five weeks |
|---|---:|---:|---:|---:|---:|
| Leather, 12 | 12,700 XP | 12,300 (−4%) | 11,600 (−9%) | 10 Kinetics | 13% |
| Ironbound, 45 | 36,600 XP | 33,700 (−8%) | 29,600 (−19%) | 20 Kinetics | 10% |
| Plate, 70 | 108,300 XP | 95,000 (−12%) | 77,400 (−29%) | 40 Kinetics | 7% |
| Blackiron, 90 | 241,900 XP | 205,300 (−15%) | 158,900 (−34%) | 80 Kinetics | 6% |

- **Mended as soon as it is Worn:** no XP is lost, and all five pieces cost what about two gym workouts forge.
- **Five weeks late:** the example week pays 7% less XP while the outfit is Worn.
- **Never mended:** from the eleventh week it pays 17% less, and it stays there. The outfit still pays twice what bare hands do.
- The strongest gear has the most to lose, because five pieces multiply together.

### What wear can never do

- **Destroy an earned item.** A piece never breaks, never leaves the bag and never comes off by itself. It can always be mended
  back to full strength.
- **Punish rest.** It counts workouts, never days. After two weeks off, the gear is as you left it.
- **Touch past XP.** Each workout keeps the strength the gear had that day, as it already keeps the gear itself. Deleting a
  workout gives its wear back.
- **Start too soon.** The count starts at zero the first time you rest at a campfire that can mend. Until then nothing wears.
- **Strand you.** A campfire you have rested at stays yours, and mends from the map at any time, because the road only goes
  forwards. This is Claude's addition; Ollie can overrule it.

---

## The first tasks after the answers

As they stood in the proposal. None needs another decision.

1. **Points:** work out the score from the ticks the server already has, and show it on the Achievements page.
2. **Wear:** write the rule by itself, in the game's shared rules: how many workouts since the last mend, and what the piece still
   gives. Nothing uses it yet.
3. **Before wear is switched on:** run the December study again with wear in it. A hard trainee now reaches the first level 99
   after 293 workouts, and the target is 260 to 365. That has not been measured with wear, mended or not.
4. **Then:** mending at the campfire, and a way to spend Kinetics, which does not exist yet. Both come out with the world, in the
   same release as wear.

**Figures from:** the [December economy study](../analysis/2026-12-23-economy-rehearsal.md), the
[gear study](../analysis/2026-12-22-gear-grade-options.md), the [gear rules](../superpowers/specs/2026-12-22-gear-engine-design.md),
the [prices agreed on 22 December](2026-12-22-owner-answers.md) and the task list in `content/ironroad-content.sqlite`.
