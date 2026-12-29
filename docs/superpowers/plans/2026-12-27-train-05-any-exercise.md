# Train 05: Any exercise

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A workout can hold any exercise in the library, not only what the routine listed, and the player decides which other
places their workouts come from.

**After it, a player can** swap an exercise for another that works the same muscles, bring a later one forward, add as many as
they like, see the bar loaded for the weight they are about to lift, and switch Hevy off without losing anything already in the
Log.

**Architecture:** One new route lists every exercise the player may use, with what they last did; the phone keeps a copy, so the
list opens without signal. Choosing one asks slice 1's `GET /train/figures` for that exercise and puts it into the live workout.
The drawn bar is a picture of slice 3's plate rule and does no sums. The Hevy switch is a dated record on the server, read at the
one point every Hevy workout passes before it is scored.

**Spec and programme links:** [design](../specs/2026-12-27-train-in-ironroad-design.md) ("One log, every source", "Lifting",
"Making a routine" for a new exercise's sets); [programme](2026-12-27-train-0-programme.md) (row 5; "every exercise as it joins";
"One log" decisions). Boards in `design/concepts/train/`: `03-before-and-after.png` (Every workout counts; Swap exercise),
`08-making-a-routine.png` (Add exercises, iPhone and iPad), `01-lifting.png` (the bar), `05-ipad.png` (Swap and Finish).

**Roadmap nodes,** one for each pull request, in a chain, each claimed when its work starts (`releaseExemption` worded as on
`sh-watch-first`). **Two releases, and the chain runs 2, 3, 1, 4:** swap, add and the drawn bar go out as soon as 2 and 3 are in; Hevy's
switch follows. Swapping needs nothing from the switch. 2 and 1 are released `dark`, each switched off by "nothing uses it until <the node that does>":

1. `in-train-sources` (depends on `sh-train-swap`): **Hevy's switch on the server** (Tasks 1 to 4). Nothing changes until somebody
   turns it off.
2. `in-train-exercise-list` (depends on `sh-train-records`): **the exercise list on the server** (Task 5).
3. `sh-train-swap`: **swap, add and the drawn bar** (Tasks 6 to 10). The first release, with its own line in What's new.
4. `sh-train-any-exercise`: **Every workout counts** (Task 11; depends on `in-train-sources`). The second release.

**Names.** Those of [slice 1](2026-12-27-train-01-log-a-lift.md) and [slice 4](2026-12-27-train-04-records.md) are used as their
plans give them; `LiftKit`, `PlateRule`, `HoldClock` and `TrainAssets.xcassets` are [slice
3](2026-12-27-train-03-rest-and-holds.md)'s. None was built when this was written, so Task 1 begins by correcting this plan
against the merged code. The contents below do not change.

## Constraints

- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and timings
  from `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict. Where this plan and
  a board disagree, the board wins, unless the programme records the difference.
- **Hevy off means:** a Hevy workout that **finished** while the switch was off is not brought in, then or later. One that
  finished before still counts, however late it arrives. What is already in the Log stays as it is: a change or deletion made in
  Hevy while it is off does nothing here.
- **Hevy off does not touch routines.** They still come from Hevy, and TRAIN still lists them.
- **The switch is not under `/train`.** If `lift` were taken out of `IRONROAD_TRAIN_PARTS` after a fault, a player who had
  switched Hevy off could not get it back.
- **Slice 1's limits stand:** 40 exercises and 500 sets. At 40, Add exercise is absent, and the list lets no more be chosen than
  there is room for.
- **An exercise joins at once,** with or without signal. Without figures its sets say "XP waiting", have no rosette, and can be
  logged.
- **A swap keeps the rest time** and brings the new exercise's own last sets. Sets already logged stay with the exercise they were
  done on.
- **A new exercise** (never done) gets three sets of 10 with no weight, and "No weight yet".
- **The same muscles** means at least one main skill in common. An exercise with no main skill opens the whole list.
- **One bar picture:** `pl-bar` is one end of a bar, 150 × 14 points, whose sleeve runs from x = 66 to 150. Plates are 20, 10, 5,
  2.5 and 1.25 kg.
- **No exercise's name in a sentence, a question or a button.** Two lines, never cut. Three of Hevy's titles end in a space: trim
  them.
- Panels are the app's own. `PresentationScanTests` forbids a new `.sheet(`.

## Pictures to draw first

Drawn on the canvas first, so that each joins `contract.json` under slice 5 with its device and what must be there, and its name joins
`--ironroad-train-state`. Sent to Ollie as they are made; the work goes on. Also kept as one sheet,
`design/concepts/train/11-any-exercise.png`, with its prompt file and a row in `design/concepts/train/README.md`:

- iPhone (402 × 874): where "Add exercise" sits in a workout, under the last exercise; the swap list with the longest name in
  `tools/qa/fixtures/exercise-templates.json` and "Remove exercise"; an exercise that joined without signal; "Every workout counts" with
  Hevy off, and with the heart-rate fields under Apple Health.
- iPhone: the weight panel for a lift with no bar (dumbbells), and for a weight the plates cannot make.
- iPad, wide and tall: "Swap exercise" and "Add exercises" in the right pane with the exercise list still on the left; "Every
  workout counts" in Settings.

Pull requests 1 and 2 do not wait for it.

## Review focus

1. **A workout saved to Hevy at 18:00, switched off at 18:05, arriving at 18:20.** It counts. Task 2, `lateButDoneBefore`.
2. **The player tidies up Hevy after switching it off** and deletes forty old workouts there. No XP moves. Task 3,
   `tidyingUpHevy`.
3. **Swapping with two of four sets logged.** Two rows stay, two move. Undo still reaches the logged one. Task 6, `swapPartWay`.
4. **Swapping to something already later in the workout.** The two change places; it does not appear twice. Task 6, `laterToday`.
5. **Figures that arrive after a set of the new exercise was logged.** The set gets its XP, and a weight typed by the player is
   not overwritten. Task 7, `figuresArriveLate`.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `Choice`, `RoutinePick`, `Swap`, `SwapLong`, `TrainNoRoutine`.
- **Lines that fall due now on screens already built:** `Load` (drawn-bar, plates-match); `LoadAdded` (swap-button); `LoadAssist`
  (swap-button); `LoadDumbbell` (swap-button); `LoadMachine` (swap-button); `Main` (swap-button); `PadSet` (swap-and-loaded-bar);
  `PadTrainNarrow` (swap-beside-finish); `PadTrainPortrait` (swap-beside-finish); `SetsAllDone` (no-swap); `SetsBody` (swap-button);
  `SetsFirst` (swap-button); `SetsFirstSum` (swap-button); `SetsHold` (swap-button); `SetsLastOfExercise` (swap-button);
  `SetsOutOfOrder` (swap-button); `SetsSprintRunning` (swap-button).
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 5. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files

New:
- `game/sources/IronroadCore/WorkoutSources.swift`: the switch's payload and the rule for dates.
- `game/sources/IronroadPersistence/SQLiteWorkoutSourceStore.swift`; `game/sources/IronroadServer/WorkoutSourceRoutes.swift`.
- `game/sources/IronroadCore/Train/TrainExerciseList.swift`: the list's payload, its order and its search.
- `game/sources/IronroadPersistence/SQLiteTrainExerciseStore.swift`: the library with what each player last did.
- `app/sources/Shared/Train/TrainExerciseListStore.swift`: the phone's copy. `app/sources/Shared/Orchestration/LoadedBarLayout.swift`: where
  each plate goes.
- `app/sources/iOS/Train/ExerciseListScreen.swift`, `LoadedBar.swift`; `app/sources/iOS/EveryWorkoutCountsPage.swift`;
  `app/sources/iOS/Pad/PadTrainExerciseList.swift`.
- Tests: `WorkoutSourcesTests`, `TrainExerciseListTests` (Core); `SQLiteWorkoutSourceStoreTests`, `SQLiteTrainExerciseStoreTests`
  (Persistence); `WorkoutSourceRouteTests` (Server); `LoadedBarLayoutTests` (Orchestration);
  `app/tests/iOS/TrainAnyExerciseTests.swift`, `EveryWorkoutCountsTests.swift`.

Changed:
- `Database.swift`, `AccountTableManifest.swift`, `Stores.swift`, `ServerStores.swift`, `SQLiteStoreSet.swift`,
  `ServerComposition.swift`, `WebhookRouter.swift`, `TrainService.swift`.
- `ScoringWorkoutProcessor.swift`, `WorkoutReconciliation.swift`, `SQLiteReconciliationStore.swift`, `Monitoring.swift`,
  `SQLiteMonitoringStore.swift`, `LiftHistoryImportService.swift`, `SQLiteLiftRecordsStore.swift`.
- `game/sources/IronroadCore/Train/LiveWorkout.swift`; `app/sources/Shared/Train/LiveWorkoutStore.swift`, `SkillsAPIClient+Train.swift`,
  `LiveWorkoutFiles.swift`; `app/sources/iOS/Train/LiveWorkoutScreen.swift`, `WeightPanel.swift`; `app/sources/iOS/Pad/PadTrainWorkout.swift`,
  `TrainPlace.swift`; `WorkoutLogCopy.swift`.
- `SettingsPages.swift`, `SettingsCopy.swift`, `SettingsScreen.swift`, `PadSettingsDetail.swift`.
- `PlayerRouteAccessTests`, `WatchKeyRouteTests`, `MigrationLedgerTests`, `UnconfiguredWriteRouteTests`, `OperatorSummaryTests`,
  `LiftHistoryIsolationTests`, `PreviewMatchesServerTests`, `SettingsPagesTests`, `CardioAwardStoreTests`, both privacy pages in
  `docs/product/` (`2026-12-22-privacy-audit.md`, `2026-12-22-privacy-policy.md`), `HANDOVER.md`, `app/sources/Shared/releases.json`.

## Tasks

Commands, with `N` set to the pull request's own node and `S=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/$N`:

```
PKG <Suite>  = ./tools/scripts/test.sh --scratch-path "$S/swift" --filter <Suite>      # no match also exits 0: read the count
APP <Suite>  = the xcodebuild line of slice 1's plan with this N, -only-testing:IronroadTests/<Suite>
UI <Test>    = the same with -only-testing:IronroadUITests/<Test>, on "$N iPhone" and "$N iPad"
```

Run `tools/scripts/regenerate-project.sh` after adding a file under `app/sources/`.

### Task 1: Today's code, and the pictures

- [ ] Claim `in-train-sources`, open the draft pull request, and correct this plan against slices 1 to 4 as merged, in its first commit.
- [ ] Draw the states, add them to the contract, run `python3 tools/art/validate_art.py`, and send them to Ollie. Tasks 2 to 7 do not
  wait.

### Task 2: The switch, and what it leaves out

**Files:** `WorkoutSources.swift`, `SQLiteWorkoutSourceStore.swift`, `Database.swift`, `AccountTableManifest.swift`,
`Stores.swift`, `ScoringWorkoutProcessor.swift`, `ServerComposition.swift`. **Produces:**

```sql
CREATE TABLE hevy_source_change(user_id TEXT NOT NULL REFERENCES account(user_id), changed_at DOUBLE NOT NULL, is_on INTEGER NOT NULL,
  PRIMARY KEY(user_id, changed_at));
CREATE TABLE hevy_workout_left_out(user_id TEXT NOT NULL REFERENCES account(user_id), workout_id TEXT NOT NULL, ended_at DOUBLE NOT NULL,
  left_out_at DOUBLE NOT NULL, PRIMARY KEY(user_id, workout_id));
```
```swift
public struct HevySwitch: Sendable, Equatable {                       // no changes: always on
    public struct Change: Sendable, Equatable { public let at: Date; public let isOn: Bool }
    public init(_ changes: [Change])
    public var isOn: Bool { get }
    public var changedAt: Date? { get }
    public func wasOn(at date: Date) -> Bool                          // a change counts from its own instant
}
public protocol WorkoutSourceStore: Sendable {
    func hevy(for user: UserID) async throws -> HevySwitch
    func setHevy(on: Bool, at date: Date, for user: UserID) async throws -> HevySwitch      // writes nothing when it is already so
    func leaveOut(workoutID: String, endedAt: Date, at date: Date, for user: UserID) async throws
}
// ScoringWorkoutProcessor.init gains, beside slice 1's `isRepeat` and defaulted nil:
//   leavesOut: (@Sendable (_ workoutID: String, _ endedAt: Date) async throws -> Bool)?
```

In `processSerially`, straight after `occurredAt` is known (line 738) and before `isRepeat`: when `revision == nil`, the ID does
not start with `ironroad-` and `leavesOut` answers true, return nil. The ledger row is completed, so nothing retries it. It is the
one place the webhook, the import and the retry all pass, and the end time is not known before the fetch.

- [ ] Failing tests. `HevySwitch`: off at 18:05, on at 20:00 gives on at 18:04:59, off at 18:05 and 19:59:59, on at 20:00. Store:
  the same state twice writes one row; two players do not share a switch; erase and export cover both tables. Processor and
  ingest, Hevy off since 18:05: `lateButDoneBefore` (ended 18:00, one award); `finishedWhileOff` (ended 18:30: no award, chest or
  Energy debit, one left-out row, ledger row `completed`); `backOn` (switched on at 20:00, the 18:30 one delivered again: still
  out; one that ended at 20:30 scores); `ourOwn` (an `ironroad-` workout scores while Hevy is off).
- [ ] `PKG WorkoutSourcesTests` and the others; expected `cannot find 'HevySwitch' in scope`. Implement, add the migration's name
  (v98, or the next free number) to `MigrationLedgerTests`, run the Linux migration check (`./tools/scripts/linux-migration-gate.sh --work-dir "$S/linux"`). Commit.

### Task 3: What is already in the Log stays, and no alarm rings

**Files:** `WorkoutReconciliation.swift`, `SQLiteReconciliationStore.swift`, `Monitoring.swift`, `SQLiteMonitoringStore.swift`,
`LiftHistoryImportService.swift`, `ServerComposition.swift`. **Produces:** `ScoringFact.leftOut`, beside slice 1's
`repeatOfLogged`; `ReconciliationPass.classify(events:facts:hevy: HevySwitch = HevySwitch([]))` with skip reasons
`skipped_left_out` and `skipped_hevy_off`; `WorkoutReconciliationService(… hevy: @escaping @Sendable () async throws ->
HevySwitch = { HevySwitch([]) })` on both of its inits; `MonitoringMeasurements.hevyIsOff: Bool = false` and
`hevyOnSince: Date? = nil`; `LiftHistoryImportService(… rescans: @escaping @Sendable () async -> Bool = { true })` on both of its
inits. `ServerComposition` gives the last two the switch from `WorkoutSourceStore` (about lines 609 and 446).

- An event dated while Hevy was off is skipped; one with no date is judged by `hevy.isOn`. The cursor moves on as it does today, so
  nothing is kept to be applied later. The switch is read once a pass, before the cursor moves; if it cannot be read the pass ends
  there and the cursor stays, as after a Hevy error.
- A left-out workout is `.leftOut`, never `.unknown`, so a later edit in Hevy is not reported as a missed workout. The unscored
  count skips it too.
- `webhookSilence` reads `ok` with the note "Hevy is switched off." while it is off, and counts its days from the later of the
  last workout and `hevyOnSince`.
- Hevy's older history is not read again while it is off. `rescans` is asked at one point only, just before `beginRescan`. A
  reading already begun, the first or a weekly one, still finishes: `beginRescan` clears `scan_completed_at`, and until a reading
  completes there are no records, marks or new bests at all. When it answers false the pass ends as a new `PassEnd.held`, which
  waits `retryInterval` (15 minutes); `.idle` would ask again every 2 seconds, because the reading stays due.
- After Hevy is switched on again, the next weekly reading brings lift records into line with what the player changed in that
  older history meanwhile. It pays and takes no XP.

- [ ] Failing tests: `tidyingUpHevy` (a scored workout deleted, another edited, both dated while off: no revision, both unchanged,
  the cursor has moved; after switching on, a further edit is applied); `leftOutThenEdited` (no revision, unscored count 0);
  `silence` (30 quiet days while off is `ok`; switched on 2 days ago after 30 is `ok`; 6 days ago is `warn`); `rescan` (due while
  off: no page is fetched, `scan_completed_at` stands and the next wait is 15 minutes; a weekly reading half done when it is
  switched off goes on to its end; the first reading too).
- [ ] Run `WorkoutReconciliationTests`, `MonitoringEvaluatorTests`, `SQLiteMonitoringStoreTests`,
  `SQLiteReconciliationStoreTests`, `LiftHistoryImportServiceTests` and see the new ones fail. Implement, run them. Commit.

### Task 4: The switch's route

**Files:** `WorkoutSourceRoutes.swift`, `WebhookRouter.swift`, `ServerStores.swift`, the route tests, both privacy pages.
**Produces:**

```
GET /workout-sources  .read                 -> 200 {"schemaVersion":1,"hevy":{"isOn":true,"changedAt":null}}
PUT /workout-sources  .appWrite, no Watch   {"schemaVersion":1,"hevy":{"isOn":false}}
    -> 200 the same shape | 400 workout_sources_invalid | 403 hevy_unavailable | 413 | 503
```
```swift
public struct WorkoutSourcesPayload: Codable, Sendable, Equatable {
    public struct Hevy: Codable, Sendable, Equatable { public let isOn: Bool; public let changedAt: Date? }
    public let schemaVersion: Int; public let hevy: Hevy?       // nil for a player whose Hevy is not read here
}
```

`hevy` is nil for anyone but the owner, with the comment `pl-hevy-per-user` carries elsewhere. A body over 1 KiB is 413. A missing
store answers 503 before the body is read.

- [ ] Failing tests: the first `GET` is on with no date; `PUT` false twice gives one change and the same date; a second player
  gets no `hevy` and 403 on `PUT`; `{}` is 400; the read key cannot `PUT` and a Watch's key is told 403. Raise both pinned counts
  by 2. Implement, run `IronroadServerTests`. In the privacy pages say that the server keeps when Hevy was switched on and off,
  and the ID and end time of each workout left out. Commit. Ship pull request 1.

### Task 5: The list of exercises

**Files:** `TrainExerciseList.swift`, `SQLiteTrainExerciseStore.swift`, `SQLiteLiftRecordsStore.swift` (its rule for who sees a
made-up exercise moves to one shared constant, unchanged), `TrainService.swift`, `WebhookRouter.swift`,
`LiftHistoryIsolationTests` (its list of files that may name the history tables gains `SQLiteTrainExerciseStore.swift`, with the
reason: it reads what was last done, and nothing is scored from it). **Produces:** `GET /train/exercises` (`.read`), 200 or 503.

```swift
public struct TrainExerciseListPayload: Codable, Sendable, Equatable { public let schemaVersion: Int; public let exercises: [TrainExerciseListing] }
public struct TrainExerciseListing: Codable, Sendable, Equatable, Identifiable {
    public struct Last: Codable, Sendable, Equatable { public let at: Date; public let weightKilograms: Double?; public let repetitions: Int?
                                                       public let durationSeconds: Double?; public let distanceMetres: Double? }
    public let id: String; public let title: String; public let mark: String?; public let movement: String?
    public let entryKind: LiftEntryKind; public let mainSkills: [Skill]; public let otherSkills: [Skill]; public let last: Last?
}
public enum TrainExerciseOrder {
    public static func same(as current: TrainExerciseListing, in all: [TrainExerciseListing]) -> [TrainExerciseListing]
    public static func matching(_ search: String, skill: Skill?, in all: [TrainExerciseListing]) -> [TrainExerciseListing]
}
```

- Main and other skills come from `ExerciseAttributionTable.builtIn.roles(for:)`, else Hevy's own muscle groups. `mark` and
  `movement` come from `CanonicalLiftMovements.entry(for:)`.
- `last` is the best working set of the newest day it was done, in the Log or in Hevy's counted history: the heaviest, then most
  reps; the longest hold; the farthest. Counted history keeps weights and reps only (`lift_history_set`), so a hold or a run done
  only there has a date and no figure.
- `entryKind` is slice 1's reading of Hevy's type. `short_distance_weight` is weight and reps; `steps_duration` and
  `floors_duration` are time and distance, so their `last` may hold a time alone.
- **Order for a swap:** shares a main skill and is not the current one; the same movement first; then most skills shared, main and
  other together; then those done before, newest first; then title (the board `Swap`'s order, changed 28 December: a press never
  done stands above a fly done lately). An exercise paid by time or distance swaps with its own kind.
- **Search** ignores case and accents and finds every typed word anywhere in the title. With no search: done before, newest first,
  then title.
- Read with one query for the library and one for last times, never one per exercise.

- [ ] Failing tests: `same` over eight made-up listings gives the one order above, exactly, and an empty list for one with no main
  skill; "press incline" finds "Incline Press Machine"; a warm-up is never `last`; a title with a trailing space arrives trimmed;
  a second player does not see the owner's made-up exercises; a lift in counted history has a `last`, and a hold there has its
  date and no seconds; the body for all of `tools/qa/fixtures/exercise-templates.json` is under 200 KB; `lift` switched off is 503.
  Raise both pinned counts by 1. Implement, run. Commit. Ship pull request 2.

### Task 6: Swapping and adding, in the live workout

**Files:** `LiveWorkout.swift`, `game/tests/IronroadCoreTests/LiveWorkoutChangeTests.swift` (new),
`game/tests/IronroadPersistenceTests/PreviewMatchesServerTests.swift`. **Consumes:** `TrainExerciseFigures`, `TrainExerciseListing`.
**Produces:**

```swift
public extension LiveWorkout {
    enum SwapOutcome: Equatable, Sendable { case replaced(block: UUID), split(done: UUID, next: UUID), changedPlaces }
    mutating func swap(block: UUID, for listing: TrainExerciseListing, figures: TrainExerciseFigures?) throws -> SwapOutcome
    mutating func add(_ listings: [TrainExerciseListing], figures: [String: TrainExerciseFigures]) throws -> [UUID]    // at the end, in the order chosen
    mutating func fill(_ figures: TrainExerciseFigures)       // figures that arrived after it joined
    mutating func remove(block: UUID) throws                             // only when nothing in it is logged
}
```

- **Nothing logged:** the block is replaced where it stood, with a new block ID. **Part logged:** the logged rows stay in their
  block and the new one follows straight after it. Either way the one that arrives becomes `front`, a rest goes on, and a hold
  or a distance clock running in the one that leaves (`hold`, `distanceClock`) ends and logs nothing.
- **How many sets:** the number of unlogged working sets that are leaving. Their figures are the new exercise's own last sets in
  order, the last one repeated, and at least one set. Warm-ups leave with the old exercise. Never done before: the reps that were
  aimed for, and no weight.
- **Added:** its own last sets, all of them; never done before, three of 10 with no weight. Rest is the figures' rest, else 120
  seconds.
- **Already later in the workout, nothing logged in it:** the two blocks change places and keep their sets.
- `supersetID` belongs to the place, not the exercise: the one that arrives takes it, so A1, B1, A2, B2 goes on.
- Figures live in `LiveWorkout.figures`, one record for each template ID, so the same exercise twice is filled once.
- `fill` adds the record to `figures` and changes only rows the player has not logged or touched, then the scorer and slice 4's
  `LiveRecords` work everything out again. It needs a `touched` mark on a row, optional in the draft.

- [ ] Failing tests: `swapWhole` (four sets at 60 × 10 become the other's 40 × 12, 40 × 11, 40 × 10, 40 × 10 from three last sets,
  rest still 150, `front` the new block); `swapPartWay`; `laterToday`; `neverDone`; `swapEndsAHold` (and a distance clock); `addTwo` (order chosen, both
  at the end); `sameExerciseTwice` (adding one already done makes a second block with its own ID, and its gains continue the
  first's as the scorer's rule for repeats has it); `removeRefusesLogged`; `fillKeepsTouched`.
- [ ] `supersetGoesOn` and `noRoom` (the 41st throws and changes nothing) complete the list. `PKG LiveWorkoutChangeTests`:
  expected `has no member 'swap'`. Implement, run, then add one swapped and one added exercise to `PreviewMatchesServerTests`:
  equal to 0.01. Commit.

### Task 7: Joining, with and without signal

**Files:** `TrainExerciseListStore.swift`, `LiveWorkoutStore.swift`, `LiveWorkoutFiles.swift`, `SkillsAPIClient+Train.swift`,
`app/tests/iOS/TrainAnyExerciseTests.swift`. **Produces:** client `trainExercises() async throws -> TrainExerciseListPayload`;
`@MainActor @Observable final class TrainExerciseListStore { private(set) var exercises: [TrainExerciseListing]; func refresh()
async }`; on the workout store `swap(block:for:)`, `add(_:)`, `remove(block:)` and `retryFigures() async`.

- The list is kept in the account's Train folder and read before the network. It is refreshed when TRAIN opens and after a save.
- The exercise joins and the draft is written first. Then `trainFigures(ids:startedAt:at:energy:)` asks for all those chosen at
  once, and each answer goes to `fill`. A failure is quiet; blocks without figures ask again on the 15-second refresh and at
  Finish. Only `figures.exercises` is taken: the player's part stays START's until Finish reads it again.

- [ ] Failing tests: `figuresArriveLate` (join, log 40 × 10, type 42.5 on the next row, then figures: the logged row has its XP,
  42.5 stands, the third row has last time's weight); `noSignalEver` (three sets logged, Save works, the server prices them);
  `closedAndReopened` (the block and its missing figures survive); `listWithoutSignal` (yesterday's copy opens). Implement, run,
  commit.

### Task 8: The list on the screen

**Files:** `ExerciseListScreen.swift`, `PadTrainExerciseList.swift`, `LiveWorkoutScreen.swift`, `PadTrainWorkout.swift`,
`TrainPlace.swift`, `WorkoutLogCopy.swift`. **Produces:**

```swift
struct ExerciseListScreen: View {
    enum Choice: Equatable { case one(replacing: TrainExerciseListing), several(already: Set<String>) }
    let choice: Choice; let laterToday: Set<String>; let width: CGFloat; let chosen: ([TrainExerciseListing]) -> Void
}
// TrainPlace.Panel gains `swap(block: UUID)` and `addExercises`, so a changed iPad window keeps the list open
```

- **Swap exercise:** Cancel, a card for the exercise leaving ("Set 1 of 4"), "Works the same muscles" with their icons, the rows,
  and "All exercises" at the foot, which clears the filter and opens search. One tap swaps and closes. When nothing in the leaving
  exercise is logged, its card also has "Remove exercise". *Claude's choice:* one added by mistake needs a way out. Swap is there
  until every set of the *workout* is done (changed 28 December: `SetsFirstSum` and `SetsLastOfExercise` have it beside a finished
  exercise, and only `SetsAllDone` has none). From a finished exercise the other comes next, with all of last time's sets; one
  that was to come later today only comes forward. At most four choices stand above "All exercises", none of them cut off.
- **What a row says:** "Later today: do it now" first, then by what was last done: "Last time 65 kg × 10", "Last time 8 reps",
  "Last time 10 kg added × 8", "Last time 20 kg of help × 8", "Last time 0:45", "Last time 1.2 km"; "Last done 12 May" when there
  is only a date; "New to you". A weight prints by slice 4's `liftedKilograms`.
- **The empty workout** (`TrainNoRoutine`), held back from slice 1 until now: with no routines at all, TRAIN's big card starts a
  workout with nothing in it, open on Add exercises.
- **Add exercises:** search, a chip for each lifting skill, rows that take a gold number in the order tapped, "ADD 2". Untapping
  renumbers. The choice survives a search or another chip. `already` holds the exercises with sets still to do: they are ticked
  and cannot be chosen, as board 08 has it. One whose sets are all done can be added again.
- iPhone: over the workout, in its own frame. iPad: in the right pane, a grid of two or three columns by width, the exercises
  staying on the left; Swap and Finish stand under them, Add exercise ends the list.
- The rest clock goes on and stays in view. Slice 1's policy says what may cover a workout: a rest that ends does not close the
  list.
- Pictures by `ExercisePicture.assetName(templateID:)`; without one, the plain icon and the kit's word beside the name.

- [ ] Failing tests: every row line above, exactly; a weight of 81.25 kg is not rounded; an exercise with sets to do is ticked and
  one with none is not; "Remove exercise" goes once a set is logged; numbers after untapping the first of three; the
  longest fixture title whole on two lines at 375 points; every fixed string passes the `workoutLog` tier. Implement, compare with
  boards 03 and 08 at full size. Commit.

### Task 9: The drawn bar

**Files:** `LoadedBarLayout.swift`, `LoadedBar.swift`, `WeightPanel.swift`, `PadTrainWorkout.swift`, the `pl-*` art in
`design/concepts/train/art/` cleaned into slice 3's `app/sources/iOS/TrainAssets.xcassets` (`pl-25` is the 2.5 kg plate and `pl-125` the
1.25). **Consumes:** slice 3's `LiftKit.of(templateID:title:mark:entryKind:)` and `PlateRule.load(_:)`, with its `eachSide`,
heaviest first, `leftOver` of the whole weight, and `isLighterThanBar`. **Produces:**

```swift
struct LoadedBarLayout: Equatable {
    struct Piece: Equatable { let asset: String; let frame: CGRect }     // in the 150-point drawing, y centred on the bar
    let pieces: [Piece]                                                  // plates outwards from x = 66, then the clip
    init(eachSide: [Double])
}
```

- Sizes: 20 kg 11 × 62, 10 kg 9 × 46, 5 kg 7 × 34, 2.5 kg 5 × 26, 1.25 kg 4 × 20, clip 6 × 18. The clip always shows, so plates
  stop before the first that would end past x = 144. The words below always give the whole load.
- Under it, in slice 3's words: "20 + 10 + 1.25 each side"; for an empty bar "Just the bar"; for a weight below the bar's, no
  drawing and "Lighter than the bar"; for one the plates cannot make, "0.5 kg more than these plates make".
- Shown when `LiftKit` is `.barbell`. Dumbbells and the rest, with the lifts that load one end of a bar, keep slice 1's panel.
  The steps are slice 1's, 2.5 kg here and 2 kg for dumbbells, and the figure can still be typed.
- iPhone: in the panel from the foot. iPad: a card above the rep strip with its notch at the weight, so the strip and its rosette
  stay in view and move.

- [ ] Failing tests: `[20, 10, 1.25]` gives plates at x 66, 77 and 86 and the clip at 90; `[]` gives the clip alone at 66; eight
  20s give seven plates and the clip at 143; six 20s, 10, 5 and 2.5 (295 kg) draw the 20s and the 10, and the clip at 141; each y
  is 7 − height ÷ 2. 80.5 kg draws 20 and 10 with "0.5 kg more than these plates make"; 15 kg draws nothing. App test: tapping
  +2.5 at 80 kg turns the line to "20 + 10 + 1.25 each side" and moves the rosette from rep 10 to rep 8 against a mark of 104.
  Implement, compare with `01-lifting`. Commit.

### Task 10: The whole of it, on the practice server

**Files:** `app/tests/iOSUITests/IronroadTrainTests.swift`, run by slice 0's `tools/qa/check_train.py`.

- [ ] `testSwapAddAndSave`: start a routine, log one set, swap, log a set, add two exercises, bring a later one forward, close the
  app and open it again, stop the server, add one more and log it, start the server, save. The saved workout holds each exercise
  in order with its own sets, and the result's total equals the finish's. On iPhone 17 Pro and an iPad.
- [ ] Do the steps in "The contract for this slice" for every screen but Every workout counts, on both devices, the new states included.
  Read the pages at iPad wide, tall and narrow. Mend what differs. Ship pull request 3 and release its node.

### Task 11: Every workout counts

**Files:** `EveryWorkoutCountsPage.swift`, `SettingsPages.swift`, `SettingsCopy.swift`, `SettingsScreen.swift`,
`Pad/PadSettingsDetail.swift`, `SkillsAPIClient+Train.swift` (`workoutSources()` and `setHevy(isOn:)`), `SettingsPagesTests`,
`CardioAwardStoreTests`, `app/tests/iOS/EveryWorkoutCountsTests.swift`, `HANDOVER.md`, `releases.json`.

- `SettingsPage.workoutsFromHealth` becomes `everyWorkoutCounts`, keeping its raw value `cardio` and its place third in the list,
  so today's identifiers stand. Title "Every workout counts"; detail "Ironroad, Apple Health and Hevy".
- From the top, as the board `Choice` has it: "EVERY WORKOUT COUNTS"; one list of the newest four workouts of the Log, mixed, with their
  pictures, days, XP and slice 1's badges; "Log here" with Ironroad, "Pays as you go"; "Bring in the rest" with two switches. Apple Health, "Swims, rides, anything your Watch records", is today's
  `CardioAwardStore` switch (`phone.settings.cardio.toggle`); its heart-rate fields and notes stay beneath it when it is on. Hevy,
  "Any workout you save there" (`phone.settings.hevy.toggle`), reads and writes `/workout-sources`.
- **A source switched off dims its past workouts in the list** (to 0.22, over 0.25 s) and never removes them. Their XP stays.
- Off, the Hevy row says "Off since 3 Jan. What you have stays, and so do your routines." Back on, for that visit: "Workouts you
  finished while it was off stay out."
- The Hevy row is absent when the server sends no `hevy`. A switch the server did not confirm goes back, with "Not changed. Try
  again when you have signal."
- iPhone and iPad share the page's parts and its store; only the arrangement differs, as `PadSettingsWorkouts` does now.
- **Not here:** the first run's copy of this screen, its DONE button, and its line "Lifts need Hevy Pro". They belong to
  `sh-train-friends`.

- [ ] Failing tests: the list's order and the new title in `SettingsPagesTests`; no em dash in the new words; the row's four
  states; `offDimsNeverRemoves` (Hevy off: four rows still, the Hevy ones dimmed, the others not; the same for Apple Health); a refused
  switch goes back; no Hevy row for a second player. Change the old title in `CardioAwardStoreTests` (three
  places).
- [ ] Screen test `testSwitchHevyOffAndOn` against the practice server: switch off, deliver a Hevy workout that ended just now,
  see the Log unchanged; switch on, deliver one that ended after, see it arrive.
- [ ] Do the steps in "The contract for this slice", on both devices, its gate for the whole slice.
- [ ] Add the release note. The programme's "Done, for every slice". Ship. At the release, `shipped.py --also` names the first three
  nodes, and the three things under "For `sh-train-friends`" below are written into that node's summary.

## Server, storage and release notes

- **Migration:** `hevy-source`, two new tables, v98, or the next free number when it merges. Two `.account` lines in the manifest.
  Passed on Linux first.
- **Routes:** three more, so `PlayerRouteAccessTests` and `WatchKeyRouteTests` go up by 3 from whatever they hold that day (94
  after slice 6 as planned, so 97). `PUT /workout-sources` joins the list in `UnconfiguredWriteRouteTests` and `writeStores`. None
  opens to a Watch's write key; its read key may use both GETs, which slice 8 needs.
- **Switches:** `lift` in `IRONROAD_TRAIN_PARTS` governs `/train/exercises` only.
- **Order:** the exercise list is live on the server before the app that swaps, and the switch before the app that shows it. An older app never calls
  them. This app against an older server hides the Hevy row and keeps the routine's own exercises.
- **Rehearsal on a copy of the live data:** switch Hevy off, run one reconciliation pass and the health report, and see the same
  XP totals and no new alarm.
- **HANDOVER.md:** replace "Workouts from Health" with the new page, and add what switching Hevy off means.
- **Release note:** "Swap or add any exercise during a workout, and see the bar loaded for you." Then, with the switch: "Choose which apps' workouts count."

## Hands-on list

- Switch Hevy off, save a real workout in Hevy, and see that it stays out; switch it on and see the next one arrive.
- Read the drawn bar at arm's length in the gym. Swap with one hand, between sets.

## Left for later

- **For `sh-train-friends`:** the first run shows this same page; it ends with DONE there; and `FirstRunCopy.noProTitle` ("Lifts need
  Hevy Pro") goes, once a player who is not the owner can log lifts here.
- 15 and 25 kg plates: no picture exists, and slice 3's rule does without them. Choosing which plates your gym has.
- Making your own exercise: slice 10. Using this list for a routine: slice 9.
- Reordering exercises by hand during a workout.
