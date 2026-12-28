# One screen for planning and TRAIN: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Choosing what to do is one screen, with Routines and Exercises, whether it is opened from a day in the week or from TRAIN.

**Two releases,** after [Exercises](2026-12-28-exercises.md). Each is a card, a branch, a pull request and a release of its own.

| | A player can | Tasks |
|---|---|---|
| **3. One screen** | Plan and train from the same list and the same routine page; START does what was planned | 1 to 8 |
| **4. Exercises in the week** | Add "Treadmill run, 15 min" to Monday, and find it ticked in TRAIN on Monday | 9 to 11 |

**Architecture:** The list is one pure model, `ChooserModel`, made from what the server already sends for each place, and one view that draws it.
Which of the two ways in it was is a value, `ChooserWay`, which decides the words, how many may be ticked and what the button does. On the server,
a finished workout settles one plan instead of a whole day, and TRAIN is told which plan is today's and can start it as it was planned.

**Tech stack:** Swift 6.4, Hummingbird, GRDB, SwiftUI. No new dependency.

**Spec:** [One routine library, and one screen to choose from it](../specs/2026-12-28-one-routine-library-and-screen-design.md),
Part 2, rules 1 to 12, 18, 20 and 22. Pictures `01` to `06`, `11` to `14`, `18` and `19`.

**Roadmap nodes:** `sh-one-routine-screen` (release 3), and `sh-plan-exercises` (M, after it), made with `claim.py --new` when it starts.

## Global constraints

- **No migration.** A plan is a JSON body and a logged workout keeps its own; both gain optional keys. The previous server must read every plan this one writes.
- **An older app must still read every plan.** `XPForecastPlanKind` gets no new case, because an older app refuses the whole list over a word it does not know.
- An app sends a new key only to a server that has said it takes it: `planID` only for a plan the server named in `GET /train`. The server is released first.
- What a saved workout earned does not change. Forecasts change only where two workouts were planned for one day.
- TRAIN opens with no signal, as now, from the copy on the device: the list, what is planned today and its changes.
- The new controls follow TRAIN's switch. A player who may not lift in TRAIN sees planning's list with nothing new but its place in the app's frame.
- No accessibility work; only `.accessibilityIdentifier`. Titles wrap and are never cut. `releases.json` gains one line in each release.
- Builds, tests and waiting: 30 minutes for each release. Run only the filters named here. App code is built once, at the release's own check.
- Words, exactly: `ADD TO MONDAY 28`, `TRAIN NOW`; `Routines`, `Exercises`; `Planned for today`, `Longest since you did it`; `Add to Monday`, `START`; `THIS WEEK`.

## Review focus

1. **Finishing the morning's workout must not remove the evening's,** in the week, Home, the reminders or the Watch. (task 1)
2. **A page that leaves one plan out before asking what is still ahead.** Two places do. The workout that settled that plan would then settle another. (task 1)
3. **The planned routine was changed, or deleted, after it was planned.** START begins today's routine with the changes that still fit, or the plan's own copy. (task 2)
4. **START with no signal** still has the sets changed for today. (tasks 2, 5)
5. **Something ticked in planning, then TRAIN is opened.** One place's ticks never show in the other. (task 4)

---

# Release 3: one screen

### Task 1: One finished workout settles one planned workout

**Files:** modify `Sources/IronroadServer/XPForecastService.swift`, `XPForecastService+Train.swift`, `XPForecastPastSessions.swift`, `Sources/IronroadPersistence/SQLiteXPForecastStore.swift`, `Sources/IronroadCore/Train/LoggedWorkout.swift`, `Sources/IronroadServer/TrainRoutes.swift`; test `Tests/IronroadPersistenceTests/XPForecastServiceTests.swift`.

**Interfaces, produced:**

```swift
extension LoggedWorkoutSubmission { public let planID: String? }          // optional key of POST /train/workouts, up to 64 bytes
extension XPForecastPastSession { public let planID: String?; public let routineID: String? }   // nil for Hevy's and Health's
extension XPForecastService {
    /// The plans no session has settled, in their order.
    static func waiting(_ plans: [XPForecastPlanRecord], after sessions: [XPForecastPastSession]) -> [XPForecastPlanRecord]
    func stillAhead(leavingOut planID: String? = nil, at: Date, calendar: XPForecastCalendar, for: UserID) async throws -> [UpcomingPlan]
}
```

Sessions are taken oldest first, and each settles one plan of its own day that `settles` allows: the plan it was started from, else one of the routine it was done from, else the first
by planned time and then by when it was added. `settles` itself stays, with its rule that Health's record settles only a plan of that activity. `stillAhead` reads all the plans itself and
leaves one out **after** the matching, so its six callers cannot get that wrong.

- [ ] **Step 1: Write the failing tests.** `workoutSettlesToday` and `savedAfterTheWorkout` pin the old rule: change them to this one. Add:

```swift
@Test func eachFinishSettlesOne()          // 09:00 and 17:00 planned; one workout at 11:00 → the 17:00 waits; a second at 18:00 → none
@Test func theOneItWasStartedFrom()        // morning push, evening legs; a workout with legs' planID at 11:00 → push waits
@Test func elseTheSameRoutine()            // the same with no planID and routineID "legs" → push waits
@Test func leavingOneOutChangesNoOther()   // one workout done; the page of the settled plan → the other still counts beside it
@Test func aRunLeavesTheLift()             // Health's run settles the planned run, and nothing else, however many lifts wait
```

- [ ] **Step 2:** `./scripts/test.sh --filter XPForecastServiceTests`. Expected: the changed and the new ones fail.
- [ ] **Step 3:** Implement. **Step 4:** Run it with `XPForecastNudgeServiceTests|TrainRouteTests` added. Expected: all pass.
- [ ] **Step 5:** Commit: `A finished workout settles one planned workout, not the day`.

### Task 2: TRAIN knows today's plan, and starts it as it was planned

**Files:** modify `Sources/IronroadServer/TrainService.swift`, `TrainRoutes.swift`, `XPForecastService+Train.swift`, `Sources/IronroadCore/Train/TrainPayloads.swift`, `LiveWorkout.swift`; test `TrainServiceTests.swift`, `TrainRouteTests.swift`.

**Interfaces, produced:**

```swift
public struct TrainPlannedToday: Codable, Sendable, Equatable {
    public let planID: String
    /// The library's, which may stand under another ID now. Nil when it has been deleted, and for a past session.
    public let routineID: String?
    public let title: String
    public let xp: Double?          // with the changes made for the day
}
extension TrainHomePayload { public let planned: [TrainPlannedToday]? }     // those still waiting today, the first first; nil from an older server
extension TrainStartPayload { public let planID: String? }                  // kept in LiveWorkout, sent with the finished workout
// GET /train/plans/:planID → TrainStartPayload. GET /train/past/:pastSessionID → TrainStartPayload. Both need `energy`, as /train/routines/:id does.
```

- A plan starts the routine as the library has it now, with `RoutinePlanAdapter.overrides(_:movedFrom:to:)` moving the day's changes onto it, the rule "Update" has. With the routine gone it
  starts the plan's own copy, and `routineID` is nil. `suggested` stays as it is for older apps.
- A past lifting workout starts with its exercises, sets and reps, and the weights last lifted. Its `routineID` is the library's routine whose "last time" it would count as (`TrainService.runs(of:)`), else nil.

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func theDaysChangesAreStarted()      // 3 × 8 at 80 kg, planned with set 1 at 82.5 → targets 82.5, 80, 80; planID kept
@Test func aChangedRoutineTakesThemAlong() // an exercise added in front since → the change is still on the bench
@Test func aDeletedRoutineStillStarts()    // deleted → home.planned has it with routineID nil, and START gives the plan's copy
@Test func twoToday()                      // two plans → planned has both in order; after one is done, only the other
@Test func aPastWorkoutAgain()             // reps as they were, weights as last lifted, routineID of the routine it was done from; of a deleted one, nil
@Test func anothersPlan()                  // a friend asks for the owner's plan → 404
```

- [ ] **Step 2:** `./scripts/test.sh --filter 'TrainServiceTests|TrainRouteTests|PlayerRouteAccessTests'`. Expected: does not compile. **Step 3:** Implement. **Step 4:** Run it again. Expected: all pass.
- [ ] **Step 5:** Commit: `START does what was planned`.

### Task 3: Push, Pull and Legs can be planned

**Files:** modify `XPForecastService.swift` (`libraryPayload`, `offered`); test `XPForecastServiceTests.swift`.

A player with no routines who may lift in TRAIN gets the three ready-made ones in `GET /forecast/routines`, in one group with no folder, each with its estimate, and can plan one.

- [ ] **Step 1: Write the failing test** `threeToStartInPlanningToo()`: none of their own → three, and one can be planned and started; with TRAIN off, or with one routine, none of the three.
- [ ] **Step 2:** `./scripts/test.sh --filter XPForecastServiceTests`. Expected: fails. **Step 3:** Implement. **Step 4:** Run it again. Expected: passes.
- [ ] **Step 5:** Commit: `The ready-made routines are in planning too`.

### Task 4: One model for the list

**Files:** create `Apps/Shared/Orchestration/ChooserModel.swift`, `Tests/IronroadAppOrchestrationTests/ChooserModelTests.swift`; `XPForecastPickGroup` and `XPForecastPick` in `XPForecastPlanScreen.swift` go into it.

**Interfaces, produced:**

```swift
public enum ChooserWay: Equatable, Sendable { case planning(day: Date), training }
public enum ChooserPick: Hashable, Sendable { case routine(String), pastSession(String), plan(String) }   // plan: today's whose routine is gone

public struct ChooserModel: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable { public let id: ChooserPick; public let title, meta: String; public let xp: String?
        public let reason: String?; public let isTicked, isFromHevy, isNew, isNewer, hasPage: Bool }
    public struct Group: Equatable, Sendable, Identifiable { public let id, title, summary: String; public let isTicked: Bool; public let rows: [Row]; public let empty: String? }
    public let topLine, button: String
    public let canPress, goesBack: Bool
    public let groups: [Group]
    public let opensAt: ChooserPick?
    public let xp, week, weekKinetics: String?

    public init(way: ChooserWay, home: TrainHomePayload?, library: XPForecastRoutineLibraryPayload?, past: XPForecastPastSessionListPayload?,
                ticked: Set<ChooserPick>?, search: String, newIDs: Set<String>, now: Date, calendar: XPForecastCalendar)
    /// Planning adds to what is ticked; training puts it in place.
    public static func tick(_ pick: ChooserPick, in ticked: Set<ChooserPick>, way: ChooserWay) -> Set<ChooserPick>
}
```

- `ticked` is nil until the player ticks something. Training then ticks by rule 1: the first of `home.planned`, else the longest since it was done, else the first. Planning ticks nothing.
- Training's rows come from `home`, which is on the device, and take their XP from `library` when it has been read for today. Planning's come from `library`, as now. The order in a folder is the library's in both.
- **This week** in training is `weekXP` and the ticked one's XP, less the XP of today's first plan unless that is the one ticked. `weekKinetics(adding:)` follows. Nil without a reading, and then the line is left out.

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func theSameListBothWays()       // the same library → the same groups, titles, order and XP; only topLine, button, goesBack and ticks differ
@Test func trainTicksTodaysPlan()      // planned → ticked, "Planned for today", opensAt it; none planned → oldest done, "Longest since you did it"
@Test func trainTicksOnePlanningSeveral()
@Test func theWeekIfDoneNow()          // week 50,000 with today's 8,000 in it: the planned one ticked → 50,000; another of 6,000 → 48,000
@Test func withNoSignal()              // home only → every row, no XP, START can be pressed, no week
@Test func aPlanWhoseRoutineIsGone()   // a row of its own above the folders, with the plan's title, ticked
@Test func aSearch()                   // finds in both, and what is ticked but not found stays ticked
```

- [ ] **Step 2:** `./scripts/test.sh --filter ChooserModelTests`. Expected: does not compile. **Step 3:** Implement. **Step 4:** Run it again. Expected: all pass.
- [ ] **Step 5:** Commit: `One list for planning and TRAIN`.

### Task 5: The screen on iPhone

**Files:** create `Apps/iOS/Chooser/ChooserScreen.swift`, `ChooserRow.swift`, `ChooserSwitch.swift`; modify `XPForecastPlanScreen.swift`, `TrainPage.swift`, `TrainScreen.swift`, `TrainPlace.swift`, `Apps/iOS/Pad/PlanPlace.swift`, `PhoneRootScreen.swift`, `Apps/Shared/Train/LiveWorkoutStore.swift`, `LiveWorkoutFiles.swift`; delete `TrainRoutineList.swift` and the parts of `TrainScreen.swift` it replaces.

- `ChooserScreen(way:, model:, place:)` is pictures 01, 02 and 13: the line at the top, the switch, New routine beside Routines, the tally, search with refresh, the groups, and the button. The tally, the search,
  the update line and the row are moved from `XPForecastRoutinePicker` with their looks as they are. Under Exercises it is `ExercisesList`, from the plan before.
- In planning it takes the week's place in the app's frame, with the arrow back; the pop-up and `XPForecastPickerSheet` go. In TRAIN it is the tab. The big card, both tiles, the levels in reach under them and `RoutineListPage` go.
- Until release 4, Exercises is in TRAIN alone, and planning has no switch: nothing is offered there that cannot be planned.
- `LiveWorkoutStore.start(planID:)` and `start(pastSessionID:)` stand beside `start(routineID:)`. `LiveWorkoutFiles` keeps a start under its plan's ID too, read when TRAIN comes to the front, so START has the day's changes with no signal.
- The choice of Routines or Exercises is remembered for each way in until the app is closed.
- Identifiers: `chooser`, `chooser.routines`, `chooser.exercises`, `chooser.row.<id>`, `chooser.open.<id>`, `chooser.press`, `chooser.back`. The UI tests that name the old ones move to these.

- [ ] **Step 1: Write the failing test** in `LiveWorkoutStoreTests`: `aPlanStartsWithNoSignal()`: kept under its plan ID, then no signal → the changed weight, and `planID` in what is sent.
- [ ] **Step 2:** Implement. The test runs in the release's check. **Step 3:** Commit: `Planning and TRAIN open the same screen`.

### Task 6: The routine's page from both

**Files:** modify `Apps/iOS/Train/RoutinePage.swift`, `RoutineHost` in it, `XPForecastRoutineScreen.swift` (its routine page goes; the reveal and compare screens stay), `PlanPlace.swift`.

`RoutinePage` takes `button: String` and `press: () -> Void` in place of `start`. It shows the exercises, sets, minutes, `Last time 42,646 XP` and the levels in reach. From planning the button is `Add to Monday`, and it
goes back to the list with the routine added. A past session opens the same page, for reading only. A past run opens the run page with that run to race; a past swim, cycle or row opens its exercise.

- [ ] **Step 1:** Implement. **Step 2:** Commit: `A routine's page is the same from the week and from TRAIN`.

### Task 7: The iPad and the Watch

**Files:** modify `Apps/iOS/Pad/PadPlanPage.swift`, `PadPlanRoutines.swift`, `PadTrainPage.swift`, `PadTrainRoutine.swift`; `Apps/watchOS/Train/WatchTrain.swift`, `WatchRoutineListScreen.swift`.

- iPad: `ChooserScreen` is the right-hand column in both. On the left is the week, or the ticked routine with its levels in reach (picture 06). Dragging a row to a day stays, in planning only.
- Watch: the order in `WatchTrain.listed` moves to `TrainHomePayload.listed(new: Set<String>) -> [TrainRoutineCard]` in `TrainPayloads.swift`, which puts
  `home.planned` first. The Watch writes `Planned for today` under its name and starts it by its plan. Its look stays.

- [ ] **Step 1: Write the failing test** `todaysPlanIsFirst()` in a new `Tests/IronroadCoreTests/TrainHomeOrderTests.swift`: two planned → both first and in order; none → the suggested one; what is new straight after.
- [ ] **Step 2:** `./scripts/test.sh --filter TrainHomeOrderTests`. Expected: does not compile. Implement. Run it again. Expected: passes. **Step 3:** Commit: `The iPad and the Watch choose the same way`.

### Task 8: Release 3

- [ ] **Step 1:** `releases.json`: `Planning a workout and starting one now use the same screen.`
- [ ] **Step 2: The rehearsal** compares, on a copy of the live data, the routines, last times and saved plans, as for the library. The forecast may differ only on a day with two plans; it prints how many such days there are.
- [ ] **Step 3: One build and one short check.** Run `LiveWorkoutStoreTests` once in that build. On iPhone: add two routines to today with one weight changed; open TRAIN, see the first ticked, START, the changed weight is there; finish it;
  the second is still planned and is now ticked. Open the same routine's page from both. Turn the network off, START, discard. On iPad: tick in each. On the Watch: today's plan is first.
- [ ] **Step 4:** Release by "A release in 20 minutes", the server first. Release the node and tear down.

---

# Release 4: Exercises in the week

### Task 9: The server plans an exercise

**Files:** modify `Sources/IronroadCore/XPForecastPayloads.swift`, `XPForecastService.swift`, `XPForecastPastSessions.swift`, `XPForecastRoutes.swift`, `Sources/IronroadPersistence/SQLitePastEfforts.swift`; test `XPForecastServiceTests.swift`.

**Interfaces, produced:**

```swift
public struct PlannedExercisePayload: Codable, Sendable, Equatable { public let kind: WorkoutRecordingKind; public let target: WorkoutTarget; public let name: String }
extension XPForecastPlanCreateRequest { public let exercise: PlannedExercisePayload? }   // exactly one of the three
extension XPForecastPlanPayload { public let exercise: PlannedExercisePayload? }
extension XPForecastRoutineLibraryPayload { public let takesExercises: Bool? }           // how the app knows it may offer them
extension TrainPlannedToday { public let exercise: PlannedExercisePayload? }
// GET /forecast/exercise?activity=&indoor=&metres=|seconds= → XPForecastRoutineEstimatePayload, for "≈3,070 XP" before it is added
```

It is stored as a past session is: kind `pastSession`, title `Treadmill run, 15 min`, with evidence made from the target. So the previous server and an older app both read it, show its name and forecast it. The evidence is
the target and the player's usual pace for that kind. With no usual pace, a time is estimated by the scorer from the time alone, and a distance at the scorer's reference speed. With no target it is not estimated, and says so as an
exercise without a weight does. It is settled by `settles` as any planned activity: a finished run settles a planned run, whichever kind.

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func aTreadmillRunOnMonday()     // .seconds(900) → title "Treadmill run, 15 min", an estimate, no sets to change
@Test func atTheUsualPace()            // ten treadmill runs at 5:45 → 15 min is priced as 2,609 m; outdoor runs at 5:00 change nothing
@Test func neverDone()                 // gym bike, 20 min → priced by the time; .none → not estimated, and the week's XP is as before
@Test func anOlderAppReadsIt()         // today's app's own decoder over the new list → every plan, this one a past session with its title
@Test func doneOnTheDay()              // a run from Ironroad on Monday settles it; a walk does not
@Test func nonsenseIsRefused()         // 0 minutes, 721 minutes, 400 km, an activity not among the ten → 400
```

- [ ] **Step 2:** `./scripts/test.sh --filter XPForecastServiceTests`. Expected: does not compile. **Step 3:** Implement.
- [ ] **Step 4:** Run it with `TrainRouteTests|XPForecastNudgeServiceTests` added. Expected: all pass. **Step 5:** Commit: `An exercise can be planned`.

### Task 10: The apps

**Files:** modify `Apps/iOS/Chooser/ChooserScreen.swift`, `Apps/iOS/Train/ExercisePage.swift`, `XPForecastPhoneStore.swift`, `ChooserModel.swift`, `XPForecastPlanScreen.swift`, `Apps/iOS/Pad/PadPlanDayPane.swift`, `Apps/watchOS/Train/WatchRun.swift`; test `ChooserModelTests.swift`.

- Planning has the switch when `takesExercises` is true. A kind opens `ExercisePage` with no ghosts, its estimate, and `Add to Monday`, which goes back to the week with it added (pictures 14 and 18).
- On its day it shows as any planned workout, with no sets to open. Pressing it opens its page, to change the target or remove it.
- In TRAIN, a planned exercise is what rule 1 ticks when it is first today. The screen then opens on Exercises, with that kind marked `Planned for today`, and its page is already set to the target.
- The Watch's run page opens at a run or a walk planned for today. It does not list the others, which it cannot record.

- [ ] **Step 1: Write the failing tests** `aPlannedRunIsTicked()` (first today → opens on Exercises, that kind marked, target 15 min; second today → Routines, as the first is a routine) and `noSwitchOnAnOlderServer()`.
- [ ] **Step 2:** `./scripts/test.sh --filter ChooserModelTests`. Expected: fails. **Step 3:** Implement. **Step 4:** Run it again. Expected: passes. **Step 5:** Commit: `Plan a run, a ride or a swim`.

### Task 11: Release 4

- [ ] **Step 1:** `releases.json`: `Plan a run, walk, cycle, swim or row for a day, by distance or time.`
- [ ] **Step 2: One build and one short check.** Add a 15 minute treadmill run and a routine to today. Open TRAIN: the run is ticked and set to 15 minutes. START, FINISH, type the distance, Save. The run is done in the week, and the routine waits.
- [ ] **Step 3:** The rehearsal, which also opens the new copy with today's server and lists the plans. Then release, the server first. Release the node and tear down.

## Calls made without asking

Ollie sees these with the plan.

- A finished run settles a planned run whether it was on a treadmill or outdoors. Changing your mind about where should not leave it unfinished.
- For an exercise never done before, the XP shown for a time is what the time alone pays, so it is likely to be low. It says "about" as every forecast does.
- Between releases 3 and 4, Exercises is in TRAIN and not yet in planning.
