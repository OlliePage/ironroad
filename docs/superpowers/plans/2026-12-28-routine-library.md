# The routine library: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ironroad keeps every routine itself. Hevy only adds to it, and never undoes a change or a deletion made here.

**After it, a player can** delete or move any routine, wherever it came from; press refresh and be told what came in; and, where
they and Hevy have both changed a routine, look at Hevy's version and keep theirs or take it. iPhone, iPad and Watch.

**Architecture:** One row for each of Hevy's routines, under Hevy's own ID, holding the version last taken. A routine changed
here is still a row in `train_routine` that stands over it, exactly as today, so every ID that a phone, a plan or a past workout
holds goes on working and the previous server can go back in. A pure function in `HevyKit` merges a complete reading of Hevy
into those rows. Everything that lists routines reads the rows and never Hevy's cached copy.

**Tech stack:** Swift 6.4, GRDB, Hummingbird, SwiftUI. No new dependency.

**Spec:** [One routine library, and one screen to choose from it](../specs/2026-12-28-one-routine-library-and-screen-design.md),
Part 1. Part 2, the shared screen, has a plan of its own, written once Ollie has seen the last drawings. Drawn on the same pictures but part of that plan: the ticks and START beside
the list, "Planned for today", "Last time 42,646 XP" on the routine's page, and `11-a-past-swim.jpg`.

**Roadmap node:** `in-routine-library`. **Pull requests:** (1) tasks 1 to 5, the server. (2) tasks 6 to 8, the apps. One release
after both, the server first.

## Global constraints

- Nothing is ever written to Hevy. `HevyClient` stays read-only.
- A reading that fails or is incomplete changes nothing. A routine missing from a complete reading stays here.
- Hevy is read only when the player asks, and once by itself for a player whose Hevy was never read, as now. Only the owner's
  Hevy is read (`user == .owner`), as now.
- "Changed in Hevy" never counts a weight on its own. "Changed here" is any own version standing over the routine.
- `RoutineDocument.maximumLive` (100) counts only routines with no `sourceRoutineID`.
- Folder IDs are whole numbers on the wire. Hevy's keep their own; one made here is negative: one below the lowest there is.
- New fields in a payload are optional, so an older app or Watch decodes it. No field or route in use today changes meaning.
- What a saved workout earned, and every row about saved workouts, stays as it is.
- Titles wrap and are never cut. No accessibility work; only `.accessibilityIdentifier`.
- Every run of `./scripts/test.sh` also takes `--scratch-path` and `--cache-path` in this node's own scratch folder. A filter that matches nothing
  still passes, so read the count.
- `~/.claude/hooks/test-budget.py`: 30 minutes a day on this branch. Run only the filters named here, and the scans once before the release.
- Words, exactly:
  - An update: `2 added, 1 updated` (a part that is nought is left out), then `1 newer in Hevy` as another part. With none: `Nothing new in Hevy`.
  - A failed one: `Hevy did not answer. Your routines are as they were.`
  - On a row and on the page: `Newer in Hevy`. The page's button: `LOOK`. Hevy's version: `HEVY'S VERSION`, `Keep mine`, `Use Hevy's`.
  - On Hevy's version, beside an exercise that differs: `yours has 3`, `not in yours`, or `changed` when the sets are as many. One Hevy's lacks: `Only in yours`.
  - After them: `Yours stays.` and, with Undo, `Hevy's version now.`
  - On a row that has just come in: `New`, until the next update or until the app is closed.
  - Moving: `Move to a folder`, `No folder`, `New folder`, then `Moved to Winter block` or `Moved out of its folder`.
  - Deleting anything: `Routine deleted`, with Undo. `versionDeleted` and its words go.

## Review focus

1. **A phone sends a change to a routine deleted meanwhile on the iPad.** It must not come back: the answer is `.gone`, and the app says "Deleted on another device." (task 2)
2. **Hevy answers with an empty list,** as it does when an account is reset. Every routine stays. (task 1)
3. **Hevy's version is taken after workouts done from the player's own.** Last time, last XP and the plan still find them, though the ID went back to Hevy's. (task 3)
4. **The Hevy key is changed.** The list must not empty, as it does today. (task 3)
5. **Refresh is the first thing pressed after the release.** The old copy is taken first, so it says what is new and not "34 added". (task 3)

## Files

| File | What it is for |
|---|---|
| Create `Sources/HevyKit/KeptRoutineLibrary.swift` | The rows as values, and the merge |
| Create `Sources/HevyKit/RoutineContents.swift` | What counts as a change |
| Create `Sources/HevyKit/OfferedSets.swift` | The sets START offers, moved out of `TrainService` |
| Create `Sources/IronroadPersistence/SQLiteRoutineLibrary.swift` | The tables, and an extension of `SQLiteOwnRoutineStore` |
| Modify `Sources/IronroadServer/OwnRoutineStore.swift` | The store's new methods |
| Modify `XPForecastService.swift`, `XPForecastService+Holding.swift`, `TrainService.swift` | Read the rows |
| Create `Sources/IronroadServer/RoutineLibraryRoutes.swift` | Moving, and Hevy's newer version |
| Create `Sources/IronroadCore/Train/RoutineLibraryPayloads.swift` | What those send |
| Create `Apps/iOS/Train/RoutineFolderPicker.swift`, `HevyVersionPage.swift` | The two new screens |
| Modify `RoutineStore.swift`, `RoutinePage.swift`, `PadTrainRoutine.swift`, `TrainRoutineList.swift`, `RoutineListPage.swift`, `XPForecastPlanScreen.swift`, `PadPlanRoutines.swift`, `WatchTrain.swift`, `WatchRoutineListScreen.swift`, `WorkoutLogCopy.swift` | Use them |

---

### Task 1: What an update does

**Files:** create `KeptRoutineLibrary.swift`, `RoutineContents.swift`, `RoutineLibraryPayloads.swift`; test `Tests/HevyKitTests/KeptRoutineLibraryTests.swift`.

**Interfaces, produced:**

```swift
/// Everything in a routine, its title included, except its weights and its IDs. Supersets are compared by which exercises share one.
public struct RoutineContents: Equatable, Sendable {
    public init(_ document: RoutineDocument)
    public init(_ routine: HevyRoutine)          // through OwnRoutineAdapter.document
}
public struct KeptRoutineLibrary: Equatable, Sendable {
    public struct Routine: Equatable, Sendable {
        public let id: String                    // Hevy's
        public var taken: HevyRoutine            // what the library holds
        public var sent: HevyRoutine?            // Hevy's newer one, offered and not yet answered
        public var folderID: Int?                // Hevy's folder for it
        public var position: Int
        public var deletedAt: Date?
    }
    public struct Folder: Equatable, Sendable { public let id: Int; public var title: String; public var position: Int }
    public var takenAt: Date?                    // nil until Hevy has been read once
    public var routines: [Routine]
    public var folders: [Folder]
    /// Where the player put a routine: Hevy's ID, or its own if it has none. A nil value is "no folder".
    public var places: [String: Int?]
    /// Every own version a routine of Hevy's has had, deleted ones included.
    public var versions: [String: [String]]
    public static let empty: KeptRoutineLibrary
    public func taking(_ hevy: HevyRoutineLibrary, own: [RoutineDocument]) -> (library: KeptRoutineLibrary, update: RoutineUpdate)
    /// Folders in order, empty ones left out, "no folder" last. Own ones with no source come first in theirs, newest first.
    public func library(own: [HevyRoutine], documents: [RoutineDocument]) -> HevyRoutineLibrary
    /// Every ID a routine has gone by, to the one it goes by now.
    public func standing(own: [RoutineDocument]) -> [String: String]
}
```

In `Sources/IronroadCore/Train/RoutineLibraryPayloads.swift`, with a memberwise initialiser each:

```swift
/// `added` holds Hevy's IDs, so the app can mark those rows.
public struct RoutineUpdate: Codable, Sendable, Equatable { public let added: [String]; public let updated: Int; public let newer: Int }
```

The rule for a routine that is in both, `own` being a live own version over it:

| | Hevy's contents as `taken` | Hevy's contents differ from `taken` |
|---|---|---|
| No `own` | `taken` = Hevy's, `sent` = nil | the same, and `updated` + 1 |
| `own`, whose contents equal Hevy's new ones | – | `taken` = Hevy's, `sent` = nil |
| `own`, whose contents differ | `sent` = nil | `sent` = Hevy's; `newer` + 1 unless `sent` already had those contents |

`folderID` and `position` always follow Hevy. A routine that moved, with no entry in `places`, counts once in `updated`.

- [ ] **Step 1: Write the failing tests.** One `@Test` for each line of the spec's table, on a library of `push` and `legs` in folder 1:

```swift
@Test func newInHevyIsAdded()            // added == ["pull"], in its folder
@Test func changedOnlyInHevyIsUpdated()  // taken.title == "Push B", updated == 1
@Test func aWeightAloneIsTakenQuietly()  // taken has 85 kg, update == .init(added: [], updated: 0, newer: 0)
@Test func changedOnlyHereStays()        // sent == nil, update all nought
@Test func changedInBothIsOffered()      // taken unchanged, sent.title == "Push B", newer == 1; read again: newer == 0
@Test func theSameChangeInBothIsNotOffered()
@Test func deletedInHevyStays()
@Test func deletedHereStaysAway()        // row with deletedAt, changed in Hevy: untouched, update all nought
@Test func anEmptyReadingRemovesNothing()
@Test func movedInHevyMoves()            // folderID == 2, updated == 1
@Test func movedHereStays()              // places["push"] = -1: library lists it under -1, update all nought
@Test func supersetsAreComparedByWhoSharesOne() // Hevy renumbers 0,0,1,1 to 3,3,7,7: no change
@Test func aFolderWithNothingInItIsNotListed()
@Test func everyNameLeadsToTheOneThatStands()   // live own: standing["push"] == own.id; deleted own: standing[own.id] == "push"
```

- [ ] **Step 2:** `./scripts/test.sh --filter KeptRoutineLibraryTests`. Expected: does not compile, `KeptRoutineLibrary` not found.
- [ ] **Step 3:** Implement both files. `library` builds a `HevyRoutineLibrary` with its existing initialiser.
- [ ] **Step 4:** Run the same filter. Expected: all pass.
- [ ] **Step 5:** Commit: `Hevy only adds to the routine library: what an update does`.

### Task 2: Kept in the database

**Files:** create `SQLiteRoutineLibrary.swift`; modify `Database.swift`, `AccountTableManifest.swift`, `OwnRoutineStore.swift`,
`SQLiteOwnRoutineStore.swift`, `docs/product/2026-12-22-privacy-audit.md` (its line on own routines); test
`Tests/IronroadPersistenceTests/SQLiteRoutineLibraryTests.swift`, `MigrationLedgerTests.swift`.

**Interfaces.** Consumes task 1. Adds to `OwnRoutineStore`:

```swift
/// Nil until something has been taken from Hevy.
func library(for user: UserID) async throws -> KeptRoutineLibrary?
/// The merge, read and written in one transaction.
func take(_ hevy: HevyRoutineLibrary, for user: UserID) async throws -> RoutineUpdate
func move(id: String, to place: RoutineMoveRequest.Place, for user: UserID) async throws -> RoutineMoving
/// Takes Hevy's newer version, or says no to it. False when `revision` is not the one waiting.
func answer(id: String, takesHevys: Bool, revision: String, at: Date, for user: UserID) async throws -> Bool
```

`enum RoutineMoving: Sendable, Equatable { case moved(RoutineFolder?), noRoutine, noFolder, badTitle }` stands beside it; nil is "no
folder". In `RoutineLibraryPayloads.swift`: `RoutineFolder { folderID: Int, title: String, count: Int }`, and
`RoutineMoveRequest { schemaVersion: Int, place: Place }` with `enum Place { case folder(Int), new(String), none }`.

The migration is `v100-routine-library`, or the next free number when it is written:

```sql
CREATE TABLE train_library (user_id TEXT PRIMARY KEY REFERENCES account(user_id), taken_at DOUBLE NOT NULL);
CREATE TABLE train_library_routine (
    user_id TEXT NOT NULL REFERENCES account(user_id), source_routine_id TEXT NOT NULL, taken_json TEXT NOT NULL,
    sent_json TEXT, folder_id INTEGER, position INTEGER NOT NULL, deleted_at DOUBLE, PRIMARY KEY (user_id, source_routine_id));
CREATE TABLE train_library_folder (
    user_id TEXT NOT NULL REFERENCES account(user_id), folder_id INTEGER NOT NULL, title TEXT NOT NULL,
    position INTEGER NOT NULL, PRIMARY KEY (user_id, folder_id));
CREATE TABLE train_library_place (
    user_id TEXT NOT NULL REFERENCES account(user_id), routine_id TEXT NOT NULL, folder_id INTEGER,
    PRIMARY KEY (user_id, routine_id));
```

It only adds, and copies nothing: the first copy is task 3's, so that no migration depends on code that will change.

What else changes in the store:
- `delete(id:)` takes any ID. With a row of Hevy's behind it, that row's `deleted_at` and the own version's are set together.
- `restore(id:)` undoes exactly that. For an ID of Hevy's it answers `.saved(OwnRoutineAdapter.document(taken))`.
- `save` answers `.gone` for an own version whose row of Hevy's is deleted.
- `answer(takesHevys: true)`: `taken` = `sent`, `sent` = nil, own version soft-deleted. `false`: `taken` = `sent`, `sent` = nil.
- A folder made here goes after Hevy's. A title that is there already, whatever its capitals, is that folder. Titles are 1 to 60
  characters after trimming, as a routine's are.

- [ ] **Step 1: Write the failing tests:**

```swift
@Test func takingTwiceChangesNothingMore()       // second update all nought; library equal
@Test func deletingOneOfHevysKeepsItAway()       // delete("push"), take the same again: not listed; restore("push"): listed
@Test func deletingAnOwnVersionTakesHevysWithIt() // delete(own.id): neither listed; restore(own.id): own stands again
@Test func aLateChangeDoesNotBringItBack()       // delete("push"); save(ownVersion of push, base 0) == .gone
@Test func takingHevysAndUndoingIt()             // answer(true): "push" stands; restore(own.id): own stands, sent == nil
@Test func keepingMineIsNotAskedTwice()          // answer(false): sent == nil; Hevy changes again: sent != nil
@Test func anAnswerToAnOlderVersionIsRefused()   // wrong revision == false, nothing changed
@Test func aFolderOfTheSameNameIsTheSameFolder() // "winter block" after "Winter block": one folder, id -1
@Test func onlyRoutinesMadeHereCountToTheLimit() // 100 of Hevy's and 99 made here: one more saves, the next is .tooMany
@Test func onePlayersLibraryIsTheirsAlone()
```

- [ ] **Step 2:** `./scripts/test.sh --filter 'SQLiteRoutineLibraryTests|MigrationLedgerTests|AccountTableManifestTests'`. Expected: does not compile.
- [ ] **Step 3:** Implement. `take` calls `KeptRoutineLibrary.taking` inside `database.writer.write`. All four tables go into the manifest with `.account(…)`.
- [ ] **Step 4:** Run the same filter with `SQLiteOwnRoutineStoreTests` added. Expected: all pass.
- [ ] **Step 5:** Commit: `The routine library is kept in the database`.

### Task 3: Everything reads it

**Files:** modify `XPForecastService.swift`, `XPForecastService+Holding.swift`, `TrainService.swift`, `XPForecastPayloads.swift`,
`TrainPayloads.swift`, `OwnRoutineAdapter.swift`; test `OwnRoutineLibraryTests.swift`.

**Interfaces.** Consumes tasks 1 and 2. Produces:
- `CurrentLibrary`: `library`, `fetchedAt` (from `takenAt`), `own`, `standing: [String: String]` in place of `sources`, and
  `kept: KeptRoutineLibrary` in place of `hevy`. `routine(id:)` answers to every name in `standing`.
- `TrainRoutineCard` and `XPForecastRoutineSummaryPayload`: `isFromHevy: Bool?`, `isNewerInHevy: Bool?`. `source` stays as it is.
- `TrainRoutineCard.folderID: Int?`, and `TrainHomePayload.folders: [RoutineFolder]?`, in their order.
- `XPForecastRoutineLibraryPayload.update: RoutineUpdate?`, set only by a refresh that Hevy answered.

How:
- `currentLibrary(for:)` reads `ownRoutines.library(for:)`. If that is nil and `store.cachedLibrary(for:)` has this server's
  `connection`, it takes that copy first. With no `ownRoutines` (some tests), it merges the cached copy into `.empty` in memory.
- `refreshLibrary` calls `currentLibrary` before it reads Hevy, then still writes `storeLibrary` (the way back), then `take`.
- `TrainService.routines(for:)`: a routine's `names` are Hevy's ID with the title in `taken`, and every ID in `versions`.
- `source(of:in:)`: for one of Hevy's, `current` when the revisions are equal, or, if neither has one, when the contents are.
  A snapshot may now hold offered weights (task 4), so whole routines are no longer compared.
- `OwnRoutineAdapter.merged` and `find` go, with their tests.

- [ ] **Step 1: Write the failing tests** in `OwnRoutineLibraryTests`:

```swift
@Test func theOldCopyIsTakenByItself()     // cached copy, no rows: home() and library() list the same titles, folders and order
@Test func refreshingFirstSaysOnlyWhatIsNew() // cached push and legs, Hevy also has pull: update == .init(added: ["pull"], updated: 0, newer: 0)
@Test func anotherHevyKeyKeepsTheList()    // same database, connection "other": home().routines.count == 2
@Test func aPlanStaysQuietAfterTheCopy()   // plan made before the rows exist: source == .current
@Test func hevyDownKeepsTheList()          // fetch throws: problem set, update == nil, routines unchanged
@Test func lastTimeSurvivesTakingHevysVersion() // done under own.id, answer(true): card "push" has that lastDoneAt and lastXP
@Test func aPlanForAnOwnVersionFindsHevysAgain() // plan(own.id), answer(true): source == .newerAvailable, not .deleted
```

Change the ones the spec overrules: `plansFollowTheReplacement` now expects `.deleted` after `delete(own.id)`.

- [ ] **Step 2:** `./scripts/test.sh --filter OwnRoutineLibraryTests`. Expected: the new ones fail.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `./scripts/test.sh --filter 'OwnRoutineLibraryTests|XPForecastServiceTests|TrainServiceTests|OwnRoutineAdapterTests'`. Expected: all pass.
- [ ] **Step 5:** Commit: `TRAIN and the forecast read Ironroad's own library`.

### Task 4: One XP figure

**Files:** create `OfferedSets.swift`; modify `TrainService.swift`, `XPForecastService.swift`, `XPForecastService+Holding.swift`; test
`Tests/HevyKitTests/OfferedSetsTests.swift`, `OwnRoutineLibraryTests.swift`.

**Interfaces, produced:**

```swift
public enum OfferedSets {
    /// The sets START begins with. `TrainService.targets`, `repetitions` and `kind` move here unchanged.
    public static func targets(_ exercise: HevyRoutineExercise, own: RoutineDocument.Exercise?, kind: LiftEntryKind,
                               last: (sets: [LoggedSet], doneAt: Date)?) -> [LoggedSet]
    /// The routine with those weights, and those repetitions where it has none. A range of repetitions, a hold and a distance stay.
    public static func offered(_ routine: HevyRoutine, own: RoutineDocument?, templates: [String: HevyExerciseTemplate],
                               last: [String: (sets: [LoggedSet], doneAt: Date)]) -> HevyRoutine
}
```

`XPForecastService` prices, plans and shows a routine through `offered` in five places: the estimates in `libraryPayload`,
`routineDetail` (not for a saved plan), `createPlan`'s snapshot, `updatePlan` with `refreshSource`, and `holdingSources`.
`currentLibrary` stays as the player and Hevy wrote it.

- [ ] **Step 1: Write the failing tests:**

```swift
@Test func planningAndStartAgree()       // push at 80 kg in Hevy, last lifted at 90: the plan's snapshot, the detail and START all say 90
@Test func aRoutineNeverLiftedKeepsHevysWeight() // 80 everywhere
@Test func noWeightInHevyIsNoLongerUnknown()     // weight nil in Hevy, last lifted 60: estimate.xp > 0
@Test func aSavedPlanKeepsItsFigure()    // plan saved, then a heavier workout: the plan's snapshot is unchanged
@Test func aRangeOfRepetitionsStays()    // 8 to 10: repRangeEnd == 10 after `offered`
@Test func anOwnRoutineWithNoRepetitionsOpensWithSome() // a copy with nil repetitions, changed here: its page shows last time's, or 8
```

- [ ] **Step 2:** `./scripts/test.sh --filter 'OfferedSetsTests|OwnRoutineLibraryTests'`. Expected: the new ones fail.
- [ ] **Step 3:** Implement. For the last test, `TrainService.document(of:)` fills in repetitions for an own document too.
- [ ] **Step 4:** Run it with `XPForecastServiceTests|TrainServiceTests` added. Expected: all pass.
- [ ] **Step 5:** Commit: `Planning and START work a routine out from the same weights`.

### Task 5: Moving, and Hevy's newer version

**Files:** create `RoutineLibraryRoutes.swift`; modify `RoutineLibraryPayloads.swift`, `OwnRoutineRoutes.swift`, `WebhookRouter.swift`;
test `Tests/IronroadServerTests/RoutineLibraryRouteTests.swift`, `PlayerRouteAccessTests.swift`.

All need `lift` and shut a Watch out, as `OwnRoutineRoutes` does.

| Route | Body | Answer |
|---|---|---|
| `PUT /train/routines/:id/folder` | `{"schemaVersion":1,"place":"folder","folderID":12}`, or `"new"` with `"title"`, or `"none"` | 200 `RoutineMovedPayload { schemaVersion, folder: RoutineFolder? }`; 404 `routine_not_found` or `folder_not_found`; 400 `routine_invalid` |
| `GET /train/routines/:id/hevy` | – | 200 `HevyVersionPayload { schemaVersion, revision: String, start: TrainStartPayload }`; 404 when none waits |
| `PUT /train/routines/:id/hevy` | `{"schemaVersion":1,"takes":true,"revision":"2026-12-28T…"}` | 204; 409 `routine_changed` when Hevy has a newer one still |
| `DELETE /train/routines/:id`, `POST …/restore` | as now | as now, for any ID up to 128 characters |

A revision that Hevy left out is sent as `""`.

- [ ] **Step 1: Write the failing tests:** one for each answer in the table, and `aWatchKeyIsRefused` for the three new routes.
- [ ] **Step 2:** `./scripts/test.sh --filter 'RoutineLibraryRouteTests|PlayerRouteAccessTests'`. Expected: 404 from every new route.
- [ ] **Step 3:** Implement. `HevyVersionPayload.start` is `TrainService.start`'s own body, given `sent` in place of the routine.
- [ ] **Step 4:** Run it with `OwnRoutineRouteTests` added. Expected: all pass.
- [ ] **Step 5:** Commit, and open pull request 1 for review: `Any routine can be moved or deleted, and Hevy's newer version taken`.

### Task 6: The apps' store

**Files:** modify `SkillsAPIClient+Routines.swift`, `RoutineStore.swift`, `LiveWorkoutStore.swift`, `WorkoutLogCopy.swift`; test
`Tests/IronroadAppOrchestrationTests/` beside the existing tests of `WorkoutLogCopy`.

**Interfaces, produced** on `RoutineStore`:

```swift
func delete() async -> Bool                       // any routine; the guard on isHevys goes
func move(to place: RoutineMoveRequest.Place) async -> Bool
func readHevysVersion() async -> HevyVersionPayload?
func answerHevy(takes: Bool, revision: String) async -> Bool   // false keeps the page as it was
```

and in `WorkoutLogCopy`:

```swift
static func update(_ update: RoutineUpdate?, problem: Bool) -> String    // LiveWorkoutStore.refreshRoutines() returns it
/// Hevy's exercises in order, then those only the player has. Matched by template, the first with the first. `mark` is nil where nothing differs.
static func hevysVersion(_ hevys: RoutineDocument, mine: RoutineDocument) -> [(exercise: RoutineDocument.Exercise, mark: String?)]
```

- `applied(to:)` keeps the card's `isFromHevy`, `isNewerInHevy` and `folderID`.
- After `answerHevy(takes: true)` the notice `Hevy's version now.` has Undo, which calls `restoreRoutine(id:)` with the own version's ID.
- A move or an answer needs a signal: without one nothing changes on screen and the notice is `Not moved. That needs a signal.` or `Not changed. That needs a signal.`

- [ ] **Step 1: Write the failing test:**

```swift
#expect(WorkoutLogCopy.update(.init(added: ["a", "b"], updated: 1, newer: 0), problem: false) == "2 added, 1 updated")
#expect(WorkoutLogCopy.update(.init(added: [], updated: 0, newer: 1), problem: false) == "1 newer in Hevy")
#expect(WorkoutLogCopy.update(.init(added: [], updated: 0, newer: 0), problem: false) == "Nothing new in Hevy")
#expect(WorkoutLogCopy.update(nil, problem: true) == "Hevy did not answer. Your routines are as they were.")
// Hevy's: squat 4 sets, row 3, curl 3. Mine: squat 3 sets, row 3 with other weights, plank 3.
#expect(WorkoutLogCopy.hevysVersion(hevys, mine: mine).map(\.mark) == ["yours has 3", nil, "not in yours", "Only in yours"])
```

- [ ] **Step 2:** Run that suite's filter. Expected: does not compile.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run it again. Expected: pass.
- [ ] **Step 5:** Commit: `The apps can move any routine, delete it, and take Hevy's version`.

### Task 7: The screens on iPhone and iPad

**Files:** create `RoutineFolderPicker.swift`, `HevyVersionPage.swift`; modify the app files in the table above.

**The drawings decide.** They are `07` to `10` and `12` in `design/concepts/2026-12-28-one-routine-screen/`, and playable on the canvas.
Take the sizes from the app's own pieces that they were drawn from.

- `RoutinePage` and `PadTrainRoutine`: with a newer version waiting, a band under the summary says `Newer in Hevy` with `LOOK`. At
  the foot, `Move to a folder` stands above `Delete routine`, for every routine but a ready-made one, which has only Delete.
- `HevyVersionPage`: Hevy's sets, minutes and XP, read only. What differs is outlined with its mark, and what only the player has is dimmed. The two buttons are at the foot. It has no START.
- `RoutineFolderPicker`: the folders with their counts, `No folder`, then `New folder` with a field. The one it is in is ticked.
- On iPad both open over the routine on the left, and the list stays on the right.
- Rows in `TrainRoutineList`, `RoutineListPage`, `XPForecastPickRow` and `PadPlanRoutines`: the Hevy badge from `isFromHevy ?? (source == "hevy")`, `Newer in Hevy`, and `New` for an ID in the last update's `added`.
- What an update did stands under the search box in planning, and in `UndoStrip`'s place in TRAIN after a pull, for 6 seconds. The arrows turn until the answer comes.
- Identifiers: `train.routine.move`, `train.routine.newer`, `train.hevy.keep`, `train.hevy.use`, `train.folder.<id>`, `train.folder.none`, `train.folder.new`, `phone.forecast.picker.update`.

- [ ] **Step 1:** Build the pieces with `TrainFixture` states for each drawing.
- [ ] **Step 2:** Capture each state on the iPhone 17 Pro and the iPad, and put it beside its drawing. Mend what differs.
- [ ] **Step 3:** Extend the existing own-routines journey in `Tests/iOSUITests` by three steps: move a routine to a new folder, delete one of Hevy's, undo it. No new screen test.
- [ ] **Step 4:** Add one line to `Apps/Shared/releases.json` under the day it merges: `Ironroad now keeps your routines. Hevy adds to them and never undoes your changes.`
- [ ] **Step 5:** Commit: `Move, delete and update any routine`.

### Task 8: The Watch

**Files:** modify `WatchTrain.swift`, `WatchRoutineListScreen.swift`.

`WatchTrain.Refresh` gains `case done(String)`, shown by the list's existing `line(_:_:)` where a failure is shown, until the list
is left or refreshed again. The words are task 6's.

- [ ] **Step 1:** Implement, then press refresh once on the Watch simulator against the QA server. Expected: `Nothing new in Hevy` under the list.
- [ ] **Step 2:** Commit, and open pull request 2 for review: `The Watch says what an update brought`.

### Task 9: Rehearse and release

- [ ] **Step 1: The rehearsal's own check.** In `scripts/snapshot_rehearsal.py`, after the boot check, ask today's server image and the new
  one, each on its own copy of the live data, for `GET /train`, `/forecast/plans` and `/forecast/routines`. Compare: titles, folders and
  order; `lastDoneAt` and `lastXP`; every plan with its `source`; `weekXP` with nothing ticked. **Any difference stops the release.** Print,
  without stopping, how many routines' estimates moved. It prints counts and never a title. Pin the comparison with one test in `scripts/tests`.
- [ ] **Step 2: The way back.** The rehearsal already opens the migrated copy with today's server. Its `GET /train` must still list every routine.
- [ ] **Step 3:** `./scripts/test.sh --filter 'Scan|Register'` once. Expected: pass.
- [ ] **Step 4:** Release by "A release in 20 minutes" in `docs/operations/production-runbook.md`, the server first.
- [ ] **Step 5: One short check, as the player would:** open TRAIN and planning, see the same routines; press refresh; move one to a new
  folder and back; delete one, undo it; START one of Hevy's and discard it.
- [ ] **Step 6:** Release the roadmap node, then tear down this branch's build output and simulators.
