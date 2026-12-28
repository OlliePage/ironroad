# Race your medals: design and scope

**Date:** 28 December 2026. **Owner:** Ollie. **Roadmap:** `sh-train-medals`.
**Status:** proposed, waiting for Ollie's approval. Nothing is built. It adds to
[Train in Ironroad](2026-12-27-train-in-ironroad-design.md). Lines marked **Ollie** are Ollie's words; everything else is Claude's
call and can be overruled.

**Working boards (playable):** the last section, "Racing your medals", of <https://claude.ai/artifact/SVHzxQ8PJ5HyLCqJKuoeh9>.
**Pictures:** `design/concepts/train/09-race-your-medals.png`, `09b-medals-paused-finished-rowing.png`, `09c-medals-watch-and-ipad.png`.

## What it is for

**Ollie:** "a token, sort of gold, silver, and bronze trophy, next to the fastest runs, swims, rowing, or cycling, or whatever it is
that we're tracking". "The user should be able to toggle those ghosts to also be running on the track, so the user can run against the
custom ghosts that they choose to run against… they can also put on the track the pace of their bronze, silver, and gold, so they can
track them on the minimap." "The goal isn't to win against them necessarily, but just as a reference."

So a player sees at a glance which of their efforts were their quickest, and can take those three along as company, whoever else they race.

**Goals.** Medals beside the three fastest efforts at each distance. Each medal can be switched on or off as a ghost, alongside the main one.
Where each one is can be read from the road, the strip, the map and the numbers. No more thinking during a run than today.

**Not goals.** A trophy room, XP for a medal, competing with other people, medals for lifting (records and the rosette do that),
accessibility work.

**It has failed if** the road is too crowded to read, a medal shouts at a player who is having a slow day, or a 1 km sprint takes gold from every 10 km.

## Approaches

| | How | Why, or why not |
|---|---|---|
| **A. One main ghost, plus up to three medals. Recommended** | "Run with" stays as it is. Under it, three switches | The name badge, the gap, "You're in front" and the chart each need one ghost to measure against. The medals stay quiet beside it |
| B. Every ghost equal, tick as many as you like | One list of switches | Four names, four gaps and four overtakes at once. Nothing tells the player which one matters |
| C. Three more rows in "Run with", one chosen at a time | Smallest | Misses the request: the medals could never run with the chosen ghost |

## The rules

1. **Like for like.** Medals are kept per distance and ranked by average pace over active time. Each effort belongs to exactly one distance: a usual race distance when within 5 per cent of it, else the nearest half kilometre.
   Usual distances: running and walking 1, 3, 5, 10 km, half marathon, marathon; rowing 500, 1,000, 2,000, 5,000, 6,000, 10,000 m, half
   marathon; cycling 5, 10, 20, 40, 100 km; swimming 400, 750, 1,500, 3,000 m, else the nearest 100 m. Shortest counted: 1 km, but 500 m rowing and 200 m swimming.
2. **A medal has beaten something.** Gold needs two efforts at that distance, silver three, bronze four. One lone effort is still
   "Your best" and can be raced; it just has no medal.
3. **A tie keeps the older one.** To take a medal, beat it.
4. **Kinds never mix.** Running, walking, indoor and outdoor cycling, rowing and swimming each have their own medals. Indoor and outdoor runs share.
5. **Any source counts:** Ironroad, Hevy or Apple Health, once each, as the history already joins them. Deleting a workout works the medals out again.
   A pace no person could keep (quicker than 2:30 per km running) is ignored.
6. **Which three are offered:** those at the distance set. With none there, the nearest distance that has a medal, the shorter when equally
   near, and its name is shown ("5 km"). With no distance set, the distance done most often.
7. **Off until switched on,** then remembered on the device for each kind of workout.
8. **The same effort is never drawn twice.** If the main ghost is also a medal, there is one figure and its badge wears the medal. Its switch reads "With you".

## What the player sees

| Where | Board | What |
|---|---|---|
| Choosing | `MedalPick` | "Also on the road" under "Run with": one switch for each medal, with its pace and date. The rows above are 58 high instead of 70, so it all fits. "Last time" and "Your best" wear their medal |
| History | `MedalHist` | A medal beside each winner, in every order. "Fastest" is grouped by distance, the set one first. The rosette leaves this list; lifting keeps it |
| The road | `MedalRun` | Each medal ghost is tinted its own metal, with a small medal overhead and no name, a little further up the road than the main one. One too far away becomes a small tab at the edge, low down: arrow, medal, gap |
| The strip | all | A small medal for each, on the line. At true scale 40 m is 2 points, so they are spread just enough not to touch. The order is always right |
| The map | `MedalMap` | The same small medals along the route, spread the same way |
| The chart | `MedalRun` | A thin line in each metal. The scale still follows you; a medal beyond it waits at the edge |
| Numbers | `MedalNumbers` | One row: each medal with its gap. The splits show the last three |
| Paused | `MedalPause` | The same switches under the ghost controls. On the map page the map slides up to make room |
| Finish | `MedalDone` | After SAVE only: the medal, "Silver, 6 km" and "Second fastest of 10", in place of the workout's name. The others move down a place. No medal, no change |
| Rowing | `MedalRow` | The same, as boats. The board shows the main ghost wearing bronze |
| Watch | `MedalWatch` | Ghosts on the road when near, and all of them on the strip. No edge tabs. It uses the switches last set on the iPhone |
| iPad | `MedalPad` | As on the iPhone, with the medals on the corner map as well |
| Log | not drawn | The medal beside the pace on the row and on the workout's own page, for every kind, swims included |

**Passing a medal** turns it over once, overhead, in 0.7 s. No words, no buzz: "You're in front" belongs to the main ghost.
**Switched on part way,** a medal ghost joins where it really would be by now. The 9 m head start belongs to a changed main ghost only.
**At the start** everyone is bunched for the first few hundred metres, as in a real race. Overhead medals stack and never overlap.
**With "Nobody"** as the main ghost, medals still run. The chart keeps your pace and has no medal lines.
**On a new route** the map can only place those behind you, because nobody knows where the road goes next. The strip shows all three.
**No live distance** (indoors, location refused): no medals on the road, as with every ghost.

## How it fits the code

- **One rule, one place.** `Medals` in `Sources/IronroadCore/Train/`: from a list of efforts, the distance each belongs to and its
  place. The server and the app both use it. Pure, no clock, no storage.
- **Server.** History and Log rows gain an optional `medal` (place and distance), worked out when read. No migration, no new route.
  An older app ignores it.
- **Ghost.** Each medal is an ordinary `Ghost` with its own 10-second track. START never waits for one: with no signal and no copy it
  runs at its average pace and says so in History, like any other.
- **Scene.** `JourneyFrame` takes a list of ghosts, main one first, and works out lanes, overhead medals and edge tabs. The strip and the map share
  one function that spreads the markers.
- **Art.** Six small pictures, drawn by `tools/art/train_medals.py`: a medal and a coin in each metal. The tint is made from the existing figures.

## Scope and order

| Step | What a player gets | With |
|---|---|---|
| 0. Two changes to slice 7 before it is built | Nothing new. It saves building twice: `JourneyFrame` takes a list of ghosts, and "Your best" follows rule 1, so 6 km set offers "Your best 6 km" and not "Your best 5 km" | `sh-train-ghost` |
| 1. Medals beside past workouts | Medals in the Log (swims, rides and rows too), History and the finish | `sh-train-medals`, straight after the ghost |
| 2. Medals on the road | The switches, road, strip, chart, numbers and pause on iPhone, for runs and walks | `sh-train-medals` |
| 3. Watch, rowing, iPad and bicycle, map | The same there | Inside slices 13, 14, 15 and 16. Each is a small addition to a screen that is being built anyway |

Steps 1 and 2 are two releases. Step 0 matters most: slice 7 has not been started, so it costs almost nothing today.

**Changes this makes to settled plans, on approval:** programme row "The best offered as a ghost (7)"; plan 07 Tasks 5, 7 and 9 (best rule, list
of ghosts, 58-high rows, rosette); board `RunPick` and the three history boards; one line each in plans 13 to 16.

**Version 2:** racing a swim, once swims can be recorded here. Fastest 5 km inside a longer run. "This one doesn't count", for a run with bad GPS. Medals for this year only.

## Left to the builder

Exact lane heights and tint strength, checked against the boards; how the switches are stored; how the Log fetches medals without slowing the page
(under 50 ms for 200 rows on a copy of the live data).

## How it will be checked

Fast tests of the rules: the 47-run fixture gives gold 23 July, silver 22 December and bronze 4 September at 6 km; two runs give only gold; a
tie; 10.4 km counts as 10; 6.4 km as 6.5; a deleted gold; a walk never beside a run; nearest distance. Of the markers: order kept with four within 5 m, and at both ends
of the strip. One journey on the practice server: switch on two medals, start, pass one, pause, switch the third on, finish, save, see the new medal in the Log.

## Not checked

`[ASSUMPTION]` Real history has enough efforts at the same distances to fill three places. The boards use the made-up 47 runs. Step 1 starts by
counting this on a copy of the live data; if distances are too scattered, the half-kilometre step gets wider.
