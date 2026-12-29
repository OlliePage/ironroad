# Race your medals: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** gold, silver and bronze for the three fastest efforts at each distance, a climb at the finish when one is won, and each medal a ghost on the road.

**Architecture:** one pure rule, `Medals`, in `Sources/IronroadCore/Train/` ranks efforts. The server and the app both ask it, so they cannot
disagree. The server works medals out when it is asked and stores nothing. On the road each medal is an ordinary `Ghost` from slice 7.

**Tech stack:** Swift 6, SwiftUI `Canvas`, Hummingbird, GRDB, Swift Testing.

**Spec:** [Race your medals](../specs/2026-12-28-medal-ghosts-design.md), approved by Ollie on 28 December 2026. Boards: the last four sections of
<https://claude.ai/artifact/SVHzxQ8PJ5HyLCqJKuoeh9>, from "Racing your medals". Pictures: `design/concepts/train/09*.png`.

## Parts, cards and order

| Part | Card | What a player gets | Waits for |
|---|---|---|---|
| A. The rule (Tasks 1 and 2) | `in-train-medal-rules`, S | Nothing yet | Nothing |
| B. Kinetics at a run's finish | Inside slice 6: [plan 06](2026-12-27-train-06-record-a-run.md), Task 14b | The approved forge after a run | `sh-forge-muscle-blows` |
| C. Medals in the Log and History, and the climb (3 to 6) | `sh-train-medals`, L | Release 1 | Slice 7 released |
| D. Medals on the road (7 to 9) | `sh-train-medals-road`, L | Release 2 | C |
| E. Watch, rowing, iPad and bicycle, map (10) | Inside slices 13 to 16 | The same there | D |

Slice 7 is changed before it is built, in [its own plan](2026-12-27-train-07-race-the-ghost.md): a list of ghosts, the stone on the ghosts' scale, "Your best" from
`Medals`, one read of past efforts, and rows 58 high.

## Global constraints

- **What the live data holds today** (a copy from 28 December 2026): no runs, one 1,000 m row, five rides that share no distance, one walk over 1 km.
  **So no medal exists yet.** A player's first screens are `MedalNew` and `MedalNone`, and the first medal comes from their second effort at a distance.
  So those two are tried first in every check.
- The boards are the contract, as in every slice: a fresh agent who built none of it compares each screen with its board.
- No medal pays XP, and nor does an older workout. No migration, no table, no new route. An older app ignores the new fields.
- No accessibility work. `.accessibilityIdentifier` only.
- Figures belong to `Medals`. No view, route or query ranks anything itself.
- Nothing on the strip or the map is moved sideways. Up or down only: 12 points for the first, 6 for each one after it.
- 30 minutes a day on a branch for all builds, tests and waiting. Only the tests for what changed; one build and one short check before each release.
- Never touch the forge's files. They belong to `sh-forge-muscle-blows`.

## Review focus

1. Five 1 km intervals logged as sets in Hevy: one medal at most, at 1 km, and none at 5 km for their sum. Tasks 1 and 3.
2. A gold is deleted from the Log: silver becomes gold at the next look, on the row, in History and in the picker. Task 3.
3. The app closes during the climb, or the workout is sent twice: the XP and chest still come, and the climb does not play again. Task 6.
4. Three medals and you all within 20 m in the first minute: every medal can be seen on the strip, none moved along it. Tasks 2 and 8.
5. A medal's track has not arrived when START is pressed: START does not wait, and that ghost runs at its average pace. Task 7.

---

### Task 1: The rule

**Files:** create `Sources/IronroadCore/Train/Medals.swift`; test `Tests/IronroadCoreTests/MedalsTests.swift`.

**Produces:**
```swift
public enum Medal: String, Codable, Sendable, CaseIterable { case gold, silver, bronze }
public enum MedalKind: String, Codable, Sendable, CaseIterable {
    case running, walking, rowing, swimming, outdoorCycling, indoorCycling
    public init?(_ activity: ActivityType, isIndoor: Bool)                    // nil for everything else
    public func distance(of metres: Double) -> Double?                       // the one distance an effort belongs to
}
public struct MedalEffort: Codable, Sendable, Equatable, Identifiable {
    public let id: String, workoutID: String, startedAt: Date, raceSeconds: Double, metres: Double
}
public struct MedalHolder: Codable, Sendable, Equatable { public let medal: Medal, distance: Double, effort: MedalEffort }
public struct MedalOffer: Sendable, Equatable {
    public enum Prompt: Sendable, Equatable { case again(metres: Double), anyTwice }
    public let distance: Double, best: MedalEffort, holders: [MedalHolder], isElsewhere: Bool, prompt: Prompt?
}
public struct Medals: Sendable, Equatable {
    public init(_ efforts: [MedalEffort], kind: MedalKind)
    public func ranked(at distance: Double) -> [MedalEffort]                 // quickest first, one for each workout
    public func holders(at distance: Double) -> [MedalHolder]                // gold first, none to three
    public func medals(ofWorkout id: String) -> [MedalHolder]                // the best first
    public func offer(planned metres: Double?) -> MedalOffer?                // nil with no efforts
    public func win(ofWorkout id: String) -> MedalWin?                       // Task 2
}
```
Rules the spec leaves open, decided here:
- An effort shorter than 95 per cent of the shortest distance counted (1 km; 500 m rowing; 200 m swimming) has none. So 960 m is a 1 km run and 760 m is not.
- Too quick to be real, and ignored: running 2:30 /km, walking 3:30 /km, rowing 1:09 /500 m, swimming 0:49 /100 m, cycling 70 km/h.
- Paces are compared to a tenth of a second per kilometre, so a tie is a tie whatever the last decimal says.
- "Nearest" is by metres; the shorter when equal. "Done most often" counts workouts; when equal, the one done last.
- With no medal anywhere, "Your best" is at the distance set if there is an effort there, else at the nearest distance that has one.

- [x] Write the failing tests. The 47 runs come from `design/contract/train/source/RunPick.dc.html`, copied into the test as date, km and seconds.
  At 6 km: gold 23 July, silver 22 December, bronze 4 September. Two runs: gold only. Three: gold and silver. One: no holder, and it is still the best.
  A tie keeps the older. 10.4 km is 10; 6.4 km is 6.5; 5.3 km is 5.5; 21 km is the half marathon; a 5,900 m row is 6,000; an 820 m swim is 800.
  Gold removed: silver takes it. Five 1 km efforts in one workout: one place. 6 km in 14 minutes is ignored. An indoor ride and an outdoor one have different kinds.
  `offer`, one test for each row of the spec's "When medals are missing" table, and one for no distance set.
- [x] `swift test --filter MedalsTests`, expect "cannot find 'Medals' in scope". Implement, pass, commit.

### Task 2: What was won, and where markers stand

**Files:** create `Sources/IronroadCore/Train/MedalWin.swift`, `Sources/IronroadCore/Train/MarkerStack.swift`; tests `MedalWinTests.swift`, `MarkerStackTests.swift`.

**Produces:**
```swift
public struct MedalWin: Codable, Sendable, Equatable {
    public let medal: Medal, distance: Double, workouts: Int                 // workouts at that distance, this one included
    public let before: [MedalHolder], after: [MedalHolder]                   // who stood on the steps, and who does now
    public let lastPlace: Int?                                               // of the workout before this one, 1 is quickest
    public var story: Story { get }                                          // worked out from the rest
    public enum Story: Codable, Sendable, Equatable { case first, upFrom(place: Int, medal: Medal?), fastest(place: Int, of: Int) }
}
public struct StripMarker<ID: Hashable & Sendable>: Sendable, Equatable { public let id: ID, x: Double, gap: Double }  // gap: you minus them
public struct PlacedMarker<ID: Hashable & Sendable>: Sendable, Equatable { public let id: ID, x: Double, lift: Double } // lift: up is negative
public enum MarkerStack {
    public static func place<ID>(_ markers: [StripMarker<ID>], you: Double, width: Double, touching: Double) -> [PlacedMarker<ID>]
}
```
`story`: `first` when nobody held a medal at this distance before. Else `upFrom` when the workout before it stood second to tenth and lower than this one does now;
its medal is nil when it held none, so third of three reads "Up from third last time" and never "from bronze". Else `fastest`. The words are the view's.

`MarkerStack` is the boards' own rule. Nearest to you first; a marker nearer than `touching` to you, or than `touching - 3` to one already placed on its side, goes one
step further out. The first step is 12, each later one 6. In front of you is up, behind is down. `x` never changes except to stay between 0 and `width`.

- [x] Failing tests. Win: a new bronze; bronze to silver; gold; first medal; last time better; last time eleventh; third of three; a slower second run wins nothing; two
  medals in one workout play the better. Stack: at every 10 m of a 6 km run with three medals at 5:33, 5:38 and 5:41 and you at 5:35, on a 342-point strip, each `x` is its real
  metres to half a point and no two markers share a place; the side always follows the gap.
- [x] `swift test --filter 'MedalWinTests|MarkerStackTests'`, expect missing types. Implement, pass, commit. Release `in-train-medal-rules` as `dark`,
  switched off by "nothing asks for a medal until the Log shows them".

### Task 2b: Workouts from before Ironroad

Card `in-train-older-workouts`. Ollie, 28 December 2026, asked whether older Apple Health workouts should count with no XP: "Yes, count them".

The server already keeps a list of Health outings that pays no XP, `diary_outing`, and slice 7's `readActivityEfforts` already reads it. So the
app sends the older ones there: runs, walks, rides, rows and swims with a distance, each as its date, distance and time. No table, no route, no screen.

- **They tick no diary task**, because a finished tier pays a reward. An outing counts there only if it ended after the player's first workout, or in
  the 31 days before it arrived, which is every one sent until now.
- **Asked for by the server.** `GET /diaries` says `wantsOlderOutings` only to a player whose Train has `run` on, which today is Ollie alone. "Recorded
  workouts" must be on too. They go once for each device and account; if a batch fails, the next visit starts again.
- **Before Train is opened to anybody else** they must be asked first, and the privacy policy must say so. Ollie's yes was for their own history.
- Older ones have no points along the way here. Slice 7 reads those from Health on the phone when one is raced.

- [x] Failing tests, then code: `SQLiteDiaryStoreTests`, `TrainRouteTests`, `PhoneDiaryStoreTests`. Release as `dark`, switched off by "running is not switched on yet".
- [ ] Slice 7, Task 4, when it reads the list: two devices' copies of one run are two rows **in the same table**, under different IDs. They are one effort there too
  (starts and ends within 2 s), or one run takes gold and silver. (Done with Task 3 below.)

### Task 3: The server says which

> **As built, 28 December 2026** (card `sh-train-medals`), where slices 6 and 7 had moved the code:
> - `readActivityEfforts` is gone. `readPastEfforts` is the one read, and `medalEfforts(_:_:)` makes the efforts of one kind from it. `PastEffort` and `RunHistoryItem` also know the ID the Log
>   lists the workout under (`entryID`, `workoutID`), so a run that is part of a Hevy workout has its medal on that workout's row.
> - `MedalHolder` carries its `kind`, so a page can say "2,000 m". `MedalReading` is part of `ActivityTrackStore`, and `MedalReplies` (`Sources/IronroadServer/`) puts the medals on the Log, on a
>   page and on the answer to a saved run. Only a player whose Train has `run` on is given any, so nobody new sees them. A reading that fails is logged, and the reply goes without.
> - Two devices' copies of one run are told by their times alone (both ends within 2 s). The first stands, unless their distances clearly differ: then the later one is a correction and stands.

**Files:** create `Sources/IronroadPersistence/SQLiteMedals.swift`; modify `Sources/IronroadCore/WorkoutPayloads.swift`, `ActivityTrack.swift`, `HealthActivities.swift`,
`SQLiteActivityTrackStore.swift`, `Sources/IronroadServer/ActivityTrackStore.swift`, `WebhookRouter.swift`, the route that answers `POST /activities/health`; tests
`Tests/IronroadPersistenceTests/SQLiteMedalsTests.swift`, `Tests/IronroadServerTests/TrainRouteTests.swift`.

**Consumes:** slice 7's `readActivityEfforts(kind:in:for:) throws -> [MedalEffort]`, the one read of past efforts from Ironroad, Hevy and Health.
**Produces:**
```swift
extension WorkoutSummaryPayload { public var medal: MedalHolder? }            // the best one; like `hasNewBest`, put on after the read
extension WorkoutDetailPayload { public var medals: [MedalHolder]? }
extension RunHistoryItem { public let medal: Medal?, distance: Double? }      // distance: the group it is listed under
extension HealthActivityReceiptPayload { public let medal: MedalWin? }        // nil while "Same activity?" is unanswered
protocol MedalReading { func medals(among entryIDs: [String], for user: UserID) async throws -> [String: [MedalHolder]] }
```
- [ ] Failing tests: a Log row, its page and its History row name the same medal for a run from each source; a swim and a row have theirs; a lift has none; five 1 km sets give one
  medal at 1 km and nothing at 5 km; deleting the gold moves the others up; a pending double has none; another player's efforts never count; the same body sent twice answers with
  the same win; a payload with no `medal` still decodes, and slice 6's app decodes one that has it.
- [ ] `swift test --filter 'SQLiteMedalsTests|TrainRouteTests'`, expect missing members. Implement; put medals on the list where `hasNewBest` is put on (`WebhookRouter.swift`, `GET /workouts`).
- [ ] (built with a speed test of its own in `SQLiteMedalsTests`; not measured on a copy of the live data) The 200-row Log and a 200-row History page each stay under 50 ms on a copy of the live data with 600 made-up runs added. Commit.

### Task 4: Pictures

**Files:** create `tools/art/train_medals.py`, `design/concepts/train/art/medals/`; add to `Apps/iOS/TrainRunAssets.xcassets`: `TrainMedalGold`, `TrainMedalSilver`, `TrainMedalBronze` (overhead),
`TrainCoinGold`, `TrainCoinSilver`, `TrainCoinBronze`, `TrainMedalSteps`.

- [x] (28 December 2026, card `sh-train-medal-climb`) Take the seven from the boards' own drawings, clean them to the art checklist, pass `python3 tools/art/validate_art.py`, look at each at its real size on the road's and the Log's
  background, and send Ollie one sheet. The dark "To win" coin and the ghosts' tints are made in code from these and slice 7's figure, so they need no picture.
- [x] Add every board named in the spec to `design/contract/train/`, with what each must show, under this plan's two cards. Commit. (Slices 17 and 18 there. `MedalPage`, `PadMedalGold` and
  `PadMedalDone` were never on the canvas and are drawn from the app's own art. `MedalWatch` and `MedalWatchWon` are slice 23; `MedalMap`, `MedalRow` and `MedalPad` join with the slices that build them.)

### Task 5: The Log and History

> **As built:** History and the picker are both in `TrainGhostPicker.swift`; there is no `TrainRunHistory.swift`. `MedalWords` is in `Sources/IronroadCore/Train/` and its tests are `MedalWinTests`.
> A page's line also gives the pace, "5:35 /km", from the drawing `MedalPage`, which no board had.

**Files:** create `Apps/iOS/Train/MedalMark.swift`, `Apps/Shared/Train/MedalWords.swift`; modify `Apps/iOS/PhoneAdventureLogScreen.swift`, `Apps/iOS/Pad/PadLogParts.swift`, `Apps/iOS/Train/TrainRunHistory.swift`,
`Apps/iOS/Train/TrainGhostPicker.swift`, `Apps/Shared/Orchestration/RunCopy.swift`; test `AppsTests/iOS/MedalWordsTests.swift`.

**Produces:** `MedalMark(medal:size:)`; `MedalWords.name(_ distance: Double, kind: MedalKind) -> String` ("6 km", "6.5 km", "Half marathon", "Marathon", "2,000 m", "750 m"),
`.title(_ holder:, kind:)` ("Silver, 6 km"), `.story(_ win:, kind:)` ("Up from bronze last time", "Up from fourth last time", "Second fastest of 10", "Fastest of 10", "Your first medal at 6 km").

- [ ] Failing tests of the words, one for each form above, and places up to "tenth".
- [x] Log rows as `MedalLog`: the coin where lifting has its rosette, on iPhone and iPad; the workout's page says "Silver, 6 km". A workout with both shows both, rosette first.
- [x] History as `MedalHist`: the medal in every order; "Fastest" grouped by distance, the set one first. "Last time" and "Your best" wear theirs.
- [ ] Photograph each beside its board and mend. Commit.

### Task 6: The climb

> **Built early, 28 December 2026** (Ollie: "yes" to starting on the artwork and the climb before the run's finish exists), card `sh-train-medal-climb`: `MedalClimb`, `MedalWords`
> (in `Sources/IronroadCore/Train/`, not `Apps/Shared`), `MedalClimbView`, `MedalArt` with the metals' tints, and `TrainRunAssets.xcassets`, made by `tools/art/train_run_assets.py`. The catalogue
> also has slices 6 and 7's `TrainRunFar`, `TrainRunGround`, `TrainRunPaused`, `TrainRunStride` and `TrainRunFireworks` under the names their plans give, so those slices add only `TrainRunStone`.
> Look at it with `--ironroad-ui-smoke --ironroad-demo-medal-climb <bronze|silver|gold|first>`, and `--ironroad-train-moment <ms>` to hold it still. What is left here is its place in the
> finish: `RunSaveStep`, `MedalDone`, iPad and the photographs beside the boards with the real finish round them.
> **As built in the finish:** "climb owed" lives in memory with the finish page (`LiveRun.owesClimb`), not in `RunSaveStep`. The finish never comes back once the app has been closed, so nothing
> could play it later. An answer that was lost and asked for again still plays it once. On an iPad on its side the whole climb is inside the picture (`PadMedalGold`), each of its pixels a
> whole number of the screen's (`MedalClimbPlace`). In one column it goes on below the picture as on iPhone, far enough to hide the run's figures whole.
> Three things differ from the boards: the spinning medal never shows its number backwards, the steps have no gaps between their bricks, and the fireworks have no faint disc behind them.

**Files:** create `Sources/IronroadCore/Train/MedalClimb.swift`, `Apps/iOS/Train/MedalClimbView.swift`; modify `Apps/iOS/Train/TrainRunFinish.swift`, slice 6's `RunSaveStep.swift`; tests
`Tests/IronroadCoreTests/MedalClimbTests.swift`, `AppsTests/iOS/LiveRunTests.swift`.

**Produces:** `MedalClimb(win:)` with `seconds: Double` (bronze 3.3, silver 4.0, gold 4.9) and `frame(at: Double) -> Frame`: where each figure stands, the glow, sparks, rays and the medal's
flight, all from the time alone, so any moment can be photographed. Times and places come from the boards' own script.

- [x] Failing tests: at 0 the steps hold `before`; at the end they hold `after`, you among them; a step nobody holds is empty throughout; the frame at any second equals one built without those before it;
  a win with no `before` (first medal) works.
- [ ] (built; the joined app found that the XP never came in after the climb, mended 28 December in `0b8528973`, to be proved by `testMedalsRunAlongAndOneIsWon`) Order at the finish: Save, climb, XP, forge, chest. `RunSaveStep` keeps "climb owed" from the accepted answer until it has started, so it plays once: a second copy of the answer, a closed app or
  the result opened again from the Log never plays it twice. A tap skips to its last frame. With no signal it waits with "XP waiting".
- [x] After it, "Silver, 6 km" and the story stay over the foot of the map, as `MedalDone`. No win: the finish is exactly slice 6's.
- [x] iPad: the same, in the place the map has at the finish, in slice 6's own iPad layout.
- [ ] A light tap on each step, a firm one with the medal; sound follows the Sound switch. Run it on the simulator for each medal, photograph 0.5, 1.5 and 3 s beside the boards. Commit.
- [ ] **Release 1.** One build and one short check on the practice server: two runs at 3 km, the second quicker, climb to gold, then see it in the Log and History; delete it and see it gone. Then
  `releases.json`: "Your three fastest at each distance now wear gold, silver and bronze." Release `sh-train-medals`.

### Task 7: Switching them on

**Files:** create `Sources/IronroadCore/Train/MedalGhosts.swift`, `Apps/iOS/Train/MedalSwitches.swift`; modify `Apps/iOS/Train/TrainGhostPicker.swift`, `TrainRunSetUp.swift`, `Apps/Shared/Train/LiveRun.swift`,
slice 6's `RunBody.swift`; tests `Tests/IronroadCoreTests/MedalGhostsTests.swift`, `AppsTests/iOS/LiveRunTests.swift`.

**Consumes:** `Medals.offer(planned:)`, slice 7's `Ghost`. **Produces:** `RunBody.medals: [MedalGhost]?` (`medal`, `ghost`), missing in an older envelope;
`MedalGhosts.make(_ holders: [MedalHolder], on: Set<Medal>, main: Ghost?) -> [MedalGhost]`, which leaves out an effort the main ghost already is and gives the main ghost that medal's mark.

**As built** (28 December 2026): the medals live in `RaceState` (`medals`, set by `race(medals:)`, missing in an older run), not in a second list on `RunBody`, because
`RaceState` is the one list of metres that the road, tabs, strip, figures and chart already read. `MedalGhosts.make(_:on:tracks:)` builds them and `Ghost.runID` says which past
run a ghost replays, so whoever is run with wears its medal also when it is changed part way through. The offer comes from `GhostChoices.medals`, which "Your best" uses too.

- [ ] Failing tests: off until switched on; the choice is kept for each kind on the device and not for another account; the main ghost that is also silver is one figure and its switch reads "With you"; a medal
  switched on at 10 minutes stands at its own 10-minute metres, with no head start; a track that fails to load gives an average-pace ghost and START has not waited; closed and opened mid-run keeps all.
- [x] "Also on the road" as `MedalPick`, and `MedalTwo`, `MedalOne`, `MedalNear`, `MedalNone`, `MedalNew` from `offer`'s holders, `isElsewhere` and `prompt`. Not shown indoors or where slice 7 hides "Run with". Commit.

### Task 8: On the road

**Files:** modify `Sources/IronroadCore/Train/JourneyFrame.swift`, `GhostGap.swift`; `Apps/Shared/Train/JourneyScene.swift`; `Apps/iOS/Train/TrainRunRoad.swift`, `TrainRunStrip.swift`, `TrainGapChart.swift`,
`TrainRunNumbers.swift`, `TrainRunPaused.swift`; tests `JourneyFrameTests.swift`, `RunStripTests.swift`.

**Consumes:** slice 7's `JourneyGhost` list and `GhostScale`; `MarkerStack.place`.

**As built:** `RunStrip.places(width:)` stacks the coins, `JourneyFrame.Edge.row` the tabs, `RunBody.medalLines(at:)` gives the chart's lines, and `MedalTurn` the turn of the coin. The
files are `Apps/iOS/Train/JourneyScene.swift` (which has the road), `TrainRunStrip.swift` (strip and chart), `TrainRunNumbers.swift` and, for the paused switches, `TrainRunRace.swift`.

- [ ] Failing tests: one list of metres feeds road, tabs, strip, numbers and chart, so at every 10 m of a 6 km run a medal is in front on all of them or behind on all; a medal beyond 48 m is a tab and no figure; tabs at
  one edge never overlap; a medal is on the same side of the level's stone on the road as on the strip; passing one turns it over once in 0.7 s and says nothing.
- [ ] Draw as `MedalRun`, `MedalNumbers` and `MedalPause`: tint, overhead medal, tabs, strip, thin chart lines that never change the scale, one row of gaps, the last three splits. With "Nobody" the chart has no medal lines.
- [ ] (photographed beside the boards; the processor and the five distances are still to be measured) A 60-second run with three medals stays under 10 per cent of one processor on the simulator. Photograph at 0, 2, 14, 46 and 60 m and beside the boards; mend. Commit.

### Task 9: Release 2

- [ ] One journey, joined to slice 7's `TrainGhostTests`: switch on two medals, start, pass one, pause, switch the third on, finish, save, climb, see the new medal in the Log. One build, one short check, one review, the contract's `gate`.
- [ ] `releases.json`: "Take your gold, silver and bronze runs along as extra ghosts on the road." Release `sh-train-medals-road`. Send Ollie the road with three medals from the released build.

### Task 10: Later slices, a line in each plan

13: `MedalWatch` and `MedalWatchWon`, with the switches last set on the iPhone; no edge tabs. Written on 28 December 2026 as card `sh-train-watch-medals`:
the switches cross with the connection (`WatchMedalSwitches`), as the heart's figures do, and only a run or a walk that the Watch itself measures has medals. 14: `MedalRow`, the three as boats. 15: `MedalPad`, and indoor and outdoor rides apart.
Rows and rides use the run's finish, so the climb and the forge come with it. 16: `MedalMap`, `MarkerStack` along the route.

**Built on 28 December 2026** (`sh-train-medals-everywhere`, slice 22 of the contract): `MedalRow`, `MedalPad` and `MedalMap`. The boats lie further
apart than runners (gold 16 art pixels up, silver 9, bronze 5), a coin and a name stand over the rower and not over the boat, and a road of 1,100
points or more has everything written larger. Nothing in the medals themselves changed.

## Left for later

Racing a swim. The fastest 5 km inside a longer run. "This one doesn't count". This year's medals only.
