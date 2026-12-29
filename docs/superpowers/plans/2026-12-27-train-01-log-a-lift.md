# Train 01: Log a lift

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a whole lifting workout is started, logged, saved and paid in Ironroad, on iPhone and iPad, and nothing of it can be
lost.

**After it, a player can** open TRAIN, start the suggested routine or any other of theirs, log each set with one tap and see what
it pays, rest, shrink the workout while they look elsewhere, save it with or without signal, and find it in the Log marked
Ironroad.

**Architecture:** The phone fetches one start payload (routine, last sets, scoring figures) and previews XP with the scorer the
server uses, `WorkoutScoring.calculate`. Save posts the sets. The server stores the body, then answers the existing processor's
`fetchWorkout` from it, so XP, loot, Energy, retry and replay are the code Hevy's lifts already use. One store outside the pages
owns the workout and writes every change to disk; one host in the view tree draws it, in a frame that comes from `ShellLayout`.

**Spec and programme:** [programme](2026-12-27-train-0-programme.md) (wins over everything),
[design](../specs/2026-12-27-train-in-ironroad-design.md): Lifting, Rest between sets, Finished, iPad. Pictures in
`design/concepts/train/`: `01-lifting.png`, `03-before-and-after.png`, `03b-finish-and-level-up.png`, `05-ipad.png`,
`06-where-it-fits.png`, `08-making-a-routine.png` (its second frame, for the routine list only).

**Roadmap nodes**, all new, made with `claim.py --new`, connected and worded as slice 0's plan says: `in-train-log` (1a; `ingest`,
L), `sh-train-host` (1b; `shell`, M, after it), `sh-train-set-table` (1c; `shell`, L) and `sh-train-log-iphone` (1d; `shell`, M;
titled for iPhone and iPad, and the node later slices depend on). One for each branch: `claim.py` will not claim a node again once
it is `dark`, and an unreleased claim stops a merge. 1a, 1b and 1c are released as `dark`.

**Pull requests, merged in order:** 1a the server, switched off (Tasks 1 to 6). 1b the tab, the host and a placeholder workout (7
to 11). 1c logging (12 to 16). 1d Save, the result, the badge, switched on (17 to 20).

**Releases** (programme, "Releases"). **After 1b, a first look:** TRAIN opens to Ollie on iPhone and iPad with their real routines. START opens
the workout, which can be shrunk, opened and left, shows its exercises with no way to log a set, and says "You can log your sets here in
the next update." It keeps no draft. **After 1d, the lift.** 1c and Task 17 reach players together, because a
workout that cannot be saved must not be started. Task 18 (the badge and the Log's waiting row) touches none of the workout's own files, so it is built beside 1c on
its own branch and node, `sh-train-log-badge`, and never holds the lift back: TRAIN shows a workout that is waiting to be sent.

## Constraints

- Never written to Hevy. Same XP, rolls and odds as a Hevy lift. No bonus for logging here. Figures and facts only, never "lift
  more".
- Stored `source` stays `hevy`, meaning the lifting path: `game_event` and `activity_record` have CHECKs. Say so where the shell
  is written.
- Workout ID `ironroad-` + lowercase UUID. The limits are in `LoggedWorkoutLimits` (Task 1).
- Owner only: `guard user == .owner`, with a comment naming `sh-train-friends`. Anyone else reads every part as off.
- **The server's `lift` part is the only switch players feel.** But an app released for other reasons between 1b and 1d would show
  a half-built TRAIN the day the server turns on. So the app has two switches of its own. `TrainBuild.isReady` shows the tab and becomes true
  with the first look, node `sh-train-first-look`. `TrainBuild.canLog` lets a set be logged and a draft be kept, and becomes true with Save, in 1d.
  Tests and `--ironroad-train-fixture` pass true for both.
- **A lift done for the first time** (Ollie, "A"): each set ticks and flashes, marked "First time", with no figure. One sum
  arrives when the exercise is done: its last planned set is logged, or another exercise is opened. It is worked out again if a
  set is added later.
- **Rest that ends while the phone is locked** (Ollie, "A"): one ordinary local alert, cancelled if they are already back. It sits
  behind `RestAlerting`, because slice 11a gives the alert to its Lock Screen panel whenever it can. Never both.
- Overruled on 28 December 2026 (`docs/product/2026-12-28-no-soft-landings.md`): the figure falls when the workout pays less.
  As first built: a figure on screen never falls because of the scorer. `shownXP` holds; the finish shows the true total. Undo, Remove set, a
  changed type or weight on a logged row are the player taking something back, so they set `shownXP` to the true total.
- Rep target: the routine's reps, else the BOTTOM of its range (`HevyRoutineSet.plannedRepetitions`), else last time's set of the
  same sort, else 8.
- **Weight offered:** last time's set of the same sort (nth warm-up to nth warm-up, nth other set to nth other set, or the last of
  that sort where there were fewer), else the routine's, else empty. One function, `LastTime.offeredWeights` (Task 5), for START
  and the TRAIN card.
- **A run, row or ride inside a lift** is as the Sprints board draws it: the distance and START NOW. Pressing it ends any rest and
  runs a clock in the same card, and the button becomes DONE, which logs the time. The distance and the time can be tapped and
  typed. No GPS and no ghost. Each finished one shows its own XP, priced by the rule the server uses; "XP waiting" only when it
  cannot be known.
- No `.sheet(` or `.fullScreenCover(` (`PresentationScanTests`). Menus are the app's own panels and take an anchor rectangle.
- House font, `XPFormat`, `IronroadStyle.numberText`, `DeviceWords.kind`; ticks, plus and minus are pixel art or text. No exercise
  named in code.
- Tiles: none. Run, Stretch and record tiles come with the slices that make them work. No Swap (slice 5), rosette (4) or rest road
  (3).
- Views take a measured width, are built for 402 × 874, and hold together at 375 × 667.
- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and
  timings from `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict.
- One builder owns this slice's app files at a time.
- **From slice 0, not built again:** the saved exercise list used when Hevy is down;
  `decodeExactJSON(_:from:keys:optionalKeys:repeatedKeys:)` with `.betweenObjects` (the programme's item 12); `tools/qa/practice/`;
  `tools/qa/check_train.py`; `app/tests/iOSUITests/PracticeServer.swift`.

Commands used below. `N` is the node, `S` is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/$N`.

```
PKG <Suite>  = ./tools/scripts/test.sh --scratch-path "$S/spm" --cache-path "$S/cache" --filter <Suite>    # no match exits 0: read the count
APP <Suite>  = xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -destination "platform=iOS Simulator,name=$N iPhone" \
  -derivedDataPath "$HOME/Library/Caches/ironroad-$N" -clonedSourcePackagesDirPath "$S/packages" -packageCachePath "$S/package-cache" \
  -resultBundlePath "$S/<Suite>-$(date +%H%M%S).xcresult" -parallel-testing-enabled NO -only-testing:IronroadTests/<Suite> test
UI <Test>    = the same with -only-testing:IronroadUITests/<Test>, and "$N iPad" for an iPad test
WATCH        = the same project, -scheme IronroadWatch -destination "generic/platform=watchOS Simulator" build
```
New Swift files: `tools/scripts/regenerate-project.sh`, then commit the project with them. Use the `storage-and-test-runs` skill first.

**Reading the Swift below.** To stay short, fields are written `name: Type`. Unless shown otherwise: types in `game/sources/` are
`public`, with public members and a public memberwise initialiser; structs and enums are `Codable, Sendable, Equatable`; fields
are `let`.

## The pictures

All drawn, on the canvas and in the contract. The numbers are the ones the tasks below use (1b needs 1, 2, 14 to 18; 1c 3 to 7, 20 and
22; 1d 8 to 13, 19, 21). No tile for a later slice appears on any of them.

iPhone: (1) `TrainHome`, `TrainNoSignal`. With no routines at all, only the row "Your routines show here" from `TrainNoRoutine`; its
empty workout and START wait for slice 5's "Add exercise". (2) Another routine is chosen in place: its row goes into the big card
(`TrainHome`, `list-scrolls`). (3) `LoadDumbbell`, `LoadMachine`, `LoadAdded`, `LoadAssist`. (4) `SetsBody`, `SetsHold`,
`SetsSprintRunning`. (5) `SetsFirst`, `SetsFirstSum`. (6) `SetsLastOfExercise`, `SetsAllDone`. (7) `SetsOutOfOrder`. (8) `FinishEmpty`.
(9) `FinishDiscard`. (10) `FinishNoSignal`, `LogRowWaiting`. (11) `FinishWaiting`. (12) `FinishTwice`. (13) `LogRowIronroad`,
`LogDetailIronroad`.

iPad: (14) `PadTrainHome`. (15) `PadTrainPick`. (16) `PadTrainPortrait`. (17) `PadTrainNarrow`. (18) `PadTrainShrunk`. (19)
`PadFinish`. (20) `PadSetsAllDone`. (21) `PadFinishDiscard`, `PadFinishNoSignal`, `PadFinishTwice`. (22) The running clock in
`PadSetsSprint`'s card, as `SetsSprintRunning` shows it.

Where a task's words and a picture differ, the picture wins: a routine is chosen in place, with no page of its own; the rows show
sets and minutes, not a date; a hold is logged from a strip of seconds in fives; after an exercise's last set a gold NEXT EXERCISE
stands ready; with nothing logged KEEP GOING is the gold button; the finish says "Saved on this iPhone" and "Sends when there is
signal", or "XP on its way" and "Saved"; and the two buttons for a workout already in the Log are "KEEP ONE" and "Keep both".

## Review focus

1. The same exercise twice in one routine, with warm-ups in both. `LiftingXP` throws on a repeated ID and shares its three paid
   warm-ups across both. Task 12, `sameExerciseTwice`.
2. Save's answer is lost, or the app dies between writing and sending. One workout, one award. Tasks 4 `aRepeatIsNotPaidTwice`, 17
   `diedBetween`.
3. Hevy's copy of a lift logged here, arriving before Save, after Save, or after the lift was deleted here. Never paid twice, and
   the server's health report stays `ok`. Task 4.
4. The phone is signed out, or changes player, with a workout on screen and one unsent. Each waits under its own account. Tasks 13
   and 17.
5. The iPad window is narrowed below 690 points in the middle of a set with the weight panel open. Same row, same panel, same
   typed figure. Tasks 8 `narrowed`, 14 and 16.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `FinishDiscard`, `FinishEmpty`, `FinishNoSignal`, `FinishTwice`, `FinishWaiting`, `Hit`,
  `Home`, `Kind`, `Load`, `LoadAdded`, `LoadAssist`, `LoadDumbbell`, `LoadMachine`, `LogDetailIronroad`, `LogRowIronroad`,
  `LogRowWaiting`, `Main`, `Save`, `SetsAllDone`, `SetsBody`, `SetsCable`, `SetsDumbbell`, `SetsFirst`, `SetsFirstSum`, `SetsHold`,
  `SetsLastOfExercise`, `SetsOutOfOrder`, `SetsSprint`, `SetsSprintRunning`, `Train`, `TrainHome`, `TrainNoSignal`.
- **iPad screens this slice builds:** `PadFinish`, `PadFinishDiscard`, `PadFinishNoSignal`, `PadFinishTwice`, `PadPlan`, `PadSet`,
  `PadSetsAllDone`, `PadSetsCable`, `PadSetsDumbbell`, `PadSetsSprint`, `PadTrainHome`, `PadTrainNarrow`, `PadTrainPick`,
  `PadTrainPortrait`, `PadTrainShrunk`.
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 1. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.
- [ ] Before the first look: the verdicts for the TRAIN screens it shows. Before the lift: all of them.

## Files

New, `game/sources/IronroadCore/Train/`: `LoggedWorkout.swift`, `LiftLoad.swift`, `TrainPayloads.swift`, `LastTime.swift`,
`LiveWorkout.swift`,
`LiveWorkoutDraft.swift`, `LiveWorkoutScorer.swift`, `SetComparison.swift`.
New, server: `game/sources/HevyKit/LoggedWorkoutAdapter.swift`; `game/sources/IronroadPersistence/SQLiteLoggedWorkoutStore.swift`;
`game/sources/IronroadServer/`: `LoggedWorkoutStore.swift`, `PlayerExerciseTemplates.swift`, `TrainService.swift`,
`XPForecastService+Train.swift`, `TrainRoutes.swift`.
New, `app/sources/Shared/Train/`: `SkillsAPIClient+Train.swift`, `LiveWorkoutFiles.swift`, `LiveWorkoutStore.swift`,
`RestAlerting.swift`.
New, `app/sources/Shared/Orchestration/`: `TrainPageLayout.swift`, `WorkoutCoverPolicy.swift`, `WorkoutLogCopy.swift`.
New, `app/sources/iOS/Train/`: `TrainPage.swift`, `TrainScreen.swift`, `TrainRoutineList.swift`, `LiveWorkoutHost.swift`,
`LiveWorkoutBar.swift`, `LiveWorkoutScreen.swift`, `SessionRoad.swift`, `LiveSetTable.swift`, `RepStrip.swift`,
`WeightPanel.swift`, `SetKindPanel.swift`, `TypedEntryPanel.swift`, `RestClockBar.swift`, `FinishWorkoutScreen.swift`,
`LocalRestAlert.swift`, `TrainFixture.swift` (DEBUG). `app/sources/iOS/Pad/`: `PadTrainPage.swift`, `PadTrainWorkout.swift`,
`TrainPlace.swift`.
Art: `NavTrain.imageset` in `app/sources/Shared/SkillAssets.xcassets/Navigation`, from `design/concepts/train/art/nav-train.png` (150 ×
150).
Changed: named in each task.

# 1a. The server, switched off

### Task 1: The shape of a logged workout
**Files:** `LoggedWorkout.swift`, `LiftLoad.swift`, `game/sources/HevyKit/HevyExerciseType.swift` (75-120),
`game/tests/IronroadCoreTests/LoggedWorkoutTests.swift`, `LiftLoadTests.swift`.
**Produces:**
```swift
struct LoggedSet { kind: String; weightKilograms: Double?; repetitions: Int?; durationSeconds: Double?; distanceMetres: Double? }
    // kind: "normal", "warmup", "failure", "dropset". One shape for what was planned, what was done last time and what is sent
struct LoggedWorkoutSubmission {
    struct Exercise { templateID: String; title: String; supersetID: Int?; sets: [LoggedSet] }     // any string ID, "own-…" included
    schemaVersion: Int; id: String; routineID: String?; title: String; startedAt: Date; endedAt: Date; keepBoth: Bool
    exercises: [Exercise] }                                                                       // schemaVersion 1
enum LoggedWorkoutLimits { static let exercises = 40, setsPerExercise = 30, sets = 500, bodyBytes = 65_536
    static let kilograms = 1_000.0, repetitions = 1_000, length = 86_400.0, age = 2_592_000.0, ahead = 120.0 }
enum LoggedWorkoutError: Error { case invalid(String) }                   // the field's name, never its value
enum LoggedWorkouts {
    static let idPrefix = "ironroad-"
    static func workoutID(for submissionID: String) -> String
    static func isLoggedHere(workoutID: String) -> Bool
    static func validate(_ s: LoggedWorkoutSubmission, now: Date) throws -> LoggedWorkoutSubmission    // end clamped
    static func sameWorkout(_ a: DateInterval, _ b: DateInterval) -> Bool }                            // half the shorter one
struct LoggedWorkoutReceipt { enum State: String { case scored, pending }
    schemaVersion: Int; workoutID: String; state: State; duplicate: Bool; resultID: String? }
struct AlreadyInLogPayload { struct Failure { code: String; message: String }                       // the 409's whole body
    error: Failure; workoutID: String; title: String; startedAt: Date }
enum LiftEntryKind: String, CaseIterable { case weighted, bodyweight, weightedBodyweight, assisted, timed, distance }
enum LiftLoad { static func kilograms(_ kind: LiftEntryKind, entered: Double?, bodyMass: Double) -> Double? }
```
- [ ] Failing `LoggedWorkoutTests`: `refuses` over a table: an ID that is not a lowercase UUID; `schemaVersion` 2; no exercises;
  an exercise with no sets; 41 exercises; 31 sets in one; 501 in all; weight -1, 1,000.5, infinity; reps 0 and 1,001; an unknown
  kind; a set with no reps, seconds or metres; an end before its start; 24 h 1 s long; ended 30 days 1 s ago; ended 121 s ahead.
  `clamps`: 60 s ahead comes back equal to `now`. `keepsUnknownTemplate`: `own-abc` passes.
- [ ] Failing `sameWorkout` cases against 18:00 to 19:00: 18:05 to 19:10 true; 18:30 to 19:30 true; 18:40 to 19:40 false; 18:20 to
  18:40 true; 19:00 to 20:00 false.
- [ ] Failing `LiftLoadTests`, body mass 82: weighted 80 is 80, 0 and nil are nil; bodyweight nil is 82; weightedBodyweight 10 is
  92, nil is 82; assisted 20 is 62, 82 is nil; timed is 82; distance is nil.
- [ ] `PKG LoggedWorkoutTests` and `PKG LiftLoadTests`: both fail to compile. Implement; `resolveLoad` takes its number from
  `LiftLoad` and keeps its own reasons and `requiresLoggedWeight`. Run both, and `PKG HevyKitTests`, unchanged and green. Commit
  "Train: the shape of a logged workout".

### Task 2: Where it is stored
**Files:** `LoggedWorkoutStore.swift`, `SQLiteLoggedWorkoutStore.swift`, `LoggedWorkoutAdapter.swift`, `Database.swift` (after
2715), `AccountTableManifest.swift` (after `lifting_reattribution_operation`, 134), `ServerStores.swift`, `SQLiteStoreSet.swift`,
`game/tests/IronroadPersistenceTests/SQLiteLoggedWorkoutStoreTests.swift`, `game/tests/HevyKitTests/LoggedWorkoutAdapterTests.swift`,
`MigrationLedgerTests` (after line 111), `AccountTableManifestTests`.
**Produces:** migration `v95-logged-workout` (or the next free number on the day it merges):
```sql
CREATE TABLE logged_workout(workout_id TEXT PRIMARY KEY NOT NULL, user_id TEXT NOT NULL REFERENCES account(user_id), routine_id TEXT,
  body BLOB NOT NULL, started_at DOUBLE NOT NULL, ended_at DOUBLE NOT NULL, received_at DOUBLE NOT NULL);
CREATE TABLE logged_workout_repeat(workout_id TEXT PRIMARY KEY NOT NULL, user_id TEXT NOT NULL REFERENCES account(user_id),
  logged_workout_id TEXT NOT NULL REFERENCES logged_workout(workout_id), seen_at DOUBLE NOT NULL);
```
```swift
enum LoggedWorkoutRecording { case recorded, duplicate, conflict }
struct StoredLoggedWorkout { submission: LoggedWorkoutSubmission; startedAt: Date; endedAt: Date }
struct LiftInLog { workoutID: String; title: String; startedAt: Date }
struct TrainLastSets { doneAt: Date; sets: [LoggedSet] }
struct RoutineRun { workoutID: String; startedAt: Date?; endedAt: Date }
protocol LoggedWorkoutStore: Sendable {
    func record(_ s: LoggedWorkoutSubmission, body: Data, receivedAt: Date, for user: UserID) async throws -> LoggedWorkoutRecording
    func recording(of id: String, body: Data, for user: UserID) async throws -> LoggedWorkoutRecording?       // nil: not stored
    func stored(workoutID: String, for user: UserID) async throws -> StoredLoggedWorkout?
    func liftInLog(sharing interval: DateInterval, except workoutID: String, for user: UserID) async throws -> LiftInLog?
    func markRepeat(workoutID: String, sharing interval: DateInterval, at: Date, for user: UserID) async throws -> Bool
    func unclaimed(for user: UserID) async throws -> [String]
    func lastSets(templateIDs: [String], for user: UserID) async throws -> [String: TrainLastSets]
    func runs(routineID: String, title: String, limit: Int, for user: UserID) async throws -> [RoutineRun] }
enum LoggedWorkoutAdapter {                                                                              // HevyKit
    static func workout(_ s: LoggedWorkoutSubmission, startedAt: Date, endedAt: Date) -> HevyWorkout }
```
- The body is kept as sent. The adapter takes its times from the row's clamped columns, written with fractional seconds, and
  always sets each set's type.
- `liftInLog` looks at `workout_log` (the conditions of `SQLiteXPForecastStore.pastSessions`, 125-129, `started_at` null read as
  `ended_at` minus an hour) and at stored lifts not yet scored, from any app or device, not deleted. `markRepeat` compares only
  with lifts logged here, **deleted ones too**, writes the row and returns true.
- `runs` matches `routine_id` for lifts logged here and the exact title for older Hevy lifts, newest first.
- [ ] Failing store tests: same ID and bytes `.duplicate`; other bytes `.conflict`; another player's ID `.conflict` and `stored`
  for them nil; a body survives reopening the file; `liftInLog` finds a Hevy lift, an unscored lift from another device, and not a
  deleted one, an `activity-` or a `derived-` row; `markRepeat` true after the lift was deleted; `unclaimed` lists a stored lift
  with no `ingest` row and drops it once claimed; `lastSets` gives 10 for body weight plus 10 kg, not 92; `runs` limited to 3.
- [ ] Failing adapter test: 60.250 s clamped times survive `HevyTimestamp.parse` to the millisecond; a hold keeps 45 s; a distance
  row keeps 400 m and 95 s.
- [ ] `PKG SQLiteLoggedWorkoutStoreTests` fails to compile. Implement. Run it with `LoggedWorkoutAdapterTests`,
  `MigrationLedgerTests`, `MigrationPortabilityTests`, `AccountTableManifestTests`, `SQLiteAccountErasureTests`,
  `SQLiteAccountExportTests`, then `./tools/scripts/linux-migration-gate.sh --work-dir "$S/linux"`. Commit.

### Task 3: Exercises looked up for a player
**Files:** `PlayerExerciseTemplates.swift`, `ServerStores.swift`, `ServerComposition.swift` (335-337), `XPForecastService.swift`
(init 190; `templatesFor` 865), the `Entrypoint.swift` of `ironroad-server` (543) and of `ironroad-qa-server` (337),
`game/tests/IronroadServerTests/PlayerExerciseTemplatesTests.swift` (new).

`ExerciseTemplateProviding` has about thirty test doubles, so the protocol does not change. **Produces:**
```swift
struct PlayerExerciseTemplates: Sendable {
    typealias Own = @Sendable (_ ids: [String], _ user: UserID) async throws -> [String: HevyExerciseTemplate]
    init(library: any ExerciseTemplateProviding, own: @escaping Own = { _, _ in [:] })        // the one place for "own-", empty now
    func templates(forIDs ids: [String], for user: UserID) async throws -> [String: HevyExerciseTemplate]
    func provider(for user: UserID) -> any ExerciseTemplateProviding }                        // what the processor is given
extension ServerStores { var playerTemplates: PlayerExerciseTemplates { get } }               // the only place one is made
// XPForecastService.init keeps `templates:` and gains `playerTemplates: PlayerExerciseTemplates? = nil`, nil wrapping `templates`;
// templatesFor(_:) becomes templatesFor(_ routines: [HevyRoutine], for user: UserID)
```
- [ ] Failing tests: `["own-1", "BENCH"]` asks the library for `["BENCH"]` only, never for `own-1` (which would refill everything
  from Hevy); `own` is asked with the same user; an ID nobody knows is simply absent.
- [ ] `PKG PlayerExerciseTemplatesTests` fails. Implement; the processor, `XPForecastService.templatesFor` and the figures all go
  through it. Run with `ExerciseTemplateCacheTests`, `XPForecastServiceTests` and `ScoringWorkoutProcessorTests`. Commit.

### Task 4: Taken once, scored once
**Files:** `ScoringWorkoutProcessor.swift` (init 616-653; `processSerially` after the date, 742), `WebhookIngestService.swift`
(`complete`, 286, and `submitLogged`), `ServerComposition.swift` (336, 383), `SQLiteReconciliationStore.swift`
(`scoringFacts`), `SQLiteMonitoringStore.swift` (99 and the unscored query), `SQLiteWorkoutImportStore.swift` (`last_completed`),
`SQLiteLiftHistoryImportStore.swift`, `WorkoutReconciliation.swift` (106-115, 233-318),
`game/tests/IronroadPersistenceTests/LoggedWorkoutScoringTests.swift` (new; a real store, as `XPForecastServiceTests` has).
**Produces:**
```swift
// ScoringWorkoutProcessor.init gains, defaulted nil:
isRepeat: (@Sendable (_ workoutID: String, _ interval: DateInterval) async throws -> Bool)?
// WebhookIngestService:
func submitLogged(workoutID: String) async -> LoggedWorkoutReceipt.State
```
- `submitLogged` claims with `staleAfter: .greatestFiniteMagnitude`, awaits `process(workoutID:isRecovery: true)` itself, never
  the runner, which returns at once, and answers `.scored` only if the ledger says completed. A failure is left to
  `FailedWorkoutRetryService`.
- `ServerComposition` wraps `fetchWorkout` for the processor alone: an ID with the prefix is read from the store for that user,
  and throws a clear error if it is not there, never asking Hevy. `WorkoutImportService` and `LiftHistoryImportService` keep the
  plain one.
- `isRepeat` runs inside the scoring gate, only for a first ingest (`revision == nil`) of an ID that is not ours; true returns
  nil, so the ledger row completes with no award. A Hevy copy with no start time is read as an hour long, as in `liftInLog`.
- `complete` does not forward `ironroad-` IDs to the dev server, which would ask Hevy for them.
- Beside `recoverPendingWorkouts()` at start-up, every `unclaimed` ID goes to `submitLogged`. That heals a crash between storing
  and claiming, and so does a repeated POST.
- A repeat has a completed row and no award, which `scoringFacts` calls `.unknown`: it would be filed as missing and turn the
  health report red. It must not answer `.scored` either: an edit in Hevy would then be filed and applied as a revision, which
  passes `isRepeat` by, and be paid. New case `ScoringFact.repeatOfLogged`, which `classify` skips for `.updated` and `.deleted`
  alike, counted as `skipped_repeat_of_logged`. The monitoring query leaves the same IDs out. `SQLiteLiftHistoryImportStore.store`
  (173-215) skips them too, or a later history scan would count the lift twice in Lift Records. `lastIngestClaimAt` and
  `last_completed` add `AND workout_id NOT LIKE 'ironroad-%'`, or our own lifts would hide a silent Hevy feed.
- Accepted and written down: Hevy's copy being scored in the same second as Save can pay both.
- [ ] Failing `LoggedWorkoutScoringTests`: `paysWhatHevyPays`: the same sets under a Hevy ID in a twin database give the same
  outcome `totalXP`, to 1e-6. `aRepeatIsNotPaidTwice`: `submitLogged` twice leaves one award, one chest, one Energy debit.
  `hevysCopyAfter`, `hevysCopyAfterDelete`, `hevysCopyEdited`, `historyScanAfter`: no award, a completed ledger row, a repeat row,
  then a reconciliation pass, and the monitoring report's status is ok. `sameEveningElsewhere`: 20:00 to 21:00 beside 18:00 to
  19:00 is paid. `failedThenRetried`: a template read that throws once answers `.pending`, and `retryFailedWorkouts()` pays it
  once. `restart`: a stored, unclaimed lift is paid when `ServerComposition.build` runs. `notForwarded`: the dev client saw
  nothing. `silentHevy`: a new logged lift does not move `lastIngestClaimAt`.
- [ ] `PKG LoggedWorkoutScoringTests` fails. Implement. Run with `ScoringWorkoutProcessorTests`, `ServerCompositionTests`,
  `SQLiteReconciliationStoreTests`, `SQLiteMonitoringStoreTests`, `SQLiteWorkoutImportStoreTests`, `DevForwardingTests`. Commit.

### Task 5: What the phone needs to price a set
**Files:** `TrainPayloads.swift`, `LastTime.swift`, `XPForecastPayloads.swift` (257-395), `XPForecastService.swift` (loosen `store`, `now`,
`scoringVersion`, `bonusWeekends`, `templatesFor`, `currentLibrary` to internal), `XPForecastService+Train.swift`,
`TrainService.swift`, `game/tests/IronroadCoreTests/TrainPayloadTests.swift`, `LastTimeTests.swift`,
`game/tests/IronroadPersistenceTests/TrainServiceTests.swift`.
**Produces:**
```swift
enum LastTime {                                                                  // warm-ups pair with warm-ups, every other kind together
    static func set(_ index: Int, of planned: [LoggedSet], in last: [LoggedSet]) -> LoggedSet?       // nil where there were fewer
    static func offeredWeights(_ planned: [LoggedSet], last: [LoggedSet]) -> [Double?] }
typealias Scoring = XPForecastScoringContextPayload                              // short here only; write it out in the code
enum TrainPart: String, CaseIterable { case lift, run, watch, lockScreen, watchRun, machines }
struct TrainParts { init(_ on: Set<TrainPart>); subscript(part: TrainPart) -> Bool { get } }   // six Bools; a missing one is false
struct TrainPlayerFigures { schemaVersion: Int; scoringVersion: Int; instant: Date; bodyMassKilograms: Double?; energyMultiplier: Double
    trainingMultiplier: Double?; comebackMultiplier: Double?; drinkMultiplier: Double?; flexibilityMinutesEarlierToday: Double; totalsBefore: [Scoring.Totals] }
struct TrainRecordMarks { }                                                      // slice 4 adds optional fields
struct TrainExerciseFigures {
    struct Activity { type: ActivityType; countsDistance: Bool }                 // how a run, row or ride is paid; nil for a lift
    templateID: String; title: String; shortName: String?; mark: String?; entryKind: LiftEntryKind; activity: Activity?
    needsWeight: Bool; equipment: String?; shares: [Scoring.Share]; rollingBest: Scoring.Best?; modifiers: [Scoring.Modifier]
    lastSets: [LoggedSet]; lastDoneAt: Date?; restSeconds: Int?; marks: TrainRecordMarks? }        // marks nil until slice 4
struct TrainFiguresPayload { player: TrainPlayerFigures; exercises: [TrainExerciseFigures] }
struct TrainStartPayload {
    struct Exercise { templateID: String; title: String; notes: String?; supersetID: Int?; restSeconds: Int?; targets: [LoggedSet] }
    schemaVersion: Int; routineID: String; title: String; exercises: [Exercise]; figures: TrainFiguresPayload; lastXP: Double? }
struct TrainRoutineCard { routineID: String; title: String; folderTitle: String?; source: String   // "hevy"; slice 9 adds "ironroad"
    exerciseCount: Int; setCount: Int; minutes: Int?; lastXP: Double?; lastDoneAt: Date?; skills: [String]; templateIDs: [String]
    inReach: [XPForecastLevelUpPayload] }
struct TrainHomePayload { schemaVersion: Int; parts: TrainParts; suggested: TrainRoutineCard?; routines: [TrainRoutineCard]
    problem: String?; fetchedAt: Date? }

struct TrainService: Sendable {
    init(forecasts: XPForecastService, workouts: any LoggedWorkoutStore, history: any WorkoutHistoryStore,
         templates: PlayerExerciseTemplates, parts: Set<TrainPart>, now: @escaping @Sendable () -> Date = Date.init)
    func parts(for user: UserID) -> TrainParts                                   // all false unless .owner
    // Internal. The one reader of routines; slice 9 extends it:
    func routines(for user: UserID) async throws -> [(routine: HevyRoutine, folderTitle: String?, source: String)]
    func home(energy: RecoveryEnergyXPTier?, timeZone: String, for user: UserID) async throws -> TrainHomePayload
    func start(routineID: String, energy: RecoveryEnergyXPTier?, for user: UserID) async throws -> TrainStartPayload
    func figures(ids: [String], startedAt: Date?, at: Date?, energy: RecoveryEnergyXPTier?, for user: UserID) async throws
        -> TrainFiguresPayload }
// XPForecastScoringContextPayload gains a memberwise initialiser, and beside creditedXP, which then calls it:
struct Credited { total: Double; xpBySkill: [Skill: Double]; bySet: [String: [Double]] }
func credited(exercises: [Exercise]? = nil, at instant: Date? = nil) throws -> Credited
```
- Figures come from a probe: a made-up routine with one priced set of each asked exercise, through
  `RoutinePlanAdapter.plannedSession` with `context.adapterContext(sessionID:plannedAt:startsAt:)` and `XPForecast.forecast` on
  `context.state` (never `pickerState`, which drops comeback and drink). So an exercise with no reps in the routine still has its
  shares, best and gear.
- One instant for the whole request: `at` when it is given and in range, else one `now()`. It goes to `planningContext(asOf:)` and
  is the probe's `plannedAt` too; an `at` earlier than `asOf` throws `sessionBeforeState`. `player.instant` is that instant.
- The service sets the bonus multipliers itself, by the rules scoring uses, because the forecast's differ for a workout that has
  begun. Weekend: the one live at `at`, else at `startedAt` (`stampBonusWeekend`); the forecast looks at the start alone.
  Comeback: `Comeback.earned(start: startedAt, previousEnd:paidGaps:)`; the forecast takes a start already past as now. Drink:
  `isUsed(withComeback:)`.
- `at` further than 24 h back or 120 s ahead is out of range, so now is used. More than 40 IDs is 400; no IDs gives the player's
  figures and an empty list (a run needs only those). An unknown ID
  comes back with no shares, so its sets wait.
- A distance type, an unrecognised type, and a custom exercise the scorer refuses have `shares: []`. `needsWeight` is
  `TemplateScoring.weightedSetsOnly`.
- `activity` comes from `HevyActivityAdapter.activityByTemplateID`, nil for a custom exercise; `countsDistance` is its
  `measuresDistance` and not an indoor bike.
- **Offered weights.** `start` fills each target's weight with `LastTime.offeredWeights(targets, last: lastSets)`, and `inReach` is
  worked out from the same weights, handed to `RoutinePlanAdapter.plannedSession` as `RoutinePlanOverride`s. A paired set that had
  no weight leaves the routine's.
- `suggested`: today's planned routine, else the one done longest ago, else the first. `minutes`: median length of the last three
  runs, nil without one. `lastXP`: `totalXPIncludingMuscleMemory` of the newest run, and the credited XP of the runs, rows and rides
  inside it, which are paid as awards of their own. `inReach`: at most two levels, for the suggested card only. `routines`: one flat
  list, most recently done first, `folderTitle` as small text.
- No library read yet: `problem: "library_unavailable"` and an empty list, not an error.
- [ ] Failing payload tests: `TrainParts` decodes `{}` as all false and ignores `"boats": true`; `credited().total ==
  creditedXP().total` and the sum of `xpBySkill` equals it, to 1e-9.
- [ ] Failing `LastTimeTests`: planned W, W, 1, 2, 3, 4 at 60, 60, 80, 80, 80, 80 against last W 40, 82.5, 82.5, 85 gives 40, 40, 82.5,
  82.5, 85, 85, and `set` is nil for the second warm-up and the fourth working set; no last time gives the routine's; neither gives nil.
- [ ] Failing service tests: `offeredWeight`: routine 80, last time 82.5: the target is 82.5 and `inReach` equals a routine typed at
  82.5; a sprints row has `activity` `.running` with `countsDistance` true, an indoor bike false, a bench press none; `lastXP` of a
  workout with a treadmill row includes that row's; body weight plus 10 kg gives `.weightedBodyweight`, `lastSets[0].weightKilograms
  == 10`; a set with
  neither reps nor range still has shares; a range 6 to 10 targets 6; a treadmill row stays as `.distance` with `shares == []`; a
  routine of cardio alone starts; `player.scoringVersion` is 9 with outfits; a waiting drink and a comeback appear; started Friday
  23:50 UTC before a bonus weekend with `at` Saturday 00:10 gives 1.5, and so does Sunday 23:30 with `at` Monday 00:10; a workout
  started ten minutes short of the comeback gap and finished past it gives no comeback; figures with `at` 20 minutes ago answer and
  carry that instant; a second player reads every part false; a
  routine gone is `.routineNotFound`; superset numbers are kept.
- [ ] `PKG TrainServiceTests` fails. Implement. Run it with `TrainPayloadTests`, `LastTimeTests`, `XPForecastServiceTests`,
  `XPForecastDemoFixtureTests`, all unchanged. Commit.

### Task 6: Four routes and a switch
**Files:** `TrainRoutes.swift`, `WebhookRouter.swift` (register after 234; `writeStores` 1097-1103), `ServerConfiguration.swift`
(698), `QAServerConfiguration.swift` (431), both `Entrypoint.swift` files, `fly.toml` (after 95),
`game/tests/IronroadServerTests/TrainRouteTests.swift` (new), `PlayerRouteAccessTests` (107, and the replay set), `WatchKeyRouteTests`
(299), `UnconfiguredWriteRouteTests`, `OperatorSummaryTests`, `ServerConfigurationTests`, `QAServerConfigurationTests`,
`TwoPlayersTests`.
```
GET  /train?energy=&timeZone=                        .read   200 always; every part false while off or not the owner
GET  /train/routines/:routineID?energy=              .read   404 routine_not_found
GET  /train/figures?ids=a,b&startedAt=&at=&energy=   .read   400 invalid_request
POST /train/workouts                                 .appWrite, cost .replay, watch: nil
  200 LoggedWorkoutReceipt | 400 logged_workout_invalid | 409 logged_workout_conflict | 409 already_in_log (AlreadyInLogPayload)
  | 413 payload_too_large
The last three: 503 service_unavailable while `lift` is off (figures: while `lift` and `run` are both off) or the store is missing,
then 403 logging_unavailable if not the owner
```
- `IRONROAD_TRAIN_PARTS`: a comma list of `TrainPart` names, empty unless set; an unknown name stops the server with
  `ConfigurationError.invalid`. QA defaults to `lift`. `fly.toml` carries `""` until 1d. The phone keeps a workout through a 503
  and a 403 and tries again.
- POST in this order: store and switch, owner, size, `decodeExactJSON(…, repeatedKeys: .betweenObjects)` (keys schemaVersion, id,
  title, startedAt, endedAt, keepBoth, exercises; optional routineID), validate, known ID, `liftInLog` unless `keepBoth`, record,
  `submitLogged`, receipt with `workoutOutcomes.resultID(ofWorkout:for:)`. The known-ID check comes first, or a repeat could be
  told it is already in the Log.
- [ ] Failing route tests: two exercises of three sets is 200 `scored` with a `resultID`; the same bytes again `duplicate: true`
  and the same `resultID`; one byte changed 409 `logged_workout_conflict`; a Hevy lift sharing 45 of 60 minutes first gives 409
  `already_in_log` with its title and start and nothing stored, and the same with `keepBoth: true` is 200; two lifts from two
  devices the same way; `GET /workouts/ironroad-…` shows the typed weights; after `DELETE` the same POST does not bring it back;
  65,537 bytes is 413; `{}` is 400 with the store and 503 without it; switched off is 503 and stores nothing; a second player is
  403 and stores nothing; figures with no `ids` is 200 with an empty list, 200 too with `run` alone on, and 503 with both off.
- [ ] Change the pinned counts 87 to **91** in both files; the replay test's set gains `POST /train/workouts` and its title says
  three; `openToAWatch` stays at fifteen.
- [ ] `PKG TrainRouteTests` fails. Implement. Run the named suites, then the whole of `./tools/scripts/test.sh --scratch-path "$S/spm"
  --cache-path "$S/cache"`. Commit.
- [ ] Update `docs/product/2026-12-22-privacy-audit.md` and `-privacy-policy.md` (lifts typed in Ironroad are kept as sent),
  HANDOVER.md, and mark lines 35 and 149-152 of `docs/superpowers/specs/2026-12-26-watch-key-design.md` as replaced. Ship 1a;
  release the node as `dark`, switched off by "`IRONROAD_TRAIN_PARTS` is empty".

# 1b. The tab, the host and a placeholder workout

### Task 7: A copy rule, a tab, and the Watch as it was
**Files:** `DisplayCopyPolicy.swift` (219-311, 372-395), `ShellDestination.swift`, `WorkoutLogCopy.swift`,
`app/sources/watchOS/IronroadWatchApp.swift` (164), `app/sources/watchOS/WatchWorkoutDashboard.swift` (62), `NavTrain.imageset`,
`DisplayCopyPolicyTests`, `ShellDestinationTests`, `ShellOverlayPresentationTests`.
**Produces:** `ContextTier.workoutLog` with context set `["workoutLog"]`: exempt from `exercises`, `loads` and `counts`, and bound
by `Banned.schedules` less workout, workouts, train and routine, written as that subtraction so a word added later is banned here
too. `ShellDestination.train`, declared **last** so its seed is 2,010 and no other stone changes; title "Train", asset `NavTrain`,
ID component `train`. `bottomRow` is `[.map, .home, .train, .adventureLog, .settings]`. `static func tabs(inFight: Bool,
showsTrain: Bool) -> (top: [ShellDestination], bottom: [ShellDestination])` is the one answer to "which tabs show now"; in a fight
it is no top row and today's four at the foot. `watchDestinations` leaves `.train` out by name. `registerDisplayStrings()` filters
`.train`; `WorkoutLogCopy.registerDisplayStrings()` registers its title and every fixed Train sentence under `workoutLog`.
- [ ] Failing tests: `tabs(inFight: false, showsTrain: false).bottom` equals today's four; with it, Train is third of five; in a
  fight there is none; `watchDestinations` equals today's seven literally (home, skills, adventureLog, quests, inventory,
  wornEquipment, settings); `.wiki.seed == 2_009`, `.train.seed == 2_010`; `rowsPartitionTheDestinations` counts ten, and `rows`
  and `watchParity` are brought up to date; "Save workout" passes the tier, "Train daily", "Your programme" and "two sessions"
  fail it, "Train" still fails `shellDestinations`.
- [ ] `PKG ShellDestinationTests` fails. Implement, with `.tab(.train)` joining the Watch's `.map` and `.bag` cases in both
  switches. Run it, `DisplayCopyPolicyTests`, `DisplayCopyRegistryTests`, then `WATCH`. Commit.

### Task 8: The frame
**Files:** `ShellLayout.swift`, `TrainPageLayout.swift`, `app/sources/iOS/Pad/PadWindow.swift` (48-52), `ShellLayoutTests`,
`game/tests/IronroadAppOrchestrationTests/TrainPageLayoutTests.swift`, `app/tests/iOS/PhoneShellLayoutTests.swift`.
**Produces:**
```swift
static func make(size: CGSize, inFight: Bool, previous: Style? = nil, showsTrain: Bool = false, liveBarHeight: CGFloat = 0)
    -> ShellLayout
let liveBar: CGRect?                    // nil at height 0. iPhone: over the page's foot. iPad: under the page's frame, as wide as it
enum WorkoutFill { case page, window }
func workoutFrame(_ fill: WorkoutFill, in window: CGSize) -> CGRect
// on ShellDestination; railGroups has two callers in PhoneRootScreen (419, 1189) and one in PadWindow (48)
static func railGroups(inFight: Bool, showsTrain: Bool) -> [[ShellDestination]]
static func shortcuts(showsTrain: Bool) -> [(key: Character, tab: ShellDestination)]
// ShellKeyboard: var showsTrain = false, set by the root beside `available`; the Go menu lists shortcuts(showsTrain:)
struct TrainPageLayout { columns: Int; exercises: CGRect?; work: CGRect; finishBeneathList: Bool
    static func make(size: CGSize) -> TrainPageLayout }
```
`railTabCount` becomes `railTabs: CGFloat` from the tabs shown. `workoutFrame(.page)` is the whole window on iPhone, and on iPad
the panel below its title strip, moved right by `outerMargin`; `.window` is the whole window on both (slice 3 uses it). The bar is
shown only while a workout is shrunk. On iPhone, as the board Home draws it, it is 50 points high and 358 wide, floating over the
foot of the page in the place of the bar of four levels, which is hidden meanwhile; the well and panel do not change. A name of two
lines makes it taller, upwards, and `pageBottomMargin` grows by the same. On iPad it is 64: the framed page is made 64 shorter and
the bar fills what it gave up, right of the rail, so no page has to know about it. `TrainPageLayout`: two columns
from 640 points of content, the list 38 per cent of the width between 240 and 360, else one. Shortcuts number the first nine only;
Settings keeps Command-comma.
- [ ] Failing tests: `phoneFramesAreUnchanged` untouched; a 50-point bar on the phone
  is 358 wide, centred, ends 1 point above the bottom tabs and moves no other frame, and one of 70 adds 20 to `pageBottomMargin`; on
  iPad 64 comes
  off the panel only; ten tabs give heights 985→86, 787→70, 697→61, 480→56 and scroll below
  560, nine as today; `workoutFrame(.page)` at 402 × 874 is the window and at 1210 lies inside the panel, right of the rail;
  `shortcuts(showsTrain: true)` has nine entries, 7 Home, 8 Train, 9 Log, none of them `"10"`, and with false 7 Home, 8 Log, 9
  Settings. `TrainPageLayout`: 1,043 and 679 wide give two, 589 and 347 × 560 one, and every rectangle stays inside the size.
  `narrowed`: `make` at 1210 then 600 changes style and keeps `liveBar` non-nil.
- [ ] `PKG ShellLayoutTests` fails. Implement. Run with `TrainPageLayoutTests`, `ShellChromeTests`, `LogPageLayoutTests`
  (`railOrder` and `tabHeights` change with the signatures and also run with Train); `APP PhoneShellLayoutTests` (`railOutline`
  runs over nine and ten). Commit.

### Task 9: The workout as a value
**Files:** `LiveWorkout.swift`, `LiveWorkoutDraft.swift`, `SetComparison.swift`, `game/tests/IronroadCoreTests/LiveWorkoutTests.swift`,
`LiveWorkoutDraftTests.swift`, `SetComparisonTests.swift`.
```swift
struct LiveWorkout {
    struct RowReference: Hashable { block: UUID; row: UUID }
    struct SetRow: Identifiable { id: UUID; target: LoggedSet?; var set: LoggedSet; var loggedAt: Date? }
    struct Block: Identifiable { id: UUID; templateID: String; title: String; notes: String?; supersetID: Int?; restSeconds: Int
        var rows: [SetRow] }
    struct Rest { after: RowReference; startedAt: Date; var endsAt: Date }
    struct DistanceClock { row: RowReference; startedAt: Date }          // START NOW was pressed on this row
    enum Entry { case repetitions(Int), hold(seconds: Double), distance(metres: Double?, seconds: Double) }
    id: UUID; routineID: String?; title: String; startedAt: Date; lastXP: Double?
    private(set) var blocks: [Block]; private(set) var rest: Rest?; private(set) var front: UUID?
    private(set) var distanceClock: DistanceClock?
    var figures: TrainFiguresPayload; var shownXP: Double; var finishedAt: Date?
    init(_ start: TrainStartPayload, id: UUID, at: Date, makeID: () -> UUID = UUID.init)
    var current: RowReference? { get }                                  // nil once every row is logged
    mutating func log(_ entry: Entry, at: Date) throws                  // the current row
    mutating func startClock(at: Date)                                  // the current row, a distance; ends the rest
    mutating func logDistance(_ row: RowReference, at: Date) throws     // DONE: the typed time, else the clock's whole seconds
    mutating func setDistance(_ metres: Double?, _ row: RowReference); mutating func setTime(_ seconds: Double?, _ row: RowReference)
    mutating func undoLast(in block: UUID)                              // that block's last logged row, and its rest
    mutating func setKind(_ kind: String, _ row: RowReference); mutating func setWeight(_ kg: Double?, _ row: RowReference)
    mutating func addSet(to block: UUID, id: UUID); mutating func removeSet(_ row: RowReference)
    mutating func bringForward(_ block: UUID)
    mutating func moveRest(by seconds: TimeInterval, now: Date); mutating func endRest()
    func endedAt(finishedAt: Date) -> Date
    func submission(finishedAt: Date, keepBoth: Bool) -> LoggedWorkoutSubmission? }     // nil when nothing is logged
struct LiveWorkoutDraft { schemaVersion: Int; kind: String; deviceID: String; revision: Int; updatedAt: Date; body: LiveWorkout
    enum Reading { case draft(LiveWorkoutDraft), leftAlone(kind: String, schemaVersion: Int), damaged }
    static func read(_ data: Data) -> Reading }                         // the envelope first, the body only for "lift" version 1
enum SetComparison { static func line(_ set: LoggedSet, last: LoggedSet?, kind: LiftEntryKind) -> String?
    static func marks(_ kinds: [String]) -> [String] }
```
- `current`: the first unlogged row of `front`; when that block is done, the first block with one left, in routine order. **Hevy
  supersets in order:** within neighbouring blocks that share a `supersetID`, the next row is the partner's with the fewest logged
  sets, so A1, B1, A2, B2; a partner with none left is passed over.
- Rest starts from the logged row's block (`restSeconds`, else 120). None between partners of one round, none after the workout's
  last set. `moveRest` below now ends it. A new log replaces a rest still running.
- `setWeight` also changes the block's later unlogged rows that held the same weight. A set added copies the last row. Only logged
  rows are submitted; blocks with none are left out.
- **The distance clock** is a stored start, in the draft like everything else. A distance row opens with the routine's metres, else
  last time's. A typed time ends the clock and stands. `logDistance` does nothing for a row already logged, or with neither clock nor
  time, and `startClock` nothing within a second of a set being logged, so a second press of DONE neither logs again nor starts the
  next. Removing the row, bringing another exercise forward and Discard end the clock and log nothing. Finish leaves it running, so
  that Keep going returns everything as it was; only logged rows are sent.
- `endedAt`: Finish, or 30 minutes after the last set if that is earlier.
- [ ] Failing tests: log, undo and log leaves one logged row and one rest; logged at 18:00:00 with 90 s ends 18:01:30; -15 twice
  with 20 s left ends it; 120 s when the routine gives none; superset A(3) B(2) runs A1 B1 A2 B2 A3 and rests only after B1, B2;
  bringing the third exercise forward and finishing it returns to the first; finish 23:40 with the last set at 19:02 ends 19:32;
  nothing logged submits nil; weight 80 to 82.5 on row 2 moves rows 3 and 4 and not the logged row 1; removing a block's only row
  leaves the block with none and it is not submitted; the same template in two blocks keeps its own rows. `theDistanceClock`:
  with rest running, `startClock` at 18:00:00 leaves `rest == nil`; `logDistance` at 18:01:32.4 logs 400 m and 92 s and starts a rest;
  the same call again changes nothing; `startClock` at 18:01:33 does nothing and at 18:01:34 starts. `aTypedTimeWins`: 95 typed at 40 s
  ends the clock and logs 95. Draft: a round trip
  keeps the rest and the clock; `kind: "run"` and `schemaVersion: 2` are `.leftAlone`; half a file is `.damaged`; a body with an
  extra unknown
  field reads.
- [ ] Failing `SetComparisonTests`: 80 × 9 after 80 × 8 is "+1 rep"; 80 × 10 is "+2 reps"; 82.5 × 8 is "+2.5 kg"; 82.5 × 6 and 80
  × 7 are nil; assisted 15 after 20 is "5 kg less help"; a hold 50 s after 45 is "+5 s"; marks for warmup, normal, normal,
  failure, normal, dropset are W, 1, 2, F, 4, D: as the board Kind says, F uses up a number, W and D do not.
- [ ] `PKG LiveWorkoutTests` fails to compile. Implement. Run the three. Commit.

### Task 10: The client, the store's shell, and what is open
**Files:** `SkillsAPIClient.swift` (677 `sendAPI`, the two request builders and `transport` become internal),
`SkillsAPIClient+Train.swift`, `LiveWorkoutStore.swift` (home and parts only), `TrainPlace.swift`, `ShellPlace.swift`,
`IronroadApp.swift` (beside `_lampSpends`, 198), `app/tests/iOS/TrainClientTests.swift`.
**Produces:**
```swift
// app/sources/Shared/Train: the Watch complication compiles only the base file and is not touched
extension SkillsAPIClient {
    func trainHome(energy: RecoveryEnergyXPTier?, timeZone: String) async throws -> TrainHomePayload
    func trainStart(routineID: String, energy: RecoveryEnergyXPTier?) async throws -> TrainStartPayload
    func trainFigures(ids: [String], startedAt: Date, at: Date, energy: RecoveryEnergyXPTier?) async throws -> TrainFiguresPayload
    func saveLoggedWorkout(body: Data) async throws -> LoggedWorkoutReceipt }
enum LoggedWorkoutRefusal: Error, Equatable, Sendable { case notOpenToThisPlayer, alreadyInLog(AlreadyInLogPayload), conflict, invalid,
    tooLarge }
enum TrainBuild { static let isReady = false }                          // 1d sets it true
@MainActor @Observable final class LiveWorkoutStore {
    struct Services { var client: () -> SkillsAPIClient?; var scope: () -> String; var energy: () -> RecoveryEnergyXPTier?
        var now: () -> Date; var isReady = TrainBuild.isReady }         // Task 13 adds files, Task 15 alert, Task 17 send
    init(_ services: Services)
    private(set) var workout: LiveWorkout?                              // in memory only until Task 13
    private(set) var home: TrainHomePayload?; private(set) var homeProblem: HomeProblem?      // .noSignal, .notConnected, .server
    var showsTrain: Bool { get }        // isReady, and any part on as last read for this account, or a workout live or unsent
    func refreshHome() async; func start(routineID: String) async throws; func accountChanged() }
@MainActor @Observable final class TrainPlace {                         // only what is OPEN: ShellPlace.clear() loses nothing
    enum EntryField { case distance, time }
    enum Panel: Equatable { case weight(LiveWorkout.RowReference), kind(LiveWorkout.RowReference)
        case entry(LiveWorkout.RowReference, EntryField), finish, discard }
    var isWorkoutOpen = false; var panel: Panel?; var typed: String?; var showsRoutineList = false; func clear() }
```
`saveLoggedWorkout` reads the 400, 403, 409 and 413 answers itself before `sendAPI` can flatten them. A routine that is gone arrives as
today's `XPForecastRoutineIsGone`. `startedAt` and `at` are sent as `APIJSONCoding` writes dates, with milliseconds:
`forecastDate` drops them, and the figures would then be for another instant than the one saved. The parts last read
are remembered at `ironroad.train.parts.<accountScope>`, as `ironroad.xpForecast.openFolders.` is kept. With `lift` off and another part on,
TRAIN shows no suggested card, no routines and no START, only what the other parts bring (slice 6's Run tile is the first). Opening
TRAIN also starts
`energyStore.refresh()`: a workout is paid from the newest Energy reading taken before it STARTED, so a reading sent after Save is
too late.
- [ ] Failing `TrainClientTests` over a stub transport: 403 is `.notOpenToThisPlayer`, not `.unauthorised`; the 409s are told
  apart and `already_in_log` carries title and start; 413 is `.tooLarge`; 401 stays `.unauthorised`; 503 is `.server(status: 503)`;
  the bytes sent
  equal the bytes given; `at` 18:32:07.250 arrives as that; `ids` is one comma-joined item. Store: `showsTrain` false for a new
  account, true after a reading with any one part on (each of the six alone), false with all off, still true after a failed one,
  false for another account, and false while `isReady` is false
  whatever the server says.
- [ ] `APP TrainClientTests` fails. Implement. Run, then `WATCH`. Commit.

### Task 11: The page, the host and the bar
**Files:** `TrainPage.swift`, `TrainScreen.swift`, `TrainRoutineList.swift`, `PadTrainPage.swift`, `LiveWorkoutHost.swift`,
`LiveWorkoutBar.swift`, `WorkoutCoverPolicy.swift`, `TrainFixture.swift`, `PhoneRootScreen.swift` (318, 384-452, 491-498, 519-543,
581-584, 604, 623-650, 881, 1009, 1022, 1069, 1186, 1203-1255, 1303, 1356), `ShellPlace.swift` (`--ironroad-open=train`),
`PhoneShellOverlay.swift` (221, 258-287), `PhoneOutcomeInbox.swift` (588, 1132), `PhoneShellTabs.swift`,
`game/tests/IronroadAppOrchestrationTests/WorkoutCoverPolicyTests.swift`, `PadPlacesTests`, `PhoneOutcomeInboxTests`,
`app/tests/iOSUITests/IronroadTrainTests.swift` (new).
**Produces:**
```swift
enum WorkoutInterruption: CaseIterable { case visitor, diary, foundItem, launchResult, resultBanner, waitingBanner, equipmentToast,
    smallXP, tabKeys, pageKeys }
enum WorkoutCoverPolicy { static func allows(_ what: WorkoutInterruption, workoutInFront: Bool, railShows: Bool) -> Bool }
struct LiveWorkoutHost: ViewModifier { let store: LiveWorkoutStore; let place: TrainPlace; let layout: ShellLayout; let isInFront: Bool }
struct PhoneShellTitle { text: String; clockFrom: Date? }
// PhoneShellOverlay takes title: (ShellDestination) -> PhoneShellTitle?, and footFades: Bool
// PhoneOutcomeInbox:
var isHeldByWorkout: Bool                       // true: advanceBanner() and evaluateLaunch() keep what they have; false: they run
func openResult(id: String) async -> Bool       // joins a fetch, accepts quietly, opens; false, and nothing shown, if it cannot
var shownElsewhere: String?                     // another screen shows it: no banner or launch; didRenderCanonical may mark it seen
```
- `isInFront` is `place.isWorkoutOpen && store.workout != nil && (phone || openDestination == .train)`. In front, the policy
  allows nothing except `tabKeys` where the rail shows. It is asked at every gate in the file list, so a later slice changes one
  function.
- The host is one modifier between the banners and `.onOpenURL`, so results and visitors still come over it when the policy lets
  them. It sits at one place in the tree for every fill; two hosts would lose the scroll and the open panel when an iPad window
  changes.
- iPhone: whole screen, its own header. iPad: opening the workout selects `.train`; the framed page keeps its rail, its title is
  the routine's and the clock, `footFades` is false.
- Ways out that shrink it first: `selectTab`, `openConnection`, `openDestination`, `openHomeItself`, `openSealedReward`,
  `routeStoredAction`, `.onOpenURL`, a tapped notification. Shrunk, the bar shows on every page and one tap opens the workout.
- A fight closes the Train page (581-584) and hides the bar; the workout itself carries on.
- TRAIN page: suggested card (title at any length on two lines, "16 sets, about 52 min", three skill icons, exercise pictures or
  `InterfacePixelArt.lift`, START, "Last time 11,571 XP", up to two levels in reach), then the plain list: title, sets and
  minutes, Hevy badge. A tap puts that routine in the big card with its own START (`TrainHome`, `PadTrainPick`). On iPad a tap on
  that card opens
  the routine as `PadPlan` draws it, the exercises down the left and nothing on the right; on iPhone there is no such page before
  slice 9. Pull down: `POST
  /forecast/routines/refresh` through today's client, then `refreshHome()`. No routines: the row "Your routines show here" alone, with no START until slice 5. No
  signal: the kept page and "No signal", with Try again.
- `--ironroad-train-state <name>` (DEBUG) opens the real screen with the figures of that board, for the contract's photographs.
- `--ironroad-train-fixture` (DEBUG) gives `showsTrain`, a home and a start payload with no server, five blocks: a weighted lift,
  a superset pair, a hold, a distance row. 1b's workout shows its exercise names and a clock and nothing else.
- [ ] Failing `WorkoutCoverPolicyTests`: every case refused in front, but `tabKeys` with the rail; every case allowed otherwise.
  Failing inbox tests: held, a new result queues and no banner shows, the launch rule waits; released, both happen once;
  `openResult` returns true and opens once although a refresh brings the same result; false with `presentedDetail == nil` when the
  fetch throws; with `shownElsewhere` set the result raises no banner and `didRenderCanonical` marks it seen. `PadPlacesTests`:
  `place.clear()` closes the page and leaves the store's workout.
- [ ] `PKG WorkoutCoverPolicyTests` and `APP PhoneOutcomeInboxTests` fail. Implement.
- [ ] Failing `IronroadTrainTests/testAWorkoutShrinksAndComesBack` with the fixture: `phone.navigation.train`, `train.start`,
  `train.workout`; `train.shrink`; `train.bar` on Home and Log; a tap returns. On the iPad: `testLiftingStaysInsideThePage`
  (`phone.navigation.rail` is still there; tab 9 opens the Log and the bar shows) and `testAKeyboardOpensTheTabs` still passes
  with 7. Implement until green, `UI IronroadTrainTests`, then `UI IronroadPadTests`.
- [ ] Photograph 1, 2 and 14 to 18 beside their pictures and mend. `make app-check`. Ship 1b: no release line, nothing shows.

# 1c. Logging

### Task 12: What each set pays
**Files:** `LiveWorkoutScorer.swift`, `game/tests/IronroadCoreTests/LiveWorkoutScorerTests.swift`,
`game/tests/IronroadPersistenceTests/PreviewMatchesServerTests.swift`.
```swift
enum SetXP { case xp(Double), waiting }
struct LiveWorkoutScorer {
    struct Reading { total: Double; xpBySkill: [Skill: Double]; rows: [UUID: SetXP]; sums: [UUID: Double]     // sums: first-time blocks
        distanceXP: Double }                                            // the part of `total` paid outside the lifting award
    init?(_ figures: TrainFiguresPayload)                               // nil: this app does not know the server's scoring version
    func read(_ workout: LiveWorkout, at instant: Date, isFinishing: Bool = false) throws -> Reading
    func strip(_ workout: LiveWorkout, row: LiveWorkout.RowReference, through: Int, at instant: Date) throws -> [SetXP]
    struct Road { end: Double; total: Double; xpBySkill: [Skill: Double]; blocks: [UUID: Double]; levels: [Level] }
    struct Level { skill: Skill; level: Int; at: Double }               // `at`: the workout's XP when it is reached
    func road(_ workout: LiveWorkout, at instant: Date) throws -> Road }
```
- One scorer entry per template ID, its rows in workout order, because a repeated ID throws; figures are mapped back to rows.
  Loads from `LiftLoad`, a hold's reps from `LiftingXP.holdRepetitions`.
- A row's figure is the total with the rows logged up to it, less the total without it, so the column always adds up to the total,
  muscle memory included. `strip` is the same sum for the row not yet logged, never below 0.
- **A run, row or ride** (`activity` is set): `ActivityScoring.score` over the block's logged rows added together, warm-ups left out, with
  metres only where `countsDistance`; then `WorkoutScoring.grade` on `totalsBefore`, times Energy, the weekend and the comeback, no
  drink. That is what the server does with the same rows (`HevyActivityAdapter.rows`, `ActivityAwardRequest`), and why it is not in
  the lifting award's own total. A row's figure is found as a lift's is, by taking the row away.
- `total` is the rows that have a figure plus `sums`; a first-time lift not yet done is in neither. The same first-time lift in a
  later block waits again, and its sum is what that block adds.
- `road` reads the workout as if each row still to do were done at its target weight and reps, or its distance in last time's time, in
  the order `current` would take them. `total` and `xpBySkill` are that reading's. `end` is the greatest of `total`, `lastXP` and
  `shownXP`, so the line never runs off. `blocks` is what each block still
  to come adds, none for a first-time lift. `levels` is the first two reached, by the level rule of `SkillTotals` on
  `totalsBefore`, each placed within its set in proportion.
- `.waiting`: no shares, no body mass where the body is the load, no weight on a weighted lift, a distance that has no
  `activity`, no time or a pace the rules refuse, or a first-time lift (no `rollingBest`) that is not done. "Done" is every planned
  row logged, another block in front, or `isFinishing`. Its rows
  stay waiting; its block's sum is in `sums`.
- A nil scorer (old app, new version) shows "XP waiting" everywhere and stops nothing.
- The strip runs 1 to 30, and 1 to 100 when the lift carries no weight. For a hold each step is five seconds, 5 to 600.
- [ ] Failing `LiveWorkoutScorerTests`: with a stored best, `strip` never falls from 1 to 30; `rows` sum to `total` within 1e-6
  after eight logs, an undo and a changed type; `xpBySkill` sums to `total`; `sameExerciseTwice`: two blocks with two warm-ups
  each do not throw, and the fourth warm-up is `.xp(0)`; failure pays 1.15 times normal in `bySet` with no muscle memory; a
  first-time lift gives `.waiting` for 40 × 10 and 60 × 5, then one sum for the block when done, and that sum changes when a set
  is added; stopping after two of three sets gives the sum with `isFinishing`; `sprints`: three of 400 m in 90, 91 and 92 s each have a
  figure, the three add up to the one score for 1,200 m in 273 s, and `distanceXP` is that; 400 m with no time, 400 m in 20 s and a
  custom distance exercise are `.waiting`; version 99 gives nil.
  `road`: with nothing logged, `end` equals `read(...).total` of the same workout with every row logged at its target, within
  1e-6, and the blocks sum to it; a skill 100 XP short of a level gives one mark, where the workout has paid that skill 100; a
  larger `lastXP` becomes `end`.
- [ ] Failing `PreviewMatchesServerTests` (figures from `TrainService`, saved through `submitLogged`, compared with the outcome's
  `totalXP`, never with `xp_event` alone, to 0.01): plain lifts; the same exercise twice; added weight; assisted; a hold; a
  first-time lift; worn gear; Energy at 0.75; a waiting drink; a comeback; a weekend that begins, and one that ends, during the
  workout; muscle memory; lifts beside a treadmill row, `total` less `distanceXP` against `totalXP`, and `distanceXP` against the
  credited XP of
  that row's own award.
- [ ] `PKG LiveWorkoutScorerTests` fails. Implement, building the context once in `init`. `read`, `road` and `strip(through: 30)`
  for 30 logged sets takes under 16 ms: measure in a release build and write the figure in the pull request. Commit.

### Task 13: Nothing is ever lost
**Files:** `LiveWorkoutFiles.swift`, `LiveWorkoutStore.swift`, `app/tests/iOS/LiveWorkoutStoreTests.swift`.
```swift
@MainActor struct LiveWorkoutFiles {                       // Application Support/Ironroad/Train/<SHA-256 of accountScope>/
    init(directory: URL? = nil)
    func readDraft(scope: String) throws -> LiveWorkoutDraft.Reading?   // nil: none. Throws .notReadableYet before the first unlock
    func write(_ draft: LiveWorkoutDraft, scope: String) throws
    func removeDraft(scope: String) throws; func moveAsideDraft(scope: String) throws
    func unsent(scope: String) throws -> [UnsentWorkout]; func write(_ unsent: UnsentWorkout, scope: String) throws
    func removeUnsent(id: String, scope: String) throws
    func keep(home: TrainHomePayload, scope: String); func keptHome(scope: String) -> TrainHomePayload?
    func keep(start: TrainStartPayload, scope: String)                  // the ten newest, so START works with no signal
    func keptStart(routineID: String, scope: String) -> TrainStartPayload? }
struct UnsentWorkout: Identifiable {                                    // one file each; `body` is the exact bytes that are sent
    schemaVersion: Int; id: String; var body: Data; title: String; startedAt: Date; endedAt: Date; setCount: Int; previewXP: Double?
    var question: AlreadyInLogPayload?; var setAsideReason: String? }
// LiveWorkoutStore gains:
private(set) var reading: LiveWorkoutScorer.Reading?; private(set) var road: LiveWorkoutScorer.Road?
private(set) var strip: [SetXP]; private(set) var unsent: [UnsentWorkout]
private(set) var problem: DraftProblem?                                 // .fromANewerApp, .damagedAndKept, .couldNotWrite
func load(); func change(_ body: (inout LiveWorkout) throws -> Void) rethrows
func log(_ entry: LiveWorkout.Entry); func undoLast(in block: UUID); func discard()
```
- The store loads, logs and saves with no screen; its tests have none, and the Lock Screen (11) and the Watch (8) rely on that.
- Synchronous and on the main actor, shaped like `PhoneOutcomeReceiptPersistence`: whole-file atomic writes,
  `.completeFileProtectionUntilFirstUserAuthentication`, and from `CardioAwardPersistence` the backup exclusion, the damaged file
  moved aside, and "not readable yet" as a retry.
- `change` writes the draft, `revision + 1`, before the published value moves. A failed write keeps the set on screen, says "This
  \(DeviceWords.kind) could not keep your last change.", and tries again on the next change.
- The device ID is a UUID kept in `UserDefaults` at `ironroad.train.device`. It names an install, not a person.
- A `leftAlone` draft is never overwritten: START is refused with "Update Ironroad to finish the workout already on this
  \(DeviceWords.kind)."
- `start` takes the live payload, else the kept one. A workout already live is never replaced.
- `accountChanged()` drops what is in memory and loads the new scope. It deletes nothing.
- [x] Failing tests: a new store over the same folder has the same rows, `shownXP`, rest and distance clock; each of log, undo,
  weight, kind, add,
  remove, rest, bring forward raises `revision` by one on disk; a figures failure still logs; `shownXP` holds when a first-time
  sum lowers the total, and falls to the true total after an undo; account B sees neither A's draft nor its unsent, and A does
  again; a `run` draft is still there byte for byte after `load` and a refused START; a damaged one is moved aside and START
  works; no signal starts from the kept payload; discard removes the file.
- [x] `APP LiveWorkoutStoreTests` fails. Implement. Run it, and `PKG PlayerFileNameScanTests`. Commit.

### Task 14: The set table and the rep strip
**Files:** `LiveWorkoutScreen.swift`, `SessionRoad.swift`, `LiveSetTable.swift`, `RepStrip.swift`, `WeightPanel.swift`,
`SetKindPanel.swift`, `TypedEntryPanel.swift`, `PadTrainWorkout.swift`, `app/tests/iOS/LiveWorkoutPresentationTests.swift`,
`IronroadTrainTests`.

- Match `01-lifting.png` (iPhone) and `05-ipad.png` (iPad: exercises left with Finish beneath, table right), without Swap. Header:
  chevron, routine title, clock, Finish; "Last time 11,571"; the total; the session road, filled to total ÷ `road.end` with last
  time's tick (11,571 of 12,627 stands at 0.916) and up to two levels ringed as the preview passes them, never announced.
- Exercise: picture or plain icon, `shortName` with `mark` so two versions of one movement differ, else the full title; two lines,
  never cut and never in capitals; "Rest 2:30" and the player's note under it. Table: set, last, kg, reps, XP. The current row is
  the framed panel: weight button and strip.
- Strip: one shared view over `[SetXP]`, opens centred on the target, snaps to a whole rep, fades at a cut edge and not at an end,
  keeps its place when the weight changes. A tap logs; a swipe never does. The row flashes, "+1,747" rises, then the total counts
  up, at the times on the board Hit: the plate gone at 1,050 ms, the total still by 1,270. A first-time set ticks and flashes,
  marked "First time"; when the exercise is done its one sum rises and
  joins the total. The strip leaves the board's 18 points above its cells, where slice 4's rosette hangs.
- Tapping the block at the start of a row opens the type panel, "Set type": "Warm-up set", "Normal set", "Failure set", "Drop set",
  "Remove set". Tapping the last
  finished row undoes it. "Add a set" under the table. The other exercises are listed below, each with its sets and weight and
  what it would pay at its targets (`road.blocks`, dimmed; none for a first-time lift); a tap brings one forward.
- `WeightPanel(value:kind:mark:anchor:)`: typed, or steps of 2 kg for dumbbells (mark `DB`) and 2.5 for everything else; a comma or a
  full stop; 0.25 kg the finest; captions by
  `LiftEntryKind` and `mark` ("kg", "kg each hand", "kg added", "kg of help"). No weight button on body-weight reps. A hold has
  no weight button either: its strip is seconds in fives, each with its XP (`SetsHold`), and one tap logs it, until slice 3 brings its ring.
- **The distance card** (boards SetsSprint and PadSetsSprint) fills the current set's panel: "400 m" large, "Last 1:32", and START NOW
  the width of the card. Pressed, the time counts up where last time's stood and the button reads DONE. A tap on the distance or on
  the time opens `TypedEntryPanel`; with a time typed the button is DONE as well. The table's heads are Set, Last, m, time and XP. The
  shrunk workout's bar shows this clock while it runs.
- **The routine's page** (iPad, board PadPlan) reads `trainStart`, live or kept: each exercise's XP from
  `road.blocks`, then one card with `road.total` and a bar for each skill in `road.xpBySkill`, longest first.
- On iPhone a panel rises from the foot; on iPad it is a card beside its button by `LogPageLayout.floating(_:beside:gap:in:)`.
  Both read `TrainPlace.panel` and `typed`, so a changed window keeps them.
- After the last set of an exercise the next stands in the framed card with NEXT EXERCISE (`SetsLastOfExercise`); it opens on that
  button, or
  by itself when the rest ends. After the last of all, the card says "All sets done" with FINISH, and "Add a set" stays (`SetsAllDone`).
- `isIdleTimerDisabled` is true only while the workout is in front and the app active.
- [x] Failing presentation tests: the strip's opening rep for target 8, for none with last 11, for neither (8); it ends at 100 for
  body-weight reps; "82,5" and "82.5" both give 82.5, "82.6" gives 82.5; captions for each kind; a step from 28 is 30 for `DB` and
  30.5 without; the longest title in
  `tools/qa/fixtures/exercise-templates.json` is whole in two lines at 375 and 402 points; a first-time row says "First time" and draws
  no figure.
- [x] `APP LiveWorkoutPresentationTests` fails. Implement.
- [x] Failing `IronroadTrainTests/testASetIsOneTap` on the fixture: START; tap rep 8 three times; undo one; change one to Failure;
  weight 82.5 on the next; the superset pair alternates; a hold of 45 s; a distance: START NOW ends the rest, end the app and open
  it while the clock runs, DONE
  twice logs one row, with its XP; the next with 1:35 typed; shrink, open the Log, return: the table is as left. End the app and open
  it: the same. iPad: `testTheWeightPanelSurvivesANarrowWindow`. Then
  photograph 3 to 7, 20 and 22 and mend against the pictures. Commit.

### Task 15: Rest, and the one alert
**Files:** `RestClockBar.swift`, `RestAlerting.swift`, `LocalRestAlert.swift`, `app/sources/Shared/RemoteNotificationRouting.swift`
(73-116), `IronroadAppDelegate.swift` (107, 141), `docs/operations/push-notifications.md`, `app/tests/iOS/RestAlertTests.swift`,
`RemoteNotificationRoutingTests`.
**Produces:** `@MainActor protocol RestAlerting { func set(endsAt: Date, title: String, body: String); func cancel() }`;
`LocalRestAlert` over `UNUserNotificationCenter`, one request `train.rest` in category `TRAIN_REST_OVER`;
`RemoteNotificationTapRoute.workout`.

- The bar runs along the foot of the workout, over the table: time left, -15, +15, a thin line that empties. At nought it reads
  "Rest over" and stays until the next set. Clocks come from `startedAt` and `endsAt`, never a counter.
- Set as the scene goes to the background with rest left, moved with the rest, cancelled when it returns, and on undo, Save and
  Discard. Without permission there is no alert. Words: "Rest is over", then the exercise and
  "Set 3 of 4".
- **Permission is asked once,** the first time a rest runs with the app in front and the question never answered, through the app's own
  `PhoneNotificationCoordinator.requestPermissionFromUser()`. The store reaches it by `Services.askForAlerts: () async -> Bool = { true }`,
  true when alerts are allowed. If they are not, the rest bar says once, ever: "Notifications are off, so a locked
  \(DeviceWords.kind) stays quiet when rest ends." (`ironroad.train.alertsOffShown`). Going to the background never asks.
- The category must be handled first in `willPresent` (shows nothing) and in `tapRoute` (opens the workout). Today anything
  unknown is looked up as a result and opens the bell.
- [x] Failing tests with a scripted alert: background with 40 s left sets one for that instant; +15 first moves it; back cancels
  it; the last set sets none; an undo, Save and Discard cancel; no permission sets none; two rests ask once; a refusal shows the
  line once and a second store over the same defaults does not; START NOW cancels it; closed for 60 s and
  reopened, 90 s of rest shows 30 left. Routing: the category gives `.workout`, never `.outcome`.
- [x] `APP RestAlertTests` fails. Implement, run. Photograph the rest bar beside `01-lifting.png`. Commit.

### Task 16: 1c as a whole
- [x] On the iPad, turn it and drag the window 1210, 834, 744, 600, 375 × 667 in the middle of a set with the weight panel open.
  Row, panel, typed figure and rest stay. Photograph each. (Turned for real; the sizes are windows made by `TrainShellTests`, not dragged.)
- [ ] `./tools/scripts/test.sh --scratch-path "$S/spm" --cache-path "$S/cache"`, `make app-check`, `UI IronroadTrainTests` on both
  devices, `WATCH`. One review. Merge 1c: `canLog` is false, so START still opens the first look.

# 1d. Save, the result, the badge, switched on

### Task 17: Finish, Save, and every way it can go
**Files:** `FinishWorkoutScreen.swift`, `LiveWorkoutStore.swift`, `LiveWorkoutHost.swift`, `PhoneRootScreen.swift`,
`WorkoutLogCopy.swift`, `app/tests/iOS/FinishWorkoutTests.swift`, `LiveWorkoutStoreTests`.
```swift
enum Saved { case scored(workoutID: String, resultID: String?), pending(workoutID: String), waitingForSignal
    case alreadyInLog(AlreadyInLogPayload), setAside(String) }
func beginFinish() async; func keepGoing(); func save() async -> Saved; func sendUnsent() async
func answer(_ id: String, saveBoth: Bool) async -> Saved?
// Services gains send: (Data) async throws -> LoggedWorkoutReceipt. The Watch sends another way (slice 8)
```
- Finish keeps `finishedAt` in the draft and asks `trainFigures` for the workout's own exercises at `endedAt(finishedAt:)`, the
  same instant the submission carries. No answer in 5 s: the figures from START stand. The screen is `03b`'s first frame: title,
  minutes, sets, "XP waiting", a bar for each skill, SAVE WORKOUT, Keep going, Discard. It shows the true total, not `shownXP`.
  Nothing logged: KEEP GOING and Discard only (`FinishEmpty`), and Discard then asks nothing.
- Otherwise Discard asks once and says what goes: "Discard 12 sets?", "They can't be brought back.", with Discard and "Keep them".
- **Save, in this order:** write the unsent file; remove the draft; clear the workout; send. A launch that finds both a draft and
  an unsent file with its ID removes the draft.
- **A clock that runs fast.** A phone more than two minutes ahead gets 400 with the reason "endedAt". That workout is not set
  aside: it is kept and the same bytes are sent again, as for no signal, because the server takes them once its own clock has
  passed that time. When it was first refused is kept with it, and after a day of the same answer it is set aside. (Decided
  28 December 2026, after the first look went out.)
- A finished workout this app cannot open (damaged, or a newer app's) is said plainly on TRAIN and in the Log. Its file is never
  deleted: OK on a damaged one renames it, and a newer app's stays where that app will find it.
- "Could not keep your last change" says what to do if it stays. New fields in the kept files are optional.
- 200 removes the file. `already_in_log` keeps it with its question. 400, 413 and `logged_workout_conflict` keep it set aside, and say
  so. 401, 403, 429, 503, a lost answer and no signal keep it and try the same bytes again: after Save, on becoming active, and on
  each `workoutCoordinator.cycleFinished`. One send at a time.
- After an answer the host closes first, then `outcomeInbox.openResult(id:)`, or closing the result would return to an empty
  workout. No `resultID`: refresh, then `canonicalWorkout(for:connection:)`. Nothing after 20 s: "XP on its way" and "Saved",
  and the ordinary refresh announces it.
- No signal: "Saved on this \(DeviceWords.kind)" and "Sends when there is signal".
- Already there: "Already in your Log", its title and when it ended, "KEEP ONE" (removes the file)
  and "Keep both" (rewrites the body with `keepBoth: true`, same ID, whole file, then sends). If the app closes on the question,
  TRAIN and the Log show the row with it.
- [x] Failing store tests: `diedBetween`: files as left after writing and before removing give one workout and one send; a lost
  answer then a retry sends identical bytes; 503 keeps, 400 and 413 set aside, 409 keeps the question and `sendUnsent` skips it; "Keep
  both" sends the same `id` with `keepBoth` true; "KEEP ONE" leaves no file and sends nothing; sign-out with one
  unsent, sign-in again: it sends, and never under the other player's key; two `sendUnsent` at once send once.
- [x] Failing `FinishWorkoutTests`: each `Saved` gives its own sentence; none names a device literally; 52 min for 51 m 40 s;
  nothing logged has no Save button; the total on the finish is `reading.total`.
- [x] `APP LiveWorkoutStoreTests` and `APP FinishWorkoutTests` fail. Implement, run. Photograph 8, 9, 11, 12, 19, 21. Commit.
- As built: the sending is `WorkoutOutbox`, which the store owns, and its tests are `SaveWorkoutTests`. `save()` answers nil when
  nothing could be written. The result opens first and the finish closes behind it, so neither TRAIN nor a banner is seen
  between them. The server's `already_in_log` also says when the one in the Log ended, which the board shows.

### Task 18: In the Log, marked
**Files:** `game/sources/IronroadCore/WorkoutPayloads.swift`, `SQLiteWorkoutHistoryStore.swift` (210, 230, 366),
`PhoneAdventureLogScreen.swift` (556-655), `PhoneHomeScreen.swift` (746), `app/sources/iOS/Pad/PadLogParts.swift`,
`game/tests/IronroadPersistenceTests/SQLiteWorkoutHistoryStoreTests.swift`, `app/tests/iOS/PhoneWorkoutPresentationTests.swift`.
**Produces:** `public enum LogBadge: String, Codable, Sendable { case ironroad, hevy, health }`; `badge: String?` on
`WorkoutSummaryPayload` and `WorkoutDetailPayload`, last and defaulted nil (the summary lists its `CodingKeys`, so add it
there), sent by the server on every row, those read from a frozen original too, and drawn only if the app knows it. Server rule:
`isLoggedHere` is ironroad, else `ActivityReceipts.recordingApp`, else hevy. `ActivityReceipts.recordingApp` does not change.

- One small badge on Home's latest workout, the Log row and the detail, on both devices. Unsent workouts stand at the top of the
  Log: title, sets, "Waiting to be sent", the question or the reason it was set aside, with Remove only for the last two. Remove
  on a scored lift is today's `DELETE`; a pending one answers 404, so the phone hides Remove until it is scored.
- [x] Failing tests: `ironroad-…` gives "ironroad", a bare UUID and `activity-hevy-…` "hevy", `activity-health…` and `derived-…`
  "health"; a payload
  without `badge` decodes; `"badge": "lantern"` decodes and draws nothing; a frozen original keeps its badge.
- [x] `PKG SQLiteWorkoutHistoryStoreTests` fails. Implement, run, with `ActivityReceiptsTests` unchanged. Photograph 10 and 13.
  Commit.

### Task 19: The whole of it, on the practice server
**Files:** `app/tests/iOSUITests/IronroadTrainTests.swift`, `tools/qa/check_train.py` (its `play` gains a lift sent to `POST
/train/workouts`; its worlds pass `IRONROAD_TRAIN_PARTS=lift`).
- [x] `check_train.py phone --test IronroadTrainTests/testAWholeWorkout`, on an iPhone 17 Pro: START, every set, Finish, Save,
  result, Log row with its badge, Remove. Then again with the app closed half-way, the server stopped before Save, "Saved on
  this…", the server started, one award. Then a Hevy copy of the same hour first, Save, "already in your Log", both answers. Then
  Save, then Hevy's copy: one award, and `GET /health/report` (the operator's key) says `ok`. **As built:** three tests, since each
  run is one test on a new server, listed in `docs/operations/qa-rig.md`. The practice server pays by Energy, as the live one does.
- [x] iPad Pro 11-inch: the first run in landscape, the finish in portrait.
- [ ] `python3 tools/scripts/snapshot_rehearsal.py all --preapprove-rehearsal`, then on that copy: `GET /train` lists the real routines,
  one workout is saved, and its result equals the preview to 1 XP. The copy uses a made-up body weight, so take the preview from
  the same copy.
- [x] Do the steps in "The contract for this slice", on iPhone and iPad, the new states included; differences mended. Parts of a board
  that belong to a later slice (rosettes, Swap, the drawn bar, tiles) are listed under that slice, never called a match here. **As
  built:** every line of slice 1 has its verdict. Five screens still differ and wait for Ollie: the iPad's own frame (PadPlan,
  PadTrainHome, PadTrainPortrait, PadTrainNarrow) and which runner SetsSprint draws. `gate --slice 1` refuses until Ollie has said.
- [x] `python3 tools/art/validate_art.py`, `./tools/scripts/test.sh`, `make app-check-full` once, on the branch. **As built:** the full
  check's parts were run on the node's own simulators. What failed is not Train's: `testRegisteredRetryRestoresLostServerRegistration`
  ends on "Registering", and five Watch screen tests refuse the 46 mm Watch that the full check picks.
- [ ] One review of the branch.

### Task 20: Switch it on
Done with the first look, after 1b:
- [x] `project.yml` line 20: `MARKETING_VERSION: 0.2.0`, regenerate, and put right the comment at `app/sources/Shared/ReleaseLog.swift`
  line 5, which says it never changes. `fly.toml`: `IRONROAD_TRAIN_PARTS = "lift"`, with the date and why. `TrainBuild.isReady =
  true`. The line for `releases.json`. HANDOVER and the runbook's switch table.
- [x] Before that switch: with `canLog` false no path from START writes a draft, sends anything or changes XP, tested.

Done with the lift:
- [x] `TrainBuild.canLog = true`; the first look's sentence goes. The line for `releases.json`. The note to Ollie, from the hands-on list below.
- [ ] Merge, release by "A release in 20 minutes", server first. Read `GET /train` live: `lift` true and the routines there. Do
  one real short workout on the released app, end to end, with Ollie's yes or by Ollie's own hands: it writes real XP.
- [ ] `shipped.py --dry-run`, then without it, for all four nodes. Tear down each node's worktree, build folder and simulators by
  name.

## Server, storage and release notes

- **Migration:** one, `v95-logged-workout`, two new tables, no ALTER, no CHECK. Rolling the server back leaves scored lifts alone;
  an unscored one fails and is retried every five minutes until the newer server returns.
- **Routes:** 87 to 91 player routes. Replays 2 to 3. A Watch's key still opens fifteen writes; it can read the three GETs, which
  slice 8 wants.
- **Switch:** `IRONROAD_TRAIN_PARTS`. To turn TRAIN off after a fault: set it to `""` and deploy. The tab goes at the next
  reading, except where a workout is live or unsent, which is kept.
- **Order:** 1a's server goes out dark with any release. 1d: server, then app. Apps from before 1d never show TRAIN and ignore
  `badge`.
- **What's new:** "Log your lifts in Ironroad: start a routine from the new Train tab."

## Hands-on list

Goes with the lift's release, in the note to Ollie. (1) Can a sweaty thumb hit the rep it means, at the strip's size, between sets? (2) Does the alert come
through a locked iPhone at the right moment, once, with music playing? (3) A gym with no signal: START from the kept routine,
Save, and the workout goes by itself outside. (4) A whole hour with the screen awake: battery used.

## Left for later

- Records and rosettes (4). Swap, adding an exercise, the drawn bar, "Every workout counts" (5). The rest road, a hold's ring and
  what to put on the bar (3). The pour (2): until then today's result screen opens.
- Version 2: changing a workout after Save; carrying one on from another device; logging reps from a keyboard; a second Save
  checked again inside the scoring gate, which closes the one-second race in Task 4.
- Painted pictures for the 125 exercises that use the plain icon. Friends (`sh-train-friends`).
