# Train in Ironroad: the programme

**What this is.** The order of work for the [design](../specs/2026-12-27-train-in-ironroad-design.md), cut into slices, and
what the slices share, so that no slice has to guess and no two decide differently. Each slice has its own plan beside this
one. Where a slice's plan or the design's older wording differs from this page, this page wins.

**Why it was redone.** On 27 December 2026 Ollie said: "I really feel this is a new version of the app, and we can break it
up into slices and then start planning it, building it all the way through to completion… Let's make sure that we can
one-shot it to the best of our ability while keeping the quality high." The first plan was checked against the code after
the iPad (PRs 442 to 444, 447) and the Watch (PR 451) had merged, and had faults that would have stopped the first slice.
This breakdown was then attacked by four critics and compared with two others drawn up independently.

**Approved to build.** Ollie, 27 December 2026: "Once the plans are done, you can start building, and I pre-approve the plans at that
approval gate… just get started on orchestrating and managing sub-agents to spin off and start building them in parallel." So no
slice stops for approval of its plan. Pictures of screens not yet drawn are sent to Ollie as they are made and the work goes on; a
change Ollie asks for is made when it comes. Widening access, spending money and deleting data still need asking.

## The rules that decided the cut

1. **Each slice ends with something a player can do,** on a released app. Only slice 0 is preparation.
2. **iPhone and iPad together, every time.** They are one app. An iPad window decides its layout by width, so a tab hidden
   "on iPad" appears when the window is narrowed, and the iPad's settled rule is that nothing is hidden because the device is
   an iPad.
3. **Ollie tries each part as it arrives** (27 December 2026, replacing that morning's ruling that testing waits until everything is
   built). "Let's try and deliver a slice at a time so that the user can benefit from incremental test flight upgrades, so they can
   sort of see it and play test it and give feedback, rather than it being waterfall… while there is continued work on delivering
   the other slices." How that works is under "Releases" below. A part that needs a locked phone, a wrist, a road or a machine
   still sits behind a small protocol with a working fallback and keeps a record of what happened, so a fault found on the day
   replaces one adapter, not a screen.
4. **A release is the smallest part a player can use,** often less than a slice. A slice may be several pull requests and several
   releases, in order. No pull request holds a whole programme, and nothing finished waits for something else to be finished.
5. **What cannot be recovered later is kept from the first day:** a run's distance over time, and its route.
6. **Each slice's missing pictures are its first step.** They pass the art checklist and are sent to Ollie before that slice is released,
   without stopping the work. A look Ollie has rejected is never brought back.

7. **The boards are the contract.** Ollie, 27 December 2026: "I want the Train and Ironroad Claude design artefact to be a sort of
   contract where, when a subagent has built whatever slice has been given, it should be compared… so we can make sure that what's
   been built has been aligned to what was agreed." The agreed boards, their pictures and what each must show are kept in
   [`design/contract/train/`](../../../design/contract/train/README.md). Every screen is built from its board and compared with it by
   somebody who did not build it. Where a plan and a board differ, the board wins, unless Ollie has said otherwise since or this
   page records the difference. A difference stays a fault until it is mended or Ollie agrees it.

## Releases

Each row goes to TestFlight as soon as it is ready. The order may change with what Ollie says; the size may not grow.

**New in build 3640 with Server v54, 28 December 2026, 22:01:** the last of row 10, and rows 11, 12a, 12b, 17, 18 and 20
([record](../../operations/2026-12-28-train-v54-release.md)). The next release starts from there.

| Release | From | What Ollie can try |
|---|---|---|
| 1. Today's repairs | 0 | Energy when Apple Health has no sleep; saving a plan after changing several sets |
| 2. A first look at TRAIN | 1b | Open the tab on iPhone and iPad, look through the real routines, press START and shrink the workout. It says that logging comes next |
| 3. Lift | 1c, 1d | A whole workout: log each set, rest, save, get paid, find it in the Log |
| 4. The finish | 2 | The XP pouring in and the levels landing after Save |
| 5. Rest on the road | 3a | The road before dawn, with what the bar needs next |
| 6. Holds and facts | 3b, 3c | A plank timed by the ring; a fact while resting |
| 7. Rest on the Lock Screen | 11a | See rest and log a set without opening the app |
| 8. Lifts in Apple Health | 6, Task 12 | A lift closes the rings |
| 9. A run | 6 | Run outdoors with distance, pace, splits and pausing |
| 10. Records | 4, Tasks 1 to 9 | The rosette, the record pop-up, records at the finish |
| 11. A lift's own page | 4, Task 10 | Its history and records in one place |
| 12. The ghost | 7 | Race last time, a best, any past run or a pace |
| 12a. Medals | [Medals](2026-12-28-train-medals.md), part C | Gold, silver and bronze in the Log and History, and the climb when one is won |
| 12b. Medals on the road | The same, part D | Take them along as extra ghosts |
| 13. Swap, add and the drawn bar | 5, Tasks 5 to 10 | Change the workout while it runs |
| 14. Every workout counts | 5, Tasks 2 to 4 and 11 | Choose which apps' workouts pay |
| 15. Lift from the Watch | 8 | A whole workout with the iPhone at home |
| 16. Your own routines | 9 | Make, change and delete them |
| 17. A run on the Lock Screen | 11b | Distance, pace and the gap, locked |
| 18. Your own exercise | 10 | Make one that pays the right muscles |
| 19. Watch beside iPhone | 12 | Heart rate on the iPhone, a tap when rest ends |
| 20. Run from the Watch | 13 | The ghost on the wrist |
| 21. The river | 14a, 14b | Row it on any machine, typing the distance at the end |
| 22. Join a rower | 14c | One tap, and the boat follows the machine |
| 23. Join a treadmill | 15a, 15b | The same on a treadmill, and the iPad's race |
| 24. The bicycle | 15c | A gym bike, and a ride outdoors |
| 25. The inked map | 16 | The route drawn as you go |
| 26. Version 1.0 | 17 | What is still untried, then all of it |

**How each one goes.**

1. **Master can always be released.** What is merged is either usable or cannot be reached: its server part is off, or START, the tile
   or the button that leads to it is not there yet. An unfinished part says plainly what comes next, and never takes a workout it cannot keep.
2. **It opens to Ollie first.** Every part is switched on for the owner in the release that carries it (`parts`), and to others later as
   "Laid in slice 1", 9, says. A part with a bad fault is switched off on the server the same hour, without a new app.
3. **Ollie gets a short note with it:** what is new, two or three things to try, which of them need a gym, a road or a locked phone, and what is
   known to be missing. The lines come from that slice's hands-on list. TestFlight's own "Send Beta Feedback" with a screenshot, or a
   message here, are both read.
4. **Nothing waits for the answer.** The next part is already being built.
5. **What Ollie finds comes before anything new.** A lost workout, a wrong payment or a crash is mended and released the same day. A smaller
   fault goes with the next release, and a mend never waits longer for one than a day. A change of taste alters the board and the contract first,
   then the screen, so the two never part.
6. **A release is made from its own clean checkout of master** and builders carry on meanwhile. On a busy Mac use `IRONROAD_SLOW_MAC`.
7. **Every release keeps all the gates** (the contract verdicts no longer stand in front of one: Ollie, 28 December 2026, `docs/product/2026-12-28-owner-answers-train.md`): the tests, the rehearsal on a copy of the live data, the way
   back and the live checks. The check is one short one: item 4 below.

## The slices

| # | Slice | After it, a player can | Needs |
|---|---|---|---|
| 0 | [Clear the road](2026-12-27-train-00-clear-the-road.md) | See two small faults gone. Behind it: whole workouts run against the practice server, and releases have a working route | nothing |
| 1 | [Log a lift](2026-12-27-train-01-log-a-lift.md) | Do a whole lifting workout in Ironroad, on iPhone or iPad | 0 |
| 2 | [The finish](2026-12-27-train-02-the-finish.md) | Watch the XP pour in and the levels land after Save | 1 |
| 3 | [Rest and holds](2026-12-27-train-03-rest-and-holds.md) | Rest on the road before dawn with the bar for the next set beside them; time a plank with the ring | 1 |
| 4 | [Records](2026-12-27-train-04-records.md) | See the rosette move, the record pop-up, and four kinds of record | 2, 3 |
| 5 | [Any exercise](2026-12-27-train-05-any-exercise.md) | Swap, add an exercise, load the drawn bar, and choose which workouts count | 4 |
| 6 | [Record a run](2026-12-27-train-06-record-a-run.md) | Run with Ironroad on iPhone: numbers, splits, pausing, saved to Apple Health and paid | 2 |
| 7 | [Race the ghost](2026-12-27-train-07-race-the-ghost.md) | Run the road against last time, a best, any past run or a set pace | 6 |
| 8 | [Lift from the Watch](2026-12-27-train-08-lift-from-the-watch.md) | Do a whole lifting workout with the iPhone at home | 5 |
| 9 | [Your own routines](2026-12-27-train-09-your-own-routines.md) | Make, change and delete routines, and start from three | 5 |
| 10 | [Your own exercise](2026-12-27-train-10-your-own-exercise.md) | Make an exercise that pays the right muscles | 9 |
| 11 | [The locked phone](2026-12-27-train-11-the-locked-phone.md) | See rest and log a set from the Lock Screen, and feel rest end there (11a); follow a run there (11b) | 11a: 3. 11b: 4, 7 |
| 12 | [Watch beside iPhone](2026-12-27-train-12-watch-beside-iphone.md) | See heart rate and zones on the iPhone, and feel rest end on the wrist | 6, 8, 11b |
| 13 | [Run from the Watch](2026-12-27-train-13-run-from-the-watch.md) | Race the ghost on the wrist | 7, 8 |
| 14 | [Row a boat](2026-12-27-train-14-row-a-boat.md) | Join a Concept2 rower and row the river against the ghost | 7, 12, 13 |
| 15 | [Treadmill and bicycle](2026-12-27-train-15-treadmill-and-bicycle.md) | Join a treadmill or a bike, and ride against the ghost | 14 |
| 16 | [The inked map](2026-12-27-train-16-the-inked-map.md) | See the route as a drawn map, for runs, rows and rides | 7, 15 |
| 17 | [Tried, mended, 1.0](2026-12-27-train-17-tried-and-mended.md) | Trust all of it | all |

**Every part that can stand alone is built at once** (changed 28 December 2026, after Ollie: "I'm not happy with the progress, at the speed of
progress"). Ten builders started that afternoon, each with its own branch; this replaces "never more than two builders of the app at once" and
the pairs below, which now only say where two branches will meet. Only builds take turns, on the M5 Mac mini and on the M4, which Ollie offered
the same day. The order of the releases is whichever part is ready first, one at a time. They carry on while a release goes out.
Lifting: 1, 2, 3, 4, 5, 9, 10. Moving: 6, 7, 14, 15, 16. Watch and Lock Screen: 11a, 8, 11b, 12, 13. **11a comes straight after 3**, because Ollie wants the end of rest to
come through that panel.

Pairs that may run together, and how far. 3 with 6's server and Core work (Tasks 3 to 5, 7, 8 and 13): 6's changes to the draft, the store
and the host wait until 3b has merged. 4 with 7. 9's server beside 8: 8's first pull request (the route and the sender) merges before 9
starts on the store or the router, and after that 8 stays in `Apps/watchOS`. 10 with 11b. 13 with 14a only: 14b and 14c start once 13 has
merged. 11a runs alone but for 4's record rules in Core. 16 with nothing. 2 runs alone, because it rewrites how a result opens.
4 and 5 never overlap: both change the set row and what an exercise's figures carry.

**Ollie's acceptance rule for machines** ("just remember to include this in the plans when we start building it as an acceptance
criterion: that we can connect with these workout machines"): slices 14 and 15 are released so they can be tried, but their
roadmap entries say "waiting for the machines" and are not called done until the four checks pass on real ones, at whichever visit
comes first:
joined with one tap; the figure follows the machine's own distance to the finish; a dropped link comes back without losing the
workout; the saved distance matches the machine's screen.

**Friends.** 1.0 is Ollie's until sign-in is switched on. A friend without Hevy then needs lifts scored for each player with no
Hevy key, their body weight, and a records history that starts empty. That is its own small piece after sign-in
(`sh-train-friends`), not `pl-hevy-per-user`, which needs Hevy Pro.

## Answered by Ollie, 27 December 2026

Ollie wrote these on [the page of questions](https://claude.ai/artifact/PU6LN9o7CpvLM1jSjBL5Ro). They are settled.

| Question | Answer | Where it is built |
|---|---|---|
| A lift done for the first time | "A": each set ticks and flashes, marked as a first time, and one sum arrives when the exercise is done (its last planned set, or another exercise opened) | 1c; the Watch in 8 |
| Rest ends and the phone is locked | "A - preferably via the live activity that will be on" | An ordinary alert in 1c, cancelled if they are already back. From 11a the Lock Screen panel gives the alert whenever the app is able to, and the ordinary one only when it is not. Never both |
| Save workouts to Apple Health, and keep a run's distance every ten seconds on Ironroad's server | "A": yes to both. No location or heart rate goes to the server. This widens decision 16 | 6 |
| What gives way to TRAIN on the Watch | "I never said there should be a constraint on just 9, so just add one more hexagon to the list, right? Put TRAIN in the centre." Nothing gives way: ten cells | 8 |
| Which gym | "David Lloyd's in Bristol, and you can do some research online to see what machines they use" | [What was found](../../research/2026-12-27-david-lloyd-bristol-machines.md); 14, 15 |
| Should a stretch pay a skill of its own | "A": yes, Flexibility, as its own later slice with the guided list. The Stretch tile stays off TRAIN until then | `sh-train-stretches`: [plan](2026-12-28-train-stretches.md) |
| An Admin key for the M5 Mac mini | "yes", and made the same day | Done. That Mac now signs a store build; its first upload is still to come. It is no longer part of slice 0 |

**The tenth hexagon.** TRAIN takes the centre and HOME the lower left, as drawn. EQUIPMENT moves down one place to the new cell, below HOME and
beside ENERGY. Every other cell stays put, at the same size and in the same stone. `WatchHoneycombMetrics.Position` gains `secondaryBottomLeading` at
one cell left and two rows down; the canvas already reaches that far, and the shared edges go from 16 to 18.

## Answered by Ollie, 28 December 2026

Ollie wrote these on [the page of four questions](https://claude.ai/artifact/RNXY5Yw94aiLnSzPkLuR5S).

| Question | Answer | What follows |
|---|---|---|
| Keep the small muscle marks on the XP line while lifting? | "A": as it is now | Nothing changes. Do not remove them |
| Show exercises you have finished? | "B": still listed | On iPhone a finished exercise stays at the bottom of the list, in green, with its XP and a tick; a tap opens it to fix a weight or add a set. Board `design/canvas/train/DoneListed.dc.html`. Card `sh-train-finished-list`, by whoever holds the lift screen |
| Should slice 12 be built next? | "All of it in parallel." | The slices that are left are built side by side, one builder for each piece that stands alone. What needs another slice still waits for it, and the build and test limits stand |
| Do these run maps look like maps somebody drew? (asked again at about 20:46, with `design/concepts/train/map-proof/sheet.png`) | "Yes" | Slice 16 is built, starting that night. This settles the look, not how the red mountains scale |
| How do the red mountains scale? (asked by Ollie, in answer to the same question the first time) | Open. "So those red mountains are when there are level-ups in that specific run. How does this scale and generalise? What if there are no levels to be had? What if the user would level up 5 times, or 15 times, or 25 times? How does it scale?" | Only the choice of mountains, their size and their names waits: slice 16's plan has the question and what is proposed |

## Decided by Claude, told once

| Question | Decision, and why |
|---|---|
| Version number | The release's own, since 29 December 2026: "One version number" in `CLAUDE.md`. There is no 1.0; "1.0" in these plans means Train finished |
| How a lift reaches scoring | Stored as an Ironroad workout and scored by the path Hevy lifts use. Never written to Hevy |
| How a run reaches scoring | Saved to Apple Health, then sent through today's `POST /activities/health` with that workout's own ID, so the copy any device finds later answers `duplicate`. Never through the lifting path; no third source. If Health is refused it is sent under an ID the app makes |
| The same lift in two places | Lifts that share half the shorter one's time are one workout, whichever app or device recorded them. The second Save is asked "KEEP ONE" or "Keep both". Hevy's later copy of a lift logged here is kept but not paid. It is a copy only when what was logged here in that time holds at least half as many sets, so a set tried in Ironroad never costs a whole workout logged in Hevy (the lead's decision, 27 December 2026) |
| The same run in two places | New server work in slice 6: two Apple Health runs that share 95 per cent of their time under different IDs ask today's "Same activity?" question before the second is paid. Today that question compares Hevy with Health only, so both would pay |
| A lift deleted here that Hevy also has | Deleted means deleted |
| Changing a workout after Save | Version 2 |
| Live figures | An XP figure during a workout falls when what the workout pays falls (28 December 2026, `docs/product/2026-12-28-no-soft-landings.md`; until then it held). A lift can lower its earlier sets, and a run pays less as it slows |
| Preview against result | Scoring figures are read at START, for every exercise as it joins, and again at Finish. A preview says "XP waiting"; only the server's result is celebrated |
| Which skill a run shows | The one its planned finish time will pay. With no distance and no ghost, Conditioning until 10:00, then Endurance |
| Menus | The app's own panels, never system sheets: a guard test forbids new ones |
| Two levels at once in one skill | The bar runs through both, then one banner names the last, as today |
| Runs and rows inside a lifting workout | The distance and START NOW, as drawn on the Sprints board. Pressing it on a run or a walk opens the moving road, with the clock, the distance and DONE under it. A chevron shrinks the road to the clock in the set's card, and the card's road button opens it again. DONE logs the time. The distance and the time can be tapped and typed. Nothing measures the distance here, so there is no ghost and no figure is taken from the road. A row opens the river the same way. Asked for by Ollie on 28 December 2026 ("open the road from routines"); until then the clock ran in the card alone |
| Activities that can be started | Run and walk in 6; row in 14; bike in 15, indoors and out. Stairs and swims still arrive from Apple Health |
| One workout on two devices | Each device keeps its own. "Carry on here" is version 2 |
| Who saves when Watch and iPhone are both there | Only the device it was started on. The helper throws its own Health session away, or Health would hold two |
| Heart rate on iPad | Shown wherever the boards draw it, whenever there is a reading: a strap or earphones joined to the iPad, the gym machine's own reading, or the Watch's reading passed on by the player's iPhone nearby (slice 12, never through the server). Apple gives a Watch workout to an iPhone only, so with none of the three the plain figures show |
| The iPad's run | The same screens in its own layout. In 6 and 7 it has no live distance, so its ghost, gap and chart arrive with the treadmill in 15 and its map in 16. It is not called matched before then |
| Machine rows and rides on the Watch | As drawn on the four Watch boards. The iPhone holds the machine and passes distance, gap, pace and stroke over the link slice 12 lays (14 the row, 15 the ride). With the machine on an iPad the Watch shows heart rate and time. A Watch joined to a machine by itself is version 2 |
| A run with no live distance (indoors, location refused, an iPad) | The same on iPhone and iPad: the road moves at the set pace, else at 6:00 a kilometre (10:42 walking), with no ghost, badge, chart or metres. The two-part switch stays. The distance is typed at the finish |
| A walk's figure | The runner's, with the stride driven by the walk's own metres, as the design says. A walking figure of its own is later art work |
| What a timed workout does after Save | The same pour as a lift: one skill at a time, with one banner for each skill that rose. The row, ride and iPad boards, drawn earlier, fill all the bars at once; the run's finish was drawn later and stands for all |
| The weight offered | Last time's set of the same sort: nth warm-up to nth warm-up, nth other set to nth other set, or the last of that sort. Else the routine's, else empty. One function for START and the TRAIN card |
| Set type, Remove set and Undo on the Watch | A tap on the set's block opens a small page with Warm-up, Normal, Failure, Drop set and Remove set. Going back to a logged set shows Undo in place of the tick |
| Any past run as the ghost, on the Watch | Version 2: pick it on the iPhone. The Watch offers Your usual, last time, the best and a pace |
| Past runs as ghosts | A run recorded here races as it was run. An older one moves at its average pace, and says so |
| Heart zones | Ironroad's own five, one shared function. Time below zone 1, and time before the first reading, counts in zone 1. Time without a reading later stays in the last zone. So the five always add up to the clock |
| Concept2 rower | Concept2's own format first, the common standard second; other machines the common standard |
| Exercises with no picture (125 of 464) | The plain icon. Drawing the commonest is separate art work |
| Moving figures and scenes | The approved concept art, cleaned to the art checklist, ships. Painted replacements are later art work. Each plan lists its pieces |
| Minimum iOS | Stays 18. Recording a run appears on iOS 26 and later |
| Personal-best XP bonus | Ollie wants it. It waits for a figure in `pr-personal-record-bonus`, once slice 4 can find records |

## Where a plan had moved away from a board

Found on 27 December 2026 by comparing every plan with every board. The board wins, so these hold whatever a plan says.

| Where | What is built |
|---|---|
| The rosette on the rep strip (4) | About 30 points, hanging over the cell's top edge, with room left above the strip |
| The level banner after Save (2) | It drops the moment the bar reaches the top, stays 2 seconds, and the pour stands still until it goes, then carries on from the same place |
| The words along the foot while resting (3) | In 8 seconds after rest starts, sliding for 0.9 seconds; still; gone 22 seconds before the end. None in a rest under 45 seconds |
| Sprints inside a lift (1) | Each finished sprint shows its own XP, priced by the rule the server uses. "XP waiting" only when it cannot be known |
| Dumbbells (1, 5, 8, 9) | Step by 2 kg on every device; everything else by 2.5 |
| The shrunk workout's bar on iPhone (1) | 50 points high |
| Changing the ghost while paused (7, 13, 14, 15) | The ghost and its badge slide to their new place at each press, in about half a second. On the Watch the ghost slides and the badge stays away until RESUME, as drawn. RESUME keeps the choice; going back to the first one puts it where it has got to by then. From 5:38 the first press goes to 5:35, then in fives |
| A pause in a race (6, 7, 13, 14, 15, medals) | Ollie, 28 December 2026: the race clock never stops. Your ghost runs on while you are paused, a ghost stands where its own run was paused, and ghosts, "Your best" and medals go by the whole time from START to the end. The time, pace, splits and XP shown for a run still leave pauses out |
| "Just ahead" (7) | Joins at 9 metres like every other change. Slower and Faster stay: a press turns it into a set pace from the player's present one |
| "You're in front" (7) | At the crossing, for as long as the board holds it. It can come again only after falling 3 metres behind |
| The best offered as a ghost (7) | Changed on 28 December 2026 with [medals](2026-12-28-train-medals.md): a usual race distance counts within 5 per cent, any other run belongs to its nearest half kilometre, and the best is the quickest at the distance set, so 6 km offers "Your best 6 km". With none there, the nearest distance, by its true name. No rosette in History: medals follow |
| A single timed hold (3) | "Stop" stands where the board says "Skip", and logs the seconds held. Skip belongs to the guided list after 1.0 |
| TRAIN with no routine at all (1, 5) | The empty workout comes in 5 with "Add exercise". Until then only "Your routines show here" |
| A set on the Watch, undone (8) | The last logged set of the exercise, again and again until the one wanted. Earlier sets show their figures |
| A weight typed on a routine's own page (9) | Offered until that exercise is next done, then last time's weight as always |
| A run's finish (6) | Four figures: distance, time, pace, last time. Three with no history |
| Last time, on every timed finish (6, 14, 15) | In metres. The row and ride boards said seconds and are corrected |
| Rowing splits (14, 16) | Every 1,000 metres |
| Titles (14, 15) | "Rowing machine" and "Stationary bike", as drawn, under the looser level of the copy rule |
| What a ride pays | Endurance (Conditioning when short), Quads and Glutes. The boards drew Calves and are corrected |
| The Watch's list of exercises (8) | Built. A card opens that exercise; turning past the last reaches the actions |
| The Watch's crown on a set (8) | Starts on the reps; a tap moves it to the weight |
| The Watch at a record (8) | The full screen as drawn, about 3 seconds, then rest. The medal Ollie rejected was the iPhone's |
| Rest on the Watch (8) | No buttons |
| Making a routine (9) | Tapping a ticked exercise takes it out again, with Undo. A starter can be deleted. A changed Hevy routine says "Your own version now. The one in Hevy stays as it was." |
| Every workout counts (5) | The board's headings and four workouts; a source switched off dims its past workouts and never removes them |
| The ghost on the map (16) | The mark in the board's own file |

True limits, told to Ollie: the Lock Screen panel is at most 160 points high and only the system's own bar can move there; an iPad run on a treadmill has
no route, so its finish shows the place picture and never an invented map.

## Laid in slice 1, not changed later

1. `LoggedWorkoutSubmission`, `schemaVersion` 1: optional `routineID`; any string `templateID`, `own-` included; sets with kind,
   weight, reps, seconds and metres. The server keeps the body as sent, and stores the routine and clamped times as columns.
2. The draft on disk is an envelope: `schemaVersion`, `kind` (`lift` now, `run` later), device ID, revision, `updatedAt`, body. An
   unknown kind or newer version is left alone, never treated as damage. Later fields are optional.
3. Exercise blocks and set rows have their own IDs. A template ID is never identity. Rest keeps its start and its end.
4. Scoring figures come in two parts: the player's (version, totals, body mass, multipliers, instant) and one record per exercise
   (shares, rolling best, modifiers, load kind, equipment, last sets, rest, and record marks that stay empty until slice 4).
5. `GET /train/figures` gives those records for a list of exercise IDs, and the player's figures alone when no ID is given, while `lift` or
   `run` is on. START embeds the same records; Finish asks for the
   workout's own. It is a GET, so a Watch's read key can use it.
6. The live scorer returns XP by skill, and for each set either a number or "waiting".
7. Exercise templates are looked up for a player, with one place that answers `own-` IDs, empty for now. Routines are read through
   one function that slice 9 extends.
8. The Log's source badge is an optional field sent by the server, not worked out from an ID.
9. `GET /train` carries `parts` (`lift`, `run`, `watch`, `lockScreen`, `watchRun`, `machines`), each switched on the server and given to the owner only
   until slice 17 passes. TRAIN shows when any part is on. A fault found in the gym is then turned off without a new app. After slice 17
   everything opens to others except `lift` and `watch`, which waited for `sh-train-friends` and are open since 28 December 2026.
10. One workout host, in the view tree and never a system cover, whose frame comes from `ShellLayout`: whole screen on iPhone, the framed
    page on iPad, the whole window for rest and runs. One function for the tabs shown now. One policy for what may appear over a workout.
11. The result inbox gains a quiet way to open one result. A result already shown elsewhere is claimed by its workout's ID, in slice 2.
12. A strict JSON reader that allows a key to repeat between items of a list. Today's refuses it anywhere.
13. `LiftEntryKind`, because `LiftLoadKind` already means something else.

Not slice 1: the distance track and its table, the route, and the race-distance protocol belong to slice 6.

## What every slice shares

**Folders.** Payloads and rules with no screen in `Sources/IronroadCore/Train/`, tested by the package tests. The live workout, its
store and files in `Apps/Shared/Train/`, because the Watch cannot see `Apps/iOS`. The client is a file there that extends
`SkillsAPIClient`; it is not in the Watch complication, which compiles `SkillsAPIClient.swift` but not that folder. Screens in
`Apps/iOS/Train/`, the iPad's arrangement in `Apps/iOS/Pad/PadTrain*.swift`, the Watch's in `Apps/watchOS/Train/`.

**One live workout, outside the page state,** so that an account change, a turned iPad or a lost tab cannot drop it. It loads,
changes and saves with no screen, because the Lock Screen button and the Watch need that. Every set, and a run's track every ten
seconds, is on disk before any call to Apple or the server.

**Nothing optional stops a workout.** Health refused, a dead session, a lost machine or no signal never blocks logging or Save.

**Views take a measured width,** never ask which device they are on, and survive 375 by 667.

**One recorder and one distance source.** Slice 6 lays the `WorkoutRecorder`, `RaceDistanceSource` and `HeartRateSource` protocols, each with a
scripted version for tests. GPS, the Watch and a machine are adapters.

**The trial record.** From slice 6, a small capped file of timed lines (session state, app asleep or awake, age of the last reading,
link dropped, save result; no heart rate and no location), with one "Send trial record" button in Settings.

**No accessibility work, no Reduce Motion variants, no exercise named in code.**

**Numbers, in the order the slices are built.** Player routes: 98 after 6 (28 December 2026), then 101 after 5, 104 after 9, 106 after 10.
Migrations: v95 logged workout (1), v97 activity track (6), then the next free number at merge: workout sources (5), own routine (9), own exercise (10). Writes
open to a Watch key: 15 today, 16 after 8, 17 after 13. If the order changes, the numbers follow it.

**The trial record leaves the Watch too.** The Watch sends its file to the iPhone when a workout ends and when the app opens; "Send trial
record" shares both. The first line of each names the build, the device, its system and the kind of workout.

## Files with one owner at a time

`PhoneRootScreen.swift`, `PhoneOutcomeInbox.swift`, `PhoneShellOverlay.swift`, `ShellDestination.swift`, `ShellLayout.swift`,
`DisplayCopyPolicy.swift`, `SkillsAPIClient.swift`, `WebhookRouter.swift`, `ServerComposition.swift`, `Database.swift`,
`AccountTableManifest.swift`, `XPForecastService.swift`, `XPForecastPayloads.swift`, `HealthWorkoutMapping.swift`, `IronroadWatchApp.swift`,
`WatchWorkoutHub.swift`, `WatchWorkoutDashboard.swift`, `WorkoutLogCopy.swift`, `TrainPlace.swift`, `JourneyScene.swift`, `WatchActions.swift`, both privacy files, `HeartRateQueryScanTests.swift`, `project.yml`,
`releases.json`, the pinned route counts, the practice tools (`practice_world.py`, `check_train.py`, `PracticeServer.swift`), and the shared Train files: the live workout, its store, its scorer, its payloads, its server
service, the workout screen, the set table and the rep strip. The Xcode project and generated files are rebuilt after joining, never
merged by hand. A migration takes its number when it merges; v95 is free today.

## Done, for every slice

1. One node for each pull request, because a merged node cannot be claimed again. Claimed, on its own branch and worktree, with a draft pull
   request at the first commit. The plan is read again against that day's code first.
2. Missing pictures drawn, passed by the art checklist, and sent to Ollie.
3. Each rule had a test that failed first. A migration has passed on Linux.
4. **One short check, about 15 minutes, by whoever built it.** The fast tests once, then one real workout played through on the practice
   server on an iPhone 17 Pro, on the build that is released. The iPad or the Watch is opened where its screens changed. A passed test is
   not run again because of a join or a small edit elsewhere. Builds, tests and waiting stay under 30 minutes a day on a branch.
5. **One comparison with the boards.** The builder photographs the new screens once with `--ironroad-train-state <name>` and mends what they
   see. The lead, who built none of it, looks at the pairs once and records the verdicts. Screens the slice did not touch are left alone.
   A difference that spoils nothing is listed for Ollie and goes in the next release.
6. **No chain of checkers.** The lead reads the change once while the release is prepared. Every screen test on every device runs at most
   once a day in the background; no piece waits for it, and what it finds goes in the next release. Where a slice's plan still asks for
   more than items 4 to 6, these win (28 December 2026: the lifting and Save pieces each spent about six of seven and a half hours
   waiting).
7. Merged, released, checked on the live server, roadmap moved, workspace cleared. A part no real device has tried says so on the roadmap.
8. The next piece is started while this one is checked and released.
9. The note to Ollie sent, with what only a real device can show. Whatever is still untried stays on the list in slice 17's plan.

Items 4 to 9 hold for each release, not only for the last one of a slice.
