# Train 08: Lift from the Watch

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement
> this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a whole lifting workout on the Watch, from the routine list to the loot box, with the iPhone at home.

**After it, a player can** pick a routine, set weight and reps with the crown, feel the end of rest and a record, swap or add an
exercise, save, and open the box.

**Architecture:** the Watch uses slice 1's `LiveWorkout`, `LiveWorkoutStore`, `LiveWorkoutFiles` and scorer unchanged; only the
screens, Apple's session and the sender are its own. The sender goes through `WatchActions`, so it keeps today's key and today's
honest messages. The workout sits above the Watch's navigation stack in the view tree, owned by its own object, so nothing that
arrives can remove it. Apple's session only keeps the app awake and reads the heart; losing it loses neither a set nor the save.

**Spec and programme links:** [programme](2026-12-27-train-0-programme.md), row 8 (it wins);
[design](../specs/2026-12-27-train-in-ironroad-design.md), "Watch" and "Rest never strands you"; [slice
1](2026-12-27-train-01-log-a-lift.md) for every rule not repeated here. Boards: the Watch ones in `design/contract/train/boards/`,
first drawn in `design/concepts/train/04-watch-workout.png` and `04b-watch-finish-and-run.png` (1 to 5).

**Roadmap nodes,** one for each pull request, because `claim.py` will not claim a node again once it is merged. Each depends on the
one before; `releaseExemption` worded as on `sh-watch-first`.

| Pull request | Node | Tasks |
|---|---|---|
| 1. The route and the sender | `in-train-watch-save` (`ingest`, S; depends on `sh-train-any-exercise` and `sh-watch-first`) | 1 to 3 |
| 2. Apple's session, its wording, the trial record | `sh-train-watch-session` (`shell`, M) | 4, 5, 5a |
| 3. The workout | `sh-train-watch-lifting` (`shell`, L) | 6 to 10 |
| 4. The launcher and the release | `sh-train-watch` (`shell`, L) | 11, 12 |

The first three are released `dark`, switched off by "`watch` is not in `IRONROAD_TRAIN_PARTS`". **Slice 9's server may be built beside
this slice, once pull request 1 has merged.** After that nothing here changes `LiveWorkoutStore.swift` or `WebhookRouter.swift`.

## Constraints
- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and timings
  from `source/`. Where this plan and a board differ, the board wins. A fresh agent who built none of it compares each screen; the
  builder never records a verdict.
- **A lift is never forgotten.** No switch, sign-out, account change or refusal deletes one: only 200, "KEEP ONE",
  or the player's own Remove or Discard. This is on purpose unlike `WatchOutingStore`, whose `settle()` deletes when changes are
  off.
- **On disk before anything else:** the draft, then the drums move. At Save the unsent file, then the server, then Health.
- `POST /train/workouts` opens to a Watch key as `.replay`: 10 a minute and 60 a day, shared with outings.
- A heart reading older than **10 seconds** is not shown, as in slice 6. The tap for rest comes within **5 seconds** of the end or
  not at all. One end of rest gives one tap: never the tap and an alert both.
- The weight drum turns in steps of **2.5 kg**, or **2 kg** for a dumbbell (mark `DB`), slice 1's rule, from 0 to 1,000. The reps
  drum runs **1 to 30**, or 1 to 100 with no weight.
- The boards are at 46 mm. Screens take a measured width and must hold at 40 mm (162 points wide).
- `.heartRate` is written in one Watch file only. Everywhere else the word is `beats`.
- Every new word goes in slice 1's `WorkoutLogCopy`, so `DisplayCopyRegistryTests` reads it.
- Commands. `N` is the pull request's node, `S` is `/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/$N`. A filter that
  matches nothing also passes, so read the count.
```
PT <Suite> = ./tools/scripts/test.sh --scratch-path "$S/spm" --cache-path "$S/cache" --filter <Suite>
WT <Suite> = xcodebuild test -project Ironroad.xcodeproj -scheme IronroadWatch -destination "platform=watchOS Simulator,name=$N Watch" \
  -derivedDataPath "$HOME/Library/Caches/ironroad-$N" -resultBundlePath "$S/<Suite>-$(date +%H%M%S).xcresult" \
  -only-testing:IronroadWatchTests/<Suite>
```

## Pictures to draw first
Drawn on the canvas first, so that they join the contract under slice 8 (source, picture, what must be there), and gathered on one
sheet, `design/concepts/train/12-watch-lifting-states.png`, at 46 mm unless said. Sent to Ollie as they are made; the work goes on.
- **Launcher:** all ten cells, as Task 11 places them, and TRAIN with a running clock.
- **Routines:** loading; empty; refresh arrows turning; refresh failed with the last list kept; no key yet. **Routine page**
  before START.
- **Set:** body weight (reps drum alone); a hold getting ready, held and held longer; a distance with START NOW, and its clock running
  with DONE; the page of set types with Remove set; a logged set with Undo; "First time", then its sum; "XP waiting"; the last set
  done.
- **Rest:** no heart rate; "Ready"; the wrist down. **Heart rate refused**, one line, shown once. **Actions:** the add and swap
  list.
- **Finish:** the two choices when the lift is already in the Log; saved with no signal; History with a kept row, a row set aside and
  the three source badges.
- **40 mm:** a set with the longest name, rest, and the finish.

## Review focus
1. The app is killed between the draft being written and the drums moving: the set is there once, not twice or never. Task 7.
2. Save with no signal, then "Watch can make changes" is turned off, or the account changes. Task 3.
3. A tapped notice, a complication, a nudge, a found item or a new server address arrives mid-set. Task 9.
4. Rest ends while another app is in front, or the wrist comes up two minutes late. Task 8.
5. Another workout app starts and Apple ends our session: logging goes on, the old heart rate goes. Task 4.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **Watch screens this slice builds:** `WatchActions`, `WatchDiscard`, `WatchHome`, `WatchHomeDown`, `WatchLong`, `WatchMedal`,
  `WatchOverview`, `WatchRest`, `WatchRoutines`, `WatchRoutinesNew`, `WatchRoutinesTurn`, `WatchSave`, `WatchSaved`, `WatchSet`,
  `WatchStrike`.
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 8. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files
Each task names its own. New ones are in `game/sources/IronroadCore/Train/` (rules with no screen), `app/sources/Shared/Train/` (how the store
sends) and `app/sources/watchOS/Train/`, with tests of the same names in `game/tests/IronroadCoreTests/` and `app/tests/watchOS/`, and
`app/tests/watchOSUITests/WatchTrainUITests.swift`. Changed outside `app/sources/watchOS/`: `HoneycombMould.swift`, `LiveWorkoutStore.swift`,
`LocalRestAlert.swift` (moves), `WorkoutLogCopy.swift`, `WatchGrant.swift`, `WebhookRouter.swift` (one argument),
`ConnectionSettings.swift`, slice 6's `TrialRecordFile.swift` and its Settings row, `check_train.py`, `practice_world.py`,
`QAServerConfiguration.swift`, `fly.toml`, `project.yml` and the generated project, the two release scripts, both privacy documents,
decision 25, `releases.json`.

## Tasks
### Task 1: Read this plan again against the code of that day
- [ ] Claim `in-train-watch-save`, open the draft pull request, and correct this plan in its first commit. Check each:
  - Slice 0's `ServerRefusal` in `WatchActions.send`. Slice 1's `LiveWorkoutStore.Services` and its `send`, `UnsentWorkout`,
    `Saved`, `LoggedWorkoutRefusal`, `RestAlerting`, `LocalRestAlert`, `TrainParts`, the scorer's `sums`; `.tab(.train)` in the
    Watch's two switches. Slice 2's `WorkoutPourPlan`. Slice 3's `RestRoad`, `HoldClock` and `moveRest`. Slice 4's
    `rosetteRepetitions` and `announcement`. Slice 5's `swap`, `add` and `TrainExerciseOrder`. Slice 1's `distanceClock`,
    `startClock(at:)` and `logDistance(_:at:)`. Whether `RestRoad.phase` and `.light` also take the two dates; if not, add that form.
  - Every file in `app/sources/Shared/Train/` compiles for the Watch. One that names `UIKit`, `ActivityKit` or `app/sources/iOS` is split in a
    commit of its own, in pull request 1. So is the move of `LocalRestAlert.swift` from `app/sources/iOS/Train/`, where slice 11a's
    `RestEndAnnouncer` goes on using it.
  - Slice 6 comes before this one in the programme's order. Its Task 6 lays `HeartRateSource`, `HeartRateReading`, `SavedWorkout` and
    `WorkoutRecorderSave`. If they are not in the code, Task 4 adds those four word for word, in the files that plan names, leaves
    out the trial record lines, and Task 5a waits for slice 12, which needs slice 6. Its `WorkoutRecorder` starts with an
    `ActivityType`, which has no case for strength, so a lift does not use it.
  - `openToAWatch` in `WatchKeyRouteTests` is still 15 routes.
  - `HoneycombMouldTests` still finds 9 cells and 16 shared edges before Task 11.
- [ ] `./tools/scripts/test.sh` passes on the untouched branch. Draw the sheet, run `python3 tools/art/validate_art.py`, send it to
  Ollie, go on. Commit.

### Task 2: The save route opens to a Watch
**Files:** `WebhookRouter.swift`, the two route tests. **Produces:** `POST /train/workouts` with `watch: .replay` in place of
`nil`.
- [ ] Failing tests. `WatchKeyRouteTests`: the route joins `openToAWatch`, both titles that say fifteen say sixteen, `opened.count
  == 16`, its test server has `lift` on, and `{}` with a Watch key answers 400. `PlayerRouteAccessTests`: `watchCosts` holds it as
  `.replay`. The route asks whether `lift` is on and never whether `watch` is: a Watch key's lift with `IRONROAD_TRAIN_PARTS=lift`
  is 200.
- [ ] PT `WatchKeyRouteTests`. Expect 15 against 16. Implement, run both suites, commit.

No new rule in `WatchBounds`: slice 1's own check already refuses a workout over 30 days old or longer than 24 hours.

### Task 3: Sending with the Watch's key
**Files:** `LoggedWorkoutSending.swift`, `LiveWorkoutStore.swift`, `WatchTrainSender.swift`, `WatchTrainSenderTests.swift`.
**Produces:**
```swift
@MainActor protocol LoggedWorkoutSending { func send(_ body: Data) async -> LoggedWorkoutAnswer }
enum LoggedWorkoutAnswer: Equatable, Sendable {
    case received(LoggedWorkoutReceipt), refused(LoggedWorkoutRefusal), later(LoggedWorkoutWait) }
enum LoggedWorkoutWait: Equatable, Sendable { case signal, minute, tomorrow, key, changesOff, server }
struct WatchTrainSender: LoggedWorkoutSending { let actions: WatchActions }
// LiveWorkoutStore.Services: `sender` takes the place of slice 1's `send` closure. An initialiser still takes the closure and wraps it
```
| Answer | Next try with the same bytes |
|---|---|
| 200 | none: the file goes |
| 409 `already_in_log`; 400, 413, `logged_workout_conflict` | slice 1's question; set aside with its reason |
| any 403 (`key_not_allowed`, `logging_unavailable`) | next day |
| 429 | 60 seconds |
| 401, no key, or changes off | when a key arrives or changes come on; the row says which |
| 503, no signal, `.unanswered` | 1, 2, 4, 8, then every 15 minutes, and at each opening |
| `.superseded` (the account or address changed under it) | nothing is written; its owner's next opening |

Sending runs in a `Task` of its own, not one that `WatchWorkoutHub.setActive(false)` cancels.
- [ ] Failing tests, each on a new store over a folder: the table, row by row; a second try has identical bytes; changes off,
  signing out and another account each leave the file, and its owner's return sends it; `WatchOutingFiles.clear` and
  `removeAccounts(except:)` do not touch it; two sends at once make one request. Slice 1's own store tests pass unchanged.
- [ ] WT `WatchTrainSenderTests`, expecting "cannot find type". Implement, run, commit. Merge pull request 1, release its node `dark`.

### Task 4: Apple's session
**Files:** `WatchWorkoutSession.swift`, `IronroadWatchAppDelegate.swift`, `HeartRateQueryScanTests.swift`,
`WatchWorkoutSessionTests.swift`. **Consumes:** slice 6's four types. **Produces:**
```swift
enum WatchWorkoutKind: Codable, Equatable, Sendable { case lift, run(indoor: Bool), walk(indoor: Bool) }     // 13 uses the last two; 12 adds row and ride
enum WatchSessionState: Equatable, Sendable { case idle, running, paused, refused, takenByAnotherApp, failed }
@MainActor protocol WatchWorkoutKeeping: HeartRateSource {          // one Apple session for the whole Watch app
    var state: WatchSessionState { get }
    func start(_ kind: WatchWorkoutKind, workoutID: String, at: Date) async    // never throws: sets state
    func pause(at: Date); func resume(at: Date)
    func finish(at end: Date) async -> WorkoutRecorderSave         // .saved, .refused, or .noAnswer after 10 s
    func discard() async; func recover(workoutID: String) async -> Bool }
final class WatchWorkoutSession: NSObject, WatchWorkoutKeeping {}  // the only Watch file with .heartRate
final class ScriptedWatchSession: WatchWorkoutKeeping {}           // debug builds and tests
```
`.traditionalStrengthTraining`, `.indoor`. Share `[workoutType]`; read `[heartRate, activeEnergyBurned]`; the workout ID is
`HKMetadataKeyExternalUUID`. Asked at the first START, after the draft is on disk. Ollie said yes to saving workouts to Apple
Health. `HealthWorkoutMapping` has no kind for strength, so the saved copy cannot pay.
- [ ] Failing tests with the scripted session: a reading taken at 18:00:00 shows at 18:00:10 and not at 18:00:11;
  `takenByAnotherApp` ends the readings and leaves three logged sets; `refused` still logs and saves; a `finish` that never
  answers is `.noAnswer` after 10 s and the lift is already sent; `recover` with a draft on disk resumes, and with none discards.
  `HeartRateQueryScanTests` adds this one file to its list.
- [ ] WT `WatchWorkoutSessionTests`. Implement; add `handleActiveWorkoutRecovery()` to the delegate; write state changes to the
  trial record. Run, commit.

### Task 5: What Apple and the player are told
**Files:** `project.yml`, the two release scripts and their tests, both privacy documents, `WatchGrant.swift`.
- Watch only: `WKBackgroundModes: [workout-processing]`. On an iPhone bundle Apple refuses it (error 90112).
- Reads: "Ironroad shows your heart rate during a workout and reads the outings you record, to work out XP. Your server gets a
  summary, never your heart rate." Writes: "Ironroad saves the workouts you record here to Apple Health, so they count towards
  your rings."
- `WatchChangesCopy.on`: "Save workouts, open loot, rub lamps and change gear without this iPhone." `WatchOutingCopy.footLine` is
  still true.
- [ ] Failing script tests: a Watch bundle without `workout-processing` is refused with "Watch workouts are not switched on in the
  app", and an iPhone bundle with it is refused. `python3 tools/scripts/tests/test_prepare_testflight.py`. Implement, make a new
  baseline for `verify-push-build-metadata.py`, run `tools/scripts/regenerate-project.sh`.
- [ ] Privacy policy lines 49 and 50 and audit lines 22 and 100 say what is now true. Run `DisplayCopyRegistryTests` and
  `PrivacyManifestScanTests`.
- [ ] Make one signed archive by the release script's route and pass its audit now, not on release day. Commit.

### Task 5a: The trial record leaves the Watch

**Built on 28 December 2026 by itself, as `sh-train-watch-record`,** after running from the Watch (slice 13) was joined. Read against that day's code:

- **The Watch already keeps a record, of runs and walks.** It runs the iPhone's `LiveRun` and `RunSender`, so it writes the same lines to its own
  `TrialRecordFile`: the header (build, "Watch7,5", system, kind); START, each pause, Finish and what followed it; the distance looking, good, lost or
  given up; every silence of more than 15 seconds in the distance or the heart rate, and how old the last distance was at Finish; the session
  refused, lost or taken by another app; the app away and back, which on a wrist is each time the arm goes down; and what each step of saving answered.
- **A lift** wrote nothing on any device. Since the same evening it does (`sh-train-lift-record`): see "A lift's record" below.
- **No heart rate, place, distance or name can be in it:** `TrialEvent` has no case for one, and the header has the model and not the Watch's own name.

**Files:** `TrialRecord.swift`, `TrialRecordFile.swift`, `ConnectionSettings.swift` (the one `WCSessionDelegate`), `WatchTrialRecordSending.swift`,
`WatchRun.swift`, `RunRecording.swift` (the "Send trial record" row), `WatchTrialRecordSendingTests.swift`, `app/tests/iOS/TrialRecordFromWatchTests.swift`.
**Produces:**
```swift
// Watch.  WatchTrialRecordSending(_ record: TrialRecordFile, post: (URL) -> Bool); func send()      // only what is new
//         ConnectionSettings.sendTrialRecord(_ copy: URL) -> Bool                                   // WCSession.transferFile, one waiting at a time
// iPhone. TrialRecordFile.keep(fromTheWatch: URL); TrialRecordFile.toShare(own: URL?) -> [URL]
// Both.   TrialRecord.add(_ event: TrialEvent, at: Date, of start: Date)                            // under its own workout
```
- Sent when a run is saved or thrown away, when one that waited has been sent, and when the app opens, if it has changed since it was last sent.
  **Never during a run,** when it grows with each look at the wrist. A copy goes, because the file grows with the next run. A transfer still waiting is cancelled
  first. The iPhone need not be in reach: the system delivers it later. One that fails goes again the next time.
- The copy sent last stays on the Watch, and is how it knows that nothing is new.
- The iPhone keeps it beside its own as "Ironroad trial record from the Watch.txt", replaced whole, and refuses anything that does not begin with a header or is
  over 256 KB. It leaves the iPhone only by "Send trial record", which shares both files; both are left out of backups. An iPad has no Watch and shares its own.
- **A late "save" line goes under its own run.** A run sent after the next had begun was written down under the newer one.
- [x] Written, with the tests named above, `WatchRunTests.trialRecord`, `TrialRecordTests.late` and two runs in `LiveRunTests.anUnsentRunHoldsNothingUp`.
- [ ] Run once in the sweep. The transfer itself needs a real Watch and iPhone: it is on the gym page.

**A lift's record** (`sh-train-lift-record`, on iPhone, iPad and Watch):

- `TrialEvent.made(from:_:_:at:)` compares the workout before and after each change and says what was done: a set logged and from where (app, Lock Screen or Watch),
  a set taken back, a rest or a hold begun and ended. `LiveWorkoutStore.change` is the one place it is asked, so no screen can forget it.
- The store adds START, Finish, Keep going, Discard, a workout taken up again, and a Lock Screen press that did nothing and why. `WorkoutOutbox` adds what saving answered:
  "save submission asked" is "already in your Log".
- The end of rest: `rest over panel 1` or `rest over tap 0`, with the seconds it was late. `rest leftToNotice` is when the app gave it to the system, which never tells
  when it has said it. `rest leftToWatch` is when a Watch that helps is to tap: it writes its own tap under "helping", in its own record.
- **A line has the time that the thing happened,** so a hold noticed late, or a rest that had run out, stands under a later line with an earlier time.
- One record on each device for lifts and runs (`TrialRecordFile.shared`). The Watch sends it when a lift is saved or thrown away, and not while one is in hand.
- No weight, repetition, exercise or routine can be in it. "Send trial record" is in Settings while lifting or running is on.
- [x] Written, with `TrialRecordLiftTests`, `LiftTrialRecordTests` (iPhone), `WatchTrainTests.trialRecord` and the new words in `TrialReplayTests`.
- [ ] Run once in the sweep.

### Task 6: The routine list
**Files:** `RoutineListChange.swift`, `WatchTrainList.swift`, `WatchRoutineListScreen.swift`, `WatchRoutineScreen.swift`,
`WatchTrainProof.swift` (debug only), tests.
**Consumes:** the store's `home`, `refreshHome()`, `start(routineID:)`; `POST /forecast/routines/refresh?timeZone=` (open to a
Watch as `.hevy`, 2 a minute and 30 a day; nothing on the Watch calls it yet). **Produces:**
```swift
public enum RoutineListChange { public static func new(before: [String]?, now: [String]) -> Set<String> }
@MainActor @Observable final class WatchTrainList {
    enum Refresh: Equatable { case still, turning, failed(String) }
    private(set) var newIDs: Set<String>; private(set) var refresh: Refresh
    func opened() async; func refreshFromHevy() async }
```
Opening reads `/train`, then the START figures of the first five routines, so a basement has them. Refresh posts, then reads
`/train` again, even when the post was refused.

`WatchTrainProof` makes the Watch app accept slice 1's `--ironroad-train-state <name>`: it opens its own real screen with that board's
figures. Every later Watch screen adds its names there; slices 12 and 13 extend it.
- [ ] Failing tests: `new(before: nil, now: ["a"])` is empty; `["a"]` to `["b","a"]` is `["b"]`; a failed read keeps the list and
  says why; 429 says "Try again in a minute"; with no key the list still reads and the button says why it cannot ask Hevy; a kept
  routine starts with the network failing; START twice makes one workout.
- [ ] PT `RoutineListChangeTests`, then WT. Implement, mend against its boards, commit.

### Task 7: A set on the crown
**Files:** `CrownDrum.swift`, `WatchOverviewScreen.swift`, `WatchSetScreen.swift`, `WatchSetKindPage.swift`, `WatchTrainActions.swift`,
tests. **Consumes:** slice 1's `log`, `undoLast(in:)`, `setKind`, `removeSet`. **Produces:**
```swift
public struct CrownDrum: Equatable, Sendable {
    public static func weights(from kilograms: Double, step: Double) -> CrownDrum   // slice 1's step: 2 for mark `DB`, else 2.5
    public static func repetitions(from: Int, hasWeight: Bool) -> CrownDrum
    public let value: Double
    public var above: Double? { get }; public var below: Double? { get }     // as board 04 draws it: smaller above, larger below
    public func turned(by notches: Int) -> CrownDrum }                       // a notch upwards adds a step
```
- The overview lists the exercises; a card opens its set, and the crown past the last card reaches the actions. The round back
  button on a set returns to it.
- One page per set in `WatchTrainHost`: pips, name on two lines, drums, back, plain tick, forward. The crown starts on the reps; a
  tap on the other
  drum moves it there. The rosette sits by `LiftRecordRules.rosetteRepetitions`.
- **Set type and Remove set:** a tap on the set's block among the pips opens a small page: Warm-up, Normal, Failure, Drop set, Remove
  set. One tap does it and closes the page.
- **Undo:** going back to the exercise's last logged set shows Undo in place of the tick, and it calls slice 1's `undoLast(in:)`. An
  earlier logged set shows its figures and neither button, because slice 1 undoes only the last one: Undo that first, then the next.
- By `LiftEntryKind`: body weight has the reps drum alone. A hold uses slice 3's `HoldClock`: the tick starts it, it logs itself at
  the target, Stop logs it sooner, and Longer adds 15 s. A distance has two drums, metres and time, and slice 1's rule: START NOW, in
  the tick's place, ends any rest and runs slice 1's clock on the time drum; the button turns to DONE, which logs the time. The crown
  can set either drum, and a time set by hand wins. No GPS and no ghost.
- After the tick, "+1,747 XP" and the muscle pictures for 2 s; `.waiting` shows no figure. A first-time set shows "First time";
  its block's `sums` figure shows once, for 2 s (Ollie, "A"), when the last planned set is logged or another exercise is opened.
- A record (`announcement`) then has its own page for 3 s: `.record` plays once and the light goes round the edge once. Rest opens
  after it. No haptic on the tick. The shown XP is `shownXP`, which falls only after Undo, Remove set or a changed type.
- Actions page: Add exercise, Swap exercise (`TrainExerciseOrder.same`), Finish, Discard. The list is `GET /train/exercises`, kept, by
  the read key. No search.
- [ ] Failing `CrownDrumTests`: 80 by 2.5 has 77.5 above and 82.5 below; 28 by 2 has 26 above and 30 below; 81.25 turned by 1 is
  82.5 and by −1 is 80; 0 has nothing above it
  and 1,000 nothing below; reps stop at 1 and 30, or 100 with no weight. Failing `WatchSetScreenTests`: the lit drum is the reps, and
  the weight after a tap on it; a tick writes the draft before
  the drums move, and a new store opened at that instant has the set once; two ticks 0.3 s apart log one set; Undo on the last logged
  set returns the same row with its figures and lowers the total, and an earlier logged set offers neither button; a set made a
  warm-up shows no rosette, plays no record and is sent as `warmup`; Remove set on a logged set lowers the total; START NOW at
  18:00:00 and DONE at 18:01:32 logs 92 s, once for two presses of DONE, also when the app was closed between them; the longest name
  in `tools/qa/fixtures/exercise-templates.json` is whole at 162 points; an exercise added with no signal takes sets and says "XP waiting";
  a first-time exercise of three planned sets shows no figure after two and one sum after the third; opening another exercise after
  two shows it then, and coming back does not show it again; a hold of 45 s left alone logs 45 s once.
- [ ] PT, WT. Implement, mend against its boards, commit.

### Task 8: Rest ends by itself
**Files:** `RestTap.swift`, `WatchRestScreen.swift`, `IronroadWatchAppDelegate.swift`, `WatchNotificationCoordinator.swift` (haptics),
`WatchArt.xcassets`. **Consumes:** slice 3's `RestRoad.phase(startedAt:endsAt:now:)` and `.light(startedAt:endsAt:now:)`; slice 1's
`RestAlerting`, `LocalRestAlert` and its category `TRAIN_REST_OVER`. **Produces:** `WatchOutcomeHaptic.restOver` (`.start`) and
`.record` (`.success`), and
```swift
public enum RestTap { public static let within: TimeInterval = 5; public static func isDue(at now: Date, endsAt: Date) -> Bool }
```
- The screen is slice 3's road, the time round the edge, heart rate green once back to where the last set began. It has no buttons, so
  the Watch cannot lengthen a rest. Ready for 2 seconds, then the next set. Slice 3's pictures sit in an iPhone catalogue, so the ones
  used go into `WatchArt.xcassets` at Watch size. With the wrist down it draws once a minute, with no seconds.
- **With Apple's session running** the app is awake: it taps at the end whichever app is in front. **Without one** (Health
  refused, or another app took it) and Ironroad not in front, `LocalRestAlert` is set for the end instead, and cancelled on coming
  back. The Watch app's own request for notices (`WatchNotificationCoordinator`) covers it; a lift adds no second one.
- The delegate handles `TRAIN_REST_OVER` before anything else: shown in front it is silent, tapped it brings the workout up. Today
  an unknown category is looked up as a result.
- [ ] Failing `RestTapTests`, rest ending 18:02:00: due at 18:02:00 and 18:02:05; not at 18:01:59 or 18:02:06. Failing
  `WatchRestScreenTests`: one tap for one rest; the next set opens after Ready; a touch opens it now and cancels the tap; after the
  last set the finish opens; session running sets no alert; session lost with 40 s left and the app away sets one, 40 s on, and coming
  back cancels it; the category never opens Results.
- [ ] Run, implement, mend against its board, commit.

### Task 9: Nothing that arrives can remove it
**Files:** `WatchTrainPresentation.swift`, `WatchTrainHost.swift`, `IronroadWatchApp.swift`, `WatchHubOutings.swift`, the
coordinator. **Produces:** `WatchTrainPresentation` with `enum Place { case none, up, aside }`, `up()`, `aside()`; and
`WatchOutingResultPlace.isFree(_ path:, workout: WatchTrainPresentation.Place)`.
- The host is drawn over the `NavigationStack`, but the root's result `.sheet` would still cover it. So during a workout the
  coordinator raises no sheet for a result nobody tapped; it stays unread in Results. Something the player tapped puts the workout
  `aside`, and TRAIN, with its clock, brings it back. A workout in progress stays reachable with `parts[.watch]` off.
- [ ] Failing `WatchTrainArrivalTests`, with a set half entered: an untapped result, a tapped result, a complication link, a
  forecast nudge, a found item, a changed server address. Each leaves the draft's bytes alone; only the tapped ones go aside;
  coming back shows the same drums. `isFree([], workout: .up)` is false, `isFree([], workout: .none)` true.
- [ ] Run, implement, commit.

### Task 10: The finish
**Files:** `WatchTrainFinishScreen.swift`, `WatchKeptLifts.swift`, `WatchWorkoutsRootScreen.swift` (History), `WatchWorkoutHub.swift`,
the coordinator. **Consumes:** the store's `beginFinish`, `keepGoing`, `save`, `answer`; `WorkoutPourPlan`; `hub.results.find(_:)`;
route `.box(dropID:entryID:)`; slice 1's `LogBadge` and `badge`. **Produces:** on `WatchNotificationCoordinator`,
`func claimResult(workoutID: String)`, called before Save sends anything, and `func releaseClaim(workoutID: String)`, when the finish
closes. They mean what slice 2's mean on the iPhone: a claimed result raises no sheet, and a push cannot play it again.
- Finish, "XP waiting, 16 sets", Save workout, Keep going, Discard (asks once, naming sets and XP). Save sends first, then ends
  Apple's session: finished after every answer, or none, but one; discarded after "KEEP ONE", or when the player
  leaves that question unanswered, because Health may already hold that one. The bars fill in the plan's order, one skill at a time,
  one banner for two levels. Done opens an unopened box, else the launcher.
- No signal: "Saved on this Watch. Sends when there is signal" History shows kept lifts first, with the reason and the
  question. Every row in History wears slice 1's source badge at Watch size, Ironroad, Apple Health or Hevy; a kept lift wears
  Ironroad's, and a badge the Watch does not know draws nothing.
- [ ] Failing tests: no result after 20 s shows "XP on its way" and "Saved" and Done works; the one that comes later opens
  nothing by itself; a result played here is marked seen and never played again by a push; "KEEP ONE" sends
  nothing and discards the session once; "Keep both" sends once and finishes it once; Keep going returns to the same set and rest;
  a kept row and an `ironroad` row wear the same badge, and `"lantern"` none.
- [ ] Run, implement, mend against its boards, commit. Merge pull request 3 with `watch` off, release its node `dark`.

### Task 11: The tenth hexagon
**Files:** `HoneycombMould.swift`, `HoneycombMouldTests.swift`, `WatchWorkoutDashboard.swift`, `WatchTrainLauncherTests.swift`,
`HANDOVER.md` (1803), `design/concepts/watch-first/README.md` (16). **Produces:**
`WatchHoneycombMetrics.Position.secondaryBottomLeading`, at x = −(tileWidth + gap) and y = √3 × (tileWidth + gap);
`WatchWorkoutDashboardDestination.layout(train: Bool) -> [(Self, WatchLauncherGeometry.Position)]`, using slice 1's
`.tab(.train)`.
- Ollie: "just add one more hexagon to the list, right? Put TRAIN in the centre." Nothing gives way. TRAIN takes the centre, HOME
  the lower left, EQUIPMENT the new cell below HOME and beside ENERGY. Every other cell stays, at the same size and in the same
  stone. TRAIN alone is filled warm brown, as on its board. HOME then draws like any other cell, with no level figure.
- TRAIN shows while `parts[.lift]` and `parts[.watch]` were both on when last read for this account, or while a lift is live or kept.
  Without it the launcher is today's.
- [ ] Failing `HoneycombMouldTests`: the reachability test takes the new cell and finds 10 cells and **18** shared edges (its
  title says eighteen), at all four canvases. Failing `WatchTrainLauncherTests`: `layout(train: false)` is today's nine, cell for
  cell; `layout(train: true)` is ten, no position used twice, TRAIN `.centre`, HOME `.bottomLeading`, EQUIPMENT
  `.secondaryBottomLeading`, ENERGY `.secondaryBottom`, and the other six as today; TRAIN is still there with no signal; another
  account does not inherit it.
- [ ] PT `HoneycombMouldTests`, WT `WatchTrainLauncherTests`. Implement, mend against its boards, put the ruling in both documents
  with its date, commit.

### Task 12: Drive it and ship
**Files:** `tools/qa/check_train.py`, `practice_world.py`, `test_check_train.py`, `QAServerConfiguration.swift`,
`app/sources/watchOS/Train/WatchPracticeConnection.swift` (debug only), `WatchTrainUITests.swift`, `docs/operations/qa-rig.md`. **Produces:**
`check_train.py watch --test <Class/testName> --simulator <id> --derived-data D --output-prefix P`, with the three options, the name
rule, the control address and the one-passing-test rule of `phone`. The practice server's own parts gain `watch`.
- The runner trusts the practice certificate on the Watch simulator, gets a Watch key from `POST /watch/key`, and passes the address,
  the read key and the Watch key to the test, which gives them to the app at launch. `WatchPracticeConnection` makes of them the
  connection and the grant an iPhone would have sent, and hands both to the code that receives those messages. The app's full write
  key never goes near the Watch. It refuses to start while the paired iPhone simulator is running.
- [ ] Failing `test_check_train.py`: `test_the_watch_gets_a_watch_key` (`irw1_…`, and the write key is nowhere in what is passed);
  `test_a_running_iphone_is_refused`; `test_the_watch_scheme` (`IronroadWatchUIAcceptance`). Implement, and add the command to
  `qa-rig.md`.
- [ ] `WatchTrainUITests` by that command, **with the iPhone simulator shut down**, each ending in exactly one stored workout: the
  whole workout; the app killed after a set; Health refused; the server stopped at Save and started later; changes turned off with a
  lift waiting, then on; a complication pressed mid-set.
- [ ] A dated note under decision 25 in `docs/product/2026-09-06-grill-session-decisions.md`: "During a workout started on it, the Watch
  taps the wrist for the end of rest and for a record. No sound, and no level-up from a live figure, both stand." Slice 11a has
  dated a note there for the Lock Screen: add to it. Slices 12 and 13 add the rest.
- [ ] Read the live server's log for calls made with the Watch's own key since version 42, and write what it shows in the pull
  request: nobody has yet proved the Watch's first release on a wrist.
- [ ] Do the steps in "The contract for this slice". Then the programme's "Done, for every slice", items 4 and 6 to 9.

## Server, storage and release notes
- No migration and no new route. One route opens to a Watch key: 15 to 16. `playerRoutes.count` is unchanged by this slice.
- `IRONROAD_TRAIN_PARTS` in `fly.toml` gains `watch`; owner only until slice 17. Server first, then the app, then the switch. An older
  Watch app ignores it.
- On the Watch: slice 1's folders, written there for the first time. An older app leaves them alone.
- `releases.json`: "Lift from your Watch: pick a routine, turn the crown for each set and save it there."

## Hands-on list (slice 17's plan already holds most of it; add what is missing)
1. A whole workout with the iPhone at home: the app stays in front between sets, heart rate is live within ten seconds of START,
   rest taps on time with the wrist down, and what an hour costs the battery.
2. The crown with a sweating hand, chalk or gloves. Another app's workout started in the middle; the Watch restarted in the
   middle.
3. Health refused at the first START, then allowed. The rings count the workout once, and the iPhone shows it once.

## Left for later
- Heart rate on the iPhone (12), runs (13), counting reps, "Carry on here", editing a routine or searching the exercise list on
  the Watch. Lengthening a rest there: its board has no button.
- Double tap to confirm a set: it needs a newer Watch than Ollie's.
