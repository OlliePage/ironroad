# Train 15: Treadmill and bicycle

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a treadmill gives an indoor run its live distance, and a ride, indoors or out, is a bicycle on the road against a ghost.

**After it, a player can** join a treadmill or a bike that shares its distance and race on it, on iPhone or iPad, with the ride on
the Watch beside the iPhone; ride outdoors
with the iPhone in a pocket; and use any other machine by typing the distance. The iPad's run gets its race.

**Architecture:** two more tables for slice 14's reader of the common standard, and one new pure rule, the average of a ride's
watts. Everything between the machine and the screen is slice 14's `MachineSession`. The bicycle is one more `JourneyKit`. An
outdoor ride is slice 6's recorder and GPS with another kind.

**Spec and programme links:** [programme](2026-12-27-train-0-programme.md), row 15 and "Ollie's acceptance rule for machines";
[design](../specs/2026-12-27-train-in-ironroad-design.md), "Rowing, cycling and other machines"; boards 07 (pictures 4 to 7), 02
and 05 in `design/concepts/train/`.

**Roadmap nodes,** one for each pull request, in a chain: `in-train-ride-history` (15a; depends on `sh-train-machines`; released
`dark`, switched off by "no screen uses it until `sh-train-treadmill`"), `sh-train-treadmill` (15b, the first release), `sh-train-treadmill-bike` (15c, the second).
**Pull requests:** 15a bytes, watts
and server history (Tasks 2 to 4). 15b the treadmill and the iPad's race (5). 15c the bicycle and the release (6 to 8). The Bike
tile and bikes in the list are not offered until 15c.

## Constraints

- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and
  timings from `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict.
- **An indoor ride is paid from watts, never from distance** (`ActivityScoring.scoredDistance` returns nil for an indoor bike).
  With no watts it is sent and paid by time, at half; if the iPhone later reads heart rate from Health's copy, today's
  `raiseToFullerReading` raises it under the same ID. An outdoor ride pays by distance. The rules do not change here.
- An indoor ride's distance is for the race, the track and the finish figure only. It is never sent as `distanceMetres` to `POST
  /activities/health`.
- The machine's own total is the distance. Never work it out from speed: one bike's console runs 2 to 11 per cent ahead of its own
  speed. A machine with no total has no ghost, and nothing is invented.
- Most ordinary gym treadmills may not share a distance at all. The words must make that normal, not a fault, and typing must be
  one tap away.
- Slice 14's rules stand: read only, let go on Save and Discard, no join without a tap, heart rate from the
  machine shown on iPhone and iPad as a last resort and never saved, and the Watch's race drawn while it helps an iPhone, here as
  `WatchRide` and
  `WatchRidePlain`. With the machine on an iPad the Watch shows heart rate and time.
- An indoor ride races indoor rides and an outdoor one races outdoor rides. A treadmill run races treadmill runs (Ollie, 28 December 2026: one
  outdoors and one in the gym are two exercises, with a history each). Medals of a run still go by every run.
- "treadmill" is a banned word in `DisplayCopyPolicy` at the strict tier. "Machine" and "bike" pass. The list's words go in
  `MachineCopy`, the moving screens' in `RunCopy`.
- With no live distance the ride's road moves at the set pace, else at 25 km/h, on iPhone and iPad alike, with no ghost, badge,
  chart or distance, and the two-part switch stays: slice 7's rule for a run.
- Save plays the pour of slice 2, one skill at a time with a banner for each that rose (the programme's ruling), not the bars at
  once that the ride boards draw.
- `PKG X` is `swift test --scratch-path <node Scratch>/swiftpm --filter X`. It passes when it matches nothing, so read the count.

## Pictures to draw first

Drawn while 15a is built, on the canvas first so that they join the contract: each is pinned and added to `contract.json` under
slice 15 with its device and what must be there, and its name to `--ironroad-train-state`, before its screen is built. Sent to
Ollie as they are made; the work does not stop for an answer.

| Device | Undrawn states |
|---|---|
| iPhone | Indoor run set-up with "Machine": none, joining, joined. The list for a treadmill and for a bike, with its other help line, and "That machine does not share its distance". Set-up for a ride: outdoor, indoor, and "No rides to race yet". Ride: numbers paused, no distance shared, "Looking for you" outdoors. Finish of a ride with no watts |
| iPad | Portrait and a narrow window, of a run on a treadmill with its ghost (road, numbers, paused) and of a ride (road, numbers, paused, finish). Numbers paused. Set-up for a ride. The landscape ones are drawn |
| Watch | Beside an iPhone's ride: no distance shared (heart rate and time), no ghost, paused, outdoors with no turns a minute. 46 and 40 mm |

A ride pays Endurance (Conditioning up to 10 minutes), Quads and Glutes, never Calves, on every stone, strip and finish; "Last time"
at the finish is in
metres.
**Art:** `cyclist.png` (608×60, eight drawings of 76×60 for one turn of the pedals), cleaned to the checklist, and a paused rider
with a foot down (new). Road, hills, stone and fireworks are slice 7's. The rider goes into
`WatchArt.xcassets` too.

## Review focus

1. **A bike that sends distance and no watts, or always 0 watts.** The ride is paid by time, the preview says the same, and heart
   rate read later raises it once. Task 3, `alwaysZeroIsNotMeasured`; Task 6, `noWattsPaysByTime`, `heartRateRaisesItOnce`.
2. **Pause on a treadmill while the belt runs on.** The player is standing at the side, so those metres are not theirs. Task 2,
   `theBeltRunsOnWhilePaused`.
3. **A real machine breaks the published layout** at the resistance field, moving watts and heart rate by a byte. Task 2,
   `resistanceOneOrTwoBytes`.
4. **An old indoor ride looks like an outdoor one,** because its distance was dropped on the way to the server. Task 4,
   `anOldIndoorRideIsIndoor`.
5. **A descent at 15 m/s outdoors.** Slice 6's filter calls more than 12 m/s a fault. Task 6, `aFastDescentCounts`.
6. **A gym machine that does not say it speaks the common standard.** It never appears in a list that looks only for the four
   services. Task 5, `aNameStartingLFIsListed`.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `Ride`, `RideBehind`, `RideDone`, `RideGhost`, `RideLevel`, `RidePause`, `RidePlain`.
- **iPad screens this slice builds:** `PadRide`, `PadRideDone`, `PadRidePause`, `PadRidePlain`, `PadRun`, `PadRunPause`.
- **Watch screens this slice builds:** `WatchRide`, `WatchRidePlain`.
- **Lines that fall due now on screens already built:** `PadRunPlain` (distance-dominates, gap-in-place, split-bars, strip-on-top).
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 15. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files

New: `Sources/IronroadCore/Train/Machines/PowerAverage.swift` and its suite, `Tests/iOSUITests/TrainTreadmillTests.swift`,
`TrainRideTests.swift`, the bicycle art.
Changed in `Sources/IronroadCore/Train/`: `Machines/FitnessMachineParser.swift`, `MachineReading.swift`, `MachineOdometer.swift`,
`MachineRawLog.swift`, `MachineCopy.swift`, `NearbyMachines.swift`, `JourneyKit.swift`, `RunBody.swift`, `RunPreview.swift`,
`RunDistanceFilter.swift`, `LevelStones.swift`, `GhostChoices.swift`, `ActivityTrack.swift`. Changed elsewhere:
`BluetoothMachineLink.swift`, `ScriptedMachineLink.swift`, `MachineSession.swift`, `MachineListPanel.swift`,
`AppleWorkoutRecorder.swift`, `LiveRun.swift`, `TrainRunSetUp.swift`, `RunCopy.swift`, the run pages, `PadTrainRun.swift`,
`PadTrainRoad.swift`, the callers of slice 12's `BesideLink.ask` and `.send`, `WatchBesideScreen.swift`, `WatchArt.xcassets`;
`ActivityTrackRoutes.swift`, `SQLiteActivityTrackStore.swift`, `Sources/HevyKit/HevyActivityAdapter.swift`; `project.yml` (Health
and location wording says
rides); `scripts/prepare_testflight.py` if it checks those words; the two privacy documents; `releases.json`.

## Corrected against the code of 28 December 2026

- 15a is cut from pull request 556 and does not wait for `sh-train-machines`: slice 14's readers (`in-train-machine-bytes`) are in it.
- `MachineRawLogTests` is in `MachineLinkRulesTests.swift`, and `GhostChoicesTests` in `GhostRaceTests.swift`.
- The function is `GhostChoices.offers(from:plannedMetres:activity:isIndoor:pace:picked:now:calendar:)`. `GhostChoices.among(_:isIndoor:)` keeps the
  rides of one sort for the History list and the medals as well.
- `PowerAverage.samples(to: end)` takes the end of the workout, so that no sample is longer than it. A Concept2's samples all have the average,
  because its monitor sends no watts of the moment. What stands on its monitor at the first word may be the last person's, also when it says that it is
  under way, and is left out: the average is of what is ridden from there.
- The history's distance for a ride paid without one comes from its track, else its outing, else the one set Hevy logged for it. That
  last covers a gym bike that a Watch recorded without a distance and Hevy with one: it was in no list before.
- `isIndoor` is left out of the answer, not sent as null, where nothing says it.
- 15c is cut from 15a joined with the river (`sh-train-row`, pull request 562), whose `JourneyKit` it adds a kit to. It does not wait for the
  Bluetooth link: a machine gives its distance as a `RaceDistanceSource`, and its watts and turns to `LiveRun.hear(_:at:)`.
- What a workout is paid by is said once, in `RunBody.evidence(metres:activeSeconds:)`, for the preview and for what is sent.
- `RunPreviewTests` and `RunDistanceFilterTests` are in `RunDistanceTests.swift`; `Ghost` and `GhostChoicesTests` in `GhostRaceTests.swift`.
- `JourneyKit.metresToOne` is 4 for a ride. The board `Ride` has 1.15 points a metre, a quarter of a run's 4.6: at 30 km/h two riders are soon 50 m
  apart, which on foot is out of sight.
- **No rider with a foot down.** The contract's own line for `RidePause` is "sits still on the bicycle, hands on the bars, both feet on the pedals", which
  is the drawing the pedals stopped at. No new art.
- With no machine the finish also has room for the average watts on the bike's own screen. They may be left empty: the ride is then paid by its time, at
  half. Typed watts go to the server and not to Health, which holds what was measured.
- `racesIndoor` keeps the History, the pace, the medals and the last time of rides indoors apart from those outdoors, on the device as on the server.
- **Waits for other branches:** the Watch beside a ride (`BesideState`, `WatchBesideScreenTests`, `aRideAsksTheWatch`), which is slices 12 and 14b, and
  joining a bike, which is slice 14b and Task 5.
- **15b, the treadmill and the link of a bike,** is cut from 15c (`sh-train-treadmill-bike`, pull request 574), not before it.
  - `MachineSession` holds one machine for one sort of exercise (`isHeld(for:)`); `WorkoutRecordingKind.machine` says which. A PM5 is never in a treadmill's list.
  - **Which to try first at the gym:** no ordinary treadmill at David Lloyd in Bristol is known to share its distance. Try whichever has a touchscreen, idle and
    then moving, and note its badge. Of the bikes try a Wattbike first: they are at all three clubs, and send watts and turns but, as far as is known, no distance.
  - So a bike with no distance is **not** let go of. It is kept for its watts, by which the ride is paid, the road has nobody to race on it, and the distance is typed.
    A rower or a treadmill with none is let go of after 5 s of movement, as planned.
  - Drawn for it, as they had no board: `MachineList`, `MachineNone`, `MachineJoined`, `MachineWho`, `PadMachineList` and `PadMachineWho`. Each opens
    with `--ironroad-train-state`. They are not on the canvas yet, and nobody has compared the app with them.
  - The iPad's race needed no new page: `TrainRunRacePages` already draws it with `PadTrainRow` where there is a distance and the room.
  - The scripts are `treadmill`, `lfTreadmill`, `lfSilent`, `bike`, `wattsBike` and `concept2Bike`. A paused treadmill is a press in the test, not a script.
  - The screen test is `TrainRunTests/testATreadmillRunIsKeptAndPaid`. The 30 s without the link are in `MachineSessionTests`, where they cost nothing.
  - **A player who walks away still joined** (`MachineTurn`), on every machine: five minutes with no press since the machine stood still, or since its piece ended or
    began again, and the next metres are held. So are those after three minutes out of reach with the machine's own clock stopped. The workout stands still from the
    first of them, and the page asks "640 m more on it since. Yours?" Yes counts them and their time; no leaves both out and waits for RESUME; saved without an answer,
    they are left out. An interval that a Concept2 counts by itself never asks. Within the five minutes a stranger's metres still count, and a belt that nobody stops
    is never still, so nothing asks.
  - Metres run while a treadmill is out of reach are lost if the player presses Pause before it is back: nobody can say on which side of the pause they were run.
- An indoor ride now takes part in the medals of `MedalKind.indoorCycling`, which until now only Hevy's and older outings did.

## Tasks

### Task 1: Read this plan again against the code of that day
- [ ] Correct every name to what slices 6, 7 and 14 built: `FitnessMachineParser`'s table, `MachineOdometer`, `MachineSession`,
  `JourneyKit`, `PaceUnit`, `RunBody`, `RunPreview.nextLevel`, `RunDistanceFilter`, `GhostChoices`, the history item, the iPad
  pages, and slice 11b's panel if it is in.
- [ ] The gym is David Lloyd in Bristol. Read `docs/research/2026-12-27-david-lloyd-bristol-machines.md`, which the programme
  names, and write in Task 5 which treadmill and which bike to try first. If none there is known to share its distance, tell Ollie
  then, not on the day.
- [ ] Is there a public recording of a treadmill's `2ACD` or a bike's `2AD2` packets with a licence we may use (the
  VirtualEchoBike project, Apache-2.0, names one)? Add it as a fixture. Until then these two are tested on bytes worked out by
  hand, and the roadmap says so.
- [ ] Does the track route take a track whose record has no distance? Slice 6's rule compares them "when both have a distance".
- [ ] Does `HKWorkout.statistics(for: .cyclingPower)` give the time-weighted average of samples we write? Check on a simulator.
- [ ] Slice 12's `BesideState` has `kind` and `isIndoor`, and its Watch turns a ride into `.ride(indoor:)`: is it so as built?
- [ ] Claim `in-train-ride-history`, open the draft pull request, draw the pictures. Tasks 2 to 4 do not wait for them.

### Task 2: Treadmill and bike bytes
**Produces:** `FitnessMachineParser.treadmill(_:)` and `.indoorBike(_:)`, both `([UInt8]) throws(MachineByteError) ->
MachineReading`; `MachineCharacteristic` gains `treadmillData`, `bikeData`; `MachineOdometer.setAside(_ on: Bool)`, under which a
rise never counts.

**Treadmill `2ACD`,** after two flag bytes: bit 0 (backwards) speed (2, 0.01 km/h); 1 average speed (2); 2 **total distance (3,
metres)**; 3 slope (2, signed) and ramp (2, signed); 4 climb up (2) and down (2); 5 pace; 6 average pace; 7 energy (5); 8 heart
rate (1); 9 effort (1); 10 seconds (2); 11 seconds left (2); 12 force and power (4). The width of 5 and 6 is disputed, so if
either is set take speed and distance and stop.
**Bike `2AD2`:** bit 0 (backwards) speed (2, 0.01 km/h); 1 average speed (2); 2 turns a minute (2, halves); 3 average turns (2); 4
**total distance (3, metres)**; 5 resistance (2 or 1, slice 14's rule); 6 watts (2, signed); 7 average watts (2, signed); 8 energy
(5); 9 heart rate (1); 10 effort (1); 11 seconds (2); 12 seconds left (2). Distance is bit 4 here and bit 2 elsewhere.
A PM5 on a bike uses Concept2's format already read in slice 14, with `averageWatts` from `0033`.

- [x] Failing `FitnessMachineParserTests`, bytes worked out by hand. Treadmill `0C 05 B0 04 29 09 00 0F 00 09 00 96 BE 02` is
  3.333 m/s, 2,345 m, 150 beats, 702 s. The same with bit 5 set as well gives speed and distance only. `resistanceOneOrTwoBytes`:
  bike `FE 0B A8 0C B8 0B B4 00 B0 00 4C 36 00 0A 00 D4 00 C9 00 2C 01 58 02 0A 94 81 06` (27 bytes) is 9.0 m/s, 90 turns, 13,900
  m, 212 W, average 201 W, 148 beats, 1,665 s; with `0A 00` cut to `0A` (26 bytes) every figure is the same; cut to 20 bytes it is
  9.0 m/s, 90 turns, 13,900 m and nothing more.
- [x] Failing `MachineOdometerTests`: `theBeltRunsOnWhilePaused`: 1,000, set aside, 1,080, taken up again, 1,090 gives 1,010. A
  treadmill read every second whose figure moves 100 m at a time, 36 s apart, gives 1,000 and then 1,100 with no jump. A bike's
  reset at a paused console goes on from what was reached.
- [x] Failing `MachineRawLogTests`: `heartRateIsBlanked` for both packets above: `96` and `94` become `00` and nothing else
  changes; a treadmill packet with bit 5 or 6 set is cut before that field, because where its heart rate sits is not known.
- [ ] `PKG 'FitnessMachineParserTests|MachineOdometerTests|MachineRawLogTests'`, expect missing members, implement, pass, commit.

### Task 3: A ride's watts
**Produces:**
```swift
public struct PowerAverage: Codable, Equatable, Sendable {           // an optional field of RunBody
    public mutating func take(_ reading: MachineReading, at: Date, paused: Bool)
    public var averageWatts: Double? { get }                          // over measured, unpaused seconds; nil when never above 0
    public func samples() -> [(start: Date, end: Date, watts: Double)] // ten seconds each, for Apple Health
}
```
The common standard sends the watts of the moment: each value holds until the next, 3 s at most, and 0 while coasting counts.
Concept2 sends no watts, only the average of the piece (`averageWatts`): keep it with the piece's seconds, and weight the pieces
after a reset. Where a reading has both, `watts` is used.

- [x] Failing `PowerAverageTests`: 100 W for 60 s then 200 W for 30 s is 133.3. 200 W for 60 s then 0 W for 60 s is 100.
  `alwaysZeroIsNotMeasured` is nil. A pause of 60 s at 250 W changes nothing. Concept2: 201 W at 600 s, a reset, 150 W at 300 s is
  184.0. 100 W for 57 s, then one reading of 200 W and 30 s of silence, is 105.0. Encode, decode, carry on.
- [ ] `PKG PowerAverageTests`, implement, 7 pass, commit.

### Task 4: Past rides in the history
**Produces:** `GET /activities/history?kind=cycling`, and `"isIndoor": true | false | null` on every item
(`RunHistoryItem.isIndoor: Bool?`). `GhostChoices.offer(from:plannedMetres:activity:isIndoor: Bool? = nil)`; nil keeps every outing.
Best distances for rides are already in `MedalKind.outdoorCycling` and `.indoorCycling`, which never mix. The iPad's road draws medals as board `MedalPad`. Order
of truth: the track's own `isIndoor` and distance; a `diary_outing` of kind `indoorCycling`, which the app has sent since 22
December 2026, is indoor; a Hevy exercise in `HevyActivityAdapter.indoorBikeTemplateIDs` (made `public`) is indoor, with the
distance as logged; an older `diary_outing` of kind `cycling` whose ride has an `activity_record` with no distance is indoor,
because the app sends a distance for every outdoor ride that has one; any other ride with a distance is outdoor. Runs and rows
without a track say null.

- [x] Failing tests in `SQLiteActivityTrackStoreTests`: an indoor ride recorded here, whose record has no distance, is listed at
  13,900 m and `isIndoor` true. `anOldIndoorRideIsIndoor`: a diary outing of kind `cycling` and 20,000 m beside a record with no
  distance. `aMarkedIndoorRideIsIndoor`: kind `indoorCycling`, 20,000 m, with no record at all. A Hevy indoor bike of 10,000 m is
  indoor. An outdoor Health ride is outdoor. A ride with no distance anywhere is absent. `ActivityTrackRouteTests`: a `cycling`
  track is taken when its record has no distance; slice 6's app still decodes the answer.
- [x] Failing `GhostChoicesTests`: an indoor ride is offered indoor rides only, an outdoor one outdoor only, a run every run; none
  gives Set a pace and Nobody.
- [ ] Implement, `./scripts/test.sh`, commit. Review and merge 15a, release the server.

### Task 5: The treadmill, and the iPad's race
Indoor Run and Walk gain the "Machine" line slice 14 gave Row. `BluetoothMachineLink` subscribes to the characteristic of the
chosen kind: `2ACD`, `2AD1` or `2AD2`; a machine with another one only is "for something else". The help line is "Start the machine
first, and stand next to it. Not every machine shares its distance." The recorder keeps Apple's own walking and running distance
switched off, so Health holds the machine's.
**Machines that do not announce themselves.** Some Life Fitness machines share their figures but do not say so before they are
joined. While the list is open and nothing is joined, the look has no service filter, and Core keeps what belongs:
```swift
extension NearbyMachines { public static func belongs(name: String?, services: [String]) -> Bool }   // one of slice 14's four, or a name starting "LF"
```
Joined by its name alone, it is asked for its services. With any of the three characteristics it is a machine like any other; with
none, let go and show "That machine does not share its distance. Carry on without one and type it at the end." Its name does
not say what it is, so the player's own choice of Run or Bike does. While joined or reconnecting the look keeps its filter,
because iOS finds nothing without one while the app is out of sight; `rejoin` asks for the known machine directly.
**Paused:** the ghost goes on, by slice 7's race clock. A treadmill stays paused until RESUME, and `setAside` drops the belt's metres. This differs from a rower or a bike
on purpose, and the saved figure is then less than the console's.
With a live distance the iPad's run has the ghost, badge, gap chart, strip and pause controls of the iPhone, in `PadTrainRoad`, with
heart rate and
zones as drawn while there is a reading;
without one it stays as slice 7 left it. The lines of `PadRun`, `PadRunPause` and `PadRunPlain` that the contract gives to slice
15 are built here.

- [x] Failing `NearbyMachinesTests`: `aNameStartingLFIsListed` ("LF 1234" with no services belongs; "Elf lamp", "lf" and no name
  do not; any name with `1826` does). `MachineSessionTests`, on two new scripts: `lfTreadmill` (joined by name, has `2ACD`) drives
  the run; `lfSilent` (joined by name, has neither) is let go, says so, and typing still works.
- [x] Failing `MachineSessionTests`: `aTreadmillDrivesTheRun`; `resumeIsOnlyByHand`; `aBikeIsRefusedForARun`;
  `noTotalFallsBackToTyping` after 5 s of movement. `RunPreviewTests`: 5,000 m in 1,500 s indoors is 7,560.00 base XP by
  `performanceDistance`, as outdoors.
- [x] Implement, with the scripts for `ScriptedMachineLink`.
- [ ] Run `testATreadmillRunIsKeptAndPaid` by `check_train.py phone`, on an iPhone 17 Pro and an iPad. Photograph the iPad beside `PadRun`, `PadRunPause` and `PadRunPlain`, and mend. Commit. Review and merge 15b.

### Task 6: The ride, rules and recording
**Produces:** `JourneyKit.cycling` with `Figure.bicycle`; `PaceUnit.kilometresPerHour`; `RunDistanceFilter(topSpeed: Double = 12)`;
`RunBody.averageWatts: Double?`.
Kit: 8 drawings, 6.0 m a turn, the machine's cadence when it sends one, splits of 5 km, km and km/h, turns a minute as the third
figure, labelled as on the board `Ride` (left out outdoors), a press to the next half km/h, `round(speed × 2 ± 1) / 2`, which slides the
changed ghost to 40 m ahead as slice 7 does. "How far" goes from 1 to 200 km in steps of 1. Set a
pace starts at the usual, else 25 km/h (`usualSpeed`), from 5 to 60.
Recorder: `.cycling`, indoor or outdoor, `distanceCycling` and `cyclingPower` samples, both added to the write request. Apple's own
cycling distance is switched off as walking and running distance is, so Health holds ours. Outdoors: GPS, top speed 25 m/s, the
route kept as for a run. On an iPad an outdoor ride has the clock and a typed distance, as its outdoor run has.
Preview: indoors the evidence is watts and active seconds, no distance. XP at steady watts grows with time, so
`nextLevel.metresAway` is XP to go ÷ XP so far × metres so far, and nil before 60 s or without watts. The strip and stones use it,
and say km. The submission carries `averageWatts` and, indoors, no distance. The diary outing slice 6 posts beside it is
`indoorCycling` indoors, so an indoor ride never counts as metres on the road. At START the iPhone asks the Watch to help with
`BesideState.Kind.ride` and `isIndoor`, as slice 14 does with `row`, and sends `race` once a second, so that the
Watch draws `WatchRide` and `WatchRidePlain` by slice 14's pages with `JourneyKit.cycling`. An iPad asks through slice 12's relay,
with no `race`. If slice 11b is in, its panel reads km and km/h.
**The Watch as built:** see slice 14's note of 28 December 2026 in Task 9 of its plan. The pedals go by `cadence` when the bike sends one.

- [ ] Failing `RunPreviewTests`: indoors 150 W for 1,800 s is 4,200.00 base XP by `performancePower`: Endurance 4,200.00, Quads
  and Glutes 1,386.00 each, the same at 10 km and at 20 km. `noWattsPaysByTime`: 1,800 s with 20 km typed is 2,100.00 by
  `durationEstimate`. Outdoors 20,000 m in 2,400 s is 12,096.00 by `performanceDistance`. 4,200 XP in 13,500 m with 420 to go is
  1,350 m away.
- [ ] Failing `RunDistanceFilterTests`: `aFastDescentCounts`: 15 m/s for 60 s gives 900 m within 2 per cent on a ride, and the
  running cases still pass. `LiveRunTests`: an indoor ride submits `averageWatts` 201 and `distanceMetres` nil, its track ends
  at 13,900, and its diary outing is `indoorCycling`. `aRideAsksTheWatch`: START of an indoor ride asks the scripted link once for
  an indoor ride, and an outdoor one for an outdoor ride; an iPad's state has no `race`.
  `WatchBesideScreenTests`: 13.9 km, 35.4 km/h and Endurance 62 at 14.6 km reads "13.9 km", "35.4 km/h" and "62 in 0.7 km", with one
  badge on the strip. `HealthActivityRouteTests`: the indoor ride's body
  is paid once, and Health's copy with the same ID and watts of 200.8 answers `duplicate`. `heartRateRaisesItOnce`: a ride of 1,800
  s with no watts pays 2,100.00 base;
  the same ID again with heart rate worth 3,000 answers `duplicate` and leaves 3,000, not 5,100. That one may pass at once: it
  guards today's rule.
- [ ] `PKG 'RunPreviewTests|RunDistanceFilterTests|HealthActivityRouteTests'`, then `make app-check`. Implement, pass, commit.

### Task 7: The bicycle on the road
- [ ] Failing `JourneyFrameTests`: 90 turns a minute for 60 s is 90.0 turns; with no cadence 60 m is 10.0 turns; the road moves
  with metres alone. `Ghost`: 30.0 km/h is 500 m in 60 s, one press Faster is 30.5, and
  from 30.2 it is 30.5. `GhostChoicesTests`: 20 km set, bests at 10 and 40 km only, gives "Your best 10 km".
- [ ] Slice 6's panel of kinds gains "Outdoor ride" and "Indoor ride"; indoors has the "Machine" line. "No rides to race yet.
  This one will be here next time." where there are none. The finish shows distance, time, km/h and last time, then the skills the
  server pays; the
  title is "Gym bike" indoors and "Outdoor cycle" outdoors, the names of the ten exercises (28 December 2026).
- [ ] Photograph every state beside its board on both devices, the iPad wide, tall and narrow, and mend. Scripts `bike`, `bikeNoWatts`,
  `concept2Bike`.
- [ ] `TrainRideTests` on the practice server, iPhone 17 Pro and iPad: join, ride, app closed part way, finish, save: paid by
  power, then raced from the history on its own track. The same with no watts, and with no machine. Outdoors once with `simctl
  location` at 8 m/s: route in Health, distance within 3 per cent, paid by distance. Commit.

### Task 8: Release
- [ ] Privacy documents: the server also gets a ride's average watts and its track. Health and location wording says rides.
- [ ] Do the steps in "The contract for this slice", with the states drawn for "Pictures to draw first" among them.
- [ ] Review the branch, the programme's short check, merge, release, live check. Release the node `dark`, switched off by "waiting
  for the machines: slice 17's four checks on a real treadmill and a real bike". Copy the hands-on list into slice 17's plan.
  Clear the workspace.

## Server, storage and release notes

- No migration, no new route, pinned counts unchanged. The history takes `cycling` and gains an optional field that older apps
  ignore. **Server first,** then the app.
- Switch: `machines` hides the "Machine" line. Rides, typed or outdoors, follow `run`.
- `releases.json`: "Ride against your last ride, indoors or out, and race on machines that share their distance."

## Hands-on list

1. **The four checks on a treadmill and on a bike,** as slice 17 words them, and the treadmill once more on the iPad.
2. Which machines appear in the list at all? Photograph the console of each kind that does not. Does anything that is not a
   machine appear, now that names starting "LF" are listed too?
3. Treadmill: pause at the console, then carry on; pause in Ironroad with the belt moving. Does its shared distance match its
   screen, and in what steps does it move?
4. Bike: are the watts real, and does the XP on Save match the preview? Are coasting and a console reset right? A Concept2 bike,
   if there is one.
5. An outdoor ride of 30 minutes with the iPhone locked in a pocket: distance, route, battery, and one payment if a Watch recorded
   it too.
6. The Watch beside the iPhone for a whole indoor ride: its bicycle, speed and distance keep up with the console.

## Left for later

Racing on a bike that sends only power and turns. Keiser bikes, which only broadcast.
Apple's own tap-to-pair, which no other app can read live. Stairs and cross-trainers as live kinds. Automatic pause when a belt
stops. The painted road on the map is slice 16.
