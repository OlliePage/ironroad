# Train in Ironroad: design

**Date:** 27 December 2026. **Owner:** Ollie. **Roadmap:** `sh-train-in-ironroad`.
**Status:** design closed on 27 December 2026. **Ollie:** "finish our design session here on the board
and actually start building plans and specs to actually implement it in the fashion that we have
designed." Nothing in the app is built. Points marked **Ollie** are Ollie's words; the rest is Claude's
choice, on boards Ollie has seen, and can be overruled.

**Order of work and shared decisions:** [the programme](../plans/2026-12-27-train-0-programme.md), with one plan for each
slice beside it. This page was checked against the code of 27 December 2026 and corrected; the programme wins on order,
on what each release holds, and on the questions it lists as settled or waiting for Ollie.

**Working boards (playable):** <https://claude.ai/artifact/SVHzxQ8PJ5HyLCqJKuoeh9>.
**Pictures and verdicts:** [`design/concepts/train/README.md`](../../../design/concepts/train/README.md).

## What it is for

**Ollie:** Ironroad should become the main workout app. Today a workout is recorded in Hevy, or
reaches Ironroad through Apple Health, and Ironroad pays afterwards. Both stay. A player may
instead log in Ironroad, on iPhone, Watch or iPad, and feel each set pay as it is done: small
rewards, often, collected up at the end, without getting in the way of the workout.

Goals: one tap logs a set; each set answers with its XP; a run has something ahead of it; the end
is the big moment. A friend without Hevy Pro could score lifts, which the approved first run
cannot offer today.

Not goals: paying more for logging here; nagging, streaks or pressure to add weight; the open
world; accessibility work (separate app); rep counting in the first version.

## One log, every source

**Ollie:** logging here and logging elsewhere is an "and", not an "or". Someone may lift in Ironroad,
swim with Apple's Workout app and use Hevy now and then. Accept all of it.

- **Log here:** Ironroad, which pays as you go. Everyone gets the TRAIN tab, in the middle.
- **Bring in the rest:** two separate switches, Apple Health and Hevy. Both can be on. Apple Health
  is where other apps leave their workouts, not a place to log.
- Every workout lands in the same Log with a badge for where it came from, and pays the same XP and
  loot odds. One from another app is paid when it arrives.
- First run and Settings show the same screen, "Every workout counts". There is no mode to choose.

The same reward whatever recorded the workout is an existing ruling
([source-neutral outcomes](2026-09-22-source-neutral-outcomes-design.md)). Logging in Ironroad is
one more source under `nt-source-plugins`, not a second scoring path. A workout seen in two places
pays once. The app already imports swims, rides and rows from Apple Health, leaves Health's strength
sessions out so Hevy's are not paid twice, and matches Hevy outings with Health's. Workouts logged
in Ironroad need the same matching (`in-activity-identity`).

A workout fills the screen, so the tabs step aside. Shrunk, it rides above the tabs on every
page. XP Forecast stays on Home, and finished workouts land in Log.

## Approaches considered

1. **A forge scene with each set struck as a coin.** Rejected by **Ollie**: ugly, too busy, and it
   squeezed out the sets and reps.
2. **A plain set table like Hevy's.** **Ollie:** a good base, but only a copy.
3. **The set table with a rep ladder and a session road.** Chosen for the boards. The table does
   the work; the two additions are what Hevy cannot do, because they need Ironroad's XP.

## Lifting

- **Set table.** Past Hevy workouts fill "Last" from the first day. Finished rows are green with a tick. "Last" turns into "+1 rep" or "+2.5 kg" in
  green when beaten. The current set sits in its own framed panel.
- **Set type (Ollie).** Every set has its own row, warm-ups included, and starts with a small block:
  W warm-up, F failure, D drop set, or the set's number. Tapping the block opens a half-sheet with
  the four types and Remove set; on the iPad the same menu opens beside the block. Never a "2 warm-ups" summary row. Warm-ups and drop sets take no
  number, so the count reads as it does in Hevy. Changing the type re-scores the row at once by the
  rules the server already has: a warm-up pays at a fixed low effort, for the first three of an exercise, and never holds a record, a failure set
  pays 15% more, a drop set pays as a normal one.
- **Rep strip.** One cell for each rep count with the XP it pays. Tapping the rep
  you stopped on logs the set. The fewest reps that would beat your best
  estimated one-rep max carry a rosette, and it moves as the weight changes (**Ollie** asked how it
  forms: it is the app's own record arithmetic in `LiftRecords.swift`, never a prediction; one rep counts
  as the weight itself). It marks the one-rep max record only, not a heaviest weight. On the iPad the
  weight button opens the loaded bar above the strip, so the rosette is seen moving. No level icon on a rep (**Ollie**). Tapping the last finished row undoes it. A logged set never needs a second screen.
- **Session road.** One thin XP line across the workout, with the levels it reaches and a tick for
  last time. A reached level is ringed, not awarded. The small muscle marks on the line stay (**Ollie**, 28 December 2026).
- **Finished exercises (Ollie, 28 December 2026).** On iPhone they stay at the bottom of the list, in green, each with its XP and a tick.
  A tap opens one again, to fix a weight or add a set. Board: `design/canvas/train/DoneListed.dc.html`.
- **Weight.** Tapping it opens a drawn bar that loads the plates for that weight.
- **Rest** starts by itself, with −15 and +15. See "Rest between sets".
- **Swap** opens "Swap exercise": exercises for the same muscles, one tap to change.

**The reps are a strip you swipe (Ollie).** It runs from 1 to 30 and opens centred on the reps you are aiming
for. The numbers are cut off and faded at both edges so it plainly carries on, and roll into place when a
set opens. The fade goes at either end of the strip. It settles on a whole rep, changing the weight keeps your
place, and only a tap logs a set, never a swipe. The iPhone's set and rest screens and the iPad share it; the
Watch keeps the crown. Each figure comes from the same scoring rules the server uses, for that weight, set type and rep count.

### Rest between sets

**Ollie** asked for the resting period to be delightful and useful without being gimmicky.

- A few seconds after a set the table gives way to the road before dawn, with your character sitting
  beside it. The light rises as the rest runs down; full daylight means ready.
- It opens by itself about two seconds after a set, or once a record pop-up has gone, on the iPhone and
  the iPad alike. It never opens over the weight or set type menu, nor after the last set.
- The chevron brings the table back with the clock along the foot; on the iPad a tap anywhere on the
  road does the same. A tap on that clock returns to the road. Whichever you leave open is
  what the next rest shows.
- The panel for the next set stays in the same place, so logging is still one tap.
- **Rest never strands you (Ollie asked).** On the Watch and iPad the rest scene covers the sets, so when the clock ends it
  taps the wrist (Watch), says Ready for two seconds, then opens the next set by itself. A tap goes there sooner, during
  the rest too. If your wrist was down, the set is what you see when you raise it. On the iPhone the reps are already on the
  rest screen, so it stays put.
- **What is on the road** follows one rule on iPhone and iPad (**Ollie** asked how it scales): a barbell shows a loaded bar; dumbbells
  show a pair; a machine, cable, bodyweight or unknown exercise shows a clear road; between runs,
  rows and rides the figure stands and stretches. The panel says what to add to each side.
  Exercises carry no equipment field: the kit is the word "barbell" or "dumbbell" in the title, as
  `EquipmentExerciseTags` already reads it, and the effort type separates runs and rows. Of the 464 known
  exercises, 27 barbell and 3 dumbbell lifts do not say so (Front Squat, Power Clean, Sumo Deadlift). The app's
  own movement list, `CanonicalLiftMovements`, already marks the equipment of 451, so it is read first.
- Heart rate falls beside the clock on both and turns green once it is back where your last set
  began. Only with a Watch or another live source; otherwise it is absent.
- **"Did you know?" (Ollie):** one line each rest, the first of these that applies, never repeated in
  a workout, and nothing when nothing true fits:
  1. Your own note for this exercise or routine, headed "Your note".
  2. A sentence filled in from your history. About eight sentences serve every exercise.
  3. A fact about the muscle group, about three each, forty in all.

  Facts live in the existing `content/ironroad-content.sqlite`, are checked by the existing
  `ironroad-content check`, and match on the main muscle group. No text per exercise, no AI, no new
  database. The two facts drawn are checked: the triceps is the largest
  upper-arm muscle (372 cm³ against 144 cm³ each for biceps and brachialis; Holzbaur 2007, J Biomech
  40:742, table 2), and heart rate has a fast phase of recovery in about the first minute
  (PMC10048507, PMC5407206). The rest of the forty are not written; each needs a source like these.
- On iPhone and iPad it is a see-through strip across the foot of the scene, like a news ticker
  (**Ollie** for the iPad; the iPhone follows it). It slides in, then stays still to be read. On the
  iPhone it sits just above the next set and takes one or two lines. The Watch does not show it: the
  clock, heart rate and next set fill that screen.

### Names

**Ollie:** wording must work with every length of name. No sentence, question or button contains an
exercise name. A name stands alone, in the app's existing short form, wraps to two lines at a
smaller size, and is never cut off.

## What each set gives back

| Moment | Response | Length |
|---|---|---|
| Set logged | The row flashes and "+1,747" rises straight up to the total above it on a small bronze plate (**Ollie**). The total waits for it, then counts up. The same on the iPad | About 1 s |
| Record beaten | A rosette in the row and one line at the top | About 3 s |
| Level reached | The marker on the road is ringed once the XP arrives, and stays ringed. Nothing else | Still |
| Workout saved | XP pours out, bars fill, levels land one at a time | About 8 s |

**Record pop-up.** One line, three things: a rosette, which record, the figure. "Best one-rep max,
104 kg". **Ollie** asked that it say which record it is, and then that it be far simpler than a card
with a picture, name, figure and gain. The lift's name is already on the screen beneath; anywhere
else, such as the Lock Screen, the name replaces the rosette. A gold light leaves the rosette,
draws the pill's edge once, meets its own tail in a spark, and fades (**Ollie**). The pill then slides back up the way it came. About 3 s, the same on the iPad. The gain, and the fact that a one-rep
max is an estimate, belong in the lift's record. One pop-up per set: the most meaningful record
wins, in the order estimated one-rep max, heaviest weight, most reps at a weight, set volume. The
rest are listed at the finish. Easter eggs, such as a lift passing your body weight, use the same
line and stay rare.

The rosette takes the place of the set's number. On a failure or drop set the letter stays and the
rosette takes the tick's place, so neither fact is lost.

**Quiet rules.** One thing at a time. Nothing covers the current set. No response to a warm-up
beyond its XP. A set that falls short of last time's says by how much, in amber: "−1 rep"
([no soft landings](../../product/2026-12-28-no-soft-landings.md)). Never urge a heavy single. Sound follows
the existing Sound switch, which is off by default.

## Levels wait until the workout is saved

**Ollie:** during the workout XP only gathers; levels land once it is submitted, because a player
may discard it and nobody should have a level taken back.

- During a workout, every total is a preview and says so by being called XP waiting at the finish. A live figure falls
  when what the workout pays falls: a heavier set can lower what a lift's earlier sets pay, and a run pays less as the player
  slows or stands. What a set cost is shown as what one brings is. A run's level is ahead again when its XP is lost. Nothing is
  lost, and so nothing falls, while the sum of a first-time lift is only being done again, for ten seconds with no new metres,
  or while a machine is out of reach (28 December 2026, [no soft landings](../../product/2026-12-28-no-soft-landings.md)).
- **A lift done for the first time** has no history to judge effort by, so each set's figure would move with the next one.
  **Ollie** chose: each set ticks and flashes, marked as a first time, and one sum arrives when the last planned set is
  logged or another exercise is opened.
- **Save workout** sends it for scoring. The celebration plays the server's result, not the
  phone's preview, so the two can never disagree on screen.
- XP pours into one skill at a time. A bar that fills triggers the parchment "Congratulations!"
  banner and carries on into the next level. Then records, Kinetics and the chest.
- **Discard** asks once, saying what goes. Nothing was awarded, so nothing is reversed.
- With no signal, the workout is kept on the phone and saved when it returns; levels wait for it.

This holds for lifts, runs, timed holds, iPhone, Watch, iPad and the Lock Screen.

## Running

**Ollie** asked for a pacer, an overtake, a clear answer when a runner leaves the screen, a whole
run strip, a map, a view without animation, and larger heart rate and splits.

- **Before:** how far, and who with: last time, your usual, your best, any past workout, a pace you set, or nobody.
- **History (Ollie):** every workout of this kind Ironroad holds, whichever app it came from, in one scrolling
  list. Tap one and it is the ghost. Sorted by newest (under months), fastest, or nearest to the distance you
  set; the best has a rosette. A workout with no distance or no time is left out, since it cannot be raced.
  If the one picked was shorter than today's, the ghost carries on at its average pace. The badge names it by
  its date. Rowing and cycling use the same screen. A run recorded here is raced as it was run.
  One from another app is too, when Apple Health kept its distances along the way. A run with only a distance and a time keeps to its average pace, and the list says so.
- **A true ghost (Ollie, 28 December 2026):** "It should actually trace the run rather than just linearly get the correct time." A sprint, a slow
  start, a fast finish and a stop all come where they came. Points are ten seconds apart, so a dash of a few seconds is smoothed.
- **The race clock never stops (Ollie, the same day),** as in the London Marathon. It runs from START to Finish, for you and the ghost. It decides ghosts, "Your best"
  and medals. A ghost stands still where its own run was paused, for as long, and you can run past it. Pace, splits and XP leave pauses out. The
  finish says both: "33:48 running, 35:48 in all". A pause nobody ran after is not counted, so a forgotten Finish costs nothing.
- **Nobody:** no ghost, and the chart shows your own pace against your average instead of a gap.
- **Whole-run strip:** you, the pacer, kilometre marks, levels ahead and the finish. With no
  distance set it runs to the next level, then redraws.
- **Three views** by one switch: the road (animated), the map, and numbers only. The choice is
  remembered.
- **Gap chart:** metres in front of or behind the pacer. It climbs when you are faster, falls when
  you slow, and crossing the dotted line is the overtake. It rescales when the gap is large, so the line never
  leaves the chart. It replaces an XP line because XP
  follows distance, so that line barely bends.
- **The running is always animated (Ollie).** A full stride of twelve drawings from the app's own figure: heel strike,
  the knee giving under the weight, push-off, both feet in the air, the heel tucking up. The planted foot moves back at
  the same speed as the ground, so it never slides. The ghost runs its own stride, slightly out of step. No setting on
  the device swaps this for a still picture gliding along; rowing and cycling follow the same rule.
  **Drawing rule (Ollie):** head, neck and chest are one piece, both legs share one skin tone, and lines inside the
  body are soft brown, with black only round the outside. Otherwise he seems to have a second pair of shoulders.
- **Name badge (Ollie):** the ghost wears its name and the live gap overhead, "Last time +14 m", green
  in front and amber behind, on iPhone, Watch and iPad. It steps aside for the overtake message. The
  gap is not repeated on the chart (**Ollie**). It uses the same name as the picker, so a best carries its
  distance ("Your best 5 km", "Your best 5,000 m"), taken from the workout and never typed in. A long name
  slides to stay on the screen.
- **Heart zones (Ollie):** five bars, each growing with the time spent in that zone. The current one is at full
  colour and the rest are dimmed. The five times add up to the workout's clock, because time below zone 1 is shown in zone 1. In the numbers view the bars are the
  backdrop (**Ollie**): they rise from the time strip to the level bar, and the distance and heart rate stand on them
  with a dark edge. The zone's label, not its bar, shows which one is current there.
  The Watch shows the same thing on a second page (**Ollie** asked for parity): turn the crown, or swipe, between the road
  and the numbers, with the five zones behind and the time in each beneath. No map on the Watch; it is too small to read.
- **Fireworks at a level (Ollie):** passing the stone for a level sends up three small fireworks as a nod to the level that will land
  if you save the workout. They play once per level, last just over two seconds, hang in the sky while you go by, and
  stand behind the figures. They change no number and say nothing: the level itself still lands only after Save. The same on
  iPhone, iPad and Watch, for running, rowing and cycling. With no stone on the road, as on a new route, they rise from
  the roadside. In the map and numbers views the level's marker turns green, as now.
- **Off screen:** a marker holds the edge with an arrow, the name and the same signed, coloured gap (**Ollie**: you should see who is gaining), above everyone's heads so no name covers a runner. The pacer also stays on
  the strip and the map.
- **On the Watch:** the same badge, counting live for running, rowing and cycling. When the ghost is out of
  sight the badge stays and a small arrow shows which way it went.
- **Map:** the road belongs to the drawing (**Ollie**): the route is laid first and the mountains, water,
  bridges and trees are arranged round it, and the part you have run soaks in as red ink. The ink keeps
  to the road's own width and passes behind the trees and between the bridge rails. Each skill that gains
  levels is one mountain in the drawing (**Ollie**, 28 December 2026), taller the more levels it gains and
  named with the range, such as "Calves 47 to 49"; no levels, no red mountain. Its rock is inked brown while it waits and red once reached, with
  a flag on the summit and the name lettered on or beside the rock. To prove when building: arranging scenery round
  any real route. The concept shows one hand-laid route. The scenery does not match real places.
  Levels stand on the road ahead only when following
  a route you have run before. On a new route only the strip shows them, because we cannot know
  where you will turn.

The running scene is a workout screen, not the game world, which stays closed.

**Phone locked:** one Live Activity updates itself with distance, heart rate, pace, gap and strip.
No push notifications. The runner does not animate there. Only an overtake may light the screen,
and the whole panel can be turned off. Lifting gets the same panel with rest and Log set. An app that is asleep cannot change
its panel when rest reaches 0:00, so the panel must read correctly at zero by itself. **Ollie:** yes, a locked phone
alerts when rest ends, "preferably via the live activity that will be on". The panel gives the alert whenever the app is able to, an ordinary alert
does otherwise, never both, and neither if the player is already back. It is the second thing allowed to light the screen.
The reps are changed there with −1 and +1, side by side between +15 s and Log set, because falling short is as common as doing one
more (**Ollie**, 28 December 2026: yes).

**Paused (Ollie).** Dusk falls and the runner stops and stretches. The ghost runs on, and the gap with it (changed on
28 December 2026; it used to wait). "Paused 0:48" counts. Resume takes Pause's place in gold and Finish turns plain. The same
in all three views.

**Changing the ghost while paused (Ollie).** For a long workout where you feel stronger or weaker than you
expected. The chart gives way to one control: Slower and Faster either side of the ghost's pace (5 seconds
a kilometre, 1 second per 500 m, or half a km/h at a time), and beneath it Last time, Usual, Best and Just ahead.

- Anyone you change to starts a few metres in front of you, so there is a race again at once however wide
  the gap was. It waits there until you resume. Leave the ghost alone and it runs on. The start gaps drawn are 9 m running,
  20 m rowing and 40 m cycling, to be tuned when built.
- Just ahead has no pace of its own: it speeds up and slows down with you and stays a few metres in front.
- The name badge says who it is now: "5:30 /km −9 m", "Your best 5 km", "Just ahead".
- The finish screen always compares with last time, whoever you raced.
- On the Watch the crown sets the ghost's pace while paused. The four named ghosts stay on the iPhone and iPad.

**Finished (Ollie).** Finish opens a screen, not an ending. Save workout fills the bars and lands the
levels, then the chest. Keep going undoes a mistaken press. Discard asks once.

It is one screen for every timed workout: a run, a walk, a row, a ride, a swim (**Ollie**: no hard-coded
values). No activity has its own screen or its own wording. Four slots are filled from the workout:

- Picture: the route on the map when there is one, otherwise the place you were moving through (next section).
- Name: the exercise's name.
- Figures, four at most: distance, time, pace, and the difference from last time. The unit of pace
  comes from the kind of workout (/km, /500 m, /100 m). A figure that was not measured is left out.
- Skills: whichever skills this workout pays, from the server.

The buttons are the ones a lifting workout has. The ghost is "Last time" on every screen, not "Last run".

## Rowing, cycling and other machines

**Ollie:** a treadmill run is drawn as a run through the hills, so a rowing machine is a boat on a river and
a stationary bike is a bicycle on the road, racing the ghost in the same way. The machine is never drawn.

- **One screen, four parts that change:** the figure (runner, boat, bicycle), the ground (road or river), the
  units (km and /km, m and /500 m, km and km/h) and the third figure (last kilometre, strokes a minute, rpm).
  Everything else is the run screen: three views, the strip, the ghost, pausing, changing the ghost, finishing.
- A kind of cardio that has no figure of its own uses the runner on the road. Stairs do. Walking did, until Ollie asked for
  a walk of its own (29 December 2026): the figure `walker`, twelve drawings, 1.4 m of road to a stride.
- The rower sits with their back to the way they are going, as in a real boat, so a ghost you are beating is in view.
- On the map, indoor running and cycling follow the painted road and rowing follows a dashed course that stays on the water.
- **Where the distance comes from:** a live race needs the machine to send its distance. Many gym machines
  share it over Bluetooth using a common standard (Fitness Machine Service). [ASSUMPTION] Which machines
  Ollie uses do so is not checked. Where one does not, there is no ghost: the scene keeps moving, time and
  heart rate still show, and the distance is typed in on the finish screen. A made-up distance is never shown. On a treadmill
  an iPhone that is carried measures it by the player's steps instead, since 29 December 2026 (`StepDistanceSource`).

**Concept2 machines.** The PM5 monitor sends distance, time, pace, stroke rate and heart rate over Bluetooth, up to ten
times a second, and Concept2 publishes the format and invites other developers to use it ([its developer
page](https://www.concept2.com/support/software-development)). The app connects to the monitor directly: no Concept2
account and no server work for the live figures. The older PM3 and PM4 monitors have no Bluetooth. Still to prove on a real
machine: connecting mid-workout, and whether the monitor will talk to a second app at the same time.

**Connecting (Ollie asked).** The app does it, not the iPhone's Bluetooth settings: choose the workout, stand by the
machine, tap it in the list. Since 29 December 2026 the page of a treadmill, a gym bike or a rowing machine looks by itself as it opens and
says what is near, and joining still takes the tap (Ollie, asked whether Train should look by itself: "yes"). On a PM5 the player first presses Menu, then Connect. Rowers use Concept2's own format first, because
it gives distance to a tenth of a metre and strokes a minute, with the common standard behind it. Every other machine uses the
common standard. A PM5 made since 2017 speaks both. A machine talks to one app at a time, so the iPhone or iPad holds it and
the Watch shows heart rate and time. A stationary bike is paid from its watts, not its distance, by the rules already there.

**Acceptance criterion (Ollie, 27 December 2026).** Rowing and cycling are not finished until Ironroad connects to real gym
machines, because that is what makes the race possible. Proven on real machines, not a simulator: a Concept2 rower with
a PM5, and at least one treadmill and one bike that speak the common standard. For each: it is found and joined with one
tap, the figure moves with the machine's own distance to the finish, a dropped connection comes back without losing the
workout, and the saved distance matches the machine's screen. The indoor run passes the same test on the treadmill.

**Not through Apple.** Apple's own pairing (GymKit) gives the machine's figures to Apple's Workout and Fitness apps. No
way was found for another app to read them live. It is the fallback: record it with Apple, and the finished
workout comes in through Apple Health and pays, without a race.

## Timed holds and stretches

A ring fills round the exercise picture with the XP so far, a mark for last time, and Hold longer. This is for a hold inside a
lifting workout, such as a plank. The guided stretch list on the board pays Flexibility, which no stretch does today; **Ollie** wants it,
as a later release of its own, and TRAIN shows no Stretch tile until then.

## Watch

Built from the workout screens **Ollie** supplied: routines, exercise list, a set, actions, finish,
discard. Weight and reps are two crown wheels; a plain tick confirms the set, with no number on it (**Ollie**),
and the XP arrives afterwards, the total always marked "XP"; a rosette sits beside the rep that would be a record. Long names take two lines.
**Ollie** found the first version basic, so every workout screen now sits on dark forged stone with
bronze-edged cards. Weight and reps are drums with the sets done as pips above; a record lights the
screen edge; rest is the same road, heart rate and clock, with the time left drawn round the edge.
A run keeps the road on top and, below it, distance, heart rate, pace, the next level and the strip. A tap on the wrist marks the end of rest, a record and an overtake.

The routine list reads the latest from the server each time it opens, so a routine just made on the
iPhone or iPad is already there. A round refresh button sits at the bottom right (**Ollie**) for the
times it is not, such as a routine only just saved in Hevy: pressing it reads the workout app again,
its arrows turn until the answer comes, and a new routine slides in marked New. If the read fails the
last list stays, so you can still train. Today the server reads Hevy's routines only when asked, from
the refresh button in the iPhone's planner, and the Watch has no routine list; both are part of this.

This revises decision 25, under which live cardio on the Watch has no haptics, no audio, and a figure that
updates on wrist-raise. The three taps and the live badge replace the first and last of those. No audio,
and no level-up from a preview, both stand.

### Built on the Watch that plays by itself

[The Watch's first release](2026-12-26-watch-first-release-design.md) merged on 27 December 2026
(PR 451). It gives the Watch [its own key](2026-12-26-watch-key-design.md) to the server, keeps finished
outings while there is no signal, and opens boxes without the iPhone. It left out "Ironroad's own run or
lifting screens"; those are this design. It has not yet been proven on a real Watch with the iPhone off.

| Already there | How a workout logged on the Watch uses it |
|---|---|
| The Watch's key and its short list of routes | One more route, for saving a lift, with its own limits |
| `WatchActions`: what was sent, refused or unanswered | The same, and the same honest messages |
| Outings kept as exact bytes and sent again | The same pattern in a store of its own |
| The chest page, wear and lamps | The end of a workout leads to that chest page |

Four things differ from that release, on purpose:

- **Lifts do not go through Hevy.** The key's page says a Watch lift would be written into the player's Hevy
  and come back. That was written before Ironroad had a log of its own. A lift logged here is saved by our
  server as an Ironroad workout, on every device. Nothing is written to Hevy.
- **A logged lift is never forgotten.** Turning off "Watch can make changes" deletes kept outings, because the
  iPhone sends the same ones. Nobody else has a lift logged on the Watch. It stays until it is taken,
  whatever the switches say.
- **A run recorded here is not also an outing.** The Watch sends every finished outing it finds in Apple
  Health. One that Ironroad itself saved there has to be left out, or it could pay twice.
- **Heart rate is new on the Watch.** That release reads none and says so in its permission wording. The
  wording, the privacy entries and the test that keeps heart rate in one file all change with the Watch
  workout.

All nine launcher cells are in use. **Ollie:** "I never said there should be a constraint on just 9, so just add one more hexagon to the
list, right? Put TRAIN in the centre." So the launcher has ten: TRAIN in the centre, HOME lower left as drawn, and EQUIPMENT one place
further down, in the new cell beside ENERGY. The rest stay where they are, at the same size.

A run or a lift saved on the Watch is Apple's own workout too, so it fills the rings. When a Watch and an iPhone are both in use, only the
one that started the workout saves it; the other throws its session away. Heart rate from the Watch reaches the iPhone and never
the iPad, because Apple passes a Watch workout only to the iPhone it is paired with.

## iPad

The iPad ships in every slice together with the iPhone. While lifting, the rail and the framed page stay, and a shrunk workout sits
along the foot of the page; rest and runs fill the window. In a narrow window it is the iPhone's layout. No heart rate or zones are
shown, and a run has typed distance and no ghost until a machine is joined.

While lifting, the exercises are on the left with Swap and Finish beneath them, and the set table is on the
right with the current set given the most room.

Exercise list on the left, the same table and rep strip on the right. Rest is a sunrise:
the road starts dark and full daylight means lift, so it reads across a gym without the number.
What waits on the road follows the same rule as the iPhone. The −15 and +15 buttons are large (**Ollie**).

A run has the same three-way switch as the iPhone (**Ollie**). It is small and faint and sits under the
corner square, in the same spot for road and map (**Ollie** found it at the top centre "too dominant");
each part is still 66 by 48 points, big enough to press while running. The numbers view has no corner
square, so it sits at the top right. In the road view a square corner map follows you; pressing it swaps
the map to full size and the road to the corner (**Ollie**). The iPad needs a sharper drawing of the map than the concept uses.

TRAIN sits between Home and Log in the lower half of the rail, the same order as the iPhone's bottom
tabs. The rail and framed page follow the iPad app that went live on 27 December 2026.

## Making a routine

**Ollie** asked for this to be drawn before any building starts. The look is proposed. The TRAIN tab's
Routines tile opens the list. The screens are in [sheet 08](../../../design/concepts/train/08-making-a-routine.png).

- **One page for a routine, whoever made it.** It is the page you start from and the page you change. Changes save
  as they are made, so there is no edit mode and no Save button. Deleting a routine or removing an exercise shows
  Undo for six seconds. Changing a routine never touches a workout already done or in progress.
- **New routine opens the exercise list.** Tap exercises in the order you want to do them; each shows its number. Search
  by name or tap a muscle, which lists exercises that work it most. Yours come first, by how recently you did them. One already in the
  routine is dimmed.
- **It names itself** from the muscles its exercises mainly work ("Chest and Triceps"; four or more is "Full Body")
  and keeps doing so until you type a name. Names are up to 60 characters and wrap to two lines.
- **Sets come filled in from last time:** the same number of sets, weights and reps. An exercise new to you gets three
  sets of 10 and says "no weight yet". It pays no figure until it has a weight, and the total then ends in "+", the
  planner's own rule that a partly estimated session must not look complete.
- **Changing a set** uses the same rep strip, weight sheet and set types as lifting. A change carries to the sets after it
  that still matched. Time replaces reps for a hold, in steps of five seconds; body-weight exercises show no weight.
  Holding + or − should run on (not drawn).
- **What it pays** is worked out on the phone by the scoring rules as you go, with the skills it pays most: four on
  the iPhone, three on the iPad.
- **On the day, the weight offered is last time's,** and the routine's own weight is used only when there is no last time.
  So a routine never goes stale. Its exercises, order, sets, reps, set types and rest are what it fixes.
- **Swap** opens the same exercise list, already filtered to the main muscle, and keeps the rest time.
- **A Hevy routine** wears Hevy's badge. The first change makes your own version, which takes its place in the list and stops following
  Hevy; a line says so. Nothing is written to Hevy. Delete your version and Hevy's comes back. A
  routine still Hevy's has no Delete, because Hevy would only send it again.
- **Not in the list?** Make your own exercise: a name, the muscles it works (main one first), and whether it is counted
  in kg and reps, reps or time. The main muscle earns in full and the others a third, as for every exercise.
  This needs a server change: today a custom exercise is not scored until it has been reviewed.
- **No routines yet:** three ready-made ones (Push, Pull, Legs) instead of an empty page. Once you have changed,
  moved or planned one, the other two stay until you delete them (Ollie, 29 December 2026).
- **iPad:** the routine stays on the left; the right is the exercise list, or the sets of the exercise you tap.
- **Watch:** nothing new. A routine made here is in the Watch's list the next time it opens. Routines are not edited there.

Version 2: making a routine from a workout you have done, pairing exercises into supersets (one from Hevy keeps its
pairs until you change it, and is done in order), and folders.

## What has to change in existing rules

- **Speech rule.** `DisplayCopyPolicyTests` stops any screen naming a training action. Workout
  screens need an exemption limited to exercise names and set figures. Prices and facts only;
  never an instruction to lift more.
- **Lifting Live Activities** are recorded as intentionally unimplemented because Hevy gives no
  start event. Logging in Ironroad gives one.
- **Decision 25** gains the three wrist taps and the live badge above.

## Order of building

Eighteen slices, in [the programme](../plans/2026-12-27-train-0-programme.md).

Version 2: the Watch counting reps (drawn on one board and unproven), changing a workout after it is saved, carrying a workout from one
device to another, a machine joined straight to the Watch, recording a swim, and the splits of older runs.

## Still open

- Whether the machines at Ollie's gym share their distance.
- The XP bonus for a personal best was agreed in principle in September with no figure chosen, so
  no screen shows one.

## Figures on the boards

Lifting XP was worked out with the scoring rules for an 82 kg player at Chest 55, Triceps 50 and
Shoulders 54; a run pays 6,071 XP a
kilometre in all in the same example, split by the app's own rule: Endurance in full, and a third each
to Conditioning, Calves, Quads and Hamstrings. XP for the swim, the Hevy workout and
the other exercises, rowing and cycling, "Last time 11,571",
paces, heart rates, dates and Kinetics are illustrative.
