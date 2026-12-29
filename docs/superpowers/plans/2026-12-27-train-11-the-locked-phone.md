# Train 11: The locked phone

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a workout in progress shows on the Lock Screen and in the Dynamic Island, a set can be logged there, and rest ends there.

**After it, a player can** (11a) put the iPhone down between sets, see the rest clock with the next set beside it, change the reps, add
15 seconds, log the set without opening Ironroad, and be told when rest is over; (11b) on a run see distance, pace, heart rate and the
gap to the ghost.

**Architecture:** one Live Activity, in the existing `IronroadSkillsWidget` extension, so the release still holds six bundles. The app
works out a small `TrainPanelState` from the live workout and hands it to the extension, which only draws it. The buttons are
`LiveActivityIntent`s: iOS runs them in the app's own process, starting it in the background if it was closed, and they change the one
live workout through the same store as the screen. The panel uses no push, no server call and no Apple workout session.

**Spec and programme links:** [programme](2026-12-27-train-0-programme.md) (it wins), row 11 and "Answered by Ollie";
[design](../specs/2026-12-27-train-in-ironroad-design.md), "Phone locked", "Names", "What each set gives back", "Levels wait", "What has
to change in existing rules". Boards: `LockScreen` (lifting) and `RunLock` (running) in `design/contract/train/`.

**Roadmap nodes** (area `outcomes`; `releaseExemption` worded as on the other Train nodes): `nt-train-lock-screen` for 11a (M; depends on
`sh-train-rest-road` and `sh-train-holds`), which supersedes `nt-live-activities`; `nt-train-lock-screen-run` for 11b (S; depends on it,
`sh-train-ghost` and `sh-train-records`).

**Pull requests and releases:** two of each. **11a comes straight after slice 3** (Tasks 1 to 9).
**11b comes after slice 7** (Tasks 10 to 12). Nothing in 11a may use slices 4, 6 or 7. 11b may be built beside slice 10, so its new
words go in slice 6's `RunCopy`, not in `WorkoutLogCopy`.

## Constraints
- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and timings
  from `source/`. Where this plan and a board differ, the board wins. A fresh agent who built none of it compares each state; the
  builder never records a verdict.
- **While the app is asleep only the panel's own clocks move,** so every state must stay true if it is never updated again.
- **At zero it reads "Rest 0:00" beside the next set, with Log set still there,** whether or not anything has redrawn it. "Ready" is the
  rest road's word and never stands on the panel.
- **Rest ends once, in one voice:** the panel's when the app can stay awake until then, slice 1's ordinary alert when it cannot, neither
  when the player is in the app. An app logging lifts gets only about 30 seconds awake after it leaves the screen or a button is
  pressed, so a rest of two minutes normally ends by the ordinary alert. Task 6 tries the one way round that.
- The ordinary alert asks for permission as slice 1 does: once, when rest first runs, with one line if it was refused. The panel asks
  for nothing.
- A press writes the draft to disk, settles the end-of-rest alert, then updates the panel, in that order.
- State at most 2,048 bytes encoded (Apple allows 4 KB with the attributes). At most 160 points high at 370 wide.
- An exercise name stands alone, in the app's short form, on two lines at most, never cut off, with "Set 4 of 4" beneath it, as the
  contract's `name-alone` asks.
- The system typeface, as drawn: `PlayerTypographyScanTests` does not read the widget folders. No level is announced on it.
- Two things may light the screen: an overtake, and the end of rest.
- **Never write `.heartRate` in the panel's code.** `HeartRateQueryScanTests` looks for that text in every Swift file under `app/sources/`.
  The field is `beatsPerMinute`.
- `ActivityKit` is imported only in `app/sources/iOS`, `app/sources/SkillsWidgets` and `app/sources/SkillsWidgetSupport`; the Watch compiles `app/sources/Shared`.
- Lifting from iOS 18; runs from iOS 26. An iPad has the Lock Screen panel and no island.
- Commands `PKG`, `APP` and `UI` are slice 1's, with `N` set to this half's node, so the simulators are `nt-train-lock-screen iPhone`
  and so on; slice 0's `check_train.py` accepts names that start `nt-train-`. A filter that matches nothing also passes: read the count.

## During a hold
Holds were built after this plan was written. One keeps when it began and how long it is to be (`HoldClock`), logs itself as of the moment
it ended, and its rest runs from then. All of that is known as it starts, so nothing has to wake the app:
- **The panel shows what comes after the hold:** the next set, and the whole of the rest that follows, whose clock stands still until
  the hold ends and then runs by itself. That is true during the hold, during the rest and at 0:00. The last set's XP is left out, because
  the hold has not earned its own yet.
- **After the workout's last hold nothing comes,** and "All sets done" would be false while it is still held. The panel then shows that hold
  itself, with Open and no clock, until the app is next awake.
- **No button on the panel ends a hold.** While it runs the next set is not yet the one in hand, so Log set and the rep buttons answer
  `.notThisSet` and +15 answers `.noRest`. Once it is over a press settles it first, and then does as it says.
- The alert is already that of the rest after the hold (`LiveWorkoutStore.followRest`).
- [ASSUMPTION] `Text(timerInterval:)` and `ProgressView(timerInterval:)` show the whole length before the interval begins. Look at it in
  Task 7. If they do not, the panel shows the next set with no clock until the app is awake.

## Pictures to draw first
Drawn on the canvas first, so that they join the contract under 11a or 11b (source, picture, what must be there), and gathered on one
sheet, `design/concepts/train/09-locked-phone.png`, on the approved board's look:
- **Lifting, Lock Screen (11a):** rest at 0:00; no rest (before the first set, and between the two lifts of a
  superset); every set done; a set just logged with its XP, and with "XP waiting"; a hold, a typed distance or a lift with no weight yet
  (Open in place of Log set); a hold going on, with the next set and its rest standing still; body-weight reps; the longest name in `tools/qa/fixtures/exercise-templates.json`, on two lines; rest over, lit up.
- **Reps:** the board has only "+1 rep", but falling short is as common. Ollie said yes on 28 December 2026 to −1 and +1 side by side,
  between +15 s and Log set, in place of "+1 rep".
- **A record (11b):** the lift's name in the rosette's place.
- **Running, Lock Screen (11b):** no ghost; no heart rate; paused; behind the ghost; no distance (time only); not updating.
- **Dynamic Island:** compact, minimal and expanded, for lifting (11a) and for running (11b).
- **iPad Lock Screen**, lifting. **Settings**, iPhone and iPad: the switch on, off, and turned off by iOS.

## Review focus
1. The panel redraws after a press, so a quick second press lands on the *next* set's button and would log it. Task 4.
2. iOS had ended the app, and the panel's set was already logged or undone. Task 4.
3. Slice 1 sets its alert when the app *leaves* the screen. A rest begun from the panel would end in silence, the old alert would ring
   mid-set, or both voices would speak. Task 6.
4. After Save, Discard, a change of account or a finish while closed, a panel is left for a workout that is gone. Task 5.
5. A run's app has died and its panel still shows a frozen gap as if live. Task 11.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `LockScreen`, `RunLock`.
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 11a and 11b. Mend until nothing differs. A fresh
  agent who built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built
  before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files
New in 11a:
- `game/sources/IronroadCore/Train/`: `TrainPanelState.swift`, `TrainPanelRule.swift`, `RestEndVoice.swift`
- `app/sources/Shared/Orchestration/TrainPanelLift.swift`: `TrainPanelState.lift`, beside the names, places and weights it takes from
  `LiveWorkoutPresentation` and `WorkoutLogCopy`, which Core cannot see
- `app/sources/SkillsWidgetSupport/Train/`: `TrainActivityAttributes.swift` (and `TrainPanelLink`), `TrainPanelIntents.swift`,
  `TrainPanelView.swift`, in the one folder that both the app and the extension compile
- `app/sources/SkillsWidgets/TrainLiveActivity.swift`: the `ActivityConfiguration` and the Dynamic Island
- `app/sources/iOS/Train/`: `TrainPanelController.swift`, `TrainPanelHost.swift` (joins the store, the panel and the buttons),
  `TrainPanelActivities.swift` (the ActivityKit adapter), `RestEndAnnouncer.swift`, `SettingsLockScreenPanelRow.swift`
- Tests of the same names in `game/tests/IronroadCoreTests/` and `app/tests/iOS/`, but `TrainPanelStateTests` in
  `game/tests/IronroadAppOrchestrationTests/`; `app/tests/iOS/TrainPanelBench.swift`, the scripted iPhone that the app's three share; `app/tests/iOSUITests/IronroadTrainPanelTests.swift`

New in 11b: `game/sources/IronroadCore/Train/RunPanelPacing.swift`, its test, `app/sources/iOS/Resources/TrainPanelSilent.caf` (0.1 s of silence).

Changed:
- `app/sources/SkillsWidgets/IronroadSkillsWidget.swift` gives up `@main` to a `WidgetBundle`; the widget and its kind string stay as they are
- `project.yml`, `app/sources/iOS/Info.plist`, generated project: `NSSupportsLiveActivities` on the app; `app/sources/Shared/ExercisePictures.xcassets`
  (3.3 MB) and the plain icon (`NavTrain`, as `TrainExerciseArt` has it) in the extension. The extension does not compile
  `WorkoutLogCopy` either, and the panel's words are in it: give it that file, and take the two lines that read `ShellDestination` out of it
- `app/sources/iOS/IronroadApp.swift`, `PhoneRootScreen.swift` (`.onOpenURL`, line 584), slice 1's `LiveWorkout.swift`, `LiveWorkoutStore.swift`,
  `LiveWorkoutPresentation.swift` (`aim`), `WorkoutLogCopy.swift`
- `app/sources/Shared/Orchestration/SettingsPages.swift`, `app/sources/iOS/SettingsScreen.swift`, `app/sources/iOS/Pad/PadSettingsPage.swift`,
  `SettingsPagesTests`
- `tools/scripts/prepare_testflight.py`, its tests, `tools/scripts/tests/test_widget_identity.py`, `releases.json`, and the written rules in Task 9
- `QAServerConfiguration.swift`, `tools/qa/practice_world.py` and `fly.toml`, for the `lockScreen` part

# 11a. Rest and Log set

### Task 1: Read this plan again against that day's code
**Read again on 28 December 2026,** with slices 1 to 3 released. What each check found stands after it.
- [x] Claim `nt-train-lock-screen`, open the draft pull request, and correct this plan in its first commit. Check:
  - `LiveWorkout` (`current`, `rest`, `blocks`, `figures`), `LiveWorkoutScorer.Reading` (`rows`, `sums`), `LiveWorkoutDraft.revision`,
    `LiveWorkoutStore.Services` (its `alert`), `RestAlerting`, `LocalRestAlert`, and that slice 1's alert is on, as Ollie answered.
    *As named, but the service is `restAlert`, and it is on. The store sets it only when the scene has said that the app is away and only
    if alerts were allowed while this process ran. Neither is known to an app started by a press: `followPress` (Task 4) mends both.*
  - **One store per process** serves the screen and the buttons, made in `IronroadApp.init` with no window. If a view owns it, move
    it first. *It is made there already.*
  - What `moveRest(by: 15, now:)` does once rest has ended. This plan wants 15 seconds from now, on the screen and the panel alike.
    *It does that.*
  - `check_train.py phone` takes a simulator whose name starts `nt-train-`. If slice 0 was built without it, add it here with its test.
    *It takes it.*
  - `keptHome(scope:)` answers `parts` with no signal. `IRONROAD_TRAIN_PARTS` is still the switch.
    *The store keeps `parts` in its own setting as well, so a press with no signal knows them.*
  - `PhoneRootScreen`'s `.onOpenURL` still sends every link to `PhoneSkillsWidgetRoute.open`, and since slice 1 *shrinks* the workout. *It does.*
  - "Permissions for Train" in `docs/operations/testflight.md`: what slice 0's throwaway archive proved about this key.
    *Apple accepted `NSSupportsLiveActivities` and a plain Live Activity in the `IronroadSkillsWidget` extension.*
- [x] Commit the corrected plan. The whole script is not run first: since 28 December 2026 the fast tests run once, before the release.

**Where it stands, 28 December 2026.** Tasks 3 to 6, without Task 6's experiment, are written with their tests and read by the compiler's
parser only: a release held the Mac. Nothing of them has been compiled or run, so their boxes stay open until their tests have passed. The
new files are not in the Xcode project yet.

### Task 2: The pictures
- [ ] Draw the 11a states on the canvas, add each to `contract.json` under slice 11a, run `python3 tools/art/validate_art.py`, add the
  sheet's row to `design/concepts/train/README.md`, and send it to Ollie. The work goes on. Tasks 3 to 6 do not need the drawings; Task
  7 does.

### Task 3: What the panel says
**Files:** `TrainPanelState.swift`, `TrainPanelLift.swift`, `TrainPanelStateTests.swift`. **Consumes:** `LiveWorkout`, `LiveWorkoutScorer.Reading`, `SetXP`,
`LiftEntryKind`. **Produces:**
```swift
public struct TrainPanelState: Codable, Hashable, Sendable {
    public enum Body: Codable, Hashable, Sendable { case lift(Lift) }     // Task 11 adds run(Run)
    public let revision: Int; public let body: Body                      // the draft's own revision
    public struct Lift: Codable, Hashable, Sendable {
        public let next: NextSet?      // nil once every set is logged
        public let rest: Rest?
        public let answer: Answer? }   // of the last set logged, for as long as it is the last
    public struct NextSet: Codable, Hashable, Sendable {
        public enum Action: String, Codable, Sendable { case log, open }
        public let rowID: UUID; public let name: String; public let setLabel: String; public let load: String?
        public let count: String?; public let repetitions: Int?; public let mostRepetitions: Int; public let action: Action }
    public struct Rest: Codable, Hashable, Sendable { public let startedAt: Date; public let endsAt: Date; public let phase: Phase }
    public struct Answer: Codable, Hashable, Sendable { public let xp: Int? }
    public enum Clock: Equatable, Sendable { case none, counting(ClosedRange<Date>), over }       // over is drawn "0:00"
    public static func clock(_ rest: Rest?, isStale: Bool) -> Clock
    public static func lift(_ workout: LiveWorkout, reading: LiveWorkoutScorer.Reading?, revision: Int, now: Date,
                            picture: (String) -> String?) -> TrainPanelState
    public var staleAt: Date? { get }  // a lift: when rest ends; nil with no rest or once it is over
}
public struct TrainPanelAlert: Equatable, Sendable { public let title: String; public let body: String }
```
`name` is what slice 1's table shows: the movement, with its `mark` only beside a twin in the same workout, else the title. `isOver` is `now >= endsAt` when the
state is made. `action` is `.log` only for a row
counted in reps with every figure it needs; a hold, a distance or a missing weight is `.open`. `mostRepetitions` is the strip's own top: 30,
or 100 with no weight. `xp` is the row's figure; for `.waiting` it is the exercise's sum once `sums` has one, else nil, and the panel says
"XP waiting". `picture` is the asset name from `ExercisePicture.assetName(templateID:)`.
- [ ] Failing tests, on a workout of one weighted lift (80 kg, target 8, a warm-up and four sets, 150 s rest) then a 60 s hold:
  - `beforeTheFirstSet`: rest and answer nil, `clock == .none`, `setLabel` "Warm-up set" (the app's word), action `.log`.
  - `restAtZeroStillReads`: rest 18:00:00 to 18:02:30, made at 18:00:00: not stale gives `.counting(18:00:00...18:02:30)`, stale gives
    `.over`; `staleAt` is 18:02:30. Made at 18:02:30 it is `.over` either way and `staleAt` is nil.
  - `lastSet`: `setLabel` "Set 4 of 4", `load` "80 kg", `repetitions` 8. `theHoldOpens`: action `.open`, `repetitions` nil.
    `everythingDone`: `next` and `rest` nil, the last answer still there.
  - `aHoldGoingOn`: with a set after it, that set and the rest from the hold's end; the workout's last, itself with `.open` and no rest;
    neither has an answer.
  - `aLiftWithNoWeightYetOpens`; `bodyWeightRepsLog`: `load` nil, action `.log`, `mostRepetitions` 100.
  - `firstTimeLift`: `answer.xp` nil after its first set, and the sum after its last. `noScorer`: a nil reading gives nil, never 0.
  - `fits`: a name of 100 four-byte characters with a rest and an answer encodes to 2,048 bytes or fewer and decodes equal.
- [ ] `PKG TrainPanelStateTests`: "cannot find 'TrainPanelState' in scope". Implement, run. Put the panel's words in
  `WorkoutLogCopy`: "Rest",
  "Log set", "Open", "+15 s", "−1", "+1" and Task 8's; "All sets done", "Finish" and "XP waiting" are there. `PKG DisplayCopyRegistryTests`. Commit.

### Task 4: A press with nobody watching
**Files:** `TrainPanelRule.swift`, `TrainPanelRuleTests.swift`, `TrainPanelIntents.swift`, `LiveWorkout.swift`, `LiveWorkoutStore.swift`,
`IronroadApp.swift`, `TrainPanelActionTests.swift`. **Produces:**
```swift
public enum TrainPanelAction: Equatable, Sendable {
    case logSet(rowID: UUID, repetitions: Int), changeRepetitions(rowID: UUID, by: Int), addRest(seconds: Int)
}
public enum TrainPanelRule {
    public static let secondsBetweenSets = 5.0                                    // from the newest `loggedAt`, and from when the panel had been drawn after a Log set on it
    public enum Decision: Equatable, Sendable { case go, noWorkout, notThisSet, noRest, tooSoon, openInstead, notKept }
    public static func decide(_ action: TrainPanelAction, workout: LiveWorkout?, pressedAt: Date, lastLog: LastLog? = nil) -> Decision
}
// LiveWorkout:       public mutating func setRepetitions(_ count: Int, _ row: RowReference)   // an unlogged row; the strip opens on it
// LiveWorkoutStore:  func perform(_ action: TrainPanelAction, pressedAt: Date? = nil, lastLog: TrainPanelRule.LastLog? = nil) -> TrainPanelRule.Decision;  var onWrite: (() -> Void)?
//                    func followPress() async    // the alert of a rest begun by a press, in an app that no scene has said is away
@MainActor enum TrainPanelBridge { static var handler: (@MainActor (TrainPanelAction, Date) async -> Void)? }   // set in IronroadApp.init, before any window
struct LogSetIntent: LiveActivityIntent { @Parameter var rowID: String; @Parameter var repetitions: Int }
struct ChangeRepetitionsIntent: LiveActivityIntent { @Parameter var rowID: String; @Parameter var by: Int }
struct AddRestIntent: LiveActivityIntent { @Parameter var seconds: Int }
```
All three intents: `isDiscoverable = false`, `openAppWhenRun = false`, `authenticationPolicy = .alwaysAllowed`. `perform()` awaits the
handler and returns. The handler loads the draft if none is in memory, calls the store's `perform`, then awaits the alert (Task 6) and the
panel (Task 5), because iOS may put the app to sleep as soon as it returns. The button carries the row and reps as drawn. A row that is not in hand is
never logged; reps chosen since the panel was drawn are (`nt-train-lock-press`, 28 December 2026). Changed reps go in the unlogged row's own `set`, which the draft already keeps, and stop at 1 and
`mostRepetitions`. The strip opened on the routine's count whatever the set said, so `aim` now puts the set's own count first where it is
not the routine's. A set undone therefore opens on what was logged, and one added on the day on the set it was copied from. +15 adds to a running rest;
after zero it starts 15 seconds from now. `onWrite` fires after every written change, START, load, Save, Discard and account change,
and also when the app comes or goes and when the parts are read, because the panel turns on those too. A workout on its finish has no panel;
Keep going brings it back.
- [ ] Failing `TrainPanelRuleTests`: the current row at 18:04:00, last set 18:01:00, is `.go`; the row after a set logged at 18:03:57 is
  `.tooSoon` and at 18:03:55 is `.go`; the same with no rest between superset partners; a logged row or an unknown ID is `.notThisSet`; no
  workout is `.noWorkout`; a hold is `.openInstead`; +15 is never `.tooSoon`, and is `.noRest` where there is none.
- [ ] Failing `TrainPanelActionTests`, each on a **new store over a folder on disk**, with no screen and a client that fails the
  test if called:
  - `logsWithTheAppClosed`: 80 kg by 9 is on disk when a second store opens the folder; rest runs 150 s from the press.
  - `twoPressesLogOneSet`: two presses 0.4 s apart, the second with the *new* row's ID, leave one set logged and one rest.
  - `aStalePanelLogsNothing`: the row was logged in the app; the draft's bytes are unchanged and the panel is still redrawn.
  - `diskFirst`: slice 1's store keeps a set on screen when the write fails. A press with nobody watching must not: `perform` takes
    the row back
    when `problem` is `.couldNotWrite`, so nothing is logged, the panel stays as it was and the press can be made again.
  - `changedRepsSurvive`: +1 from 8, a new store, then Log set logs 9. From 30 it stays 30, from 1 it stays 1.
  - `unreadableIsNotEmpty`: a draft that exists but cannot be read (before the first unlock after a restart) logs nothing, is not
    overwritten, and does not end the panel.
- [ ] `PKG TrainPanelRuleTests` and `APP TrainPanelActionTests` fail to compile, naming `TrainPanelRule`. Implement, run again, commit.

### Task 5: One panel for one workout
**Files:** `TrainActivityAttributes.swift`, `TrainPanelController.swift`, `TrainPanelActivities.swift`, `TrainPanelControllerTests.swift`.
**Consumes:** `LiveWorkoutStore.onWrite`. **Produces:**
```swift
struct TrainActivityAttributes: ActivityAttributes { typealias ContentState = TrainPanelState; let workoutID: UUID; let startedAt: Date }
@MainActor protocol TrainPanelPresenting: AnyObject {          // ActivityKit behind it; a scripted one in tests
    var isAllowed: Bool { get }                                // ActivityAuthorizationInfo().areActivitiesEnabled
    func shown() -> [(id: String, workoutID: UUID)]            // active or stale only
    func start(_ attributes: TrainActivityAttributes, _ state: TrainPanelState) throws -> String
    func update(_ id: String, _ state: TrainPanelState, alert: TrainPanelAlert?) async
    func endAll(except id: String?) async                      // dismissed at once, those iOS has already ended included
}
@MainActor final class TrainPanelController {
    init(panels: any TrainPanelPresenting, defaults: UserDefaults, now: @escaping () -> Date)
    static let preferenceKey = "train.lockScreenPanel"         // absent means on
    var isShown: Bool { get }
    func restIsOver(_ alert: TrainPanelAlert) async -> Bool    // the panel as last sent, its rest over; false when it is not there
    func synchronise(_ workout: (id: UUID, startedAt: Date, state: TrainPanelState)?, partIsOn: Bool, appIsActive: Bool, alert: TrainPanelAlert?) async
}
```
`TrainPanelHost`, made in `IronroadApp.init`, calls `synchronise` from `onWrite`, at launch and whenever the app comes forward. `pushType` is nil. Calls run one after the
other, and a state with a lower revision than the last one sent is dropped. The controller keeps which workout it started a panel for, and
when. **A panel that is missing less than eight hours after its start was swiped away; later, iOS closed it.** ActivityKit cannot say which
to an app that was asleep.
- [ ] Failing `TrainPanelControllerTests`: START in front starts one; the same state twice sends one update; revision 7 then 6 keeps 7; in
  the background it never starts one but does update; Save and Discard end it; at launch with no workout every panel ends; two
  panels for one
  workout leave one; a panel for another workout ends; missing at 7 h 59 min it stays away for that workout and returns for the
  next; missing
  at 8 h, coming forward starts it again; the switch off, the part off or `isAllowed` false ends it and starts none; switched off and on, a
  swiped one returns; a `start` that throws leaves the workout logging and is not tried again until the app next comes forward.
- [ ] `APP TrainPanelControllerTests` fails, implement, run, commit.

### Task 6: Rest ends once
**Files:** `RestEndVoice.swift`, `RestEndVoiceTests.swift`, `RestEndAnnouncer.swift`, `RestEndAnnouncerTests.swift`, `IronroadApp.swift`.
**Consumes:** `RestAlerting`, `LocalRestAlert`, `TrainPanelController`. **Produces:**
```swift
public enum RestEndVoice: Equatable, Sendable {
    case none, panel, notice
    public static let margin = 2.0
    public static func choose(endsAt: Date?, now: Date, appIsActive: Bool, panelIsShown: Bool, awakeFor seconds: Double) -> RestEndVoice
}
@MainActor protocol AwakeHolding: AnyObject {                  // beginBackgroundTask and backgroundTimeRemaining; scripted in tests
    var secondsLeft: Double { get }; func hold(expired: @escaping () -> Void); func release() }
@MainActor final class RestEndAnnouncer: RestAlerting {}       // takes LocalRestAlert's place in the store's Services, and owns it
```
Active, no rest, or rest already over: `.none`. Panel shown and awake for the time left plus 2 seconds: `.panel`. Otherwise `.notice`.
The store calls `set` only while the player is away, so the announcer never has to ask whether the app is active. iOS says there is no end
to the time it gives until an app has once asked for some, so `AwakeHolding` never answers more than 30 seconds.
For `.panel` the ordinary alert is cancelled first, the app is held awake, and at `endsAt` the panel gets `isOver` with a `TrainPanelAlert`
in slice 1's own words ("Rest is over", then the exercise and set) and sound. If iOS takes the time back early, the ordinary alert is set
again before letting go. A press on the panel with the app away calls `set` itself, since no scene changes then (`followPress`, Task 4). With
notifications refused neither voice speaks, as the line the player was shown says.
- [ ] Failing `RestEndVoiceTests`, rest ending 18:02:30 and awake for 30 s: at 18:00:00 `.notice`; at 18:02:01 `.notice`; at 18:02:02
  `.panel`; at 18:02:05 with no panel `.notice`; in the app `.none`; at 18:02:30 `.none`.
- [ ] Failing `RestEndAnnouncerTests`, scripted alert, panel and hold: a press with 150 s of rest cancels the old alert and sets one for the
  new end; +15 moves it 15 s; the last set leaves none; with 20 s left there is one panel alert and no ordinary one; the hold
  expiring at 10 s
  left sets one ordinary alert and the panel says nothing; coming back, Undo, Save and Discard leave neither; the panel swiped away
  during the
  hold gives the ordinary one.
- [ ] `PKG RestEndVoiceTests` and `APP RestEndAnnouncerTests` fail, implement, run, commit.
- [ ] **One hour, thrown away if it fails:** Ollie would rather the panel spoke every time. iOS 26 can start a panel later by
  itself, with an
  alert: `Activity.request(attributes:content:pushType:style:alertConfiguration:start:)`. On an iOS 27 simulator, from a press and
  on leaving
  the app, ask for one at `endsAt` and end the old one with `dismissalPolicy: .after(endsAt)`. Use it on iOS 26 and later only if,
  with the app
  terminated: one panel is on the Lock Screen at every moment, it lights once within 3 s of zero, its Log set works, and +15 can still move
  it. Then it is a third answer to "can the app", tested as above. If not, write what happened in the pull request and tell Ollie in
  one line.
  Every success other people report was on a simulator ([what was
  found](../../research/2026-12-27-gym-machines.md)), so a pass
  here ships switched off, with the ordinary alert speaking and the owner's row "Try the timed rest card" (slice 17, Task 1) in the same release.
  It is switched on for everybody after it passes on Ollie's own locked iPhone, by slice 17's rule in Task 4.

### Task 7: The panel itself, and a build Apple accepts
**Written, compiled and tried on 28 December 2026**; the pull request (#513) says what has been seen to work and what has not. What differs
from the text below and from Task 3:
- `Rest.isOver` became `phase`: `running` or `over`. The rest after a hold is given to iOS as a range before it begins: it is drawn at its
  whole length and starts by itself. It waited for the system's redraw at the stale date at first, and stood at 1:30 after the hold had
  ended: iOS plans to mark a panel stale two minutes after its last update at the soonest (its log: asked for 15:13:47, set for 15:14:57).
  **Nothing on a panel may wait for a stale date that is less than two minutes away** (seen on the iOS 27 simulator).
  Task 11's 30 seconds for a run has to be thought of again.
- `picture` moved from `NextSet` to `Lift`, so that "All sets done" keeps the last exercise's, and `NextSet` gained `count` for the island.
- The figure is 64 points, 42⅔ and 21⅓ in the island, so that each drawn pixel covers a whole number of the screen's.
- `NavTrain` moved to a catalogue of its own, `app/sources/Shared/TrainIcon.xcassets`: the one it was in is 32 MB, too much for the extension.
- The practice server still has `lift` alone; `check_train.py phone --panel` adds `lockScreen`, so the other journeys have no panel over them.
- The 80 exercise pictures of 256 dots were cut to 64, each dot the same.

**Files:** `TrainPanelView.swift`, `TrainLiveActivity.swift`, `IronroadSkillsWidget.swift`, `project.yml`, the release scripts and their
tests, `TrainPanelViewTests.swift`.
- `@main struct IronroadWidgets: WidgetBundle { IronroadSkillsWidget(); TrainLiveActivity() }`. The views take only a state and
  `isStale`, so
  the app's tests can draw them.
- Clocks are `Text(timerInterval:countsDown:showsHours: false)` with even-width digits in a fixed-width frame, or the compact island
  stretches to its full width. The bar is `ProgressView(timerInterval:countsDown: true)` in the built-in linear style, tinted: a custom
  style does not move by itself.
- Lift: picture (or the plain icon), name, set and the last answer on one line ("Set 4 of 4", "+1,747 XP"), "80 kg × 8", clock
  headed "Rest",
  bar, then +15 s, the rep buttons and Log set. With no rest, no clock, bar or +15. When done: "All sets done", and Finish, a link
  that opens
  the app. Open is a link too.
- Island compact: picture and clock, "0:00" once rest is over; with no rest, the picture and "2/4". Minimal: the clock, or the picture.
  Expanded: the panel without the bar.
- [ ] Failing script tests: in `test_prepare_testflight.py`, a phone bundle without `NSSupportsLiveActivities` true is refused with "Lock
  Screen panel is not switched on in the app", and a Watch bundle needs none (its `package()` gains the key); in `test_widget_identity.py`,
  the extension has one `@main`, a bundle naming both widgets. Run each with `python3`; implement in `audit()`, `project.yml` and
  the bundle;
  run `tools/scripts/regenerate-project.sh`.
- [ ] Failing `TrainPanelViewTests`: every state on the sheet measures 160 points or less at 370 wide and at 343 wide; the longest name
  takes two lines and is whole (read back as `recognizedLines` in `PhoneOutcomePresentationTests.swift` does); a rest whose end has passed
  draws "0:00" and "Log set"; no control is under 44 points high.
- [ ] Implement, then mend each state against its board at full size. `PKG` for `PrivacyManifestScanTests` (still 6),
  `HomeHeadlineTests`, `HeartRateQueryScanTests` and `XPFormatScanTests`. Check the old Home Screen widget is still in place after
  installing over the previous build. Commit.
- [ ] Archive the branch with slice 0 Task 8's driver (`archive_command` and `audit` from `tools/scripts/prepare_testflight.py`; its own `prepare`
  builds only `origin/master`) and pass the audit. A refused capability must not be found on release day.

### Task 8: The way in, the switch, and the app killed
**Files:** `TrainActivityAttributes.swift`, `PhoneRootScreen.swift`, the Settings files, `TrainPanelLinkTests.swift`,
`SettingsPagesTests.swift`,
`IronroadTrainPanelTests.swift`; a `--panel` run of slice 0's `tools/qa/check_train.py`.

**Produces:** `enum TrainPanelLink` with `static let url = URL(string: "ironroad://train/workout")!` and `static func accepts(_ url: URL) ->
Bool`, as strict as `SkillsWidgetContract.accepts`; `SettingsRow.lockScreenPanel`; `SettingsList(missing:showsLockScreenPanel: Bool
= false)`.
- [ ] Failing tests: the link opens the workout full size at the current set, twice over, instead of shrinking it as other links do; with no
  workout it opens TRAIN; `ironroad://train/workout?x=1` and the skills link are not accepted. `SettingsList()` is unchanged; with
  the panel,
  its row follows `.sound`, on both devices.
- [ ] The row shows only while `parts[.lockScreen]` is on. Title "Lock Screen panel"; detail "Your workout while the screen is
  locked." If iOS
  has them off: "Live Activities are off for Ironroad in the Settings app." Off ends the panel at once; on starts it if a workout is live.
- [ ] Screen test on the practice server (its `IRONROAD_TRAIN_PARTS` gains `lockScreen`), `testLogSetWithTheAppClosed`: start a routine, log
  one set, `app.terminate()`, pull down the Lock Screen cover from `com.apple.springboard`, press Log set twice quickly, then open
  the app: two
  sets are logged, not three, rest is running, and the panel showed the third set. Then Save, and the panel is gone. iOS starts the app for
  the press *without* the test's launch arguments, so the workout must live where the ordinary app looks. [ASSUMPTION] A test can press a
  panel's button in the simulator; not yet tried. If not, press it with the simulator tool, record that, and let Task 4's tests stand guard.
- [ ] `--ironroad-train-state <name>` starts the app's own real panel with that board's figures. `train_contract.py capture` cannot lock a
  simulator, so for these states lock it with the simulator tool's LOCK button, then save `xcrun simctl io <id> screenshot -` as
  `<name>.png` in the photos folder; `pair`, `record` and `gate` go on as for any other.
- [ ] Implement, run on the iPhone and an iPad, commit.

### Task 9: The rules that forbid it, and the first release
- [ ] `docs/roadmap/tech-tree.json`: `nt-live-activities` stays `out`; its title gains ", superseded" and its summary becomes "Superseded by
  nt-train-lock-screen. Ironroad now records the workout itself, so it knows when one starts." Run
  `python3 tools/roadmap/build_tech_tree.py`.
- [ ] Say what is now true, dated, in: `docs/product/2026-09-06-grill-session-decisions.md` decision 25 and the §8.5 row (line 281);
  `docs/product/2026-09-06-ironroad-pitch.md` lines 275 and 464; `docs/operations/push-notifications.md:31`;
  `design/notifications/README.md`
  recommendation 4 and the "Ironroad-owned tracked workout" row; `design/notifications/notification-surfaces.html:1072`;
  `app/README.md:136`;
  `HANDOVER.md:2714`, and a dated note after the September table that holds line 2885; the design's "What has to change in existing rules".
  The rule that stays: a Hevy workout still has no panel, because Hevy says nothing until it is finished.
- [ ] The design's "Phone locked": what Task 6 found, and Ollie's answer on the −1 rep button if he gave one; no answer stays "[Waiting for
  Ollie]". `docs/product/2026-12-22-privacy-audit.md` and `-privacy-policy.md`: anyone who can see the phone can read the exercise
  and sets on
  it; Settings turns it off. Nothing new is sent.
- [ ] `git grep -n -i "live activit"` finds no line outside dated plans in `docs/superpowers/plans/`, `docs/roadmap/` and `research/` that
  still says there is none. Commit.
- [ ] Do the steps in "The contract for this slice" for 11a. Then the programme's "Done, for every slice", items 4 and 6 to 8. Add the
  release line, merge, release the app, then add `lockScreen` to `IRONROAD_TRAIN_PARTS` in `fly.toml` and deploy.

# 11b. The run, and a record

### Read again on 28 December 2026, with slices 4, 6 and 7 joined
What moved, and what is built instead. Where the text of Tasks 10 to 12 below differs, this holds.
- **Thirty seconds cannot be kept.** The handover calls it "the run panel going stale after 30 seconds". There was no run panel yet: it is
  this plan's `secondsUntilStale`. The cause is iOS, which marks a panel stale two minutes after its last update at the soonest, however
  soon it is asked to (found in 11a). `secondsUntilStale` is therefore 120, and "within a minute" in Task 11 is "in two to three minutes".
  Until then a dead app's last figures stand as they were. After a crash iOS opens the app again for the Health session, and it goes on.
- **The panel's words are the run page's own.** `RunNumbers` already makes "4.18", "4:55", "159", "+14 m" and "62 in 820 m", so the state
  carries those and the two can never differ. `TrainPanelState.run(_ reading: RunReading, revision:)` is in
  `app/sources/Shared/Orchestration/TrainPanelRun.swift`, beside `TrainPanelLift.swift`.
- **The words the extension itself needs are few,** so they have a table of their own, `RunPanelCopy`, which `RunCopy` registers. With
  `RunCopy` in the extension everything it names would have to go in as well.
- `RecordAnnouncement` is only the pop-up's: a set logged with the app away has none. The panel asks `LiveRecords.line(for:)` instead.
- **A record takes the bar's line and not the set's.** "Set 4 of 4" and "+1,747 XP" stay, because sets, reps and XP come first; the clock
  still says how long is left. It is one gold pill, with the lift's name where the app has the rosette.
- **While paused** the heart and the pace go too, not only the gap: nothing says how old they are. The panel then says nothing that
  moves but "Paused", by itself, and is not written to again until the run goes on.
- **There is no way to learn that figures while locked were refused.** Apple's talk on workouts (WWDC25, 322) and the iOS 27.3 headers give
  none. It withholds what Health holds, which here is the heart rate alone; the distance, pace and gap are Ironroad's own, from its own
  location permission. A heart rate that does not come is left out as any other, so `refusedShowsTimeOnly` is dropped.
- `RunPanelPacing.Moment` has three cases, `tick`, `turned` and `tookTheLead`: a pause, another ghost and a level passed are all told at once.
- **At launch** the lift is read before the run is. A run's panel is left alone until the run has been looked for, or a press, a crash or an
  opening of the app would take it down and, with the app away, could not put it back.
- An overtake obeys the Sound switch. The end of rest sounds as the ordinary alert does, as in 11a.

### Task 10: Read again, then the record's line
- [x] Claim `nt-train-lock-screen-run`, open its draft pull request, correct Tasks 10 to 12 against that day's code: slice 4's
  `RecordAnnouncement` and its words; slice 6's `ActiveClock`, `RunBody`, `RunPreview`, `HeartRateSource`; slice 7's `GhostGap` (one
  event, when *you* pass; being passed only turns the badge orange), `RunStrip`; what the Watch has since added. **If slice 14 has
  landed,** `Run` carries `activity: ActivityType?` from the start (none means a run), and pace, its words and the distance take their
  unit from its `JourneyKit` (a row reads "2:02 /500 m"). If it has not, slice 14 adds both. Apple's first
  iPhone session asks whether workout figures may show while locked: find how the app can tell that it was refused.
- [ ] Draw the 11b states on the canvas, add each to `contract.json` under slice 11b, pass the art check, send them to Ollie. The work
  goes on; only the views need them.
- [ ] `Answer` gains `public let record: Record?`, with `Record { name: String; text: String }`: the announcement of the last logged
  row, its
  words from `WorkoutLogCopy` and the lift's name in the rosette's place. It takes the set's line. Failing tests:
  `aRecordNamesTheLift` (80 kg
  by 9: `name` is the lift's, `text` "Best one-rep max, 104 kg" with no name in it); `none` for a set without one; `fits` with two names of
  100 four-byte characters; a state written by 11a, with no `record` key, still decodes. Implement, run, commit.

### Task 11: The run
**Files:** `TrainPanelState.swift`, `RunPanelPacing.swift`, their tests, `TrainPanelView.swift`, the live run's call to `synchronise`.
**Produces:**
```swift
public struct Run: Codable, Hashable, Sendable {                       // TrainPanelState.Run
    public struct Mark: Codable, Hashable, Sendable { public let skill: Skill; public let at: Double; public let isReached: Bool }   // at: 0...1 of the strip
    public struct Strip: Codable, Hashable, Sendable { public let xp: Int; public let progress: Double; public let marks: [Mark]; public let nextLevel: String? }   // "62 in 820 m"
    public struct Ghost: Codable, Hashable, Sendable { public let name: String; public let gapMetres: Double }
    public let distanceMetres: Double?; public let countsFrom: Date    // now minus active time, so the clock runs by itself
    public let pausedAt: Date?; public let beatsPerMinute: Int?; public let secondsPerKilometre: Double?   // always this; drawn in the kit's unit
    public let ghost: Ghost?; public let strip: Strip?                 // both nil with no live distance: nothing is worked out until one is typed
    public let writtenAt: Date
}
public struct RunPanelPacing: Sendable {
    public static let secondsBetweenUpdates = 5.0, secondsUntilStale = 30.0, secondsBetweenAlerts = 60.0
    public enum Moment: Sendable { case tick, paused, resumed, ghostChanged, levelPassed, tookTheLead }
    public mutating func next(_ moment: Moment, run: TrainPanelState.Run, now: Date, appIsActive: Bool) -> (update: Bool, alert: TrainPanelAlert?)
}
```
- The strip's ghost mark stands at `progress` less the gap's share of the strip, never on the runner's own.
- The large figure is the distance; with none, the clock. Beside it, up to three of heart, pace and gap, in that order. A missing one is
  left out, and time takes the end place. While paused the gap is left out, because the ghost runs on (Ollie, 28 December 2026). The clock is `Text(timerInterval:pauseTime:countsDown: false, showsHours: true)`, stopped at
  `pausedAt`. A heart reading is passed only while its source still calls it fresh.
- An overtake alerts "You are past it", then the ghost's own name and its gap at that moment, "Last time +1 m". Being passed alerts
  "Your ghost is past you" since 29 December 2026 (Ollie: "your ghost can beat you and thrash you"), and shows in amber with "−"
  (U+2212). Neither comes within 20 s of the last. The adapter reads the Sound switch: off uses `TrainPanelSilent.caf`, because Apple's alert has no
  silent form.
- If figures while locked were refused, distance, heart, pace, ghost and strip are nil: time only.
- An iPad's run has no distance and its app sleeps when locked, so its panel is the clock alone and stays true.
- The run never waits for the panel. No buttons: none are drawn. "Paused" and "Open Ironroad to carry on" go in `RunCopy`.
- [ ] Failing tests: ticks at 0, 3, 5 and 9 s update at 0 and 5; a pause at 6 s updates at once; `tookTheLead` in front of the app's own
  screen updates with no alert; with the app away at a gap of 1 m it alerts "You are past it" / "Last time +1 m"; a second turn
  19 s after the alert
  updates silently and one at 20 s alerts; no ghost never alerts; `staleAt` is 30 s after `writtenAt`, and nil while paused; a stale
  run hides
  pace, heart and gap, keeps "4.18 km" and says "Open Ironroad to carry on"; a stale run with no distance is the clock with no message;
  paused freezes the clock and counts "Paused" upwards; `refusedShowsTimeOnly`; six marks and a 60-character ghost name fit in 2,048 bytes.
- [ ] `PKG RunPanelPacingTests` fails to compile. Implement, run, mend each state against its board at full size.
- [ ] On the simulator with `simctl location` playing slice 6's loop at 3 m a second and the app behind the Lock Screen: distance on
  the panel
  stays within 25 m of the recorder's for ten minutes; end the app, and within a minute the panel says it is not updating. Commit.

### Task 12: Ship the run
- [ ] Privacy audit and policy: a run's distance and heart rate can also be read on the locked phone. Add the release line.
- [ ] Do the steps in "The contract for this slice" for 11b, which also looks again at 11a's panel. Then the programme's "Done" items 4
  and 6 to 8, merge, release. `lockScreen` is already on.

## Server, storage and release notes
- No migration, route, table or change to a pinned count. The only server change is `lockScreen` in `IRONROAD_TRAIN_PARTS`; the owner alone
  is given it until slice 17.
- New on the phone: three `UserDefaults` keys (the switch, and which workout had a panel and since when). Changed reps use a field the
  draft already has.
- Release the app first, then switch the part on. Either order is safe: an older app ignores the part, and the new app shows nothing without
  it. Switching it off ends any panel the next time the app reads `GET /train`.
- `releases.json`, 11a: "See your rest and next set on the Lock Screen, and log the set from there." 11b: "Follow your run on the Lock
  Screen: distance, pace and the gap to your ghost." Neither promises "without unlocking" until that is tried.
- `tools/scripts/verify-push-build-metadata.py --baseline-info` refuses any new Info.plist key: make a new baseline for 11a.

## Hands-on list (copy to slice 17's plan)
1. Log set with the iPhone locked, first held in view, then flat on a bench out of Face ID's sight. Apple's own pages disagree on whether it
   works. If it asks for Face ID, rest and the way in still work.
2. The same after iOS has closed the app (an hour locked), after swiping the app away, and after a restart before the first unlock.
3. Rest reaching zero while locked: does the panel stand at 0:00 beside the next set, and does one alert sound, never two or none?
4. A run of 30 minutes locked: does the panel keep up, does an overtake light the screen once, and is it silent with Sound off?
5. The Dynamic Island beside music and a call; the panel as the Watch's Smart Stack mirrors it; the iPad's Lock Screen.

## Left for later
- A panel laid out for the Watch's Smart Stack (`supplementalActivityFamilies`); until then the Watch shows the compact form. Slice 12
  checks that an overtake or the end of rest does not tap the wrist twice.
- Pause and Finish on a run's panel, undo on the lifting panel, and the hold ring counting on the Lock Screen: none is drawn.
- Rows and rides on the run's panel: whichever of 11b and slice 14 lands second joins the two, and slice 15 adds rides.
