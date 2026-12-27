# Train 09: Your own routines

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Routines can be made, changed and deleted in Ironroad, and Hevy is no longer the only place they come from.

**After it, a player can** make a routine by tapping exercises, change any routine (one of Hevy's becomes their own version),
delete one with Undo, begin from Push, Pull or Legs if they have none, and plan their own routines in XP Forecast. iPhone and
iPad.

**Architecture:** A routine is one document with a revision, made and edited on the device and sent whole. The server keeps it in
one new table and turns it into a `HevyRoutine` where the library is read, so TRAIN, START, the Watch's list and XP Forecast need
no knowledge of where it came from. Nothing is written to Hevy, and no scoring rule changes.

**Links:** [design, "Making a routine"](../specs/2026-12-27-train-in-ironroad-design.md),
[programme](2026-12-27-train-0-programme.md), board `design/concepts/train/08-making-a-routine.png` (all but "Your own exercise").

**Roadmap node:** `sh-train-routines` (new; shell, L, depends on `sh-train-any-exercise`; `releaseExemption` worded as on
`sh-watch-first`).

**Pull requests:** (1) tasks 1 to 5, rules and server, nothing visible. (2) tasks 6 to 9, the screens. One release after both.

## Constraints
- IDs: a routine made here is `ir-` and a lowercase UUID, made on the device so a repeat is safe. A starter is `starter-push`,
  `starter-pull` or `starter-legs`. Any other ID is Hevy's.
- Limits: 100 live routines a player, titles of 1 to 60 characters after trimming. Exercises, sets and figures obey slice 1's
  `LoggedWorkoutLimits` (40, 30 each, 500 in all, 1,000 kg, 1,000 reps), so any routine can be logged. Rest 0 to 600 seconds.
- `PUT` body at most 128 KiB (`maximumRoutineBodyBytes`), because 500 sets with their IDs pass 64 KiB. It is read with slice 0's
  `decodeExactJSON(…, repeatedKeys: .betweenObjects)`, which lets a key repeat between items of a list.
- An exercise new to the player gets 3 sets of 10 with no weight; a hold, 3 sets of 30 seconds; a distance exercise, one set with
  nothing typed. Rest is the figures record's, else 120 seconds.
- Saves: 1 second after the last change, never later than 5 seconds after the first unsent one, one in flight. Leaving the page or
  the app sends at once. A player may make 300 requests a minute (`PlayerRequestLimiter`), so hold-to-repeat must not send each
  step.
- A routine still Hevy's, and a starter, have no Delete.
- No exercise name in code, or in any sentence or button. Starters hold template IDs only.
- A routine's title is never in capitals and has a line limit on its own `Text` (`RoutineTitleCaseScanTests`).

## Pictures to draw first
Sent to Ollie before tasks 6 to 9 are released. Nothing waits for them but the screen each one shows.

- **iPhone:** typing a name, and a 60-character name on the page and in the list; the Undo strip on the list and on the page; the
  "your own version" line; "no weight yet" with a total ending in "+"; a routine with nothing in it; the exercise list opened from
  a routine, with rows dimmed; a row being dragged; "Not saved yet"; changed, and deleted, on another device; "Not deleted"; a
  hold and a body-weight exercise open.
- **iPad:** the routine list; the three starters; a new routine (empty left, exercise list right); naming; Undo; upright (two
  panes) and one column.

## Review focus
1. Hevy is read again and its own copy replaces the player's version, because `refreshLibrary` answers from the fresh copy and not
   from `currentLibrary`. (Task 4, `refreshKeepsTheOwnVersion`)
2. A player with no Hevy library, or one kept for another connection, has own routines. Today that answers 409 or an empty list.
   (Task 4, `ownWithNoHevyLibrary`)
3. The answer to a save is lost, and newer edits then look like another device's. (Task 2, `noAnswerGoesFirst`)
4. A list read before the change asks for the routine by Hevy's old ID, or a plan made from Hevy's copy says "deleted". (Task 4,
   `theOldNumberStillAnswers`, `plansFollowTheReplacement`)
5. A weight typed on the page is ignored at START because last time's always wins. (Task 2, `offered`)

## Files
New: `Sources/IronroadCore/Train/RoutineDocument.swift`, `RoutineEdits.swift` (carry-down, naming, filling in, offered weight,
minutes), `StarterRoutines.swift`, `RoutineSaves.swift` · `Sources/HevyKit/OwnRoutineAdapter.swift` ·
`Sources/IronroadPersistence/SQLiteOwnRoutineStore.swift` · `Sources/IronroadServer/OwnRoutineRoutes.swift` ·
`Apps/Shared/Train/RoutineStore.swift` · `Apps/iOS/Train/RoutinePage.swift`, `RoutineExerciseCard.swift`, `UndoStrip.swift` ·
`Apps/iOS/Pad/PadTrainRoutine.swift` · the tests each task names.

Changed: `Database.swift`, `AccountTableManifest.swift`, `Stores.swift`, `ServerStores.swift`, `SQLiteStoreSet.swift`,
`ServerComposition.swift`, `WebhookRouter.swift` (register, `writeStores`), `XPForecastService.swift`,
`Apps/iOS/XPForecast/XPForecastPlanScreen.swift` (`XPForecastLibraryNotice`); slice 1's `TrainService`, `TrainPayloads`,
`SkillsAPIClient+Train`, `LiveWorkoutStore`, `LiveWorkoutFiles`, `TrainPlace`, `TrainRoutineList`, `TrainPage`, `PadTrainPage`,
`WorkoutLogCopy`; slice 5's `ExerciseListScreen` and `PadTrainExerciseList`; `releases.json`; the guard tests in task 5.

`S` is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/sh-train-routines`. `PKG <pattern>` is `./scripts/test.sh
--scratch-path "$S/spm" --cache-path "$S/cache" --filter '<pattern>'`; no match also exits 0, so read the count. The Linux gate is
`./scripts/linux-migration-gate.sh --work-dir "$S/linux"`. After adding a file under `Apps/`, run `scripts/regenerate-project.sh`.

## Tasks
### Task 1: Read this plan again against the code of that day
- [ ] Recheck, and correct this page before writing code: (a) `TrainService.routines(for:)` is still slice 1's one reader, and
  `XPForecastService.currentLibrary` what it reads; at c83c17b7e `refreshLibrary` builds its answer from `cached` directly; (b)
  the fields of `TrainStartPayload`, `TrainRoutineCard` (`source`), `TrainExerciseFigures`, `LoggedSet`; (c) `LiftEntryKind`,
  `LoggedWorkoutLimits`, the strict reader's name, `LoggedWorkoutStore.lastSets` and `runs`; (d) whether START still offers the
  routine's weight before last time's; (e) `TrainExerciseListing.mainSkills`, `ExerciseListScreen.Choice`, and where slice 5 keeps
  "three of 10"; (f) `LiveWorkoutStore.start`, its `Services`, `TrainPlace.Panel`, `TrainPageLayout`; (g) the next migration
  number and both pinned route counts; (h) which `TrainPart` guards the lifting routes. Commit the corrections alone.

### Task 2: The document and its rules
**Files:** the four in Core; `Tests/IronroadCoreTests/RoutineDocumentTests.swift`, `RoutineEditsTests.swift`,
`StarterRoutinesTests.swift`, `RoutineSavesTests.swift`. **Consumes:** slice 1's `LiftEntryKind`, `LoggedSet`,
`LoggedWorkoutLimits`. **Produces** (written short, as Train 01's "Reading the Swift below" explains):

```swift
struct RoutineDocument: Identifiable {
    static let ownPrefix = "ir-"
    struct PlannedSet: Identifiable { id: UUID; var set: LoggedSet; var weightTypedAt: Date? }
    struct Exercise: Identifiable { id: UUID; templateID: String; title: String; notes: String?; restSeconds: Int; supersetID: Int?
        sets: [PlannedSet] }
    schemaVersion: Int /* 1 */; id: String; sourceRoutineID: String?; title: String; titleIsTyped: Bool
    revision: Int /* 0 until saved */; createdAt: Date; exercises: [Exercise]
    var isOwn: Bool { get }
    func ownVersion(id: String, at: Date) -> RoutineDocument      // Hevy's records its source, a starter's none; titleIsTyped true
    func validated() throws -> RoutineDocument }                  // RoutineDocumentError.invalid(field)
enum RoutineEdits {
    enum Field { case weight(Double), repetitions(Int), seconds(Double), kind(String) }
    static func change(_ field: Field, set: UUID, in: RoutineDocument.Exercise, at: Date) -> RoutineDocument.Exercise
    static func filledIn(templateID: String, title: String, entry: LiftEntryKind, last: [LoggedSet], rest: Int?)
        -> RoutineDocument.Exercise
    static func name(mainSkills: [Skill?]) -> String
    static func offered(_ sets: [RoutineDocument.PlannedSet], last: [LoggedSet], lastDoneAt: Date?) -> [Double?]
    static func minutes(_ exercises: [RoutineDocument.Exercise], recentSeconds: [TimeInterval]) -> Int? }
struct StarterRoutine {                                           // not Codable
    id: String; title: String; exercises: [(templateID: String, sets: Int, repetitions: Int, restSeconds: Int)]
    func document(at: Date) -> RoutineDocument }
enum StarterRoutines { static let all: [StarterRoutine] }
struct RoutineSaves {                                             // no clock and no network, so every order can be tested
    mutating func changed(_ document: RoutineDocument, at: Date); func sendAt() -> Date?
    mutating func sending() -> (document: RoutineDocument, baseRevision: Int)?
    enum Answer { case saved(revision: Int), changedElsewhere(RoutineDocument), gone, refused, noAnswer }
    mutating func answered(_ answer: Answer, at: Date) }
```

- **Carry-down.** A new weight, rep count or time goes to every later set of that exercise with the same kind that still held the
  old value. A new kind changes that set only.
- **Name.** The first of each exercise's `mainSkills`, in order of first appearance, joined "A", "A and B", "A, B and C". Four or
  more is "Full Body", none is "Routine". Applied on each change while `titleIsTyped` is false; clearing a typed name returns to
  it.
- **Offered weight.** The nth warm-up takes last time's nth warm-up, the nth other set last time's nth other set, or the last of
  that sort where there were fewer. The routine's own weight is used when there is no last time or no set of that sort. *Claude's
  addition:* it is also used when it was typed after the last time the exercise was done, or a weight changed on this page would
  do nothing. The page and START use this for every routine, Hevy's too (slice 1 offered the routine's first); the planner uses it
  for routines made here and goes on pricing Hevy's as Hevy sent them.
- **Minutes.** The median of the last three times it was done. Without any: 45 seconds a set, or a hold's own time, and the rest
  after every set but the last of the routine, to the nearest minute. Nil if a distance set has no time.
- **Saves.** After `noAnswer` the same document and base go again 15 seconds later, or at launch, before anything newer.
  `changedElsewhere` replaces the document and drops what was unsent. `refused` goes back to the last saved copy, or, with none,
  keeps the document and sends nothing until it is changed. `gone` ends the document.
- **Starters** (sets × reps, rest). Push `79D0BB3A` 4×8 150, `07B38369` 3×10 120, `7B8D84E8` 3×8 120, `94B7239B` 3×12 90. Pull
  `6A6C31A5` 4×10 120, `55E6546F` 3×8 120, `BE640BA0` 3×15 90, `37FCC2BB` 3×12 90. Legs `D04AC939` 4×8 150, `2B4B7310` 3×8 120,
  `C7973E0E` 3×12 120, `062AB91A` 3×15 90. They are the four drawn on each card; all have a picture, muscles and type
  `weight_reps`. Titles come from `CanonicalLiftMovements.entry(for:)?.capturedTitle`, so its names need no look-up.

- [ ] Failing tests. `carryDown`: 80, 80, 80, 70 with set 1 changed to 85 is 85, 85, 85, 70; a warm-up of 80 stays 80; changing
  set 2 leaves set 1. `names`: [chest, chest, shoulders, triceps] is "Chest, Shoulders and Triceps"; two is "Chest and Triceps";
  four is "Full Body"; [nil] is "Routine". `newToYou`: 3 sets of 10, weight nil, rest 120. `fromLastTime`: warm-up 40 × 10 and
  three of 80 × 8 come back as those four sets. `offered`: routine 80, last 82.5 gives 82.5; 85 typed after the last time gives
  85, and 82.5 again once the exercise has been done since; four sets against two of last time repeat the second; no last time
  gives the routine's. `minutes`: Push with no history is 35 (13 × 45 + 1,500 = 2,085 s); 38, 52 and 50 minutes is 50.
  `ownVersion`: source kept for Hevy's, nil for a starter; notes, superset and rest kept. `validated` refuses 61 characters, no
  title, rest 610, each limit plus one, a weight of -1; no exercises is allowed. `starters`: every ID has an attribution row and a
  title, 13 sets each.
- [ ] Failing `RoutineSavesTests`: ten changes within a second give one send; changes every 0.5 s send by 5 s; a change made while
  one is in flight goes next with the returned revision and is not overwritten by the answer; `noAnswerGoesFirst`: send A at base
  3, no answer, edit to B: A at base 3 goes again, is answered 4, then B goes at base 4; each other answer as above; a coded and
  decoded value sends the same thing.
- [ ] `PKG 'Routine(Document|Edits|Saves)Tests|StarterRoutinesTests'` fails to compile on the missing types. Implement, run,
  commit.

### Task 3: Kept on the server
**Files:** the store and what registers it; `Tests/IronroadPersistenceTests/SQLiteOwnRoutineStoreTests.swift`. **Produces:**
migration `vNN-train-routine`, next free number at merge:

```sql
CREATE TABLE train_routine(user_id TEXT NOT NULL REFERENCES account(user_id), routine_id TEXT NOT NULL, source_routine_id TEXT,
  revision INTEGER NOT NULL, body_json TEXT NOT NULL, created_at DOUBLE NOT NULL, updated_at DOUBLE NOT NULL, deleted_at DOUBLE,
  PRIMARY KEY(user_id, routine_id));
CREATE UNIQUE INDEX idx_train_routine_source ON train_routine(user_id, source_routine_id)
  WHERE deleted_at IS NULL AND source_routine_id IS NOT NULL;
```
```swift
public enum OwnRoutineSaving: Sendable, Equatable { case saved(RoutineDocument), changed(RoutineDocument), gone, tooMany }
public protocol OwnRoutineStore: Sendable {
    func live(for user: UserID) async throws -> [RoutineDocument]                    // newest made first
    func save(_ routine: RoutineDocument, baseRevision: Int, at: Date, for user: UserID) async throws -> OwnRoutineSaving
    func delete(id: String, at: Date, for user: UserID) async throws -> Bool         // true again for one already deleted
    func restore(id: String, for user: UserID) async throws -> OwnRoutineSaving?     // nil: no such routine
}
```

One write transaction each. A new ID with base 0 is made at revision 1. `save` with the stored revision writes revision + 1. With
another revision it returns `.saved` with the stored copy if that already equals what was sent, leaving out revision, else
`.changed`. A second live version of one Hevy routine returns `.changed` with the first. A deleted routine, or an unknown one with
a base above 0, returns `.gone`: only `restore` brings one back.

- [ ] Failing tests for each sentence above; 100 live routines then one more is `.tooMany`; another player's ID is separate;
  restore brings the same revision back, and `.changed` when a second version now holds the source; export and erase include the
  table.
- [ ] Add `.account("train_routine")` to the manifest and the name to `MigrationLedgerTests`. `PKG
  'SQLiteOwnRoutineStoreTests|MigrationLedgerTests|AccountTableManifestTests|MultiUserScopingTests'`, then the Linux gate. Commit.

### Task 4: In the library, wherever it is read
**Files:** `OwnRoutineAdapter.swift`, `XPForecastService.swift`, `TrainService.swift`, `XPForecastPlanScreen.swift`;
`Tests/HevyKitTests/OwnRoutineAdapterTests.swift`, `Tests/IronroadPersistenceTests/OwnRoutineLibraryTests.swift`. **Produces:**

```swift
public enum OwnRoutineAdapter {
    /// `offered` weights, so a plan and START agree. `updatedAt` is "r<revision>", so `revision` works as Hevy's does.
    public static func routine(_ document: RoutineDocument, last: [String: (sets: [LoggedSet], doneAt: Date)]) -> HevyRoutine
    public static func document(_ routine: HevyRoutine) -> RoutineDocument           // revision 0, Hevy's ID, bottom of a rep range
    public static func merged(hevy: HevyRoutineLibrary?, own: [HevyRoutine], sources: [String: String], at: Date)
        -> HevyRoutineLibrary?
    /// The one way to find a routine by ID: its own, or the own version that took its place. `sources` is Hevy ID to own ID.
    public static func find(_ id: String, in library: HevyRoutineLibrary, sources: [String: String])
        -> (routine: HevyRoutine, folder: HevyRoutineLibrary.Folder)?
}
// XPForecastService.init gains, defaulted nil, the second for lastSets:
//   ownRoutines: (any OwnRoutineStore)? = nil, workouts: (any LoggedWorkoutStore)? = nil
```

- An own version stands in its source's place and folder. The rest go into the one folder with no ID, before Hevy's loose ones; a
  second such folder would clash. Nothing at all from either is nil, as now.
- The merge happens after the cached copy is read and after a refresh. The cached copy itself stays exactly as Hevy sent it, and
  the library payload's `fetchedAt` stays Hevy's own read time, nil if Hevy was never read.
- `routineDetail`, `createPlan`, `updatePlan`, `source(of:in:)`, the three folder-title look-ups and START all use `find`. A plan
  keeps the routine ID it was asked with, because the phone matches it to what was picked (`PlanWeekPresentation.waiting`).
- `source(of:in:)` for a routine made here: `.current` needs the same routine ID and the same revision, since two own routines can
  both be "r3". The weights are not compared: the offered weight moves after each workout.
- The planner does not show starters. `XPForecastLibraryNotice` shows "ROUTINES UNAVAILABLE" only over an empty list, and its
  other line becomes "Make one in Train, or save one in your workout app and refresh."

- [ ] Failing tests: `refreshKeepsTheOwnVersion`; `ownWithNoHevyLibrary` lists, starts and plans, with `fetchedAt` nil; another
  connection's cached copy is still ignored; `theOldNumberStillAnswers` for detail, a new plan and START;
  `plansFollowTheReplacement`: a plan from Hevy's copy says `.newerAvailable`, Update takes the own version and it is `.current`;
  with the own one deleted, a plan never updated is `.current` and an updated one `.newerAvailable`, and Update gives Hevy's back.
  Doing the workout does not make its plan `.newerAvailable`; a deleted routine with no source is `.deleted`, and its plan still
  forecasts from its own copy; `document(routine(d))` keeps order, kinds, rest, notes, supersets; the same exercise twice stays
  twice.
- [ ] `PKG 'OwnRoutineAdapterTests|OwnRoutineLibraryTests|XPForecastServiceTests|TrainServiceTests'`. `XPForecastServiceTests`
  must pass unchanged; in `TrainServiceTests` only the weight START offers may change. Commit.

### Task 5: Routes and what START sends
**Files:** the routes, `TrainService`, `TrainPayloads`, the client; `Tests/IronroadServerTests/OwnRoutineRouteTests.swift`.
**Produces:**

```
PUT    /train/routines/:routineID          {"schemaVersion":1,"baseRevision":0,"routine":{…}}
       200 {"schemaVersion":1,"routine":{…}} | 400 routine_invalid | 404 routine_not_found (deleted) | 413
       409 {"error":{"code":"routine_changed",…},"routine":{…}} | 409 too_many_routines
DELETE /train/routines/:routineID          204 | 404 routine_not_found
POST   /train/routines/:routineID/restore  200 as PUT | 404 | 409 routine_changed
All three: 503 service_unavailable while `lift` is off or the store is missing, then 403 logging_unavailable if not the owner
```

- All `.appWrite`, ordinary cost, shut to a Watch. A path ID that differs from the document's, or does not start `ir-`, is 400.
- `TrainStartPayload` gains `document: RoutineDocument?` (own, Hevy's and starters) and `recentSeconds: [Double]?`, the last three
  times. `TrainRoutineCard.source` gains `ironroad` and `starter`, and its `minutes` comes from `RoutineEdits.minutes`.
- "Done before" for an own version is `LoggedWorkoutStore.runs` for its own ID and for its source's ID and title, joined by
  workout, newest first. So it keeps its place in slice 1's order (newest done first). One made here and never done stands above,
  newest first.
- Starters are listed only when the merged library is empty. START answers for their IDs always, so one begun yesterday can be
  begun again.
- The client gains `saveRoutine(_:baseRevision:)`, `deleteRoutine(id:)`, `restoreRoutine(id:)` and
  `RoutineChangedElsewhere(routine:)`, read before `sendAPI` turns the 409 into `.conflict`, as `saveLoggedWorkout` does. A 404
  already throws `XPForecastRoutineIsGone`.

- [ ] Failing tests: two exercises with three sets each is saved (the repeated-key trap); each status above; `{}` is 400 with the
  store and 503 without; a non-owner stores nothing; a routine made here opens on START with last time's weights; a starter's
  START lists four exercises with figures, with Hevy down and no Hevy library too; a workout logged from `ir-…` counts in that
  routine's minutes and place, and so do its source's; saving a changed routine leaves a finished workout's page as it was.
- [ ] Both pinned counts go up by 3. Add the routes to `UnconfiguredWriteRouteTests` and the store to `OperatorSummaryTests`.
  Update the privacy audit and policy pages (routines are kept). Run `./scripts/test.sh` whole, with the same two paths. Commit,
  ship pull request 1.

### Task 6: The page's store
**Files:** `RoutineStore.swift`, `LiveWorkoutStore.swift`, `LiveWorkoutFiles.swift`; `AppsTests/iOS/RoutineStoreTests.swift`.
**Produces:**

```swift
@MainActor @Observable final class RoutineStore {            // takes LiveWorkoutStore.Services, as slice 1's store does
    private(set) var document: RoutineDocument?; private(set) var minutes: Int?
    private(set) var estimate: (total: Double, isPartial: Bool, skills: [(Skill, Double)])
    enum Notice: Equatable { case ownVersion, notSavedYet, changedElsewhere, deletedElsewhere, notDeleted, refused }
    private(set) var notice: Notice?
    func open(id: String) async; func startNew(); func edit(_ change: (inout RoutineDocument) -> Void)
    func add(_ listings: [TrainExerciseListing]) async; func remove(exercise: UUID); func undo() async; func delete() async
    func startPayload() -> TrainStartPayload?
}
extension LiveWorkoutStore { func start(_ payload: TrainStartPayload) }     // slice 1's start(routineID:) ends in it
```

- The first edit of a Hevy routine or a starter makes the own version. A new routine is not sent until it has an exercise, so none
  is left behind empty.
- Each unsent routine is one file, its whole `RoutineSaves`, at `routines/<routine ID>.json` in the account's Train folder. It is
  written before the screen moves on, and sent again at launch and on the ordinary refresh.
- The estimate is `LiveWorkoutScorer` over the document with every set counted as done, `isFinishing` true. `startPayload()` is
  built from the document and the figures already held, so START needs neither a save nor a signal.
- Delete cancels what was unsent, after any save in flight, and a 404 counts as deleted. With no signal nothing is removed: "Not
  deleted. That needs a signal." An Undo that fails keeps its strip. Undo lasts 6 seconds; a second removal ends the first one's.
- `gone` closes the page to the list with "Deleted on another device."

- [ ] Failing tests: the estimate equals the scorer's total for the same sets; one weightless exercise leaves the others' sum with
  `isPartial` true; closed with changes unsent in two routines and reopened, both are sent; `changedElsewhere` shows the newer
  copy; `gone` closes and is not sent again; delete with no signal keeps the routine, and Undo restores one deleted;
  `startPayload()` with the server stopped has the newest edit; an account change neither sends nor deletes the other's files.
- [ ] `python3 scripts/app_check.py` fails to compile on `RoutineStore`. Implement, run again, commit.

### Task 7: The list and choosing exercises
**Files:** `TrainRoutineList.swift`, `TrainPage.swift`, `PadTrainPage.swift`, `ExerciseListScreen.swift`,
`PadTrainExerciseList.swift`, `UndoStrip.swift`, `WorkoutLogCopy.swift`; `AppsTests/iOS/RoutineScreensTests.swift`.

- The list is flat, in the server's order, Hevy's badge on Hevy's only. Below it "NEW ROUTINE"; or, with starters, the line "Three
  to start you off. Change anything you like." and "MAKE YOUR OWN". Both open the exercise list at once, and ADD then opens the
  new routine's page. The design's Routines tile joins TRAIN and opens this list alone (`TrainPlace.showsRoutineList`).
- iPhone: slice 5's list as it is, `.several(already:)`: gold numbers, rows already in the routine dimmed and dead, "ADD 2".
- iPad, beside a routine, as drawn: `Choice` gains `adding(already: Set<String>)`. A tap adds that exercise at the end at once and
  ticks it in green; there is no ADD, and a ticked tile does nothing. In one column the iPad uses the iPhone's way.
- [ ] Failing tests: a list with only Hevy's shows no starters; each `source` has its badge or none; `.adding` calls `chosen` once
  a tap and never for a ticked tile; "NEW ROUTINE" then ADD gives a document with those exercises in order. Implement, compare
  with frames 1 to 3 and the iPad's, commit.

### Task 8: One routine
**Files:** `RoutinePage.swift`, `RoutineExerciseCard.swift`, `PadTrainRoutine.swift`, `TrainPlace.swift`;
`RoutineScreensTests.swift`, `Tests/iOSUITests/IronroadTrainRoutineTests.swift`.

- One page to start from and to change: pencil for the name, up to four skills on iPhone and three on iPad, one card open at a
  time, handle to reorder, Add exercises, START, and Delete routine on own ones only.
- The open card reuses `LiveSetTable`'s row, `RepStrip`, `WeightPanel` and `SetKindPanel`, with −15 and +15 for rest, Swap, ✕ and
  Add a set (a copy of the last). A tap on the strip here sets the target and logs nothing. Holding + or − runs on after 0.4 s at
  8 steps a second. A hold steps by 5 seconds; a body-weight exercise shows no weight. Swap opens the list on the same muscles,
  keeps the rest and fills in the new exercise's sets.
- Lines: "This is now your own version. Hevy's stays as it was." · "Routine deleted" · "Exercise removed" · "Not saved yet. It
  goes when there is signal." · "Changed on another device. This is the newest copy." Delete asks no question: Undo answers it.
- iPad from slice 1's `TrainPageLayout`: two panes from 640 points, routine left, exercise list or the chosen exercise right.
  Narrower is the iPhone's page. What is open lives in `TrainPlace`, so turning keeps it.
- [ ] Failing screen test on the practice server: make a routine of two exercises, change a weight, reorder, remove one and Undo,
  leave and return, START, log a set, finish; then change a Hevy routine and find the line and the missing badge; delete it and
  see Hevy's return without a Delete; and once with the server stopped for the edits and started again. Run it with Train 01's
  `UI` command as `-only-testing:IronroadUITests/IronroadTrainRoutineTests`, on an iPhone 17 Pro and an iPad.
- [ ] Implement. Compare every state with its picture at full size, iPad wide, upright and at 375 points. Commit.

### Task 9: Finish and release
- [ ] Plan an own routine in XP Forecast on the practice server. Check that the Watch app builds. If slice 8 is out, its list
  shows a new routine on opening, with no Watch change. Release note, one review of the branch, full screen tests once, then the
  programme's "Done, for every slice".

## Server, storage and release notes
- One migration (`train_routine`, plain `CREATE`), three routes, no new switch: `lift` in `IRONROAD_TRAIN_PARTS` governs them.
- Server first, then the app; today's apps ignore the new optional fields. An older server ignores the table, and own routines
  come back with the newer one.
- The rehearsal saves, deletes and restores one routine on the copy of the live data, and reads the forecast before and after: it
  must be the same.
- `releases.json`: "Make your own routines in Train, or change one from Hevy, on iPhone and iPad."

## Hands-on list
Nothing that only a real device can show. Add to slice 17's list: "Change a weight with a sweaty thumb between sets; does holding
+ run too fast?"

## Left for later
A routine from a workout already done, making supersets, folders, notes typed here (those from Hevy are kept and shown), editing
on the Watch, and merging two devices' changes row by row: here the newest copy wins and says so.
