# Train 04: Records

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ironroad knows four kinds of record for every weighted lift, says so quietly the moment one falls, and shows them all on
the lift's own page.

**After it, a player can** see the rosette move along the rep strip as the weight changes, see one line naming the record they
have just beaten, find the rest of that workout's records at the finish, open a lift to see its four records, and read a true
sentence from their own history while they rest.

**Architecture:** One pure rule in `IronroadCore` decides every record. The server runs it over the whole Log to fill slice 1's
empty record marks, to list a saved workout's records and to fill the lift's page. The phone runs the same rule over the marks and
the sets logged since, so the pop-up and the finish cannot disagree. Nothing new is stored: every record is worked out from sets
already kept.

**Spec and programme links:** [design](../specs/2026-12-27-train-in-ironroad-design.md) ("Lifting", "Rest between sets", "What the
app does when something happens", "Record pop-up", "Quiet rules"); [programme](2026-12-27-train-0-programme.md) (rows 4 and 5,
"Laid in slice 1" point 4: `TrainRecordMarks`, empty until now). Boards in `design/concepts/train/`: `01-lifting.png` (strip, row
and pop-up), `05-ipad.png`, `03b-finish-and-level-up.png`, `03-before-and-after.png` (the TRAIN tile).

**Roadmap nodes,** one for each pull request, each claimed when its work starts (`releaseExemption` worded as on `sh-watch-first`):

1. `in-train-records` (depends on `sh-train-finish`, `sh-train-rest-road` and `sh-train-holds`): **the rule and the server** (Tasks 1
   to 4). Changes no screen. Released `dark`, switched off by "no screen shows the records until sh-train-records".
2. `sh-train-records` (depends on the first): **the screens** (Tasks 5 to 9). Released as soon as it is in.
3. `sh-train-lift-page` (depends on the second): **the lift's own page** (Task 10). A release of its own.

**Names.** Those of [slice 1](2026-12-27-train-01-log-a-lift.md) and [slice 2](2026-12-27-train-02-the-finish.md) are used as
their plans give them; `RestLine`, `RestRoad.Moment` and the rest road's screens are those of
[slice 3](2026-12-27-train-03-rest-and-holds.md). None was built when this was written, so Task 1 begins by correcting this plan
against the merged code. The contents below do not change.

## As it was built (28 December 2026)

Read this before the tasks: where the two differ, this is what the code does.

- **Tasks 1 to 3, 5, 7 and 8** are in the first release. `LiveRecords` stands in `game/sources/IronroadCore/Train/` with the pill's
  `RecordLine`, not in `app/sources/Shared/Train/`: a line has no weight, since the pill never says one.
- **Task 4 and its half of Task 9** are built on `sh-train-history-lines`, on top of the line that the first release made on the phone
  from last time's sets. There is one rule for both, `LiftHistoryFacts`:
  - The server sends `history` on an exercise's marks, already in the order to say it. An app without it, or a server without it, goes on
    with last time's sets alone: a year ago, a long gap, last time's best.
  - **One line a lift in a workout**, as released, with the ID `history:<template ID>`. Not one for each kind: somebody who has lifted for
    a year has five that are always true, and they would push out every fact about a muscle.
  - What is news goes first: a round number of days, a year ago to the day, a long gap, a run of rises. The others are nearly always true
    (a year ago this week, last time, best set, added, first time, tonnes), so they **take turns**: each day the lift is done, the next one
    leads. "Rarest first" alone would say the same line every week.
  - **The words changed where the plan's could be false.** The app knows when a lift was first logged, not first done. A set logged today
    may already have passed a best, a run or a total, so those say "before today". What was added is counted to the last time, not to the
    best ever, which may be long lost. See the table in Task 4.
  - A round number of days is said once a set of it is logged, since only then is it today's. Until then the strip has no other line of
    that lift's, or the round number would never be said. A long gap is said only before a set of it is logged.
  - With the same lift already done earlier today, nothing is said of a gap or of last time.
  - No tonnes for a pair of dumbbells: the weight typed is that of one.
  - Figures read on another day say nothing at all. The app starts a routine with no signal from what it last read, and "last time" may by
    then be another time. That was wrong in the first release too.
  - The same words are never said of two lifts in one workout: the second has its next line.
- **The finish, the tile on TRAIN and the lift's page** (Task 9 without the rest strip, and Task 10) were built together on
  `sh-train-lift-page`, one server field and one release:
  - `FinishTile` keeps `bests(count:)`, "2 new bests", for a server that sends no `records`. Such a server's one best is a
    `record` of kind `oneRepMax`. A server that sends an empty list is believed.
  - The list is `FinishRecordGroup.list(_:)`, drawn by `FinishRecordList`. The chest stands at the list's right rather than under
    it, so that both are on an iPhone's page at once.
  - Where an iPad shows the exercises at the left, the list stands at the foot of their column (`listWithRecords` in
    `WorkoutPourScreen`). Between the prizes and the button there is room for two lines and no more.
  - Under a figure on a prize the words are lower case, "most reps at 82.5 kg", as the other prizes' are. In the list they have a
    capital.
  - The tile in reach has the movement's name, "Bench Press", since the weight says which version it is. Few names have a word
    short enough to stand beside the rosette in a third of an iPhone's row, so the longer ones go under it. The row grows with
    the name, and an upright iPad uses the iPhone's sizes for three.
  - `skillLifts` takes the strict history status, `recordHistory`, beside the loose one its counts go by.
  - `mostReps` on a lift's page is the newest such record, since every weight has its own.
  - The lift's page is about 325 points wide inside the iPhone's frame, so the four tiles always stand two in a row, and a last
    third has a row to itself. A weight's tile says its set, "85 kg × 3". No weight and no set
    is broken over two lines. The year is added once it is not this year.
  - The records stand first, under the lift's name, so that an iPhone shows all four without a scroll. How often it was done, the
    lifetime volume and the history follow. A page without records keeps today's order.
  - `--ironroad-lift-history-review` keeps a page with no records, as an older server would give. The new pages are the boards
    `LiftPage`, `LiftPageOnce` and `PadLiftPage`.
  - No screen test was added (the rule of 28 December: a journey, or nothing). The words, the order and the rule are in the fast
    tests, and one app test reads the page with four records, with none yet and with the old single best.

## Constraints

- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and timings
  from `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict. Where this plan and
  a board disagree, the board wins, unless the programme records the difference.
- **Order:** best one-rep max, heaviest weight, most reps at a weight, biggest set. One pop-up per set: the first of those beaten.
- **What can hold a record:** exercises of Hevy type `weight_reps` whose group has a skill, as `LiftRecords` does today. A warm-up
  never does. Normal, failure and drop sets do.
- **Arithmetic:** that of `LiftRecords.swift`. One rep is the weight itself; otherwise weight × (1 + reps ÷ 30), using
  `LiftingXP.Constants.default.epleyRepetitionDivisor`, rounded to 0.1 kg before comparing. A tie is not a record. Two sets of one
  workout that tie go to the earlier, by exercise and then set index. Reps are `Double`, as Hevy, the store and
  `WorkoutNewBestPayload` have them.
- **Grouping:** the group `LiftRecords` already uses. Barbell, dumbbell and cable versions of one movement share records. See
  "Left for later".
- **A first time wins nothing.** A lift with no earlier workout has no marks, no rosette and no pop-up for the whole of that
  workout. "A lift" is the group: a dumbbell version never done before is judged by the barbell's marks, as the Log judges it.
- **Marks need a complete history:** `readPersonalBestHistoryStatus(...).state == .complete`, the rule new bests follow now. While
  the weekly reading of Hevy's older history runs that is false, so records are absent until it ends, as new bests are today.
- **A weight prints as it was lifted.** Weights can be typed to 0.25 kg, and `SkillLiftsPresentation.kilograms` keeps one decimal,
  so 81.25 would read "81.3 kg". Lifted weights print with up to two decimals; estimates and set totals keep one.
- **`WorkoutNewBestPayload` and its `ruleVersion` 1 are not touched.** Installed apps refuse any other version, so the four kinds
  travel in new optional fields.
- **Never a prediction, never a push.** The rosette marks the one-rep-max record only. The tile on TRAIN never offers fewer than 3
  reps.
- **No sentence holds an exercise's name.** A name stands alone on its own line, whole, on two lines if it needs them.

## Pictures to draw first

Drawn on the canvas first, so that each joins `contract.json` under slice 4 with its device and what must be there, and its name joins
`--ironroad-train-state`. Sent to Ollie as they are made; the work goes on. Also kept as one sheet,
`design/concepts/train/10-records.png`, with its prompt file and a row in `design/concepts/train/README.md`:

- iPhone (402 × 874): the lift's page with its four records, in the style of today's `PhoneLiftRecordScreen`, with a long two-line
  name.
- iPhone: the same page for a lift done once, with no records yet.
- iPhone: the finish with three records from two lifts, one name on two lines.
- iPad, wide and tall: the pop-up in place above the set table, at the moment the light meets its tail; and the lift's page in the
  right pane.
- Added on 28 December: the iPad's TRAIN page with the tile in reach, and its finish with a list.
- Drawn on 28 December: `LiftPage`, `LiftPageOnce`, `RushDoneRecords`, `PadLiftPage`, `PadRushDoneRecords` and `PadTrainRecord`, in the
  contract under slice 4. There is no sheet, as with the rest, holds and run boards. The iPad's pop-up is not drawn: it was built and
  released with the records themselves.

Nothing else is undrawn: the strip's rosette, the row's rosette, the pop-up on iPhone and the TRAIN tile are on the boards.

## Review focus

1. **Two exercises in one workout that share a movement** (barbell, then dumbbells). The second must be judged against the marks
   the first has just raised. Task 2, `sharedMovement`.
2. **Undo, then log the same row again.** The marks fall back, and the same record is not announced twice. Task 5, `undoAndAgain`.
3. **A weight already lifted, beaten at a heavier one.** 80 kg × 9 is no record if 82.5 kg × 9 was done before. Task 1,
   `heavierCounts`.
4. **The workout just saved is in the Log when its records are worked out.** It must not be compared with itself. Task 3,
   `notAgainstItself`.
5. **A workout edited or deleted later.** Records are worked out from what is left, with no trace of the old one. Task 3,
   `deletedGivesBack`.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `Best`.
- **Lines that fall due now on screens already built:** `Load` (rosette-follows); `LoadAdded` (record-rosette); `LoadAssist`
  (record-rosette); `LoadDumbbell` (record-rosette); `LoadMachine` (record-rosette); `Main` (record-rosette); `PadSet`
  (rosette-on-record-rep, record-pill); `PadTrainNarrow` (record-rosette); `PadTrainPortrait` (record-rosette); `RestCable`
  (rosette-on-fourteen); `RestDumb` (rosette-on-twelve); `RestRoadStart` (history-line); `SetsCable` (rosette-on-fourteen);
  `SetsDumbbell` (rosette-on-twelve); `SetsFirst` (no-rosette); `SetsLastOfExercise` (row-rosettes); `SetsOutOfOrder`
  (record-rosette); `Train` (record-tile).
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 4. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files

New:
- `game/sources/IronroadCore/Train/LiftRecordRules.swift`: kinds, marks, the rule, the rosette's rep, what is in reach.
- `game/sources/IronroadCore/Train/LiftHistoryFacts.swift`: true facts about one lift, chosen from its past sets.
- `app/sources/Shared/Train/LiveRecords.swift`: the records of the workout in progress, and what has been announced.
- `app/sources/Shared/Orchestration/RecordPopUpTimeline.swift`: the pop-up's three seconds as numbers.
- `app/sources/iOS/Train/RecordPopUp.swift`: the pill and its light. `app/sources/iOS/Train/LiftRecordTiles.swift`: the four tiles, for both
  devices.
- Tests: `game/tests/IronroadCoreTests/LiftRecordRulesTests.swift`, `LiftHistoryFactsTests.swift`,
  `game/tests/IronroadAppOrchestrationTests/RecordPopUpTimelineTests.swift`, `app/tests/iOS/TrainRecordsTests.swift`.

Changed:
- `game/sources/IronroadCore/LiftRecords.swift`, `LiftRecordPayloads.swift`, `PersonalBest.swift`, `WorkoutPayloads.swift`,
  `LiftRecordCopy.swift`.
- `game/sources/IronroadServer/Stores.swift` (`LiftRecordsStore`), `WebhookRouter.swift` (the workout page), `TrainService.swift`,
  `ServerComposition.swift` (where `TrainService` is built).
- `game/sources/IronroadPersistence/SQLiteLiftRecordsStore.swift`.
- `app/sources/Shared/Orchestration/WorkoutLogCopy.swift`, `SkillLiftsPresentation.swift`.
- `game/sources/IronroadCore/Train/`: `TrainPayloads.swift`, `LiveWorkout.swift` (one optional field), `WorkoutPourPlan.swift` (its
  tiles). `app/sources/Shared/Train/LiveWorkoutStore.swift`.
- `app/sources/iOS/Train/`: `RepStrip.swift`, `LiveSetTable.swift`, `LiveWorkoutScreen.swift`, `LiveWorkoutHost.swift` (what holds the
  rest road back), `WorkoutPourScreen.swift`, `TrainScreen.swift`; `app/sources/iOS/Pad/PadTrainWorkout.swift` and `PadTrainPage.swift`.
- `app/sources/iOS/PhoneLiftRecordScreen.swift`, `app/sources/iOS/Pad/PadLiftRecord.swift`, `app/sources/Shared/releases.json`.

## Tasks

Commands, with `N` set to the pull request's own node and `S=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/$N`:

```
PKG <Suite>  = ./tools/scripts/test.sh --scratch-path "$S/swift" --filter <Suite>      # no match also exits 0: read the count
APP <Suite>  = the xcodebuild line of slice 1's plan with this N, -only-testing:IronroadTests/<Suite>
UI <Test>    = the same with -only-testing:IronroadUITests/<Test>, on "$N iPhone" and "$N iPad"
```

Take a new scratch folder after changing a stored property. Run `tools/scripts/regenerate-project.sh` after adding a file under `app/sources/`.

### Task 1: The rule

**Files:** `LiftRecordRules.swift`, `LiftRecordRulesTests.swift`. **Produces:**

```swift
public enum LiftRecordKind: String, Codable, Sendable, CaseIterable { case oneRepMax, heaviestWeight, mostReps, biggestSet } // in order of importance
public struct LiftRecordMarks: Codable, Sendable, Equatable {
    public struct Repetitions: Codable, Sendable, Equatable { public let weightKilograms: Double; public let repetitions: Double }
    public let group: String                    // the lift's key, shared by every version of the movement
    public private(set) var oneRepMaxKilograms: Double
    public private(set) var heaviestKilograms: Double
    public private(set) var repetitions: [Repetitions]   // one per weight lifted, heaviest first
    public private(set) var biggestSetKilograms: Double
    public init?(group: String, sets: [LiftRecordSet])   // nil when no set can hold a record
    public mutating func take(_ set: LiftRecordSet)
}
public struct LiftRecordSet: Sendable, Equatable { public let type: String; public let weightKilograms: Double?; public let repetitions: Double? }
public struct LiftRecordHit: Sendable, Equatable {
    public let kind: LiftRecordKind; public let weightKilograms: Double; public let repetitions: Double
    public let figure: Double; public let previous: Double    // kilograms, or reps for `mostReps`
}
public enum LiftRecordRules {
    public static func oneRepMax(weightKilograms: Double, repetitions: Double) -> Double?
    public static func hits(_ set: LiftRecordSet, against marks: LiftRecordMarks) -> [LiftRecordHit]          // in order of importance
    public static func rosetteRepetitions(weightKilograms: Double, marks: LiftRecordMarks, through: Int) -> Int?
}
```

- **Most reps at a weight:** beaten when that exact weight has been lifted before and the reps are more than were ever done at
  that weight *or any heavier one*. The previous figure is that largest count. Weights are the same when they agree to 0.01 kg.
- **Biggest set** is weight × reps. **Rosette:** the smallest count from 1 to `through` whose estimate beats the mark, or nil.
- A warm-up, a missing or zero weight, no reps, or a figure that is not finite gives no hit and moves no mark.

- [ ] Claim `in-train-records`, open the draft pull request, and correct this plan against slices 1 to 3 as merged, in its first commit.
- [ ] Write these failing tests. `prior` is made from 80 × 8, 82.5 × 5 and 75 × 7, all `normal`.

| Test | Asserts |
|---|---|
| `marks` | one-rep max 101.3; heaviest 82.5; biggest set 640; reps 82.5: 5, 80: 8, 75: 7 |
| `threeAtOnce` | 80 × 9 gives `[oneRepMax, mostReps, biggestSet]` with figures 104, 9, 720 and previous 101.3, 8, 640 |
| `lightButLonger` | after `prior`, 82.5 × 6 gives `[mostReps]`, 6 over 5 |
| `heaviestAlone` | 85 × 3 gives `[heaviestWeight]`, 85 over 82.5 |
| `heavierCounts` | 75 × 8 gives no hit: 80 × 8 was heavier and as long |
| `ties` | 80 × 8 gives no hit |
| `warmUps` | `warmup` 120 × 10 gives no hit and `take` leaves the marks equal; `failure` and `dropset` 80 × 9 give the three hits |
| `oneRep` | `oneRepMax(100, 1)` is 100; `oneRepMax(80, 9)` is 104; `oneRepMax(0, 5)` is nil |
| `rosetteMoves` | with a mark of 104 and `through: 30`: 80 kg gives 10, 82.5 gives 8, 85 gives 7, 104 gives 2, 105 gives 1, 40 gives nil |

- [ ] `PKG LiftRecordRulesTests`. Expected: it does not compile, `cannot find 'LiftRecordRules' in scope`.
- [ ] Implement. Run again: 9 tests pass. Commit "Records: one rule for four kinds".

### Task 2: The server's side of the rule

**Files:** `LiftRecords.swift`, `PersonalBest.swift`, `LiftRecordPayloads.swift`,
`game/tests/IronroadCoreTests/LiftRecordsTests.swift`. **Consumes:** Task 1. **Produces:**

```swift
/// A record a saved workout set. The kind is text, so an app that does not know a later kind leaves it out rather than losing the page.
public struct WorkoutRecordPayload: Codable, Sendable, Equatable {
    public let kind: String; public let key: String; public let name: String; public let skill: Skill
    public let templateID: String; public let exerciseIndex: Int; public let setIndex: Int
    public let weightKilograms: Double; public let repetitions: Double; public let figure: Double; public let previousFigure: Double
    public var knownKind: LiftRecordKind? { LiftRecordKind(rawValue: kind) }
}
public struct LiftStandingRecordPayload: Codable, Sendable, Equatable {
    public let kind: String; public let figure: Double; public let weightKilograms: Double; public let repetitions: Double
    public let reachedAt: Date; public let workoutID: String; public let previousFigure: Double?     // nil when it was set the first time
}
// LiftRecordPayload gains:   public var standingRecords: [LiftStandingRecordPayload]?
// LiftRecords gains, each answering empty unless history.state == .complete:
public static func marks(templateIDs: Set<String>, templates: [LiftTemplate], observations: [LiftObservation],
                         history: LiftHistoryStatusPayload) -> [String: LiftRecordMarks]                    // by template ID
public static func workoutRecords(templates: [LiftTemplate], observations: [LiftObservation],
                                  history: LiftHistoryStatusPayload) -> [String: [WorkoutRecordPayload]]    // by workout ID
```

`LiftAggregation` already walks each group's workouts in order. Beside its `previousMaximum`, carry the marks of all workouts that
ended strictly earlier, and take a workout's sets into them only when a later end time is reached. A workout lists each kind once
per lift: the set with the largest figure, and for `mostReps` the heaviest weight that beat its mark. `previousFigure` is the mark
before that workout. Sorted by exercise index, then kind. A template with no group, or not `weight_reps`, has no marks.

**Standing records.** After one workout the list is empty, because a first time wins nothing. From the second on it holds the best
one-rep max, heaviest weight and biggest set there are, with the workout that first reached each; `previousFigure` is nil for one
still standing from the first time. Most reps is the newest such record, and is left out until there is one.

- [ ] Failing tests in `LiftRecordsTests`:
  - `oneRepMaxAgrees`: for every workout of the suite's existing histories, the `oneRepMax` rows of `workoutRecords` match
    `newBests` one for one in key, set, previous figure and figure.
  - `sharedMovement`: a barbell and a dumbbell template of one movement both get marks, equal and with the same `group`, though the
    dumbbell one has never been done.
  - `firstTimeWinsNothing`: one workout of 80 × 8, 80 × 9, 85 × 3 gives no records, and marks of 104, 85, 720.
  - `eachKindOnce`: `prior` on day 1, then 80 × 9, 82.5 × 6 and 85 × 3 on day 2 gives four rows: 104 over 101.3, 85 over 82.5,
    82.5 × 6 over 5, 720 over 640.
  - `standing`: `prior` alone gives `[]`. With that day 2: four, each dated day 2, with previous 101.3, 82.5, 5 and 640. With a
    day 2 of 60 × 5 instead: three, dated day 1, 101.3, 82.5 and 640, each with no previous figure.
  - `incompleteHistory`: `eachKindOnce` with `.counting` gives no records, no marks and a nil `standingRecords`.
  - `oldAppsStillRead`: a `LiftRecordPayload` without `standingRecords` decodes, with nil.
- [ ] `PKG LiftRecordsTests`; expected `type 'LiftRecords' has no member 'marks'`. Implement. All pass, the old ones unchanged.
  Commit.

### Task 3: The store, the workout page and the figures

**Files:** `Stores.swift`, `SQLiteLiftRecordsStore.swift`, `WorkoutPayloads.swift`, `PersonalBest.swift`, `WebhookRouter.swift`,
`TrainService.swift`, `ServerComposition.swift`; tests `SQLiteLiftRecordsStoreTests`, `WorkoutHistoryRouteTests`,
`TrainServiceTests`. **Produces:**

```swift
// LiftRecordsStore, each with a default in the extension that answers [:], so the test doubles need no change
func recordMarks(templateIDs: Set<String>, historyEnabled: Bool, for user: UserID) async throws -> [String: LiftRecordMarks]
func workoutRecords(workoutIDs: [String], historyEnabled: Bool, for user: UserID) async throws -> [String: [WorkoutRecordPayload]]
// WorkoutDetailPayload gains, beside newBests:   public var records: [WorkoutRecordPayload]?
//   and, as presentableNewBests has it:         public var presentableRecords: [WorkoutRecordPayload] { get }
// TrainRecordMarks gains:                       public let standing: LiftRecordMarks?    (and `history` in Task 4)
// TrainService.init gains:                      records: any LiftRecordsStore, historyEnabled: Bool
```

`GET /workouts/:workoutID` sets `records` where it sets `newBests` (WebhookRouter.swift, about line 452) and leaves it nil for a
workout shown as it was before an edit. `skillLifts` fills `standingRecords` from the personal-best status, not from the looser
`readHistoryStatus`. `TrainService.figures` fills `TrainExerciseFigures.marks` for `GET /train/figures` and for START, with one
`recordMarks` call for all the exercises.

Every screen reads `presentableRecords`. It is empty where `presentableNewBests` is (no details, a page from before an edit, a
workout deleted at its source), and drops a record of an unknown kind, one whose figures are not finite and above 0, and one whose
exercise and set are not on the page with that template, weight and reps.

- [ ] Failing tests:
  - Store, `notAgainstItself`: with the day 2 workout stored, its records are the four rows of Task 2.
  - Store, `deletedGivesBack`: with day 2 marked deleted, `recordMarks` equals the marks of `prior`.
  - Store, `eachPlayerTheirOwn`: a second player's marks do not change when the owner lifts 200 kg.
  - Route: the workout page's JSON holds `"records":[{"kind":"oneRepMax",…` and still holds `newBests` unchanged;
    `?history=original` has neither.
  - `presentable`: a page whose set 2 is 80 × 9 keeps that record; the same record naming set 3, kind `"later"`, or a page with
    `sourceRemoved` gives none.
  - Service: `GET /train/figures` for two exercises of one movement and one timed exercise gives marks, the same marks, and none.
- [ ] Run the three suites and see them fail for a missing member, implement, run them and `IronroadServerTests`. Commit.

### Task 4: True sentences from the history

**Files:** `LiftHistoryFacts.swift`, `LiftHistoryFactsTests.swift`, `TrainService.swift`, `TrainPayloads.swift`. **Produces:**

```swift
public struct LiftHistoryFact: Codable, Sendable, Equatable {
    public let kind: String; public let date: Date?; public let weightKilograms: Double?; public let repetitions: Double?; public let count: Int?
    public enum Kind: String, CaseIterable { case timesDone, yearAgo, longGap, risingRun, lastTime, bestSet, addedSinceFirst, firstTime, lifetimeWeight }
}
public enum LiftHistoryFacts {   // news first, then the others in turns; only facts that are true
    public static func facts(_ sessions: [LiftSessionPayload], now: Date, countsTonnes: Bool = true) -> [LiftHistoryFact]
    static func facts(lastSets: [LoggedSet], doneAt: Date, now: Date) -> [LiftHistoryFact]   // the phone's own, for a server without them
}
```

`TrainRecordMarks` gains an optional `history: [LiftHistoryFact]`. `LiftRecordsStore` gains
`pastSets(templateIDs:historyEnabled:for:) -> [String: [LiftSessionPayload]]`, by template ID and with the same empty default. It
is the exercise itself, not its movement, or a dumbbell's rest would quote the barbell. Only `weight_reps` exercises have facts.
The best set of a day is the one with the largest one-rep max. Days are the player's, in Europe/London as every date on a lift's
page is. Today's own sets are left out. Every line must fit slice 3's 70 characters. A fact is sent only when:

| Kind | True when | What the strip says (`WorkoutLogCopy.history`) |
|---|---|---|
| `timesDone` | today is the 10th, 25th, 50th, 75th, 100th, or a later multiple of 50 | "Today is the 50th day you have logged this." |
| `yearAgo` | a day within 3 days of a year ago; `count` is 0 for the very day | "A year ago today your best here was 62.5 kg × 8." or "A year ago this week…" |
| `longGap` | 28 days or more since the last | "It is 43 days since you last logged this." |
| `risingRun` | the day's best rose at each of the last 3 or more | "Before today, your best here had gone up 4 times running." |
| `fallingRun` | the day's best fell at each of the last 3 or more (`docs/product/2026-12-28-no-soft-landings.md`) | "Before today, your best here had gone down 3 times running." |
| `lostSinceFirst` | last time's heaviest is below the first day's, 90 days or more after it | "Last time you lifted 7.5 kg less than when you first logged this." |
| `lastTime` | it has been done before | "Last time your best here was 80 kg × 8." |
| `bestSet` | 3 days or more on record | "Before today, your best here was 90 kg × 5, on 12 May." |
| `addedSinceFirst` | last time's heaviest is above the first day's, 90 days or more after it | "Before today, you had added 22.5 kg since you first logged this." |
| `firstTime` | 90 days ago or more | "You first logged this on 3 March 2023, with 40 kg × 10." |
| `lifetimeWeight` | 10,000 kg or more, and not a pair of dumbbells | "Before today, you had lifted 104 tonnes here." |

- [ ] Failing tests, one for each row at its edge and just short of it: 9 past days give `timesDone` 10 and 8 give none; 362 and
  368 days ago give `yearAgo` and 361 none; 28 days gives `longGap` and 27 none; no history gives `[]`; two workouts
  on one day count as one time; one that ended earlier today is not counted; London's clocks changing does not move "a year ago
  today".
- [ ] Run, see `cannot find 'LiftHistoryFacts'`, implement, run. Add the service test that the facts reach START. Commit. Ship
  pull request 1 and release its node.

### Task 5: Records in the workout in progress

Claim `sh-train-records` on a new branch, and draw the pictures above, before the first commit.

**Files:** `LiveRecords.swift`, `LiveWorkout.swift` (one optional field), `LiveWorkoutStore.swift`,
`app/tests/iOS/TrainRecordsTests.swift`. **Produces:**

```swift
struct LiveRecords: Equatable {
    /// Marks and hits from the figures and the logged rows, in the order they were logged.
    init(_ workout: LiveWorkout)             // marks from workout.figures
    func marks(for block: UUID) -> LiftRecordMarks?          // as they stand now, for the rosette on the strip
    func hits(for row: UUID) -> [LiftRecordHit]              // a row with any carries a rosette
}
struct RecordAnnouncement: Codable, Equatable, Identifiable {
    enum Line: Codable, Equatable { case record(LiftRecordKind, figure: Double, weightKilograms: Double), moreThanYouWeigh(kilograms: Double) }
    let id: UUID; let row: UUID; let line: Line
}
// LiveWorkoutStore: private(set) var announcement: RecordAnnouncement?; func announcementEnded(_ id: UUID)
// LiveWorkout gains an optional `announced: [String: Double]`: row ID and kind to figure. Only a larger figure is said again
```

- The records are worked out again from the start after every log, undo, type or weight change, as gains are. Only logging a row
  can announce.
- **The one Easter egg.** The set's weight is more than the player's body weight and the mark for heaviest weight is not. It
  happens about once in a lift's life, so it goes first; the record it hides is still in the row and at the finish. Body weight is
  `figures.player.bodyMassKilograms`; without one there is no egg. *Claude's choice.*
- Marks come with an exercise's figures. An exercise without marks has no rosette and announces nothing.
- The announcement names the row and nothing else, so slice 11 can show it on the Lock Screen with the lift's name in place of the
  rosette.

- [ ] Failing tests: `oneLinePerSet` (80 × 9 on `prior` announces `oneRepMax` 104; the row has three hits); `undoAndAgain` (undo,
  log 80 × 9 again: the row has its rosette and nothing is announced; logging 80 × 10 instead announces 106.7); `editedDown` (a
  type changed to warm-up removes the rosette, and the next 80 × 9 is judged against `prior`); `sharedMovement` (as Task 2, in two
  blocks); `reopened` (a new store over the same folder announces nothing); `passesBodyWeight` (82 kg body weight, heaviest 80,
  then 82.5 × 1 announces `moreThanYouWeigh` 82.5; a second 82.5 does not); `firstTime` (nothing at all).
- [ ] `APP TrainRecordsTests`; expected `cannot find 'LiveRecords' in scope`. Implement, run, commit.

### Task 6: The words

**Files:** `WorkoutLogCopy.swift`, `LiftRecordCopy.swift` and their tests. The workout's lines are judged by slice 1's
`workoutLog` tier; the lift's page stays under `skillRecords`, which forbids "workout" and "session".

| Where | Words |
|---|---|
| Pop-up, the words left and the figure right | "Best one-rep max" 104 kg · "Best weight" 85 kg · "Most reps" 6 · "Biggest set" 720 kg · "More than you weigh" 82.5 kg |
| Finish and tiles | "Best one-rep max" · "Best weight" · "Most reps at 82.5 kg" · "Biggest set" |
| Lift's page | heading "RECORDS"; "An estimate, from 80 kg × 9"; "+2.7 kg on 3 Dec"; "First set on 3 Dec"; empty: "Records start the second time you do this." |
| TRAIN tile | the lift's name, then "80 × 9" |

- [ ] Failing tests: every line above exactly; every line passes its tier; `historyLine(_:)` gives the eight sentences of Task 4
  and nil for an unknown kind; no line in either table takes a name as a parameter in this slice; estimates print "104 kg" and
  "101.3 kg" through `SkillLiftsPresentation.kilograms`; lifted weights go through a new `liftedKilograms(_:)` beside it, so 81.25
  prints "81.25 kg", 82.5 "82.5 kg" and 80 "80 kg". See them fail, implement, register in `sampleStrings()`,
  commit.

### Task 7: The rosette on the strip and in the row

**Files:** `RepStrip.swift`, `LiveSetTable.swift`, `PadTrainWorkout.swift`, `TrainRecordsTests`. **Consumes:**
`LiftRecordRules.rosetteRepetitions`, `LiveRecords`.

- The cell for that rep carries `PhoneNewBestRosette(size: 30)`, hanging over the cell's top edge in the room slice 1 left above the
  strip, whole at both ends of a swipe. It moves at once when the weight or an earlier row
  changes, and is absent for a warm-up and when it falls beyond the strip. The strip's place and centring do not change.
- A finished row with a hit shows the rosette, 28 points, where its number was. On a failure or drop set the letter stays and the rosette
  takes the tick's place.
- [ ] Failing tests: `strip` (mark 104, exercise at 80 kg: identifier `train.rep.10.rosette` only; at 82.5: `train.rep.8.rosette`
  only); `rowMark` for a normal, an `F` and a `D` row. Implement, run, compare with the boards `Main`, `Best` and `PadSet` at full
  size. Commit.

### Task 8: The pop-up

**Files:** `RecordPopUpTimeline.swift`, `RecordPopUp.swift`, `LiveWorkoutScreen.swift`, `LiveWorkoutHost.swift`,
`PadTrainWorkout.swift`, `RecordPopUpTimelineTests`, `TrainRecordsTests`. **Consumes:** slice 3's `RestRoad.Moment.isBlocked`.
**Produces:**

```swift
struct RecordPopUpTimeline: Sendable {   // seconds since it began, every value 0...1
    static let length: TimeInterval = 3.0
    static func drop(at: TimeInterval) -> Double      // 0 above the screen, 1 in place: in over 0.0–0.32, back out over 2.74–3.0
    static func edge(at: TimeInterval) -> Double      // how much of the edge is drawn, clockwise from the rosette: 0.30–1.65, on the
                                                      //   board's curve (0.5, 0.05, 0.35, 1)
    static func line(at: TimeInterval) -> Double      // the drawn edge's strength: 1, then fading over 2.15–2.70
    static func spark(at: TimeInterval) -> Double     // 1.58–2.18, highest at 1.76
    static func glow(at: TimeInterval) -> Double      // the pill's own glow, 1.60–2.35, highest at 1.79
}
```

- One line in a pill at the top of the page, over the row that holds the chevron, the title and Finish, 378 × 58 as the board `Best` has it:
  the rosette, the kind, the figure in `IronroadStyle.figure`. The XP total beneath stays readable. The same on iPad, centred over the
  table's column. It is an overlay on the workout, moves nothing, never covers the current set's panel, and takes no touches, so
  Finish beneath it still works.
- It starts 1.06 seconds after the tap, as the "+XP" plate goes, and never overlaps it. A second record while one shows waits for it.
- `CelebrationFeedback.shared.celebrate(.small)` as the light meets its tail. The Sound switch already governs the sound.
- The rest road opens 2 seconds after a set, or 0.64 seconds after `announcementEnded`, whichever is later: 4.7 seconds after a
  record, as on the board. `isBlocked` is true from the moment the row is logged until then. The rest clock starts at the set either
  way.
- If the workout is shrunk or the app goes to the background, the announcement ends and is not shown late.
- [ ] Failing timeline tests at 0, 0.32, 1.65, 2.0, 2.74 and 3.0: `drop` 0, 1, 1, 1, 1, 0. `edge` is 0 at 0.30, 0.52 to 0.01 at 0.9,
  1 from 1.65. `line` is 1 at 2.15 and 0 at 2.70. `spark` is 1 at 1.76 and 0 at 1.58 and 2.18; `glow` is 0 at 1.60 and 2.35. Failing
  app test: after a record set the road is shut at 4.6 s and open at 4.8 s; after an ordinary set it is open at 2.1 s.
- [ ] Implement. Record the pop-up on both devices and step through it frame by frame beside the board. Commit.

### Task 9: The finish, TRAIN and the rest strip

**Files:** `WorkoutPourPlan.swift`, `WorkoutPourScreen.swift`, `TrainScreen.swift`, `PadTrainPage.swift`, `TrainPayloads.swift`,
`TrainService.swift`, `LiveWorkoutStore.swift` (which hands `RestLine.choose` its lines). **Consumes:** slice 3's
`RestLine.choose(note:history:muscles:facts:shown:day:)` and `presentableRecords`. **Produces:**

```swift
// FinishTile: `best` and `bests` give way to
case record(name: String, kind: LiftRecordKind, figure: Double, weightKilograms: Double), records(count: Int)
public struct TrainRecordInReach: Codable, Sendable, Equatable { public let templateID: String; public let title: String; public let weightKilograms: Double; public let repetitions: Int }
// TrainRoutineCard gains:  recordInReach: TrainRecordInReach?
// LiftRecordRules gains:
public static func inReach(_ sets: [(templateID: String, title: String, weightKilograms: Double, repetitions: Int, marks: LiftRecordMarks)]) -> TrainRecordInReach?
```

- **In reach:** of the routine's working sets, one whose rosette rep is 3 or more and no more than 2 above its target. The nearest
  to its target wins, then the earlier exercise. None gives no tile.
- **Finish:** slice 2's first tile reads `presentableRecords`, and `presentableNewBests` when an older server sends no `records`.
  One record keeps slice 2's tile: figure, words, name. More give a tile, "4 records", and under the tiles a list by lift in
  workout order: the name on its own line, then each record's words and figure. The page scrolls; nothing is cut. "4 sets beat
  last time" stays.
- **Rest strip:** the facts of the **next** set's exercise go to slice 3's rule as `history:`, in Task 4's order: the first that is true at
  this rest and whose words have not been said, as one `RestLine` of kind `.history` with the ID `history:<template ID>`. The rule already
  puts it after the note and before a muscle fact, headed "Did you know?" as drawn. A kind this app does not know is left out.
- [ ] Failing tests: `inReach` with a mark of 104: 80 kg target 8 gives 80 × 10; target 7 gives nil; 105 kg target 1 gives nil;
  `FinishTile.tiles` for two lifts and four records (`.records(count: 4)`), one record, an old server's single best, and none; the
  strip's order with and without a note, and no line twice. Implement, compare, commit.

### Task 10: The lift's page, on both devices

**Files:** `LiftRecordTiles.swift`, `PhoneLiftRecordScreen.swift`, `PadLiftRecord.swift`, `app/tests/iOS/TrainRecordsTests.swift`,
`app/tests/iOSUITests/IronroadTrainTests.swift`.

- `LiftRecordTiles(records: [LiftStandingRecordPayload], width: CGFloat)`: two columns from 340 points, one below. Each tile:
  rosette, kind, figure, the set it came from, the gain and its date. The one-rep max tile alone says "An estimate". It replaces
  the BEST E1RM tile; lifetime volume and everything else stay. The tiles use the game's own type: `PlayerTypographyScanTests`
  lets the system font uses in these two files shrink and never grow.
- With `standingRecords` nil (an older server, or a history still being counted) the page is exactly as today. An empty list shows
  "Records start the second time you do this." A lift never done keeps today's page.
- The lift's name in the iPhone hero is one line that shrinks (`PhoneLiftRecordScreen.swift`, line 173). It becomes two lines,
  never cut, as the iPad's is.
- `LiftHistoryReviewSamples` gains the four records and a lift done once, for `--ironroad-lift-history-review`.
- [ ] Failing tests: four tiles in order with the words of Task 6; nil shows the old tile; an empty list shows the sentence and no
  tile; 375 points gives two columns, no cut figure and the longest title in `tools/qa/fixtures/exercise-templates.json` whole.
- [ ] Screen test `testARecordFallsAndIsListed`, against the practice server: seed two past workouts, start, raise the weight and
  see the rosette's identifier move, log the rep it marks, see `train.record.popup`, finish, see the record listed, open the lift
  from the Log and see the new figure. On iPhone 17 Pro and an iPad.
- [ ] Add the release note. Do the steps in "The contract for this slice", on both devices, the new states included. Read the pages at
  iPad wide, tall and narrow. Then the programme's "Done, for every slice". Commit and ship.

## Server, storage and release notes

- **Migration:** none. **Routes:** none new, so the pinned counts and the Watch's list do not move. **Switch:** slice 1's `lift`
  in `IRONROAD_TRAIN_PARTS`.
- **Changed answers, all optional:** `records` on `GET /workouts/:workoutID`; `standingRecords` on `GET /skills/:skill/lifts`;
  record marks and `history` in `GET /train/figures` and START; `recordInReach` on `GET /train`.
- **Order:** the server first, then the app. An older app ignores the fields; this app without them shows no rosettes and today's
  pages.
- **Rehearsal on a copy of the live data:** time `GET /train/figures` for eight exercises before and after (it reads the whole
  lift history once); it must stay under 300 ms. Read ten recent workouts' records and check each against the Log.
- **Release note:** "See a record fall as you lift, and four records for every lift on its own page." (79 characters)

## Hands-on list

Nothing. The buzz as the light closes is worth a look on the day, with the rest of slice 17's list.

## Left for later

- **Records for each kind of equipment.** Today a dumbbell version is compared with the barbell's best, so it can almost never
  win. That is how the Log already judges new bests. If Ollie wants them apart, the group in `LiftAggregation` gains the equipment
  mark, for the Log's rosettes as well.
- Records for body-weight reps and holds. The Log's own rosettes for the three new kinds.
- **Added weight and help have records since 28 December** (`sh-train-lift-mend`): the best one-rep max, the most added or the
  least help, and the most reps at one weight. No biggest set, which would have to count the body and show it. All sets of a lift
  are measured by one body weight, so that a weigh-in is never a record: the player's now on a page and in a workout, and the
  workout's own day's in the Log. A player with no weight has none. Nothing new is stored, and no XP changes.
- The XP bonus for a personal best: `pr-personal-record-bonus`, which can now find records.
- Records for a player with no Hevy history: `sh-train-friends`.
