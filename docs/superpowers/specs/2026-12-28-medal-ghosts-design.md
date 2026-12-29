# Race your medals: design and scope

**Date:** 28 December 2026. **Owner:** Ollie. **Roadmap:** `sh-train-medals`.
**Status:** approved by Ollie on 28 December 2026. [Building plan](../plans/2026-12-28-train-medals.md). It adds to
[Train in Ironroad](2026-12-27-train-in-ironroad-design.md). Lines marked **Ollie** are Ollie's words; everything else is Claude's
call and can be overruled.

**Working boards (playable):** the last four sections, from "Racing your medals", of <https://claude.ai/artifact/SVHzxQ8PJ5HyLCqJKuoeh9>.
**Pictures:** `design/concepts/train/09-race-your-medals.png`, `09b-medals-paused-finished-rowing.png`, `09c-medals-watch-and-ipad.png`, `09d-winning-a-medal.png`, `09e-medals-missing.png`, `09f-kinetics-at-the-finish.png`.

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

**It has failed if** the road is too crowded to read, ~~a medal shouts at a player who is having a slow day,~~ or a 1 km sprint takes gold from every 10 km.

*Struck on 29 December 2026.* The struck words were Claude's, not Ollie's. **Ollie**, 28 December, 23:55: "this whole soft
parenting thing where you win participation trophies and you can never lose is just so pathetic"; 29 December, 00:00: "your ghost can
beat you and thrash you". A player on a slow day is told so, and by how much: [No soft landings](../../product/2026-12-28-no-soft-landings.md).

## Approaches

| | How | Why, or why not |
|---|---|---|
| **A. One main ghost, plus up to three medals. Recommended** | "Run with" stays as it is. Under it, three switches | The name badge, the gap, "You are past it" and the chart each need one ghost to measure against. The medals stay quiet beside it |
| B. Every ghost equal, tick as many as you like | One list of switches | Four names, four gaps and four overtakes at once. Nothing tells the player which one matters |
| C. Three more rows in "Run with", one chosen at a time | Smallest | Misses the request: the medals could never run with the chosen ghost |

## The rules

1. **Like for like.** Medals are kept per distance and ranked by average pace over the whole time from START to the end, pauses included
   (Ollie, 28 December 2026: otherwise sprints with ten-minute rests would be a two-hour marathon). An effort is one workout's run, row, ride or swim.
   Where a workout holds several at one distance, such as intervals logged as sets in Hevy, only the quickest counts, so one session never takes two medals at
   a distance. Each effort belongs to exactly one distance: a usual race distance when within 5 per cent of it, else the nearest half kilometre.
   Usual distances: running and walking 1, 3, 5, 10 km, half marathon, marathon; rowing 500, 1,000, 2,000, 5,000, 6,000, 10,000 m, half
   marathon; cycling 5, 10, 20, 40, 100 km; swimming 400, 750, 1,500, 3,000 m, else the nearest 100 m. Shortest counted: 1 km, but 500 m rowing and 200 m swimming.
2. **A medal has beaten something.** Gold needs two efforts at that distance, silver three, bronze four. One lone effort is still
   "Your best" and can be raced; it just has no medal.
3. **A tie keeps the older one.** To take a medal, beat it.
4. **Kinds never mix.** Running, walking, indoor and outdoor cycling, rowing and swimming each have their own medals. Indoor and outdoor runs share.
   A ride counts as indoor when the record says so (an indoor-only Hevy exercise, Apple's indoor flag, or Ironroad's own); any other ride is outdoor. This is worked out when read.
5. **Any source counts:** Ironroad, Hevy or Apple Health, once each, as the history already joins them. Deleting a workout works the medals out again.
   A pace no person could keep (quicker than 2:30 per km running) is ignored.
6. **Which three are offered:** those at the distance set. With none there, the nearest distance that has a medal, the shorter when equally
   near, and its name is shown ("5 km"). With no distance set, the distance done most often. **"Your best" is always the quickest at that
   same distance**, so it and the switches never talk about different races.
7. **Off until switched on,** then remembered on the device for each kind of workout.
8. **The same effort is never drawn twice.** If the main ghost is also a medal, there is one figure and its badge wears the medal. Its switch reads "With you".

## What the player sees

| Where | Board | What |
|---|---|---|
| Choosing | `MedalPick` | "Also on the road" under "Run with": one switch for each medal, with its pace and date. The rows above are 58 high instead of 70, so it all fits. "Last time" and "Your best" wear their medal |
| History | `MedalHist` | A medal beside each winner, in every order. "Fastest" is grouped by distance, the set one first. The rosette leaves this list; lifting keeps it. A run that lost its medal to a newer one says so: "Gold until 28 December, by 0:09" |
| The road | `MedalRun` | Each medal ghost is tinted its own metal, with a small medal overhead and no name, a little further up the road than the main one. One too far away becomes a small tab at the edge, low down: arrow, medal, gap |
| The strip | all | A small medal for each, at its true distance. Those too close together to tell apart stack in a column: above the line when in front of you, below it when behind, the nearest one closest to the line |
| The map | `MedalMap` | The same small medals at their true place on the route, stacked the same way |
| The chart | `MedalRun` | A thin line in each metal. The scale still follows you; a medal beyond it waits at the edge |
| Numbers | `MedalNumbers` | One row: each medal with its gap. The splits show the last three |
| Paused | `MedalPause` | The same switches under the ghost controls. On the map page the map slides up to make room |
| Finish | `MedalBronze`, `MedalSilver`, `MedalGold`, then `MedalDone` | After SAVE only: the moment below, then the medal stays over the foot of the map: "Silver, 6 km", "Second fastest of 10". No medal, no change |
| Rowing | `MedalRow` | The same, as boats. The board shows the main ghost wearing bronze |
| Watch | `MedalWatch` | Ghosts on the road when near, and all of them on the strip. No edge tabs. It uses the switches last set on the iPhone |
| iPad | `MedalPad` | As on the iPhone, with the medals on the corner map as well |
| Log | `MedalLog` | The coin beside the workout's name, where lifting already has its rosette, for every kind, swims included. The best one when there are several. No pace is added to the row. The workout's own page says "Silver, 6 km" |

## The bar and the road must agree

**Ollie:** "there's a massive space between the current runner and Gold (because it looks like Gold is right on the milestone for levelling up the
calves). Yet on the screen above it, Gold is right there next to the current pace, and there is no milestone… let's just make sure those two things
are in sync when we actually come to build it."

The first boards pushed the medals apart sideways so that they never touched. That made a 20 m gap look like 500 m. These rules replace it:

1. **Nothing on the bar or the map is ever moved sideways.** You, the ghost, each medal, the level markers and the flag stand at their real metres. The bar is the whole distance set.
   Only up and down may be used to keep medals apart: 12 points for the first, 6 for each one after it.
2. **One scale on the road.** The level's stone uses the same scale as the ghosts (`GhostScale`), so whoever has passed it on the bar has passed it on the road.
   Ghosts further than 48 m are edge tabs, as before. The stone alone is drawn further out, at the scale's own slope at 48 m, so it slides in from the edge about 130 m ahead of you.
3. **The stone stands at the foot of the wall**, behind the runners, at 78% size, not on the road itself. It moves more slowly than the ground under your feet, and a thing further away should.
4. **One source.** The road, tabs, bar, map, numbers and chart all read one list of metres worked out once for each frame. No view works out its own.

This replaces a line in plan 07, Task 8: "A stone stands on the road only within the screen's own metres."

## When medals are missing

**Ollie:** "it's very likely that there are going to be many variations where there isn't a bronze, silver, and gold… You need to design what the
screen looks like". Medals fill from gold down (rule 2), so there can never be a silver without a gold.

| Earlier efforts | Board | "Also on the road" shows |
|---|---|---|
| Four or more at this distance | `MedalPick` | All three |
| Three | `MedalTwo` | Gold and silver. Bronze is a dark coin with a dashed edge, "To win", and cannot be tapped |
| Two | `MedalOne` | Gold, then two dark coins, "To win" |
| None or one here, but medals at another distance | `MedalNear` | That distance's medals, with "From 12 km" in amber where the distance is written. The same three rules apply |
| One here, no medals anywhere | `MedalNone` | One panel with three dark coins: "Run 6 km again", "The faster of the two wins gold" |
| None here, no medals anywhere | `MedalNew` | The same panel: "Run any distance twice", "Your faster run wins gold" |

- **A first ever run** offers only "Set a pace" and "Nobody" above the panel, as slice 7 already plans. The verb follows the workout: "Row 2,000 m again".
- **Once moving, only medals that exist appear.** The road, strip, map, chart and numbers never show an empty place. Paused shows the same three
  places as the picker, or none of them when there are no medals.
- **At the finish,** a step nobody holds is empty, with a dark coin and no pace (`MedalFirst`).

## Winning a medal

**Ollie:** "I think there should be a special little flourish and acknowledgement of that at the end… What if they were not bronze and are now
bronze? What if they were bronze and they were now silver? What if they get gold?"

The three medal ghosts wait on three stone steps, bronze, silver, gold, each with its pace. You run in and climb to the place you earned. Whoever stood
there hops down one step as you land, and the old bronze steps off. So the player sees what they won and whom they moved.

| | Bronze | Silver | Gold |
|---|---|---|---|
| Climb | One step | Two | Three |
| On landing | Dust, a bronze glow, a few sparks | A silver glow, more sparks | Sun rays turning behind you, three fireworks, most sparks, three jumps for joy |
| The medal | Flies from you to its place beside the words, spinning. It turns over once more for silver and gold | | |
| Length | 3.3 s | 4.0 s | 4.9 s |

- **The words:** "Silver, 6 km", and under it how far you have come since your last effort at that distance: "Up from bronze last time", "Up from fourth last time".
  With nothing to climb from (last time was as good or better, or further back than tenth), "Second fastest of 10". Falling is told as well: "Down from gold last time" (Ollie, 29 December 2026: "you have corrupted my app by making sure the user can never fall over and hides the fact of losing"). With no medal the finish says the place, "5th of 10 at 6 km". Whoever the new medal pushed down is named once the climb is over: "Your gold of 12 December is silver now, by 0:09." The figure is how much faster the new run was, over that distance. The Watch has room for the medal whose place was taken. A first medal at a distance: "Your first medal at 6 km".
- **Always the same climb**, whatever last time was, so one animation covers every case.
- **Then** the steps fade to the run's map, the medal and words glide to its foot, and the XP pours as today. One thing at a time.
- **It stays in the top of the screen,** over the map and the figures, with the XP dimmed below. The full-screen medal Ollie rejected on iPhone does not return.
- **Tap to skip.** It plays once. With no signal it waits with the levels until the workout is saved. It plays the server's result.
- **Feel:** a light tap for each step and a firmer one with the medal. Sound follows the Sound switch.
- **Several medals in one workout:** the best plays; the others are in the Log.
- **Rows, rides and swims** use the same steps and figure. **iPad:** the same, in the place the map has at the finish. Not drawn.
- **Watch** (`MedalWatchWon`): the record screen Ollie approved, with the medal in place of the rosette and the light round the edge in its metal. "Silver", "6 km, up from bronze".

## Kinetics at the finish

**Ollie:** "XP gained in the session builds up to unlock different kinetics. Then… effort is forged into kinetics, and then kinetics are the currency.
Right now, on the finishing screen, it just shows me all the XP gained, and it just says 'Open the chest.'"

The finish of a run, walk, row or ride never showed them, on any board. The order is now **medal, XP, forge, chest**.

**The forge is the one Ollie approved on 28 December 2026: "a blow for every muscle"** (canvas "Kinetic forge concepts", card `sh-forge-muscle-blows`). Another
session is building it. It replaces the three-blow forge, and an earlier draft of this section that drew the old one. Nothing here designs, copies or changes a forge:

1. The XP pours into the skills, as before. The card under them says "Next Kinetic" and shows what was carried over, "1,500 / 4,000 XP". The button is "Forge your effort".
2. The approved forge plays, full screen. For a run its blows are Conditioning, Calves, Quads, Hamstrings, then Endurance, the largest, last. About 10 s for five skills. Skip is its own.
   It starts at the first blow, because the finish has just counted the XP.
3. "View rewards" returns to the finish. The card now says "9 Kinetics", "1,920 / 4,000 XP", beside the chest, and the button is "Open the chest". With no chest, the card takes the full width.

- **The rule is unchanged:** 4,000 XP makes one Kinetic, the rest carries over, and forging takes nothing from the skills. Every figure is the server's receipt
  (`KineticsForgeReceipt`). No new rule, no new data.
- **None forged** (`KinShort`): the same forge says "Effort carried forward" and how much is left to go. The card keeps "Next Kinetic" with its bar further along.
- **Nothing eligible** (a result with no receipt): no forge and no card.
- **Watch** (`KinWatch`): one screen after the XP, the coin, "9 Kinetics" and the same bar. No forge. **iPad:** the forge's own iPad layout.
- **It plays once.** A workout forged here is not forged again when its result is opened in the Log, as today (`pendingForgeIDs`).

**What this asks of the forge**, sent to its session on 28 December: to be shown from any finish with a receipt and a list of skills; to know Endurance, Conditioning and Calves
as well as the nine lifting skills; and to be able to start at the first blow. If the built forge differs from the canvas, the built one is right and these boards are out of date.

This belongs to slice 6 and does not wait for medals. The lifting finish shows a small "3 Kinetics" and no forge. That is left alone here.

## Small rules during a workout

**Passing a medal** turns it over once, overhead, in 0.7 s. No words, no buzz: "You are past it" and "Your ghost is past you" belong to the main ghost. A medal that is home before you has the winner's page when your own ghost was beaten (plan 07, "The ghost wins").
**Switched on part way,** a medal ghost joins where it really would be by now. The 9 m head start belongs to a changed main ghost only.
**At the start** everyone is bunched for the first few hundred metres, as in a real race. Overhead medals stack and never overlap.
**With "Nobody"** as the main ghost, medals still run. The chart keeps your pace and has no medal lines.
**On a new route** the map can only place those behind you, because nobody knows where the road goes next. The strip shows all three.
**No live distance** (indoors, location refused): no medals on the road, as with every ghost.

## How it fits the code

- **One rule, one place.** `Medals` in `Sources/IronroadCore/Train/`: from a list of efforts, the distance each belongs to and its
  place. The server and the app both use it. Pure, no clock, no storage.
- **Server.** History and Log rows gain an optional `medal` (place and distance), worked out when read. The saved-workout reply also carries the
  three holders before and after, and the place taken last time, which is all the finish needs. No migration, no new route.
  An older app ignores it.
- **Ghost.** Each medal is an ordinary `Ghost` with its own 10-second track. START never waits for one: with no signal and no copy it
  runs at its average pace and says so in History, like any other.
- **Scene.** `JourneyFrame` takes a list of ghosts, main one first, and works out lanes, overhead medals and edge tabs. The strip and the map share
  one function that places the markers: true along the line, stacked across it.
- **Art.** Seven small pictures, drawn by `tools/art/train_medals.py`: a medal and a coin in each metal, and the steps. The runner, sky, road and fireworks exist. The tint is made from the existing figures.

## Scope and order

| Step | What a player gets | With |
|---|---|---|
| 0. Three changes to slice 7 before it is built | Nothing new. It saves building twice: `JourneyFrame` takes a list of ghosts, the stone uses the ghosts' scale, and "Your best" follows rule 1, so 6 km set offers "Your best 6 km" and not "Your best 5 km" | `sh-train-ghost` |
| 0b. Kinetics at the finish | The approved forge, and the card, after a run or walk; then rows and rides, which share the page | `sh-train-run-recorder` (slice 6), once `sh-forge-muscle-blows` is merged |
| 1. Medals, and winning them | Medals in the Log (swims, rides and rows too) and History, and the climb at the finish of a run saved in Ironroad | `sh-train-medals`, straight after the ghost |
| 2. Medals on the road | The switches, road, strip, chart, numbers and pause on iPhone, for runs and walks | `sh-train-medals` |
| 3. Watch, rowing, iPad and bicycle, map | The same there | Inside slices 13, 14, 15 and 16. Each is a small addition to a screen that is being built anyway |

Steps 1 and 2 are two releases. Step 0 matters most: slice 7 has not been started, so it costs almost nothing today.

**Changes this makes to settled plans, made on 28 December 2026:** programme row "The best offered as a ghost (7)"; plan 07 Tasks 5, 7 and 9 (best rule, list
of ghosts, 58-high rows, rosette); board `RunPick` and the three history boards; one line each in plans 13 to 16.

**Version 2:** racing a swim, once swims can be recorded here. Fastest 5 km inside a longer run. "This one doesn't count", for a run with bad GPS. Medals for this year only.

## Left to the builder

Exact lane heights and tint strength, checked against the boards; how the switches are stored; how the Log fetches medals without slowing the page
(under 50 ms for 200 rows on a copy of the live data).

## How it will be checked

Fast tests of the rules: the 47-run fixture gives gold 23 July, silver 22 December and bronze 4 September at 6 km; two runs give only gold; a
tie; 10.4 km counts as 10; 6.4 km as 6.5; a deleted gold; a walk never beside a run; nearest distance; each of the six rows of missing medals; five 1 km intervals in one workout give one
medal at most. Of the climb: new bronze, bronze to silver, gold, a first medal, last time better than today. Of the markers, at every 10 m of a 6 km run with three medals: each one within half a
point of its real place on the bar, none hidden, and the same side of the stone on the road as on the bar. Of the forge: 36,420 XP with 1,500 left over gives 9 and 1,920; 2,428 with
900 gives none and 3,328; no receipt gives no card. One journey on the practice server: switch on two medals, start, pass one, pause, switch the third on, finish, save, watch the climb, see the new medal in the Log.

## Not checked

The boards use 47 made-up runs. **Real history holds none.** A private copy of the live data from 28 December 2026 has no runs, one 1,000 m row, five rides
at five different distances and one walk over 1 km, all since 4 September. So nobody has a medal yet, and a wider step would not change that.
The empty places above carry the first weeks: the second effort at a distance wins the first medal. 
Older workouts in Apple Health count too, with no XP (Ollie, 28 December 2026: "Yes, count them"). How many there are is not known until the phone has sent them.

## A row that waits for its number in the art decision log

Its numbers must follow one another, and AD-057 to AD-060 are on branches that are not in yet. Once they are, this goes at the
end of `docs/art/decision-log.md` as AD-061, and out of here:

| AD-061 | 2026-12-29 | Two small sets of pixel figures for the end of a race: the approved standing figure with its arms in the air, for whoever won, and the approved figure of the Smith machine shrug without the machine, arms hanging and head down, for whoever lost. Both are made by script from approved pictures and tinted as the ghosts are. | AI | proposed | `tools/art/train_ghost_cheer.py`, `tools/art/train_ghost_beaten.py`; `Apps/Shared/TrainRunAssets.xcassets/TrainGhostCheer.imageset`, `TrainGhostBeaten.imageset`; Ollie, 29 December: "it can celebrate at the end and cheer" |
