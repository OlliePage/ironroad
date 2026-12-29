# Train in Ironroad: the boards are the contract

Ollie, 27 December 2026: "I want the Train and Ironroad Claude design artefact to be a sort of contract where, when a subagent has
built whatever slice has been given, it should be compared… so we can make sure that what's been built has been aligned to what was
agreed."

The [canvas](https://claude.ai/artifact/SVHzxQ8PJ5HyLCqJKuoeh9) is where the design is agreed. This folder pins it, so that builders
and checkers work from the same thing.

| Here | What it is |
|---|---|
| `contract.json` | Every agreed screen and moment, the slice that builds it, and what must be there |
| `boards/` | A picture of each, at the size of the real screen |
| `source/` | The board's own file, byte for byte as on the canvas. Take sizes, colours, words and timings from it |
| `built/`, `verdicts/` | The accepted photo of the real app, and who compared it, when and on which commit |

## Who does what

**The builder** opens each board before writing its screen, and builds the app's own screen to it. A screen is photographed by
opening the DEBUG app with `--ironroad-train-state <name>`: the real screen, fed the board's figures, never a copy made for the
photo. The builder photographs, compares, and mends until they see no difference. They never record a verdict.

**The checker** is a fresh agent who built none of it. It gets the pairs, the list and the running app, and is not told what the
builder thinks. It answers every line `match` or `differs`, looking at the picture for what can be seen and using the app for what
moves or is pressed. A film is judged at the moments the line names. Live data must work too: the slice's own screen test on the
practice server is separate and still has to pass.

**The lead** looks at every pair as well, then runs the gate.

**Ollie** decides changes. If something cannot or should not be built as drawn, that line stays `differs` until Ollie has said so;
then it is `agreed`, with Ollie's words beside it. Nobody else can agree a change.

## The commands

```
T=tools/design/train_contract.py
python3 $T capture --udid <simulator> --device iphone --slice 1 --out <photos>
python3 $T pair    --photos <photos> --slice 1 --out <pairs>      # board, photo, difference
python3 $T record  --slice 1 --state Main --photo <photos>/Main.png --results main.json --checked-by <agent> --built-by <agent> --commit <sha>
python3 $T gate    --slice 1 --photos <photos>
```

The devices are `iphone` (17 Pro), `ipad` (11-inch, on its side), `ipad-upright` (the same, turned first), `ipad-mini` (a mini, upright) and `watch`.
`ipad-window` is an iPad's window made narrow, which `simctl` cannot do: `RestRoadScreenTests` writes that photo when it is run with `TEST_RUNNER_TRAIN_PHOTOS=<folder>`.
`simctl` cannot turn an iPad. Boot it, then run `IronroadTrainTests/testTurnAnIPadOnItsSide` with `TEST_RUNNER_IRONROAD_TURN=1` first: it leaves it on its side.

`gate --slice N` covers the screens of slice N and of every slice the roadmap already calls built, on every device. A screen that has moved since it was accepted needs a new
verdict, so a later slice cannot spoil an earlier one unnoticed. `check` refuses a slice the roadmap calls built when any of its
screens has no passing verdict: that is the list of what is still to compare. `tools/scripts/test.sh` runs `whole`, which refuses a
contract that is itself broken and only counts the screens that wait. Until 28 December 2026 it ran `check`, and 166 screens not yet
compared stopped a release. Asked "Can releases go out before every built screen has been compared with its drawing?", Ollie
answered "Yes, release now": comparing goes on beside a release, and faults are fixed in the next one.

`gate` with `--photos` looks square by square, so a missing tick is noticed. That only works if a `--ironroad-train-state` screen is
still: its clocks stand at the board's figures and anything moving is held at the board's moment. Motion is judged in the running app.
`capture` takes a simulator's own ID and puts its status bar back. It takes the app off and puts it on again before each photo, so
what one screen kept cannot show in the next: use a simulator whose Ironroad nobody wants to keep. `--only Main Save` photographs just those. A line can only be answered once its slice is due.

The last pull request of a slice carries its verdicts and runs the gate; the earlier ones ship switched off.

## When the design changes

The canvas changes first, then this folder: the new source, its picture, its pin and its list. Everything already accepted against
the old board has to be compared again. `live` compares the pins with the canvas; a session runs it before each slice, because no
script can read the canvas by itself. A screen that was never drawn is drawn on the canvas first and joins the contract like the rest.

`DoneListed` (slice 19) comes from another canvas, https://claude.ai/artifact/RNXY5Yw94aiLnSzPkLuR5S , so `live` calls it gone from ours.
Its picture was drawn from the board's file with the app's own art. The answer behind it (Ollie, 28 December 2026, "B": finished exercises
are still listed) is newer than two lines slice 1 was judged by, which say they are not: `last-exercise` of `SetsCable` and `comes-next`
of `SetsDumbbell`. Whoever compares those two screens next answers both lines with it.

`radio` of `MachineList` was changed on 29 December 2026. It had Bluetooth left alone until the list was opened. Asked "Should Train look for a
machine by itself when you open its page?", Ollie said "yes". The row on the page then says what is near, which no board shows: `PhotoMachineNear`
opens it in the app. `page-behind` still holds, because the row has its old words while the list is open over it. `calls` and `start-asks`
were added the same day, after Ollie had seen that row. First: "It should be more sort of eye-catching as a call to action", so it has larger gold words and a
gold edge. Then: "Shouldn't it just be that you press start? And then it asks you if you want to join a machine or start without the machine", so START
asks when one is near. Asked whether the row should stay as well, for joining early and choosing whom to race, Ollie said "both". No board shows either:
`PhotoMachineNear`, `PhotoMachineFar`, `PhotoPadMachineNear`, `PhotoStartAsks`, `PhotoStartAsksWhich` and `PhotoPadStartAsks` open them in the app.

A treadmill run is measured by the iPhone's step counter since the same day, with no machine joined. Ollie asked whether the iPhone could do it "if you have it
in your pocket. Or on your wrist or on your arm as people do. Basically using the built-in step counter and accelerometer", and to the offer to build it said
"both". `run-with` of `MachineJoined` has the runs to race there from the first on an iPhone; the boards, which a simulator draws, keep the picture. The finish
then has `RunDoneAsk`'s field with what the steps came to already in it, beside "By your steps. Is it right?", because the treadmill's own screen knows better:
`PhotoStepsDone`. On an iPad, on a gym bike and on a rowing machine nothing changes.

With no distance Save is dim and there is no XP until the player has said how far, as `needs-one` of `RunDoneAsk`, `RowDoneAsk` and `WatchRunDoneAsk` says (Ollie,
28 December 2026: "Ask for a distance first"). A ride on a gym bike alone is saved either way, as `neither-needed` of `RideDoneAsk` says (Ollie, later that day: "Save
either way"), because its distance earns nothing. So `typed-if-no-machine` of `PadRideDone`, which has the distance asked for before it can be saved, is out of date:
the page asks, what is typed still shows in the figures, and Save does not wait. The line of the same name on `PadRowDone` stands.

The three of slice 20 were made from the boards' own files on 28 December 2026 and are not on the canvas yet either: `WatchChange` and
`WatchRemoved` from `WatchSet`, and `SetRemoved` from `SetsFirst` with the strip of `OwnUndo`.

The six of a won pet (slice `pets`: `PetUp`, `PetDone`, `PadPetDone`, `PetBanner`, `PetResult` and `WatchPet`) were drawn on 28 December 2026
from the app's own art and sizes and are not on the canvas yet. `PetBanner`, `PetResult` and `WatchPet` are the ordinary banner and result, outside
TRAIN. `--ironroad-train-state` opens them too, on the real screens.

The two of slice 23 (`MedalWatch`, `MedalWatchWon`) are on the canvas and move, so their pictures are one moment of them, drawn from the
board's file with the app's own art: 4.30 km into the run, where gold is on the road, and the medal's page as its light has gone.
The three of slice 21 (`PadDoneListed`, `PadDoneListedTall`, `PadDoneListedNarrow`) were made that day from `PadSetsAllDone`, `PadTrainPortrait`
and `PadTrainNarrow` with the figures of `PadSetsDumbbell`, and are not on the canvas yet. They are newer than every older iPad board that shows a
finished exercise in brown (`PadSetsDumbbell`, `PadSetsCable`, `PadSetsAllDone` and others): there the finished rows are now green with a tick, as here.

`WatchSetResting` (a set looked at while the rest runs on, slice 8) was made the same day from `WatchSet`'s own file and is not on the canvas yet.
The two dots of the rest's page are in its words, because the picture of `WatchRest` is older than they are.

The three of slice 22 (`MedalRow`, `MedalPad`, `MedalMap`) are on the canvas. Their pictures were drawn from the boards' own files with the app's
art. The pictures the canvas has for the map could not be read, so the country under `MedalMap` and in the square of `MedalPad` is pieced together
from the pictures of `RunMap`, `RowMap`, `PadRun` and `PadRunDone` here and `design/concepts/train/09c-medals-watch-and-ipad.png`. Judge the medals,
the words and the places by them, and the drawing of the map by `RunMap`.

The eight rest screens and the twelve of a hold drawn on 28 December 2026 (AD-050 and AD-052 in the decision log), and the
twenty of a run drawn that day for slice 6, the six of slice 4 (a lift's page, the finish with several records, the iPad's record
in reach), three of the medals (`MedalPage`, `PadMedalGold`, `PadMedalDone`), the nine of a player's own exercise for slice 10, the Watch's two lists of exercises for slice 8 (`WatchSwap`, `WatchAdd`) and the four of a run and a row inside a routine (`SetsRoad`, `SetsRiver` and the iPad's two) and the three of a row that nothing measures (`RowClock`, `RowDoneAsk` and `PadRowClock`) and the three of a ride (`RidePick`, `RideClock` and `RideDoneAsk`) and the six of joining a machine (`MachineList`, `MachineNone`, `MachineJoined`, `MachineWho`, `PadMachineList` and `PadMachineWho`) and the three of the switch in Settings for slice 12 (`SettingsHeartOff`, `SettingsHeartOn` and `SettingsHeartRefused`) and the eight of a guided stretch for slice 24 (`StretchList`, `StretchReady`, `StretchSides`, `StretchHold`, `StretchPaused`, `StretchDone`, `PadStretchReady` and `PadStretch`), are not on the canvas yet, so `live` calls them gone from it. Once they are there, take each one's file from the canvas and pin it again.

## The playable boards, and the Kinetics

Three boards of the canvas are played and not looked at. Their moments are screens here:

| Board | Its moments | The motion between them is asked by |
|---|---|---|
| `RestRoad` | `RestRoadStart`, `RestRoadMid`, `RestRoadEnd`, `RestDumb`, `RestCable`, `RestSprint`; its sets are `SetsDumbbell`, `SetsCable`, `SetsSprint` | `opens-itself`, `strip-comes-later`, `dawn-moves`, `strip-moves-once`, `back-to-table`, `strip-gone`, `stays-until-logged` |
| `PadRest` | `PadRestStart`, `PadRestMid`, `PadRestEnd`, `PadRestReady`; its sets are `PadSetsDumbbell`, `PadSetsCable`, `PadSetsSprint` | `sunrise-tells-time`, `ticker-strip`, `tap-shows-sets`, `ready-then-sets`, `strip-then-gone` |
| `RunDone` | `RunDoneRun`, `RunDoneWalk`, `RunDoneRow`, `RunSavedRun`, `RunSavedWalk`, `RunSavedRow` | `pour-motion`. The board fills all the bars together, and that line, which is newer, fills one at a time |

`KinForge` is a run's finish with its Kinetics, before the forge and, as `KinForged`, after it. `KinShort` is one too short to make any, and `WatchRunKinetics`
is the canvas's `KinWatch`. The boards' files are the canvas's own. Their pictures were drawn from those files on 28 December 2026 with the app's own art, the
two of `KinForge` and the one of `KinShort` under the map of `RunSavedRun`. They are newer than two lines, which have the chest as soon as the XP is in: `chest`
of `RunSavedRun` and its like, and `chest-after` of `PadRunDone`. The order is medal, XP, forge, chest
(`docs/superpowers/specs/2026-12-28-medal-ghosts-design.md`, "Kinetics at the finish").

## The one routine screen

Planning the week and TRAIN choose from one screen (`docs/superpowers/specs/2026-12-28-one-routine-library-and-screen-design.md`). Its drawings, in
`design/concepts/2026-12-28-one-routine-screen/`, joined the contract on 28 December 2026: Ollie saw 01, 02 and 06 before approving the design, said "Build it" to
07 to 12 and "Yes" to 13 to 18, and 19 follows from them. They come from another canvas, https://claude.ai/artifact/WgKyPZyjhdaHTrGFiLspUD , so `live` calls them
gone from ours. Their files are that canvas's own, byte for byte. Its `Main.dc.html` is kept here as `PlanRoutines.dc.html`, because ours has a `Main` already.

| Slice | Screens, by the numbers of the drawings |
|---|---|
| 24, the list | 01 `PlanRoutines`, 02 `TrainRoutines`, 03 `TrainLongest`, 04 `PlanAdded`, 05 `RoutineInTrain`, 06 `PadTrainRoutines`, 07 `Update`, 08 `Newer`, 09 `HevyVersion`, 10 `Folders`, 12 `PadUpdate` |
| 25, one exercise | 13 `Exercises`, 14 `PlanExercises`, 15 `ExerciseRun`, 16 `RunTimed`, 17 `ExerciseSwim`, 18 `PlanBike`, 19 `PadExercises` |

- 07 and 12 were drawn before Routines and Exercises stood at the top. Their lines ask for the top as 02 and 06 have it, and the picture is judged from the search down.
- 11, a past swim that cannot be started, was dropped by 13 to 18 and is not here.
- `PadNewer`, `PadHevyVersion` and `PadFolders` open in the app and were never drawn, so they are not here. `look` of `PadUpdate` says where Hevy's version stands.
  The folders open on the routine's own page, because that is where Move to a folder is (`foot`).

`Routines`, `RoutineFirst` and `PadRoutineList` were taken out that day, because the pages they draw are gone: TRAIN itself is now the list of routines, with New
routine at its top (rule 6 of that design), and Push, Pull and Legs stand in it for a player who has none (rule 8). `Train`, `TrainHome`, `PadTrainHome` and
`PadTrainPick`, which drew the big card and the tiles that rule 6 takes from TRAIN, went the same night: `TrainRoutines` and `PadTrainRoutines` draw those states now.

`TrainNoSignal`, `TrainNoRoutine` and `PadTrainRecord` are states no newer drawing shows, so they stay, and their lines now ask for them on today's page. **Their pictures
are still the old drawings.** Judge the lines, and of the picture only what a line names, until a photograph of the app takes its place.

**Decided by the lead, not by Ollie,** on the night of 28 December 2026, after "you can decide and ship" (Ollie, 23:16). Where the app and the drawings above
disagreed, the app was mended to the drawing, but for these, where the line was changed to the app's way. Ollie can still have any of them as drawn:

| Line | Drawn | The app, and so the line |
|---|---|---|
| `heading` of `PlanRoutines` and `PlanExercises`, `page` of `RoutineInTrain` | A gold back arrow | Cream, as on every other page |
| `facts` of `RoutineInTrain` and `HevyVersion` | "≈ 13,010 XP" | "13,010 XP", as on `RoutinePage` |
| `skills` of `RoutineInTrain` | Three icons with their names | Up to four icons with their XP and a bar, as on `RoutinePage` |
| `foot` of `PadUpdate` | Move to a folder and Delete routine at the foot of the card | Both on the routine's own page, one press away |
| `worth` of `PlanBike` | No line of XP | What the ride would pay, over the button |
| `how` of `PlanBike` | "Enter the distance when you finish." | "Enter the distance and watts when you finish.", because an indoor ride is paid by its watts |
| `usual` of `ExerciseRun` | "About 2.6 km at your usual pace" under the number, and no medals | At the right end of the "Run with" line, as on `RidePick`: under the number it would push the medals under START when a pace is open |
| `who` of `PadExercises` | Six rows of "Run with" for an outdoor run | The runner's picture and no rows, because an iPad cannot measure one |
| The three states above | The big card and its tiles | The list, with the same words, card and rosette |

`RunPickKind`, `RowPick` and `RowPickKind` were taken out on the same day: the kind is chosen from the ten Exercises, and each has a page
of its own, as `Exercises`, `ExerciseRun`, `ExerciseSwim` and `PadExercises` draw them.

Slice 26 is the guided list that `Stretch` was drawn for. Its three lines marked `later` (`guided-title`, `guided-next` and `tile-bar-clear`) are
asked of `StretchHold`, which has Flexibility's own icon and a way to pause. `Stretch` itself stays the board of a single hold (slice 3).

`RoutinePick` has one row more than its picture since 28 December 2026: equipment ("Barbell", "Dumbbell") under the muscles, in their boxes and
colours, and both rows work together. The lead asked for it on Ollie's "you can decide and ship", and Ollie has not seen it drawn. It is not on the
canvas yet, so `top` differs by that row alone, and the exercises begin 64 points lower.

"Your Hevy" in Settings, Connection (`HevyConnectionSections.swift`, on the iPhone and the iPad) has no board. It was built from that page's own rows, without
a drawing, and the choice was its builder's and not Ollie's (`pl-hevy-per-user`, 29 December 2026). It is to be photographed and shown to Ollie: with no key, connected,
with a key that Hevy refused, and while it asks whether to remove the key. The owner never sees it, because their key is one of the server's settings.
