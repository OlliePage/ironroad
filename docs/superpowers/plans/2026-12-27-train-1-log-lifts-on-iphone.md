# Train in Ironroad, part 1: log lifts on the iPhone

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended)
> or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Ollie opens TRAIN on the iPhone, starts a routine, logs every set with one tap, sees what each rep
pays, saves it, and the same scoring that Hevy lifts go through awards it.

**Architecture:** The phone fetches one start payload (routine, last time's sets, scoring figures) and
previews XP with the server's own function, `WorkoutScoring.calculate`, which is already in IronroadCore.
Save posts the sets. The server stores them, then runs them through the existing `ScoringWorkoutProcessor` by
answering its `fetchWorkout` from the stored body, so XP, records, loot, Energy, replay and automatic retry all
come from the code that Hevy lifts use. Nothing is written to Hevy.

**Tech Stack:** Swift 6.4, SwiftUI, Hummingbird, GRDB/SQLite, swift-testing, XcodeGen. No new package.

**Spec:** [Train in Ironroad](../specs/2026-12-27-train-in-ironroad-design.md). Read Lifting, Rest between sets,
What each set gives back, Levels wait, and Finished. Pictures: `design/concepts/train/01-lifting.png`,
`01b-rest.png`, `03b-finish-and-level-up.png`, `06-where-it-fits.png`. The playable boards are linked there.

## Three releases, not one

| Release | After it, Ollie can | Tasks |
|---|---|---|
| 1. Log a lift | Do a whole workout in Ironroad; the result opens on today's result screen | 1 to 9 |
| 2. The road at rest | Rest on the road before dawn, with their note and a fact | 10 |
| 3. The finish | Watch the XP pour in and the levels land after Save | 11 |

Release 1 is built on the branch of pull request 445. Releases 2 and 3 get a branch, node and pull request
each. The server goes out before the app every time; today's apps never call the new routes.

## Global Constraints

- iPhone 17 Pro, 402 × 874 points, is the only phone size. The iPad and the Watch do not show TRAIN yet.
- No accessibility work except `.accessibilityIdentifier`. No Reduce Motion variant.
- No sentence, question or button contains an exercise name. A name stands alone, wraps to two lines, is never cut.
- During a workout every total is a preview. Levels, records and loot come only from the server's result.
- No XP bonus for a personal best, and none for logging here. Same rolls, same odds, whatever the source.
- Never urge more weight or more reps. Prices and facts only.
- Migration: `CREATE TABLE` only, never `ALTER … CHECK`. `v95-logged-workout`, or the next free number.
- XP is written with `XPFormat`, numbers with `IronroadStyle.numberText`. No system fonts; no symbols except `chevron.*`.
- New Swift files: run `scripts/regenerate-project.sh`. Swift tests: `./scripts/test.sh --scratch-path <task folder> --filter <Suite>`.
  App tests: `python3 scripts/app_check.py`. Never two builds on one package cache.
- Player words are registered with `DisplayCopyRegistry` under `workoutLog`.

## Review Focus

1. iOS closes the app mid-workout. Reopened, every set, the clock and the rest are right. (Task 5)
2. Save is pressed with no signal, or the answer is lost. One workout, never two, never none. (Tasks 2 and 5)
3. Finish is forgotten and pressed hours later. The workout ends near the last set, so Energy is not charged for the evening. (Task 4)
4. The same lift is also in Hevy, whichever arrives first. It pays once. (Tasks 2 and 9)
5. A routine holds the same exercise twice, or one done with body weight or assistance. Each row previews what the server then pays. (Task 4)

---

### Task 1: The shape of a logged workout

**Files:** Create `Sources/IronroadCore/LoggedWorkout.swift`, `Sources/IronroadCore/LiftLoad.swift`,
`Tests/IronroadCoreTests/LoggedWorkoutTests.swift`, `Tests/IronroadCoreTests/LiftLoadTests.swift`.
Modify `Sources/HevyKit/HevyExerciseType.swift` (`resolveLoad` calls the new function; its results do not change).

**Produces:**

```swift
public struct LoggedWorkoutSubmission: Codable, Sendable, Equatable {
    public struct Set { kind: String; weightKilograms: Double?; repetitions: Int?; durationSeconds: Double?; distanceMetres: Double? }
    public struct Exercise { templateID: String; title: String; sets: [Set] }
    // schemaVersion = 1; id is a lowercase UUID; keepBoth is true only after the player says so (Task 9)
    schemaVersion: Int; id: String; routineID: String?; title: String
    startedAt: Date; endedAt: Date; keepBoth: Bool; exercises: [Exercise]
}
public enum LoggedWorkouts {
    public static let idPrefix = "ironroad-"
    public static let maximumBodyBytes = 64 * 1024
    public static func workoutID(for submissionID: String) -> String
    public static func isLoggedHere(workoutID: String) -> Bool
    /// Clamps an end up to two minutes ahead of `now` to `now`; throws `LoggedWorkoutError` otherwise.
    public static func validate(_ submission: LoggedWorkoutSubmission, now: Date) throws -> LoggedWorkoutSubmission
    /// The two times share at least half of the shorter one.
    public static func overlaps(_ a: DateInterval, _ b: DateInterval) -> Bool
}
public struct LoggedWorkoutReceipt: Codable, Sendable, Equatable {
    public enum State: String { case scored, pending }
    schemaVersion: Int; workoutID: String; state: State; duplicate: Bool; resultID: String?
}
public enum LiftLoadKind: String, Codable, Sendable { case weighted, bodyweight, weightedBodyweight, assisted, timed, distance }
public enum LiftLoad { public static func kilograms(_ kind: LiftLoadKind, entered: Double?, bodyMass: Double) -> Double? }
```

- [ ] Failing tests, `LoggedWorkoutTests`: refuses an ID that is not a UUID, no exercises, an exercise with no sets, more
  than 60 exercises or 60 sets in one, a negative or non-finite figure, more than 1,000 reps, more than 1,000 kg, an unknown `kind`, an end before its
  start, longer than 24 hours, ended more than 30 days ago, ended more than two minutes ahead. An end 60 s ahead comes back equal to `now`.
- [ ] Failing tests, `overlaps`: 18:00 to 19:00 against 18:05 to 19:10 is true; against 18:40 to 19:40 false; against 18:20 to 18:40 true; touching ends false.
- [ ] Failing tests, `LiftLoadTests`, body mass 82: weighted 80 is 80; bodyweight nil is 82; weighted bodyweight 10 is 92;
  assisted 20 is 62; assisted 82 is nil; weighted 0 is nil; timed is 82; distance is nil.
- [ ] Run both suites and see them fail. Implement. Run them, and `HevyKitTests`, which must pass unchanged. Commit.

### Task 2: The server takes it, once

**Files:** Create `Sources/IronroadPersistence/SQLiteLoggedWorkoutStore.swift`, `Sources/IronroadServer/LoggedWorkoutRoutes.swift`,
`Sources/HevyKit/LoggedWorkoutAdapter.swift`, `Tests/IronroadPersistenceTests/SQLiteLoggedWorkoutStoreTests.swift`,
`Tests/IronroadServerTests/LoggedWorkoutRouteTests.swift`. Modify `Database.swift`, `AccountTableManifest.swift`, `Stores.swift`,
`ServerStores.swift`, `SQLiteStoreSet.swift`, `WebhookIngestService.swift`, `ScoringWorkoutProcessor.swift`, `SQLiteExerciseTemplateCache.swift`,
`ServerComposition.swift`, `ServerConfiguration.swift`, `fly.toml`, and the lists in `PlayerRouteAccessTests`, `WatchKeyRouteTests`
(route count only), `MigrationLedgerTests`.

**Consumes:** Task 1. **Produces:**

```
CREATE TABLE logged_workout(workout_id TEXT PRIMARY KEY NOT NULL, user_id TEXT NOT NULL REFERENCES account(user_id),
  body BLOB NOT NULL, started_at DOUBLE NOT NULL, ended_at DOUBLE NOT NULL, received_at DOUBLE NOT NULL)
POST /train/workouts  .appWrite, cost .replay, shut to a Watch for now
  -> 200 LoggedWorkoutReceipt | 400 logged_workout_invalid | 403 logging_unavailable
   | 409 logged_workout_conflict | 409 already_in_log (body names the title and start) | 413 | 503
```
```swift
public protocol LoggedWorkoutStore: Sendable {
    func record(_ submission: LoggedWorkoutSubmission, body: Data, receivedAt: Date, for user: UserID) async throws -> LoggedWorkoutRecording // .recorded, .duplicate, .conflict
    func submission(workoutID: String) async throws -> LoggedWorkoutSubmission?
    /// A lift from Hevy already in the Log that shares half its time with this one.
    func liftFromElsewhere(overlapping interval: DateInterval, for user: UserID) async throws -> (title: String, startedAt: Date)?
    /// A lift logged here, and not deleted since, that a workout arriving from Hevy repeats.
    func loggedHere(overlapping interval: DateInterval, for user: UserID) async throws -> String?
}
public enum LoggedWorkoutAdapter { public static func workout(_ submission: LoggedWorkoutSubmission) -> HevyWorkout }
// WebhookIngestService: claims, processes in the request, and leaves a failure to the existing retry service
public func submitLogged(workoutID: String) async -> LoggedWorkoutReceipt.State
```

Three decisions the code needs:

- **One line decides where a workout is read from.** In `ServerComposition`, `fetchWorkout` is wrapped: an ID with the prefix is
  read from the store, anything else from Hevy. Scoring, retry after a failure and recovery at start-up then work without knowing.
- **Only the owner for now.** The ingest ledger and score store belong to one player until `pl-hevy-per-user`. Anyone else gets 403, never someone else's log.
- **The event's stored source stays `hevy`,** meaning the lifting path. A third value means rebuilding a live table and breaking installed
  apps, which read it strictly. The badge comes from the ID (Task 9). Say so in a comment where the shell is written; `nt-source-plugins` renames it.

- [ ] Failing store tests: same ID and bytes is `.duplicate`; same ID with other bytes is `.conflict`; another player's ID is `.conflict`;
  a body survives reopening the database; account erase and export include the table.
- [ ] Failing route tests: a bench workout is `scored`, with the XP that the same sets pay when they arrive from Hevy, to 0.001; it answers a repeat with
  `duplicate: true` and no second award, chest or Energy debit; `GET /workouts/ironroad-…` shows its sets; deleting it removes it and a repeat does not bring it back;
  a non-owner gets 403 and nothing is stored; a failed scoring answers `pending` and `retryFailedWorkouts()` then scores it once.
- [ ] Failing overlap tests: Hevy's copy first, then Save, answers 409 `already_in_log` and stores nothing; the same with `keepBoth: true` scores;
  Save first, then Hevy's copy, leaves one award, completes the ledger row and logs one line without player data; a later Hevy edit of that copy changes nothing;
  a Hevy workout the same evening that does not overlap scores; so does Hevy's copy of a lift that was logged here and then deleted.
- [ ] Failing cache test: Hevy down and a template 25 hours old gives the saved template; Hevy down and no template still throws.
- [ ] Setting `IRONROAD_TRAIN`, read like `IRONROAD_XP_FORECAST`, false unless set: off answers 503 on every `/train` route and stores nothing. `fly.toml` turns it on in the release.
- [ ] Run and see them fail, implement, run the four suites, then the whole of `./scripts/test.sh`. Commit.

### Task 3: What the phone needs to start

**Files:** Create `Sources/IronroadCore/TrainPayloads.swift`, `Sources/IronroadServer/TrainService.swift`,
`Tests/IronroadServerTests/TrainServiceTests.swift`. Modify `LoggedWorkoutRoutes.swift`, `XPForecastService.swift` (expose the planned session and its scoring context for "now"), `Apps/Shared/SkillsAPIClient.swift`.

**Produces:**

```swift
public struct TrainHomePayload: Codable, Sendable, Equatable {   // GET /train            .read
    available: Bool; suggested: TrainRoutineCard?; folders: [XPForecastRoutineFolderPayload]; fetchedAt: Date?
}
public struct TrainRoutineCard { routineID: String; title: String; setCount: Int; minutes: Int?; lastXP: Double?
    skills: [String]; templateIDs: [String]; inReach: [XPForecastLevelUpPayload] }
public struct TrainStartPayload: Codable, Sendable, Equatable {  // GET /train/routines/:routineID   .read
    public struct Target { kind: String; weightKilograms: Double?; repetitions: Int?; durationSeconds: Double?; distanceMetres: Double? }
    public struct Exercise { templateID: String; title: String; loadKind: LiftLoadKind; notes: String?; restSeconds: Int?
        targets: [Target]; last: [Target] }
    schemaVersion: Int; routineID: String; title: String; exercises: [Exercise]; scoring: XPForecastScoringContextPayload
}
// SkillsAPIClient: trainHome(energy:), trainStart(routineID:energy:), saveLoggedWorkout(body: Data) -> LoggedWorkoutReceipt
```

- `available` is false for anyone but the owner. The phone shows no TRAIN tab until it has read `true` for this account.
- `suggested` is today's planned routine from XP Forecast if there is one, else the routine done longest ago.
- `minutes` is the median length of the last three times; nil without one.
- `last` is what the player typed, read from `workout_set`, not the load after body weight. It includes past Hevy workouts, so the first day is not empty.
- The planning time is the server's own now. `/forecast/routines/:id` cannot be used as it is: a phone's "now" has passed when it arrives, and it answers with no session.

- [ ] Failing tests: a second player gets `available: false` and 403 on a routine; a pull-up with 10 kg added gives `loadKind` `weightedBodyweight` and `last` 10, not 92;
  a missing rep target takes the middle of the routine's range; a routine with a treadmill run keeps that exercise as `distance`; the scoring context carries the version new workouts are
  stamped with, not `ScoringVersion.current`; a routine gone from the library is 404.
- [ ] See them fail, implement, run `IronroadServerTests`. Commit.

### Task 4: The workout as it happens, and its XP

**Files:** Create `Sources/IronroadCore/LiveWorkout.swift`, `Sources/IronroadCore/LiveWorkoutScorer.swift`,
`Tests/IronroadCoreTests/LiveWorkoutTests.swift`, `Tests/IronroadCoreTests/LiveWorkoutScorerTests.swift`, `Tests/IronroadServerTests/PreviewMatchesServerTests.swift`.

**Consumes:** Tasks 1 to 3. **Produces:**

```swift
public struct LiveWorkout: Codable, Sendable, Equatable {
    public struct SetRow { id: UUID; target: TrainStartPayload.Target; kind: String; weightKilograms: Double?
        repetitions: Int?; durationSeconds: Double?; distanceMetres: Double?; loggedAt: Date?; gain: Double? }
    public struct Exercise { templateID: String; title: String; loadKind: LiftLoadKind; notes: String?; restSeconds: Int; rows: [SetRow] }
    id: UUID; routineID: String?; title: String; startedAt: Date; exercises: [Exercise]; scoring: XPForecastScoringContextPayload; restEndsAt: Date?
    init(_ start: TrainStartPayload, id: UUID, at: Date)
    var current: (exercise: Int, row: Int)?                  // first row not logged, from the exercise in front
    mutating func log(exercise: Int, row: Int, repetitions: Int, at: Date) throws
    mutating func undo(exercise: Int, row: Int)              // only that exercise's last logged row
    mutating func setKind(_:exercise:row:), setWeight(_:exercise:row:), addSet(exercise:), removeSet(exercise:row:)
    func submission(finishedAt: Date, keepBoth: Bool) -> LoggedWorkoutSubmission?   // nil when nothing is logged
}
public struct LiveWorkoutScorer: Sendable {
    init(_ scoring: XPForecastScoringContextPayload)
    func total(_ workout: LiveWorkout) throws -> Double      // logged rows only
    /// What logging this row with 1, 2, … `through` reps adds to the total.
    func gains(_ workout: LiveWorkout, exercise: Int, row: Int, through: Int) throws -> [Double]
}
```

- A gain is the change in the total, so the figures that rise always add up to it. Editing or undoing a row works out every gain again.
- The strip runs to 30 reps, and to 100 when the exercise carries no weight. *Claude's addition:* otherwise forty press-ups could not be logged.
- A weight carries down to the exercise's later rows that are not logged and held the same weight.
- `endedAt` is when Finish was pressed, or 30 minutes after the last set if that is earlier.
- Only logged rows are sent. Rest starts from the row's `restSeconds`, or 120.

- [ ] Failing `LiveWorkoutTests`: log, undo and log again leaves one row; a warm-up takes no set number; finish at 23:40 after a last set at 19:02 ends at 19:32;
  nothing logged gives nil; the value survives encoding and decoding with `restEndsAt`.
- [ ] Failing `LiveWorkoutScorerTests`: for an exercise with a stored best, `gains` never falls as reps rise from 1 to 30 (without one, a new best lowers the effort of the sets before it, so it may); the sum of the gains equals `total` to 0.001; a fourth warm-up adds 0;
  changing a set to failure raises it by the rule's 15%; a set with no weight in a weighted exercise adds 0.
- [ ] Failing `PreviewMatchesServerTests`: `total` equals the XP the server stores, to 0.01, for a bench day at rest, a routine with the same exercise twice, weighted pull-ups,
  assisted dips, a plank, an exercise never done before, worn gear, and Energy at three quarters.
- [ ] See them fail, implement, run them. `gains(through: 30)` for a 30-set workout must take under 8 ms in a release build. Commit.

### Task 5: Nothing is ever lost

**Files:** Create `Apps/iOS/Train/LiveWorkoutFiles.swift`, `Apps/iOS/Train/LiveWorkoutStore.swift`, `AppsTests/iOS/LiveWorkoutStoreTests.swift`.

**Produces:**

```swift
@MainActor @Observable final class LiveWorkoutStore {
    private(set) var workout: LiveWorkout?; private(set) var totalXP: Double; private(set) var gains: [Double]
    private(set) var unsent: [LoggedWorkoutSubmission]
    enum Saved: Equatable { case scored(resultID: String?), pending, waitingForSignal, alreadyInLog(title: String, startedAt: Date), failed(String) }
    func start(_ payload: TrainStartPayload); func log(repetitions: Int); func undo(); func discard()
    func save(keepBoth: Bool) async -> Saved
    func sendUnsent() async
}
```

- One folder per account under Application Support/Ironroad, one file for the workout in progress and one for each unsent one: written whole, protected until first unlock, left out of backup. Follow `CardioAwardPersistence`.
- The file is written after every change, before the screen moves on. Clocks come from stored times, never a counter.
- **Save** writes the exact bytes to send, then removes the workout in progress, then sends. A retry sends those bytes. 200 removes them. 400 and 409 conflict set them aside and say so. Anything else keeps them.
- Unsent ones go again when the app opens and on each 15-second refresh.
- Signing out or switching player never deletes them; they wait under their own account.

- [ ] Failing tests: a new store over the same folder has the same rows, total and rest; a lost answer then a retry sends identical bytes; closed between writing and removing leaves one workout, not two;
  a damaged file is set aside and does not stop the app; 503 keeps, 400 sets aside; `alreadyInLog` returns the workout to the screen; another account does not see it; discard removes the file.
- [ ] See them fail, implement, run `python3 scripts/app_check.py`. Commit.

### Task 6: TRAIN in the middle, and a workout that shrinks

**Files:** Modify `Sources/IronroadCore/DisplayCopyPolicy.swift`, `Apps/Shared/Orchestration/ShellDestination.swift`, `ShellLayout.swift`, `Apps/iOS/PhoneRootScreen.swift`, `Apps/iOS/WorldMap/PhoneShellTabs.swift`.
Create `Apps/Shared/Orchestration/WorkoutLogCopy.swift`, `Apps/iOS/Train/TrainFeature.swift`, `TrainScreen.swift`, `LiveWorkoutBar.swift`, and `NavTrain` in the asset catalogue from `design/concepts/train/art/nav-train.png`.
Tests: `DisplayCopyPolicyTests`, `ShellDestinationTests`, `ShellOverlayPresentationTests`, `ShellLayoutTests`, `AppsTests/iOS/TrainScreenTests.swift`.

- **Copy rule.** A fourth tier, `workoutLog`, for screens that record what the player is doing. It allows exercises, loads, counts, and the words workout, set, train and routine. It still bans frequency and programme words: daily, weekly, every day, times a week, rest day, programme.
- **Destination.** `case train`, declared last so that the stone textures of the others do not change. Bottom row: Map, Home, Train, Log, Settings. Left out of `watchDestinations`, `railGroups` and a fight. Its title registers under `workoutLog`.
- **Page.** The suggested routine with START, "Last time 11,571 XP", up to two levels in reach, then the other routines. The Run, Stretch and record tiles arrive with their own parts; no empty tiles until then.
- **Workout.** Drawn over the root, above the tabs, never as a sheet: a sheet cannot shrink and would fight the result screen. The chevron shrinks it to the bar above the tabs, which shows the exercise, the set and the clock, on every page. Pages make room for the bar.
- **Switch.** `TrainFeature`, like `XPForecastFeature` but off unless `--ironroad-train` or its default is set. Task 9 turns it on. The tab also needs `available` from Task 3, remembered per account.

- [ ] Failing tests: TRAIN is third of five; the Watch's and the iPad's lists are as before; other seeds are unchanged; with the switch off every layout is as today; the bar takes its height from the page and not from the tabs; "Train daily" fails the new tier and "Save workout" passes.
- [ ] See them fail, implement, run the package and app tests. Commit.

### Task 7: The set table and the rep strip

**Files:** Create `Apps/iOS/Train/LiveWorkoutScreen.swift`, `LiveSetTable.swift`, `RepStrip.swift`, `SetKindSheet.swift`, `WeightSheet.swift`, `SessionRoad.swift`, `Apps/iOS/Train/LiveWorkoutProof.swift` (debug only), `AppsTests/iOS/LiveWorkoutPresentationTests.swift`, `Tests/iOSUITests/IronroadTrainTests.swift`.

Match board `Main` and `01-lifting.png`: exercise picture and short name, the table (set, last, kg, reps, XP), the current set in its framed panel, the session road.

- The strip opens centred on the target reps, snaps to a whole rep, fades at the cut edges and not at an end, keeps its place when the weight changes. A tap logs; a swipe never does.
- A tap flashes the row, "+1,747" rises to the total, and only then the total counts up: about a second.
- The block at the start of a row opens the four types and Remove set. Tapping the last finished row undoes it. "Last" turns into "+1 rep" or "+2.5 kg" in green when beaten.
- Weight is a plain sheet here: type it, or step by 2.5 kg. The drawn bar is part 2. Timed and distance rows take a typed figure and show their XP after Save.
- The road marks last time's XP and the levels the preview passes; a level is ringed, not announced.
- The screen stays awake while the workout fills it. *Claude's addition.*
- No rosettes and no record pop-up yet.

- [ ] Failing presentation tests: "+1 rep" for 80 × 9 after 80 × 8; "+2.5 kg" for 82.5 × 8; blank for fewer; W, F, D and numbers for warm-up, 1, 2, failure, 3, drop set; the longest name in `qa/fixtures/exercise-templates.json` wraps to two lines and is whole.
- [ ] Screen test: open TRAIN, start, log three sets by tapping reps, undo one, change a type, shrink, visit Log, return; the table is right.
- [ ] Implement. Capture the proof screen and compare it side by side with the board; fix what differs. Commit.

### Task 8: The rest clock

**Files:** Create `Apps/iOS/Train/RestClockBar.swift`; extend `LiveWorkoutStore`, `LiveWorkoutStoreTests`.

Along the foot, over the table: the time left, −15 and +15. It starts by itself when a set is logged, never after the last set, and replaces a rest still running. Release 2 puts the road above it.

- [ ] Failing tests: logging at 18:00:00 with 90 seconds ends at 18:01:30; −15 twice from 20 seconds left ends it; closed for a minute and reopened shows the right time left; the last set starts none; undo stops its rest.
- [ ] See them fail, implement, run. Commit.

### Task 9: Save, discard, and the result

**Files:** Create `Apps/iOS/Train/FinishWorkoutScreen.swift`. Modify `PhoneOutcomeInbox.swift`, `PhoneRootScreen.swift`, `ActivityReceipts.swift`, `PhoneAdventureLogScreen.swift`, `PhoneHomeScreen.swift`, `TrainFeature.swift`, `Apps/Shared/releases.json`. Tests: `PhoneOutcomeInboxTests`, `AppsTests/iOS/FinishWorkoutTests.swift`, `IronroadTrainTests`.

**Produces:** `PhoneOutcomeInbox.openResult(id: String) async -> Bool`, which fetches, accepts and opens one result; `ActivityReceipts.badge(entryID: String) -> LogBadge` (`ironroad`, `hevy`, `health`).

- Finish shows the time, the sets, "XP waiting" and the bars as they stand, with Save workout, Keep going and Discard. Discard asks once and says what goes. With nothing logged, only Keep going and Discard.
- After Save, refresh Energy at once, because the result waits for it, then open the result by its ID. If it has not come in 20 seconds, say "Saved. Your XP is on its way." and let the ordinary refresh open it.
- With no signal: "Saved on this iPhone. It goes when there is signal." The Log shows it at the top until then.
- `already_in_log`: "This looks like one already in your Log.", with that one's time beneath, and two buttons: Keep the one in the Log, and Save both.
- Each Log row carries its badge.

- [ ] Failing tests: `openResult` opens once although the refresh finds the same result; each `Saved` case gives its own sentence; the badge for `ironroad-…`, a Hevy ID and a Health ID.
- [ ] Screen test against the practice server: a whole workout from START to the result, then find it in the Log; the same with the server stopped, then started.
- [ ] Turn `TrainFeature` on. Add the release note: "Log your lifts in Ironroad: start a routine from the new Train tab." Commit.
- [ ] Whole of `./scripts/test.sh`, `make app-check-full`, `python3 tools/art/validate_art.py`. Then a rehearsal on a copy of the live data that saves one workout there and compares its XP with the preview.
- [ ] Review the branch once, merge, release by the runbook's "A release in 20 minutes". Then do one real workout on the live app, end to end.

---

### Task 10 (release 2): The road at rest

**Files:** Create `Apps/iOS/Train/RestRoadScreen.swift`, `Sources/IronroadCore/RestScene.swift`, `Sources/IronroadCore/RestLine.swift`, their tests, and the art sets from `design/concepts/train/art/rest-phone*.png`. Modify `content/ironroad-content.sqlite` through its own tool, `ExerciseAttributionTable.swift`, `TrainPayloads.swift`.

**Produces:** `RestScene.kit(templateID:title:loadKind:) -> Kit` (`barbell`, `dumbbells`, `clear`, `stretching`); `RestLine.choose(note:exercise:muscle:shown:) -> RestLine?`.

- Opens about two seconds after a set, never over an open sheet, never after the last set. The chevron goes back to the table with the clock; tapping the clock returns. Whichever was left open is what the next rest shows. The next set's panel does not move.
- Nine light steps from night to day, faded across the rest. Heart rate only with a live source; there is none in this release, so it is absent.
- Kit: the word in the title, else a new `kit` mark in the exercise table for the barbell and dumbbell lifts that do not say so. List them with a query over the 437 rows; do not trust the spec's "about 20".
- The strip: the player's own note, then a fact for the main muscle. Forty facts, about three for each muscle group, each with a source checked by reading it and stored beside it. One without a source is not used. Sentences from the player's history come in part 2, with the records they need.
- [ ] Failing tests: Front Squat gives a barbell; "Triceps Pushdown" a clear road; a run stretches; a note comes before a fact; no line twice in one workout; nothing left gives nil; every fact has a source and fits two lines at 402 points.
- [ ] See them fail, implement, compare with board `RestRoad` at the start, middle and end. Update `docs/art` records for the new art. Release.

### Task 11 (release 3): The finish

**Files:** Create `Apps/iOS/Train/WorkoutPour.swift`, `Sources/IronroadCore/WorkoutPourPlan.swift`, their tests. Modify `FinishWorkoutScreen.swift`, `PhoneRootScreen.swift`.

**Produces:** `WorkoutPourPlan(outcome: WorkoutOutcomePayload)`: the ordered steps to play, one skill at a time, largest first, with each level inside its skill's step, then new bests, Kinetics and the chest.

- Plays only the server's result, on the finish screen that is already up. About eight seconds; a tap goes to the end. The parchment is the existing `LevelUpParchment`. The chest button opens the existing chest.
- Once, whichever way the result arrived. Workouts from Hevy and Health keep today's result screen.
- [ ] Failing tests: three skills with one level give the steps in order; a jump of two levels gives two banners; no level gives none; a skill at 99 fills no bar; the last frame equals the server's totals; it never plays twice for one result.
- [ ] See them fail, implement, compare with board `Finish`. Release.

## What comes after, in order

Each gets its own plan when it is next, from the spec, with what was learned before it.

| Part | What it adds | Has to be settled first |
|---|---|---|
| 2. Records and choice | Rosettes and the record pop-up, heaviest weight, most reps and set volume (only the one-rep max exists today), history lines and rare Easter eggs, swap, the drawn bar, "Every workout counts" | A route that lists exercises; it exists only as a test file |
| 3. Your own routines | Make and edit a routine in Ironroad | Drawn on 27 December 2026 (spec, "Making a routine"). Settle first: where routines and own exercises are stored, how an own exercise is scored, and how a Hevy routine's own version is matched to it. Routines come only from Hevy today, so Hevy cannot be left behind until this is done |
| 4. Locked iPhone | The Lock Screen panel with rest and Log set | The first Live Activity in the app; HANDOVER says lifting has none, and changes with it |
| 5. The Watch | Routines, sets, rest, save | A place for TRAIN among nine full cells; heart rate and its permission wording; a real Watch with the iPhone off |
| 6. Running | iPhone and Watch: the road, the ghost, splits, zones, pausing, the finish | Runs saved to Health must not also be sent as outings |
| 7. The map | The inked map, arranged round a real route | To prove: scenery round any route |
| 8. Rowing and cycling | The river, the road, and connecting to gym machines over Bluetooth. **Acceptance criterion (Ollie): it connects to a real Concept2 rower, a treadmill and a bike, and the race follows the machine's own distance** (spec, "Acceptance criterion"). Not done without it | Which machines Ollie's gym has; draw the "tap your machine" screen; try the connection on a real PM5 first, before any scene is built |
| 9. Timed holds and stretches | The ring | Nothing |
| 10. iPad | Lifting, then runs, on the big screen | A tenth tab: its keyboard shortcut would crash as written |

A friend without Hevy can log once part 3 and `pl-hevy-per-user` are both done.
