# Train 14: Row a boat

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a row recorded in Ironroad, drawn as a boat on a river against a ghost, with the distance read from a rowing machine.

**After it, a player can** choose Row on iPhone or iPad, stand by a Concept2 machine, tap it in a list, and race last time down
the river on the machine's own distance, with the same race on the Watch beside the iPhone. With no machine they still row, and type
the distance at the end.

**Architecture:** the bytes, the running total and the rules of the link are pure code in `Sources/IronroadCore/Train/Machines/`,
proved on bytes recorded from a real monitor. `BluetoothMachineLink` only carries out commands and passes bytes on.
`MachineSession` joins the two as one more `RaceDistanceSource`, so the live run, race and finish of slices 6 and 7 stay as they
are.

**Spec and programme links:** [programme](2026-12-27-train-0-programme.md), row 14 and "Ollie's acceptance rule for machines";
[design](../specs/2026-12-27-train-in-ironroad-design.md), "Rowing, cycling and other machines"; boards 07 (pictures 1 to 3 and
the last) and 02b in `design/concepts/train/`.

**Roadmap nodes,** one for each pull request, in a chain: `in-train-machine-bytes` (14a; depends on `sh-train-ghost`; released
`dark`, switched off by "no screen uses it until `sh-train-river`"), `sh-train-river` (14b; depends on `sh-train-ghost` and `sh-train-routine-road`; the first release), `sh-train-machines` (14c, the second). **Pull requests:**
14a bytes, total, link rules and server history (Tasks 2 to 5). 14b the river and the typed row (6, 7). 14c the link, the list,
the race, the Watch, the release (8 to 10).

**The boat comes before the Watch** (Ollie, 28 December 2026: "build the boat before the Watch work"). 14b waits for neither 14a nor
the Watch slices. It starts with a row inside a routine, which opens the river as a run opens the road (`sh-train-routine-road`), and
then adds Row to TRAIN (`sh-train-row`, Task 7). 14c still waits for slice 13. `CyclePhase` and the ghost's rowing choices move to 14c, because only a joined
machine sends a stroke rate or a live distance. **14b is released by itself:** a row with no machine joined is whole without the list, which is not offered until 14c.

## Constraints

- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and
  timings from `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict.
- **Concept2's own format first, the common standard second.** Look for services `CE060030`, `CE060000`, `CE060010` (base
  `CE06xxxx-43E5-11E4-916C-0800200C9A66`) and `1826`. It is a PM5 if its name starts "PM5" or it has a `CE0600xx` service.
- **Read only.** The one write allowed is `0x02` (a reading every 250 ms) to `CE060034`; if it fails, carry on at the default 500
  ms. Never touch `0021`, `0040`, `0041` or `2AD9`. Never subscribe to `003D`: older monitors freeze.
- **A distance is never made up.** The drawing may glide between readings; only what the machine counted is saved, tracked or
  raced.
- Typed distance works with Bluetooth off, refused or missing, and with the `machines` part off on the server.
- One monitor takes one app at a time. Let go on Save and Discard, not on Finish, because Keep going may follow. Create
  `CBCentralManager` when the list opens, never at launch: creating it shows Apple's permission question.
- **The Watch** draws `WatchRow` and `WatchRowPlain` while it helps an iPhone that holds the machine, from what slice 12's link
  carries. With the
  machine on an iPad it shows heart rate and time. A Watch joined to a machine by itself is version 2.
- A machine's heart rate shows on iPhone and iPad, and only when no Watch, strap or earphones give one. It is not saved and never
  counts for XP. Name it
  `beatsPerMinute`: `HeartRateQueryScanTests` fails a new file under `Apps/` that contains `.heartRate`.
- `DisplayCopyPolicy` bans "rower", "erg", "rowing machine", "workout", "session" and "set" at its strict tier. The list's words
  go in `MachineCopy`, the moving screens' in slice 6's `RunCopy`. No new Swift package.
- Save plays the pour of slice 2, one skill at a time with a banner for each that rose (the programme's ruling), not the four bars
  at once that the row boards draw.
- `PKG X` below is `swift test --scratch-path <node Scratch>/swiftpm --filter X`. It passes when it matches nothing, so read the
  count. Each new suite first fails with "cannot find … in scope".

## Pictures to draw first

Drawn while 14a is built, on the canvas first so that they join the contract: each is pinned and added to `contract.json` under
slice 14 with its device and what must be there, and its name to `--ironroad-train-state`, before its screen is built. Sent to
Ollie as they are made; the work does not stop for an answer.

| Device | Undrawn states |
|---|---|
| iPhone | Machine list: looking; three found, one "Used before"; nothing after 10 seconds; Bluetooth off; permission refused; no answer. Set-up with Row chosen: no machine, joining, joined, joined while already moving. Boat still, before the first pull. Reconnecting. No distance shared. A row with no machine. Numbers paused. Typing the metres at the finish |
| iPad | The list as a panel, set-up, numbers paused and typed metres in landscape; river and set-up in portrait and in a narrow window |
| Watch | Beside an iPhone's row: the river before the first pull, no distance shared (heart rate and time), no ghost, paused, "Reconnecting". 46 and 40 mm |

"Last time" at the finish is in metres, and the iPad's corner map is slice 16's.

**Art,** cleaned to the checklist from `design/concepts/train/art/`: `rower.png` (480×64, four strokes of 120×64), `river.png`
(268×80, repeats), a paused rower (new). Head, neck and chest in one piece; black only round the outside.

## Review focus

1. **The last person's 2,000 m is still on the monitor.** Counted, the row is refused and pays nothing. Task 3,
   `leftoverIsNotOurs`.
2. **The same running piece is joined again after saving,** and its first part paid twice. Task 3, `aSavedPieceIsNotTakenAgain`.
3. **The monitor starts again from 0** at an interval, or after Menu. Task 3, `theRecordedPiece`.
4. **Connect was not pressed, or another app holds the machine:** only silence. Task 8, `nothingFoundStillLetsYouRow`.
5. **The link drops, and then the app is killed.** Task 4, `aDropNeverEndsTheRow`; Task 9, `reopenedMidRow`.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `Row`, `RowBehind`, `RowDone`, `RowGhost`, `RowPause`, `RowPlain`, `RunDoneRow`,
  `RunSavedRow`.
- **iPad screens this slice builds:** `PadRow`, `PadRowDone`, `PadRowPause`, `PadRowPlain`.
- **Watch screens this slice builds:** `WatchRow`, `WatchRowPlain`.
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 14. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files

New in `Sources/IronroadCore/Train/Machines/`, each with a suite in `Tests/IronroadCoreTests/`: `MachineReading`, `PM5Parser`,
`FitnessMachineParser`, `MachineOdometer`, `MachineLinkRules`, `NearbyMachines`, `MachineRawLog`, `MachineCopy`. New in
`Apps/iOS/Train/Machines/`: `MachineLink`, `BluetoothMachineLink`, `ScriptedMachineLink`,
`KnownMachines`, `MachineRawLogFile`, `MachineSession`, `MachineListPanel`. Tests: `AppsTests/iOS/MachineSessionTests`,
`MachineListPanelTests`, `Tests/iOSUITests/TrainRowTests` (all `.swift`), `Tests/Fixtures/machines/pm5-piece-250m.jsonl` and
`LICENSE-VirtualPM5.txt`. Changed: slice 6 and 7's `JourneyKit`, `JourneyFrame`, `JourneyScene`, `RunStrip`, `GhostChoices`,
`TrainGhostPicker`,
`RunBody`, `RunSplits`, `LiveRun`, `RaceDistanceSource`, `AppleWorkoutRecorder`, the `TrainRun…` pages, `PadTrainRun`,
`PadTrainRoad`, `RunCopy`, `ActivityTrackRoutes`, `SQLiteActivityTrackStore`; slice 13's
`Apps/watchOS/Train/WatchRunRoadPage.swift` and its numbers page, slice 12's `WatchBesideScreen.swift`, `WatchArt.xcassets` (the rower and
the river) and `WatchBesideScreenTests`; the iPhone's caller of `BesideLink.send`; `DisplayCopyRegistry.swift`; for the switch
`fly.toml`, `QAServerConfiguration.swift`
and `tools/qa/practice_world.py`;
`Apps/Shared/HealthWorkoutMapping.swift` if Task 1 says so; `project.yml` and the generated project;
`scripts/prepare_testflight.py` and its test; the privacy policy and audit in `docs/product/`; `releases.json`.

## Tasks

### Task 1: Read this plan again against the code of that day
- [ ] Correct the names taken from plans 06 and 07 (`RunBody`, `ActiveClock`, `LiveRun`, `DistanceReading`, `Ghost`,
  `JourneyFrame`, `RunPreview`, the pages, `tools/qa/check_train.py`) to what was built.
- [ ] Do `ActiveClock(startedAt:)` and the recorder take a start in the past, with the track's missing points filled by a straight
  line? Is `machines` in `GET /train`, and off for a second player? Does the overlap question treat `rowing` like `running`?
- [ ] What still assumes running: the history's `kind`, splits by the kilometre, 5 s a kilometre a press, 9 m, "km" beside
  figures? Is slice 11b in? Its run panel left rows' units to this slice (Task 9).
- [ ] On a simulator with Health allowed, is `HKWorkout.totalDistance` filled for a row saved with `distanceRowing` samples? If
  not, Task 7 mends `HealthWorkoutMapping`, or a copy sent first by another device is paid by time until ours arrives.
- [ ] The gym is David Lloyd in Bristol. Read `docs/research/2026-12-27-david-lloyd-bristol-machines.md`, which the programme
  names: which rowing machine is there, and with which monitor?
- [ ] Claim `in-train-machine-bytes`, open the draft pull request, draw the pictures. Tasks 2 to 5 do not wait for them.
- [ ] Before 14b: slice 13 is on master. Read `JourneyScene`, `JourneyFrame` and `WatchRunRoadPage` again as it left them.

**Read again on 28 December 2026, for 14a only** (`claude/in-train-machine-bytes`, which stands on `claude/pl-train-join`). Tasks 2 to 5 are
written, and their boxes stay open until their tests have run:

- Medals already made the history read every kind (`readPastEfforts`), so Task 5 needed no new server code, only its tests. No migration.
  The route's tests are in `TrainRouteTests`; there is no `ActivityTrackRouteTests`.
- The overlap question (`ActivityMatching.sameSourceDouble`) treats rowing like running. `machines` is a part in `TrainPart`, and off by default.
- The race clock never stops for a pause, and a track goes by it (`raceSeconds`). Where Task 9 says "active seconds" for the points of a
  back-dated row, read race seconds.
- The gym: Concept2 rowers at Long Ashton and Westbury, likely at Emersons Green; WaterRowers too, which will be typed.
- Concept2's document (revision 0.34) agrees with every layout below. It lays `0032` and `0033` out differently inside the shared message
  `0080`, which is never listened to. The Bluetooth SIG lists resistance as one byte today and version 1.0 of the service had two.
- Give the odometer every reading, not only the merged ones: a machine that shares no distance never makes a merged one.
- `startRadio` must be answered with `ready` or `blocked` every time. `reconnecting(since:)` is when the machine was last asked for, which is
  again every ten seconds. Closing the list leaves a join under way to finish. To change machine, send `letGo`, then `open`.
- Still open, for 14b and 14c: whether `HKWorkout.totalDistance` is filled for a row, the recorder's start in the past, and all the pictures.
- For the gym: a piece somebody else left unfinished may still read as "moving" on the monitor, and would then be taken as ours by rule 1.

**Tasks 8 to 10 as written on 28 December 2026** (`claude/sh-train-machines`). Where this and the tasks below differ, this is right.
Their boxes stay open until the tests have run.

- **Rule 1 of the running total is replaced: nothing that was on the machine before START counts unless the player says so.** The last
  note above was right: a piece somebody left unfinished passed all of its tests. The page now asks, "Start from 0 m" or "Count
  them", and it stands on nothing. A piece that began after START by the machine's own clock is trusted, and one saved from the same
  machine in the last two hours is not offered again.
- **After more than three minutes out of reach, or with the app closed,** metres count only if the machine's clock went on for nearly
  all of that time. Else the piece on it is somebody else's, or a new one.
- A joined machine measures `WorkoutRecordingKind(activity: .rowing, isIndoor: true)`, "Rowing machine", one of the ten exercises. The
  line that opens the list is on `ExercisePage`, which took the place of `TrainRunSetUp`. A row outdoors is measured by the iPhone.
- Names: the session writes its log with `record(besideRoute:)`; a machine that is right for the row is `isRight`, and one that is held,
  joined or not, is `isHeld`. `RunDesk.offersMachines` is the server's `machines`.
- **iPad:** the wide page is `PadTrainRow`, from 1,100 points: at 900 the ghost's buttons have no room between the figures and the
  zones. A narrower window has the iPhone's column. The medals cannot be switched on the wide page while held: it is not drawn there.
- **While `lost`** the badge holds the last gap and says "Reconnecting". The missed metres go on the track as a straight line.
- A machine that shares no distance, will not join, or is another sort after START is let go of. The ghost goes and the metres are typed.
- `--ironroad-machine=drop30` loses its link from 60 to 90 seconds after it is joined: Apple's questions come before that.
- The screen tests are `testARowOnAMachineIsKeptAndPaid` and `testTheLastPersonsMetresAreNotMine` in `TrainRunTests`. There is no
  `TrainRowTests`. `practice_world.py` names no parts, so only `QAServerConfiguration` changed.
- `verify-push-build-metadata.py` keeps no baseline in the repository. Whoever releases makes one, and it says no, on purpose, to the
  new background mode.
- **The Watch:** its two run pages tell a row in metres and for 500 m. **Left:** `BesideState.race` is not sent yet, so
  `WatchBesideScreen` shows no river beside a row on the iPhone.
- **Left as well:** `CyclePhase` (the oars go by the metres, not by the stroke rate), the pictures of the states no board shows, and the
  photographs of slice 14 for `train_contract.py`.

### Task 2: The machine's bytes
**Produces:**
```swift
public enum MachineKind: String, Codable, Sendable, CaseIterable { case rowing, cycling, running, skiing }
public enum MachinePhase: String, Codable, Sendable { case ready, moving, resting, finished, unknown }
public struct MachineReading: Equatable, Sendable {        // nil: the machine did not say
    public var kind: MachineKind?, beatsPerMinute: Int?, phase: MachinePhase
    public var metres, machineSeconds, metresPerSecond, cadence, watts, averageWatts: Double?
    public var isMoving: Bool { get }                      // phase moving, or phase unknown and faster than 0.1 m/s
}
public enum MachineCharacteristic: String, Codable, Sendable { case pm5General, pm5Status1, pm5Status2, rowerData }
public struct MachinePacket: Equatable, Sendable { public let from: MachineCharacteristic; public let bytes: [UInt8] }
public enum MachineByteError: Error, Equatable { case tooShort(expected: Int, got: Int) }
public enum PM5Parser { public static func read(_ packet: MachinePacket) throws(MachineByteError) -> MachineReading }
public enum FitnessMachineParser { public static func rower(_ bytes: [UInt8]) throws(MachineByteError) -> MachineReading }
public struct MachineMerger { public init(); public mutating func take(_ part: MachineReading, at: Date) -> MachineReading? }
```
**Concept2,** low byte first. `0031`, 19 bytes: [0..2] time in 0.01 s, [3..5] distance in 0.1 m, [8] state. `0032`, 17 bytes:
[3..4] speed in 0.001 m/s, [5] strokes a minute, [6] heart rate (255 is none), [16] machine type. `0033`, 20 bytes: [4..5] average
watts. States 0 and 13 ready; 1, 4, 5 moving; 2, 3, 6 to 9 resting; 10 to 12 finished; others unknown. Types 0 to 8, 16 to 20, 32,
224 rowing; 128, 143, 225 skiing; 192 to 194, 207, 226 cycling; others nil. A longer packet is read, a shorter one refused.
**Common standard,** `2AD1`: two flag bytes, then the fields present, in bit order. **Bit 0 is backwards: 0 means its field is
there.** Bit 0 strokes a minute (1 byte, halves) and stroke count (2); 1 average strokes (1); 2 **total distance (3, metres)**; 3
pace (2, s per 500 m); 4 average pace (2); 5 watts (2, signed); 6 average watts (2, signed); 7 resistance; 8 energy (5); 9 heart
rate (1, 0 is none); 10 effort (1); 11 seconds (2); 12 seconds left (2). Speed is 500 / pace; pace 0 is not moving. Resistance is
2 bytes; if the length then does not fit and 1 does, 1; if neither fits, keep only what came before it. The walk takes a table of
fields; slice 15 adds two.
`MachineMerger` gives a reading each time a part with metres arrives, adding other parts' fields if under 3 s old. **Absent is
never zero.**
- [ ] Copy the recording from `Tests/VirtualPM5Tests/Fixtures/pm5-piece-250m.jsonl` in
  github.com/john-occasionally-blogs/VirtualPM5, with its licence. SHA-256
  `8b0ab4f2fe77d8e552bdff71c2ba2e594141bba20ceca64e8f562487cbb5034c`. The first line is a note; 457 packets follow.
- [ ] Failing `PM5ParserTests`: `50 46 00 0E 1C 00 05 00 0C 00 01 00 00 00 50 46 00 00 7C` (`0031`) is 180.00 s, 718.2 m,
  finished. `50 46 00 EE 0F 16 FF 16 30 F7 30 00 00 00 00 00 00` (`0032`) is 4.078 m/s, 22 strokes, no heart rate, rowing. `60 EA
  00 00 C9 00 B4 00` and twelve `00` (`0033`, worked out by hand) is 201 average watts. All 154 recorded `0031` and 153 `0032`
  read, and `0031` agrees with the file's own `elapsed_s` and `distance_m`. 18 bytes of `0031` throws `.tooShort(expected: 19,
  got: 18)`.
- [ ] Failing `FitnessMachineParserTests`: `FF 0A 3A 8C 00 00 6F 00 6F 00 FE 00 FB 00 7B 00 71 1F 00` is 140 m, 500/111 m/s, 254
  W, average 251 W, 113 beats, 31 s, cadence nil. `00 01 00 43 00 00 00 00 00 FF` is cadence 0 and metres nil. The first with `7B
  00` cut to `7B` still gives 113 beats and 31 s. Its first 15 bytes give 140 m, 254 W, no heart rate. All 150 recorded packets
  read.
- [ ] Failing `MachineMergerTests`: the second packet above and then the first is one reading, 140 m, 254 W, cadence 0; with the
  second 4 s older, cadence is nil; the second alone gives nothing.
- [ ] `PKG 'PM5ParserTests|FitnessMachineParserTests|MachineMergerTests'`, implement, 13 pass, commit.

### Task 3: The running total
**Produces:**
```swift
public struct MachineOdometer: Codable, Equatable, Sendable {
    public init(kind: MachineKind, activeSecondsAlready: Double = 0, notBefore: Date? = nil)
    public private(set) var metres: Double, backdateSeconds: Double, events: [Event]     // the last 50 events
    public mutating func take(_ reading: MachineReading, at now: Date)
    public func isStale(at now: Date) -> Bool
    public func sharesNoDistance(at now: Date) -> Bool
    public enum Event: Codable, Equatable, Sendable { case leftover(Double), adopted(Double), reset(at: Double), jump(Double) }
}
```
`reference` is the kind's speed in `ActivityScoring.Rules.v6` (rowing 500/150 m/s, which skiing borrows). In this order:
1. **First reading, moving, with machine seconds T of 3 hours or less, metres / T at most 2 × reference, and `now − T` not before
   `notBefore`** (the end of the last workout saved here): take the whole figure and set `backdateSeconds = max(0, T −
   activeSecondsAlready)`. The clock starts that much earlier, or 1,000 m would seem rowed in a second. If the recorder cannot,
   count from START.
2. **Any other first reading** is someone else's figure. Count from it.
3. **Reset:** metres fall by 3 or more, or machine seconds by 2 or more. Keep what was reached and add the new figure from 0,
   unless it is above rule 4's limit: then add nothing and count from it. Or one wild reading, put right by the next, would count
   the whole row twice. A smaller fall is held.
4. **Jump:** a rise above 3 × reference × (seconds since the figure last changed + 1) never counts, and counting goes on from
   there. After a real gap the same limit lets the missed metres in. Measure from the last change, not the last reading: a console
   that moves in steps of a hundredth of a mile, read twice a second, would otherwise never count.
5. No reading for 3 s is stale. No total through 5 s of movement means the machine shares no distance.
- [ ] Failing `MachineOdometerTests`: `theRecordedPiece`: the whole recording, timed by its own clock, ends at **503.0 m** from
  `0031` and **502** from `2AD1`; the events are leftover 250, then resets at 250, 249.8 (249 for `2AD1`) and 253.2 (253).
  `leftoverIsNotOurs`: 2,000 finished, then 0, 4, 9 gives 9. `leftoverThatClimbs`: 500 still, then 510 gives 10. `joinedPartWay`:
  moving at 1,000 m and 240 s gives 1,000, back-dated 240. `aSavedPieceIsNotTakenAgain`: the same with `notBefore` 60 s ago, then
  1,010, gives 10. `aGapCountsWhatWasMissed`: 1,000, 60 s of silence, 1,190 gives 1,190. `aJumpNeverCounts`: 1,000, then 9,000 a
  second later, then 9,004 gives 1,004. `aWildReadingPutRight`: 1,000, 9,000, 1,005, 1,010, a second apart, gives 1,005.
  `aFigureThatMovesInSteps`: kind running, 1,000 read every half second for 5 s, then 1,016, gives 1,016 and no jump.
  `staleAfterThreeSeconds`. `survivesTheDisk`.
- [ ] `PKG MachineOdometerTests`, implement, 11 pass, commit.

### Task 4: The link's rules, the list's order and the raw record
**Produces:**
```swift
public enum MachineBlock: String, Sendable { case bluetoothOff, notAllowed, notSupported }
public enum MachineLinkState: Equatable, Sendable { case idle, looking(since: Date), joining(UUID, since: Date), joined(UUID),
    reconnecting(UUID, since: Date), blocked(MachineBlock) }
public enum MachineLinkInput: Equatable, Sendable { case open, close, ready, blocked(MachineBlock), picked(UUID), heard(UUID),
    linked(UUID), failed(UUID), dropped(UUID), resume(UUID), letGo, tick }
public enum MachineLinkCommand: Equatable, Sendable { case startRadio, look, stopLooking, join(UUID), rejoin(UUID), leave(UUID) }
public enum MachineLinkRules { public static func step(_ state: MachineLinkState, _ input: MachineLinkInput, now: Date)
    -> (MachineLinkState, [MachineLinkCommand]) }
public struct NearbyMachines { public mutating func heard(id: UUID, name: String?, isConcept2: Bool, signal: Int, at: Date)
    public mutating func rows(known: [UUID], now: Date) -> [Row] }          // Row: id, title, digits, isKnown
public struct MachineRawLog { public mutating func line(_ packet: MachinePacket, at seconds: Double) -> Data? }
```
**Link.** Joining gives up after 10 s, leaves and looks again. **Reconnecting never gives up:** `rejoin` asks for the known
machine directly while `look` runs too, because a PM5 can stay silent after a drop. Radio off while joined is reconnecting. Only
`letGo` ends it. No join without a tap.
**List.** Known machines first, then strongest signal, smoothed (0.3 new, 0.7 old), re-sorted at most every 2 s so a row does not
move under a finger; gone after 6 s unheard. "PM5 430501610 Row" reads "Concept2", "1610". Others show their own name, 24 letters
at most, or "Machine".
**Raw record,** which slice 17 replays: `{"t":12.25,"c":"pm5General","h":"504600"}`, one of each kind a second, plus every packet
where the phase changes or metres fall. 2,000,000 bytes a workout, three workouts kept, sent with "Send trial record". No name or
serial. Heart rate is blanked first: byte 6 of `0032` becomes `FF`, the common standard's becomes `00`; where its place is
unknown, cut the packet at resistance.
- [ ] Failing `MachineLinkRulesTests`, `NearbyMachinesTests`, `MachineRawLogTests`: `aDropNeverEndsTheRow`: joined, dropped, 40
  minutes of ticks, linked, is joined, with no `leave`. `anUnansweredTapGoesBack` at 10 s. `radioOffThenOn` rejoins the same
  machine. `closingStopsLooking`. `rowsDoNotJump`: a stronger signal changes the order at 2 s, not at 1. `knownFirst`.
  `heartRateIsBlanked`: both formats, exact bytes. `theCapHolds`.
- [ ] `PKG 'MachineLinkRules|NearbyMachines|MachineRawLog'`, implement, 8 pass, commit.

### Task 5: Past rows in the history
- [ ] Tests in `SQLiteActivityTrackStoreTests` and `ActivityTrackRouteTests`: `GET /activities/history?kind=rowing` gives
  a row with a track, a Hevy row of 5,000 m and an Apple Health row, and none of them under `running`; `kind=skiing` is still
  refused; `POST /activities/track` takes `rowing` with source `machine`. In `SQLiteHealthActivityStoreTests`: two Health rows
  sharing 95 per cent of their time under different IDs ask before the second pays; the same ID answers `duplicate`. The older
  Hevy and Health rows must fail first, because slice 7 reads only running and walking there. The others may pass at once: they
  hold slice 6's rules to rowing. Prove each by breaking its rule by hand.
- [ ] Implement, `./scripts/test.sh`, commit. Review and merge 14a, release the server. Slice 13 changes `ActivityTrackRoutes.swift`
  too (who may use the track route): whichever comes second joins master and runs both slices' route tests again.

### Task 6: The river
**Produces:**
```swift
// Added to slice 7's types; `JourneyFrame(…kit:yourCycles:…)` itself does not change.
JourneyKit.rowing; JourneyKit.Figure.boat; JourneyKit.Ground.river; PaceUnit.per500Metres    // a walk goes on using the runner
public struct CyclePhase: Sendable { public mutating func advance(cadence: Double?, metres: Double, at: Date) -> Double }
```
Rowing: 4 drawings, 8.5 m a stroke, 29 art pixels a metre as on the road, splits of 1,000 m, each with its pace for 500 m, metres
and /500 m; a press
goes to the next whole second per 500 m, and slides the changed ghost to 20 m ahead as slice 7 does; strokes a minute as the third
figure. Oars follow the machine's stroke rate when it sends one,
else metres; the ghost's always follow its metres. Water always follows metres. No movement, no stroke. The rower faces
backwards, so a beaten ghost is in view.
`usualSpeed` is the kind's reference speed in `ActivityScoring.Rules.v6`, which is what slice 7 already uses for running and
walking; for rowing it is 2:30 /500 m, where "Set a pace" starts with no usual, from 1:15 to 5:00. A strip with no set distance
ends at least one split on. Best distances for rowing are already in `MedalKind.rowing`. The three medals are drawn as boats, board `MedalRow`.
- [ ] Failing tests in `JourneyFrameTests`: 24 a minute for 60 s is 24.0 strokes; losing the rate does not jump the phase; without
  a rate 85 m is 10.0 strokes; the same metres at two stroke rates put the water in the same place; every running figure of slice
  7 is unchanged. `Ghost` tests: 2:17 /500 m is 500 m in 137 s, one press Faster is 2:16.
  `GhostChoicesTests`: with 5,000 m set, the best is named "Your best 5,000 m" and the sort is "Nearest 5,000 m"; no earlier row
  gives Set a pace at 2:30 and Nobody. `RunSplits`: 3,483 m has three splits.
- [ ] Implement. `WatchRunRoadPage` goes on passing `.running` or `.walking`; build the Watch app, mend that page if the new ground
  or figure reaches it, and run slice 13's tests, unchanged.
  Photograph beside `Row`, `RowBehind`, `RowPause`, `RowGhost`, `PadRow` and `PadRowPause` at full size, and mend. Commit.

### Task 7: A row with no machine, start to finish
Slice 6's panel of kinds in `TrainRunSetUp` gains Row, with no Outdoor or Indoor; "How far" goes from 500 to 42,000 m in steps of 500,
or No distance. The kind is `ActivityType.rowing`, saved to Health as `.rowing`,
indoor, with `HKQuantityType(.distanceRowing)` samples and that type added to the write request, so Apple's sheet shows once more.
The Health string in `project.yml` says rows too. The title on the numbers and the finish is "Rowing machine", as
drawn: it goes in `RunCopy`, whose tier allows it. With no live distance there is no ghost, badge, chart or invented figure, on
iPhone and iPad alike: the two-part switch stays, the boat moves at the set pace, else at `usualSpeed`, no metres are shown,
tracked or counted, and the finish asks for them. If slice 12 is in, the Watch is asked to help with `BesideState.Kind.row`, from an
iPad too.
- [ ] Failing tests. `RunPreviewTests` (new, unless slice 6 made it): 5,000 m in 1,360 s is 3,860.29 base XP by
  `performanceDistance`: Endurance 3,860.29, and Back, Hamstrings and Core 1,273.90 each; 50,000 m typed for the same time returns
  "check the distance". `LiveRunTests`: a row with no source sends an empty track, source `typed`, and its boat has moved while
  its metres are nil. If Task 1 found `totalDistance` empty: `HealthWorkoutMappingTests`, a row of 5,000 m with none reads 5,000
  from `statistics(for:)` of `distanceRowing`.
- [ ] Implement. Screen test `testRowWithoutAMachine` in `TrainRowTests`: 5,000 m, row, finish, type 5,000, Save, see the XP land,
  with the practice server stopped and started before Save. Commit. Review and merge 14b.

### Task 8: The Bluetooth link and the list
**Produces:**
```swift
@MainActor protocol MachineLink: AnyObject {
    var onInput: ((MachineLinkInput) -> Void)? { get set }
    var onHeard: ((UUID, String?, Bool, Int) -> Void)? { get set }        // id, name, isConcept2, signal
    var onPacket: ((MachinePacket) -> Void)? { get set }
    func perform(_ command: MachineLinkCommand)
}   // BluetoothMachineLink: CoreBluetooth, main queue, no arithmetic. ScriptedMachineLink: DEBUG, --ironroad-machine=<script>
```
Look with the four services and `CBCentralManagerScanOptionAllowDuplicatesKey`. `rejoin` is
`retrievePeripherals(withIdentifiers:)`, then `connect`. On a PM5 subscribe to `0031`, `0032` and `0033`, then write the rate;
without those, `2AD1`. `linked` is sent once notifications are on. Scripts: `good` (the recording), `leftover`, `drop30`,
`noDistance`, `off`, `refused`, `nothing`, `ski`. `project.yml`: `bluetooth-central` in the phone app's `UIBackgroundModes`, beside
slice 12's
`bluetooth-peripheral`. `NSBluetoothAlwaysUsageDescription` stays as slice 12 left it, which is true of both: "Ironroad uses Bluetooth
to pass your Watch's heart rate from your iPhone to your own iPad, and to read the gym machine you pick."
`MachineListPanel(session:width:)` is an app panel, never a system sheet. `MachineCopy`, registered as `trainMachines`: "Machines
near you". "On a Concept2: press Menu, then Connect. Close ErgData first." "Nothing yet. Press Menu, then Connect on the machine,
and stand next to it." "That machine did not answer. Close any other app joined to it, and try again." "Bluetooth is off. Turn it
on in Control Centre." "Ironroad may not use Bluetooth." with OPEN SETTINGS. "That machine is for something else." "Used before".
"Carry on without a machine" is on every state.
- [ ] Failing `test_missing_bluetooth_purpose_or_mode_fails` in `scripts/tests/test_prepare_testflight.py`, beside slice 12's; the
  `package()`
  helper gains the new mode and words. `python3 -m unittest discover -s scripts/tests -p test_prepare_testflight.py` fails. Add the
  check to `audit`.
  It passes. Make a new baseline for `scripts/verify-push-build-metadata.py`, which refuses any new Info.plist key.
- [ ] Failing `MachineListPanelTests`: `nothingFoundStillLetsYouRow` after 10 s; `eachBlockHasItsWords`; `aSkiMachineIsRefused`
  and let go; `knownMachinesAreRemembered`, ten at most, on this device. `PKG DisplayCopyRegistryTests` with `trainMachines` in
  its required list.
- [ ] Implement. `scripts/regenerate-project.sh`, then `--check`. The Watch app gains no Bluetooth. Photograph each state on both
  devices. Put one signed archive of the branch through the release audit now, not on release day. Commit.

### Task 9: The race on the machine's distance
**Produces:**
```swift
@MainActor @Observable final class MachineSession: RaceDistanceSource {   // kind .machine
    init(link: any MachineLink, known: KnownMachines, now: @escaping () -> Date)
    private(set) var state: MachineLinkState, rows: [NearbyMachines.Row], reading: MachineReading?, odometer: MachineOdometer?
    func open(for kind: MachineKind), close(), pick(_ id: UUID), letGo(), resume(_ saved: SavedMachine)
}
struct SavedMachine: Codable, Equatable { let id: UUID; let odometer: MachineOdometer }   // optional field of RunBody
```
The list opens from set-up only. The total begins at START, with the latest reading as its first, or with the first heard after
it; `backdateSeconds` moves `ActiveClock` and the recorder back, and the track is filled by a straight line. `DistanceReading`
signals: joined is `good`, stale is `lost`, and `DistanceReading.Signal` gains `notShared`. The race is offered wherever a live
distance is, on iPad too.
While `lost` the badge holds the last gap and says "Reconnecting"; then it settles on the truth, and an overtake during the gap
fires once. **Paused:** the other boat rows on, by slice 7's race clock. 10 m more on the machine resumes by itself and those metres count, so the saved figure matches the
monitor. **Finish** freezes the metres; Keep going takes in what the machine counted meanwhile. `SavedMachine` is written with the
track, every 10 s. `MachineRawLogFile` appends Task 4's lines to `machine-<runID>.jsonl` beside slice 6's trial record. If slice
11b is in, `TrainPanelState.Run` gains an optional `activity: ActivityType?` (none means a run), and its figures take their units
from `JourneyKit`.
**The Watch:** while it helps, the iPhone sends `BesideState.race` once a second: planned metres, speed, stroke rate, the ghost's
name, metres
and speed, and the next level marks. `WatchBesideScreen` then shows slice 13's road and numbers pages with `JourneyKit.rowing`, as
`WatchRow` and
`WatchRowPlain` draw them: one level badge on the strip, heart rate and zones its own, the drawing running on between messages for 3 s at
most, as slice 7 does. With no `race`, or no distance shared, it stays slice 12's page.
**As built (28 December 2026, node `sh-train-watch-row-ride`):** the iPhone fills `race` for a row and for a ride out of doors or in,
once something has measured them. It is nil while they are paused, so slice 12's paused page shows and nothing is sent once a second,
and nil from an iPad. Two fields were added, which an older app on either side passes over: `plannedSeconds`, so that the clock leads
where a time was set, and `usualSpeed`, the speed to be quick by, which colours the pace. Speeds go to the thousandth, or "2:02" would
be a second out. `ghostMetresPerSecond` is the ghost's speed just then, not its average. `BesideRoad` (core) runs both on for 3 s. While
Apple says the iPhone is out of reach the page is slice 12's, with "Waiting for iPhone". A touch shows the way back for four seconds,
as PAUSE comes up on the Watch's own run, because the boards have no room for it over the badge. A run or a walk on the iPhone keeps
slice 12's page: no board draws one for them.
- [ ] Failing `MachineSessionTests`, on the scripted link: `figureFollowsTheMachine`; `aThirtySecondDropKeepsTheRow` (same clock,
  missed metres counted, the track never falls); `rowingOnResumesAPause` at 10 m, not 9;
  `joinedPartWayMovesTheClockBack`: START on 1,000 m at 240 s reads 240 active seconds, with 24 track points ending at 1,000;
  `finishStopsTheCountAndKeepGoingCarriesOn`: 1,000 at Finish, 1,020 at Keep going, saves 1,000 or carries on from 1,020;
  `reopenedMidRow` (a new session from the saved body rejoins and ends on the same total); `saveLetsGo`;
  `noDistanceDropsTheGhost`; `aWatchBeatsTheMachine` for heart rate, on iPhone and iPad, and with no other reading the machine's
  shows on both.
  `WatchBesideScreenTests`: a state with 3,483 m, a ghost at 3,473 m and Back 57 at 3,983 m reads "3,483 m", "2:02 /500", "57 in 500
  m" and "+10 m"; no
  message for 3 s holds the boat still; an iPad's state shows no river. For the panel: 3,483 m at 122 s per
  500 m reads "3,483 m" and "2:02 /500 m", and a state without `activity` still decodes.
- [ ] Implement. The practice server's default parts gain `machines`, in `QAServerConfiguration.swift` and `practice_world.py`. By
  `check_train.py phone --test TrainRowTests/…`, on an iPhone 17 Pro and an iPad: `testJoinRowAndSave` (`good`),
  `testDropAndReturn` (`drop30`, app closed and opened part way), `testLastPersonsMetresAreNotMine` (`leftover`), each checking
  the metres saved on the practice server. Commit.

### Task 10: iPad, privacy, release
- [ ] The iPad's row race in `PadTrainRoad`: river across the whole window, figures beneath, heart rate and zones while
  there is a reading, as `PadRow` and `PadRowPlain`; the list is a panel beside the set-up. Width decides, never the device:
  1194×834, 834×1194, 507×834.
- [ ] Privacy policy and audit: a joined machine gives distance, speed, power and heart rate; the server gets the distance; a
  trial record holds the machine's raw figures without heart rate.
- [ ] Do the steps in "The contract for this slice", with the states drawn for "Pictures to draw first" among them.
- [ ] Review the branch, the programme's short check, merge. Release the server, then the app, then add `machines` to
  `IRONROAD_TRAIN_PARTS` in `fly.toml` and deploy: it is on for the owner only. Live check: `GET /train` says `machines` true for
  Ollie, and the list opens on the released app. Release the node `dark`, switched off by
  "waiting for the machines: slice 17's four checks on a real rowing machine". Copy the hands-on list into slice 17's plan. Clear
  the workspace.

## Server, storage and release notes

- No migration, no new route, pinned counts unchanged: only the kinds the history and track take. **Server first,** then the app.
- Switch: the `machines` part of `GET /train`, owner only until slice 17, on from Task 10. Off, the list is not offered and the
  typed row stays under `run`. The way back is to take it out of `IRONROAD_TRAIN_PARTS` and deploy.
- `releases.json`: "Row a boat down a river against your last one, joined to a machine or typing the distance." Never promise that
  a machine will connect.

## Hands-on list

1. Is "Menu, then Connect" the monitor's own wording? Do the four digits match its screen? One tap joins it.
2. Row to the finish: the figure follows the monitor and the saved distance matches it. Once with intervals too.
3. Walk 15 m away and back, then lock the phone for five minutes: the row carries on and the metres are right.
4. Join a monitor showing someone else's piece; join while already rowing; press Menu part way; stop pulling for 20 s.
5. With ErgData joined, does it still appear? Does it let go after Save? A rowing machine that is not a Concept2.
6. The Watch beside the iPhone for a whole row: its boat and metres keep up with the monitor, and both links hold.

## Left for later

A Watch joined straight to a machine. Telling the monitor what to row. Its NFC mark. Ski machines. The
course on the map is slice 16.
