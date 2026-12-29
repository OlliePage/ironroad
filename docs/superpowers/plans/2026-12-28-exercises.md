# Exercises in TRAIN: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A player starts one exercise by itself, a run, walk, cycle, swim or row, outdoors or in the gym, for a distance, a time or neither.

**Two releases.** Each is a card, a branch, a pull request and a release of its own.

| | A player can | Tasks |
|---|---|---|
| **1. A time as well as a distance** | Run or walk for 15 minutes, on iPhone, iPad and Watch | 1 to 5 |
| **2. Exercises** | Start any of the ten exercises, or any one lift, from TRAIN | 6 to 11 |

[The next plan](2026-12-28-one-routine-screen.md) puts the same list beside Routines, in planning and in TRAIN.

**Architecture:** What is there is widened, not copied. A run is a `RunBody` with a kind (`WorkoutRecordingKind`: activity, and whether it is
indoors), recorded by `LiveRun`, drawn by `RunNumbers` and sent by `RunSender`. It gains a planned time beside its planned distance, and six more
kinds. The page an indoor run has today, a clock with nothing to measure, serves every exercise the iPhone cannot measure.

**Tech stack:** Swift 6.4, SwiftUI, HealthKit, Core Location. No new dependency.

**Spec:** [One routine library, and one screen to choose from it](../specs/2026-12-28-one-routine-library-and-screen-design.md),
"Exercises", rules 12 to 19, 21 and 22 as far as TRAIN goes. Pictures `13`, `15`, `16`, `17` and `19`.

**Roadmap nodes,** made with `claim.py --new` when each starts: `sh-train-time-target` (S, after `sh-train-run`) and `sh-train-exercises`
(M, after `sh-train-time-target` and `sh-train-river`).

## Global constraints

- **No server change in release 1.** Release 2 changes only what the server says: names, and `isIndoor` on an earlier run. No migration in either.
- XP does not change. `ActivityScoring` already scores all five, and nothing here touches it or a saved workout.
- An indoor bike's distance earns nothing (`ActivityScoring.scoredDistance`): it is never sent to be scored.
- A distance is never made up. Where nothing measured it, it is typed at the end or left out.
- A run going when the app updates carries on: every new key in `RunBody` and `RunAim` is optional.
- No accessibility work; only `.accessibilityIdentifier`. Words never cut. `Apps/Shared/releases.json` gains one line in each release.
- **The rowing machine is already written.** `claude/sh-train-row`, after `claude/sh-train-river`, adds it as the fifth kind, `rowing` indoors, named "Rowing machine", with its distance in
  metres, its pace for 500 m, its typed distance and the boat on the river. This plan starts from those once they are on master, and adds to them: it does not write them again. Release 2's
  list takes the place of the panel they add it to. Reading a rowing machine (`sh-train-machines`) joins whichever list is on master.
- **What was last set is kept.** `RunAim.kilometresByKind` holds whole kilometres on foot, but steps of 500 m for a row, so a kept 10 is 5,000 m. The new `RunAim` reads both as they were
  meant (task 2, `anOldAimOpens`).
- Builds, tests and waiting: 30 minutes for each release. Run only the filters named here. App code is built once, at the release's own check.
- First opening of each, unless kept from last time:

| | Distance, and its step | Time | Typed at most |
|---|---|---|---|
| Run | 5 km, 1 km | 15 min | 100 km |
| Walk | 3 km, 1 km | 30 min | 100 km |
| Cycle | 20 km, 1 km | 20 min | 300 km |
| Swim | 1,200 m, 100 m | 20 min | 20,000 m |
| Row | 5,000 m, 500 m | 10 min | 100,000 m |

- Time goes by 5 minutes, to the next multiple of 5: from 12, plus is 15 and minus is 10. Typed, from 1 to 720 minutes.
- Words, exactly: `Distance`, `Time`, `No target`; `15 min`; `of 15 min`; `2.7 km in 15 min`; `About 29 min at your usual pace`;
  `Your iPhone measures the distance.`; `Your iPhone times the swim. Enter the distance when you finish.` (`run`, `walk`, `ride`, `row`; `iPad`).

## Review focus

1. **A pause.** Ten minutes run, five paused: the clock says 10:00 of 15 min and the sound comes five running minutes later, not at once. (tasks 1, 3)
2. **The app is closed or crashes near the end of the time.** The sound still comes, and once only. (task 3)
3. **A swim whose distance nobody knows.** Its finish asks, in metres, and Save is grey until there is an answer. It is kept meanwhile, also with the app closed. (task 7)
4. **A fast descent on a bike.** The run's filter drops anything above 12 m/s as a GPS jump, so the ride would come out short. (task 6)
5. **A treadmill run beside an outdoor one.** Neither one's usual pace or last target appears on the other's page. (tasks 2, 8)

---

# Release 1: a time as well as a distance

### Task 1: A run knows its time

**Files:** modify `Sources/IronroadCore/Train/WorkoutRecording.swift`, `RunBody.swift`, `RaceState.swift`, `RunPreview.swift`; create
`Tests/IronroadCoreTests/WorkoutTargetTests.swift`.

**Interfaces, produced:**

```swift
public enum WorkoutTarget: Codable, Sendable, Equatable { case metres(Double), seconds(Double), none }

extension RunBody {
    // init gains `plannedSeconds: Double? = nil` after `plannedMetres`; both are stored, so a kept run of today's app still opens.
    public var target: WorkoutTarget
    /// 0 to 1 along the line. Time goes by the active clock. Nil with no target, or no distance yet for one.
    public func reached(at now: Date) -> Double?
    /// Where the flag stands: the distance set, or what the time will come to at the pace so far. Nil with neither.
    public func flagMetres(at now: Date) -> Double?
    /// When the time will be up if nothing stops it. Nil while paused, once finished, once told, or with no time set.
    public func timeIsUp(from now: Date) -> Date?
    public var toldTimeIsUp: Bool?
}
extension RaceState { public func strip(_ instant: /* as today */, flagMetres: Double?) -> RunStrip }
```

`flagMetres` for a time is `metres × plannedSeconds / activeSeconds`. The strip divides every place by it, so you stand at exactly the share of the
time that has gone, and the ghost and the levels stand where they will be met. `RunPreview.pay` uses `flagMetres` in place of `plannedMetres`, so a
15 minute run trains Endurance from its first step, as a 5 km one does. The five callers of `race.strip(` pass `body.flagMetres(at:)`.

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func theTimeFillsTheLine()      // 15 min set, 1,870 m at 10:30 → reached 0.7, strip.you 0.7, strip.hasFlag
@Test func aPauseStopsIt()            // 10:00 active, 5:00 paused → reached 0.667; timeIsUp nil while paused, +300 s once resumed
@Test func pastTheTimeItStaysFull()   // 16:00 of 15 → reached 1, strip.you 1, timeIsUp nil
@Test func aKeptRunOfTodaysAppOpens() // JSON without the new keys → target == .metres(5_000), plannedSeconds nil
@Test func aLongTimeIsEnduranceFromTheStart() // 15 min set, 60 s and 200 m in → lead == .endurance, as with 5 km set
```

- [ ] **Step 2:** `./scripts/test.sh --filter WorkoutTargetTests`. Expected: does not compile.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run it with `RunBodyTests|RunPresentationTests` added. Expected: all pass.
- [ ] **Step 5:** Commit: `A run can be set by time`.

### Task 2: What is chosen before START

**Files:** modify `Apps/Shared/Orchestration/RunPresentation.swift` (`RunAim`, `RunNumbers`), `RunCopy.swift`, `Sources/IronroadCore/Train/GhostChoices.swift`,
`RaceWords.swift`, `Apps/Shared/Train/RunsToRace.swift`; test `RunPresentationTests.swift`.

**Interfaces, produced:**

```swift
public struct RunAim {                       // each kind keeps its own choice, distance and time
    public enum Choice: String, Codable, CaseIterable, Sendable { case distance, time, none }
    public var choice: Choice
    public var target: WorkoutTarget
    public var words: String                 // "5 km", "1,200 m", "15 min", "No target"
    public var typedUnit: String?            // "km", "m", "min"; nil with no target
    public mutating func step(_ by: Int)
    @discardableResult public mutating func type(_ words: String) -> Bool   // false, and nothing changed, for what is no number or past the limits
    public func about(_ secondsPerKilometre: Double?) -> String?            // "About 29 min at your usual pace"; nil without a pace or a target
}
extension GhostChoices { public static func usual(_ history: [RunHistoryItem]) -> Double? }   // made public: the page and "Your usual" never differ
extension RaceWords { public static func reach(pace: Double, seconds: Double) -> String }      // "2.7 km in 15 min"
extension RunNumbers { public let isTimed: Bool; public let ofTime: String?; public let line: Double? }   // "of 15 min"; the share, where there is no race to draw it
```

`GhostChoices.offers` and `RunsToRace` take `target: WorkoutTarget` in place of `plannedMetres`. With a time, "Your best" and the medals choose as
they do with no distance. The usual pace shows on the outdoor pages in release 1, and on the rest once history says which
were indoors (task 8). The two indoor names become `Treadmill run` and `Treadmill walk`.

An aim kept by today's app has only `kilometresByKind`: 0 becomes `No target`, and anything else that distance.

- [ ] **Step 1: Write the failing tests.** Change `aim()`, which pins "No distance", and add:

```swift
@Test func threeChoices()     // a run: .distance "5 km"; .time "15 min", step(1) "20 min", type("12") "12 min", step(1) "15 min", type("12") then step(-1) "10 min"
@Test func eachKindKeepsItsOwn()   // outdoor run set to 15 min, treadmill run still "5 km"; kept and read again, both as they were
@Test func anOldAimOpens()    // {"outdoor": 0} → .none; {"outdoor": 8} → .distance, "8 km"; a row kept as 10 → "5,000 m"
@Test func nonsenseIsRefused()     // type("") , type("0"), type("900") in minutes → false and unchanged; type("5.5") in km → "5.5 km"; type("5,5") the same
@Test func aPaceForATime()    // offers(target: .seconds(900), pace: 330) → "Set a pace" says "2.7 km in 15 min"; with .metres(5_000) → "27:30 for 5 km"
@Test func theClockLeads()    // RunNumbers of a 15 min run at 10:30: clock "10:30", ofTime "of 15 min", isTimed, distance "1.87"
```

- [ ] **Step 2:** `./scripts/test.sh --filter 'RunPresentationTests|GhostChoicesTests'`. Expected: does not compile.
- [ ] **Step 3:** Implement. **Step 4:** Run it again. Expected: all pass.
- [ ] **Step 5:** Commit: `Distance, Time or No target before a run`.

### Task 3: The time is up

**Files:** modify `Apps/Shared/Train/LiveRun.swift`, `LocalRestAlert.swift`, `RestAlerting.swift`, `Apps/iOS/Train/RunRecording.swift`, `Apps/watchOS/Train/WatchTrainWiring.swift`;
test `AppsTests/iOS/LiveRunTests.swift`.

`LocalRestAlert` takes the request and category it uses, so that a run's alert (`train.time-up`, `TRAIN_TIME_UP`) and a rest's never replace each
other. `LiveRun.Services` gains `timeAlert: (any RestAlerting)?`. `LiveRun.start` takes `target: WorkoutTarget` in place of `plannedMetres`.

`LiveRun` sets the alert for `body.timeIsUp(from: now)` at START, on resuming and when a kept run is taken up again; cancels it on pause, FINISH and
discard. When the moment passes it sets `toldTimeIsUp` and writes the draft. In front it is the sound and tap that a finished rest makes; behind, a notice:
title `15 min done`, body `Keep going, or press FINISH.` The run is never ended or paused by it.

- [ ] **Step 1: Write the failing tests,** with a recording alert, as `RestAlerting` is faked today:

```swift
@Test func itIsSetAtTheEndOfTheTime()     // START with .seconds(900) → set once, endsAt start + 900
@Test func aPauseTakesItBack()            // pause at 600 s → cancelled; resume at 900 s → set for 1,200 s
@Test func itIsToldOnce()                 // past the moment, then taken up again from the disk → toldTimeIsUp, no second set
@Test func theRunGoesOn()                 // two minutes past → stage still .going, the clock 17:00
```

- [ ] **Step 2:** Implement. These run in release 1's one check, not before.
- [ ] **Step 3:** Commit: `A run says once that its time is up`.

### Task 4: The pages on iPhone and iPad

**Files:** create `Apps/iOS/Train/TrainTargetPicker.swift`; modify `TrainRunSetUp.swift`, `TrainRunNumbers.swift`, `TrainRunRace.swift`, `TrainRunHost.swift`, `LiveRunSource.swift`.

- `TrainTargetPicker(aim: Binding<RunAim>, about: String?)` is pictures 15 and 17: three choices, then minus, the figure and plus. Pressing the figure opens
  the number pad in its place, with the unit beside it; Done, or START, takes it. `No target` leaves the figure's space empty, so nothing below it moves.
  Identifiers `train.target.distance`, `.time`, `.none`, `.less`, `.more`, `.figure`. It takes the place of "How far" in `TrainRunSetUp`.
- On the way, picture 16: with `isTimed` the clock has the big figure and `ofTime` beside it, and the distance goes first in the row below.
- With no distance measured, `RunNumbers.line` is drawn under the clock as the same line and flag, without levels.

- [ ] **Step 1:** Implement. **Step 2:** Commit: `The run's pages have a time`.

### Task 5: The Watch, and release 1

**Files:** modify `Apps/watchOS/Train/WatchRun.swift`, `WatchRunSetUp.swift`, `WatchRunNumbersPage.swift`, `WatchRunRoadPage.swift`; test `Tests/IronroadAppOrchestrationTests/WatchRunPresentationTests.swift`.

"How far" over the drum becomes a button that goes through `Distance`, `Time` and `No target`. The crown turns kilometres or 5 minutes. With `No target` the
drum is empty and the crown turns the pace, if one is lit. On the way the clock leads as on the iPhone, and the wrist is tapped once when the time is up.

- [ ] **Step 1: Write the failing test** `theDrumFollowsTheChoice()`: `.time` gives a drum from 5 to 720 by 5 that says "15 min"; `.none` gives none.
- [ ] **Step 2:** `./scripts/test.sh --filter WatchRunPresentationTests`. Expected: fails. Implement. Run it again. Expected: passes.
- [ ] **Step 3:** Add to `releases.json`: `Run or walk for a time as well as a distance, on iPhone, iPad and Watch.`
- [ ] **Step 4: One build and one short check,** as the player would, on the iPhone simulator with a simulated run. Run `LiveRunTests` once in the same build. Set a 1 minute
  outdoor run; press Pause and go on; watch the line reach the flag; hear it once; keep going; FINISH; Save. Then a treadmill walk by time. Look at the Watch's set-up page.
- [ ] **Step 5:** Release: the app only, by "A release in 20 minutes". Release the node and tear down.

---

# Release 2: Exercises

### Task 6: Ten exercises

**Files:** modify `Sources/IronroadCore/Train/WorkoutRecording.swift`, `RunDistanceFilter.swift`; `Apps/Shared/Orchestration/RunPresentation.swift`, `RunCopy.swift`; create `Tests/IronroadCoreTests/WorkoutKindTests.swift`; test `RunDistanceTests.swift`.

**Interfaces, produced:**

```swift
extension WorkoutRecordingKind {
    /// Run, Walk, Cycle, Swim, Row, each outdoors first.
    public static let exercises: [[WorkoutRecordingKind]]
    public var family: String      // "Run", "Walk", "Cycle", "Swim", "Row"
    public var choice: String      // "Outdoors", "Treadmill", "Gym bike", "Open water", "Pool", "Machine"
    public var name: String
    public var isMeasured: Bool    // outdoors, and not a swim
    public var hasRoad: Bool       // a run, a walk or a row: there is no drawing of the others on their way
    public init?(templateID: String)
}
public struct WorkoutSpeed { public static func words(metres: Double, seconds: Double, activity: ActivityType) -> (figure: String, unit: String) }
extension RunDistanceFilter { public init(activity: ActivityType) }   // fastest: 12 m/s on foot, 30 on a bike, 8 in a boat; kept with it, 12 when a kept one has none
```

| | Outdoors | In the gym | Hevy's exercise |
|---|---|---|---|
| Run | Outdoor run | Treadmill run | `AC1BB830`, `243710DE` |
| Walk | Outdoor walk | Treadmill walk | `33EDD7DB` (outdoors) |
| Cycle | Outdoor cycle | Gym bike | `D8F7F851`, `213AB238` |
| Swim | Open water swim | Pool swim | `B60A678F` (pool) |
| Row | Outdoor row | Rowing machine | `0222DB42` (machine) |

`RunAim.kinds`, five by then, becomes these ten and `RunCopy.name` becomes `kind.name`. `WorkoutSpeed` is what `MedalWords` says today, moved: `/km` on foot, `km/h` on a
bike, `/500 m` rowing, `/100 m` swimming. Splits by kilometre are shown on foot only.

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func tenOfThem()        // the names above, in that order; isMeasured for exactly the four outdoors that are not a swim
@Test func hevysOwnAreThese() // each ID in the table gives its kind; a bench press gives nil
@Test func aFastDescentCounts()   // 25 m/s for 20 s, fixes 5 m out: 500 m ± 25 for .cycling; far less for .running, which is why
@Test func eachHasItsSpeed()  // 20 km in 50 min → "24", "km/h"; 2,000 m in 8 min → "2:00", "/500 m"; 1,200 m in 28 min → "2:20", "/100 m"
```

- [ ] **Step 2:** `./scripts/test.sh --filter 'WorkoutKindTests|RunDistanceTests'`. Expected: does not compile. **Step 3:** Implement.
- [ ] **Step 4:** Run it with `RunPresentationTests|MedalWordsTests` added. Expected: all pass. **Step 5:** Commit: `Ten exercises, outdoors and in the gym`.

### Task 7: Recording and saving them

**Files:** modify `Apps/iOS/Train/AppleWorkoutRecorder.swift`, `RunRecording.swift`, `GPSDistanceSource.swift`, `Apps/Shared/Train/RunSender.swift`, `Apps/Shared/Orchestration/RunPresentation.swift` (`RunFinish`), `Sources/IronroadCore/Train/RunPreview.swift`; test `RunPresentationTests.swift`, `LiveRunTests.swift`.

- **Health.** Each kind has its own activity and distance type (walking and running, cycling, swimming, rowing). A pool or open water goes in the swim's metadata. Permission is
  asked at START, for that kind's types only. The sentences Apple shows, in `project.yml`, name rides, swims and rows too. If Apple refuses a live session of that kind, the workout is written from Ironroad's own clock, which the recorder does today.
- **What is sent.** The outing has its kind: `.cycling`, `.indoorCycling` (never a distance), `.swimming`, `.rowing`. A gym bike's distance goes in the track and to Health, and is nil in
  `HealthActivitySubmission`. The track is always sent, with 0 m and no points where no distance is known: it is what says "Treadmill" to the server.
- **Without a distance.** Mended on 28 December 2026: this plan had every kind saved without one, and paid by its time. Ollie, asked what Save should do when nothing measured the distance, chose:
  "Ask for a distance first: Save stays grey until you turn the crown to put in how far you went". So the finish asks how far on every device, with no XP until there is an answer.
  The rule is `RunBody.needsDistance`, and `RunFinish.asksHowFar` is true wherever Save waits for it. Less than 10 m measured reads 0.00 and is no distance.
  A gym bike alone is asked and does not wait: its distance earns nothing, and Ollie chose "Save either way" for it.
- **The road** is offered only where `kind.hasRoad`.

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func aSwimIsAskedForItsMetres()   // 28 min, nothing typed → asksHowFar, not canSave, no total; 1,200 m typed → canSave and a total
@Test func aGymBikesDistanceEarnsNothing()   // 20 min with 5,000 and with 8,000 m typed → the same total
@Test func aTypedSwimIsPaidByIt()         // 1,200 m in 28 min → total == the scorer's performanceDistance
// LiveRunTests, run in the release's check:
@Test func whatIsSentOfAGymBike()         // submission.distanceMetres nil, outing .indoorCycling with none, track isIndoor with 8,000 m and no points
```

- [ ] **Step 2:** `./scripts/test.sh --filter RunPresentationTests`. Expected: the new ones fail. **Step 3:** Implement. **Step 4:** Run it again. Expected: all pass.
- [ ] **Step 5:** Commit: `A ride, a swim and a row are recorded and saved`.

### Task 8: The server names them

**Files:** modify `Sources/IronroadPersistence/SQLitePastEfforts.swift`, `SQLiteActivityIdentity.swift`, `SQLiteActivityReceipts.swift`, `SQLiteActivityTrackStore.swift`, `Sources/IronroadCore/Train/ActivityTrack.swift`; test beside `SQLiteActivityTrackStore`'s own tests.

Where a workout has a track, its title in the Log and in history is `WorkoutRecordingKind.name`, worked out as it is read (`shownTitle`): the stored title is never
rewritten, because a saved workout's kept copy is checked against it. A title that is not the plain name of the activity is the player's or Hevy's, and stays. `RunHistoryItem` gains `isIndoor: Bool?`, nil from an older
server. A track may already have a distance where the record has none (`distancesAgree`), which is what a gym bike needs. The app works out a kind's usual pace from the last ten of
that kind alone.

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func theLogSaysTreadmillRun()       // record + track isIndoor → "Treadmill run"; the same without a track → "Running"
@Test func aGymBikeKeepsItsDistance()     // record with no distance, track of 8,000 m, .cycling, indoors → recorded, titled "Gym bike"
@Test func noDistanceAtAll()              // track of 0 m and no points for a swim → recorded, "Open water swim", no medal, not offered to race
@Test func theTwoPacesStayApart()         // three treadmill and three outdoor runs → isIndoor on each item, and two different usual paces
```

- [ ] **Step 2:** `./scripts/test.sh --filter 'ActivityTrack|PastEfforts'`. Expected: the new ones fail. **Step 3:** Implement. **Step 4:** Run it again. Expected: all pass.
- [ ] **Step 5:** Commit: `The Log says which kind of run it was`.

### Task 9: The two pictures

**Files:** `gym-bike.png` (57 by 59) and `rowing-boat.png` (64 by 64) from `design/concepts/2026-12-28-one-routine-screen/art/`, into the exercise pictures by the way `docs/art/visual-standard.md` gives; modify `Apps/Shared/ExercisePicture.swift`, `Sources/IronroadCore/ActivityType+Picture.swift`, `ExerciseArtworkCoverage.swift`.

`WorkoutRecordingKind.pictureName` gives each of the ten its picture. The open water swim and the pool swim share one, as drawn.

- [ ] **Step 1:** Test `everyKindHasAPicture()`: ten names, and each is in the asset catalogue. `./scripts/test.sh --filter ExerciseArtwork`. Expected: fails.
- [ ] **Step 2:** Add them. `python3 tools/art/validate_art.py` and the filter. Expected: both pass. **Step 3:** Commit: `A gym bike and a rowing boat`.

### Task 10: The list and the page

**Files:** create `Apps/iOS/Train/ExercisesList.swift`, `ExercisePage.swift`; modify `TrainScreen.swift`, `TrainPage.swift`, `TrainPlace.swift`, `TrainRunHost.swift`, `TrainRunSetUp.swift`, `Apps/iOS/Pad/PadTrainPage.swift`, `Apps/Shared/Train/LiveWorkoutStore+Exercises.swift`; test `LiveWorkoutStoreTests`.

**Interfaces, produced, and used by the next plan:**

```swift
/// Pictures 13 and 14 below the switch. It knows nothing of what happens next.
struct ExercisesList: View { let open: (WorkoutRecordingKind) -> Void; let openAll: () -> Void }
/// Pictures 15, 17 and 18. `ghosts` is nil but for a measured run or walk that starts now.
struct ExercisePage: View { @Binding var aim: RunAim; let ghosts: RunsToRace?; let button: String; let press: () -> Void; let back: () -> Void }
extension LiveWorkoutStore { func start(only listing: TrainExerciseListing) async throws }   // titled by the exercise, and in it at once
```

- The Run tile on TRAIN becomes `Exercises` and opens the list. The panel for changing the kind goes from the run page. The list is always there, so a player with routines can do one lift.
- `ExercisePage` is `TrainRunSetUp` with the kind's name, `TrainTargetPicker`, the picture where there are no ghosts, the sentence on measuring, and `Last time, 21 December: 1,200 m in 28 min`.
- All exercises is the app's `ExerciseListScreen`. One in task 6's table opens its own page; any other starts, as the whole workout.
- iPad: the list on the right with START, the page on the left (picture 19). Nothing is measured, so it says "Your iPad" and asks at the end.
- Identifiers: `train.exercises`, `train.exercises.run.outdoor` and so on, `train.exercises.all`.

- [ ] **Step 1: Write the failing test** `oneLiftIsTheWholeWorkout()`: `start(only: bench)` → title "Bench Press", one exercise, `routineID` nil; with no signal and figures kept, it still starts.
- [ ] **Step 2:** Implement. The test runs in the release's check. **Step 3:** Commit: `Exercises on TRAIN`.

### Task 11: Release 2

- [ ] **Step 1:** `releases.json`: `Start one exercise by itself: run, walk, cycle, swim or row, outdoors or in the gym.`
- [ ] **Step 2: One build and one short check.** Run `LiveRunTests` and `LiveWorkoutStoreTests` once in that build. On iPhone: a gym bike for 1 minute, saved with no distance; a pool swim of
  1,200 m typed; an outdoor cycle with a simulated ride. Read each in the Log by its name. All exercises, one bench press, discarded. On iPad: open the list and one page.
- [ ] **Step 3:** The rehearsal on a copy of the live data, which must show the Log's old titles unchanged. Then release by "A release in 20 minutes", the server first.
- [ ] **Step 4:** Release the node and tear down.

## Calls made without asking

Ollie sees these with the plan.

- ~~A workout with no distance can be saved.~~ Ollie decided otherwise on 28 December 2026: Save waits until the player has said how far, but for a gym bike (task 7).
- On the Watch one button goes through the three choices, because three do not fit beside the drum. The Watch records runs and walks only, as now.
- "Your best" and the medals choose by distance alone, so with a time set they are as they are with no distance.
- A swim from Hevy counts as a pool swim, and Hevy's rowing as the machine.
