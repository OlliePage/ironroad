# Train 12: Watch beside iPhone

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement
> this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a workout started on the iPhone borrows the Watch: its heart rate comes to the iPhone, and the wrist feels rest end.

**After it, a player can** see their heart rate and the five zones on the iPhone while lifting or running, and put the iPhone down
between sets because the Watch taps when rest is over, at a record and at an overtake.

**Architecture:** at START the iPhone asks watchOS to open Ironroad on the paired Watch. The Watch runs an Apple workout session,
mirrors it to the iPhone, sends heart readings, and always throws its own session away. The iPhone sends one small picture of the
workout, whole each time, so a lost message is mended by the next. The Watch works out the end of rest from the stored date by
itself, so it taps even when the iPhone is asleep. The link sits behind one protocol; without it every screen looks as it did
before this slice.

**Spec and programme links:** [programme](2026-12-27-train-0-programme.md), row 12, "Who saves" and "Heart zones";
[design](../specs/2026-12-27-train-in-ironroad-design.md), "Heart zones", "Watch"; boards `01b-rest.png` (chip at the top right),
`02-run-and-timed-hold.png` and `04-watch-workout.png` (7), in `design/concepts/train/`.

**Roadmap node:** `sh-train-watch-beside` (new; area `shell`, M; depends on `sh-train-run`, `sh-train-watch` and
`nt-train-lock-screen-run`; `releaseExemption` as there). **Pull requests:** 1. rules, link and both adapters (Tasks 2 to 4). 2.
the screens and the release (Tasks 5 to 7).

## Constraints
- **The Watch never saves, posts or counts a workout it is helping with.** It ends with `discardWorkout()` in every path.
- **The iPhone never waits.** START, logging, rest and Save do not depend on the Watch being worn, awake, near or allowed.
- A Watch already doing its own workout is not disturbed: it answers nothing.
- A reading is shown for **10 seconds** (slice 6's rule), judged by the time it was taken, not when it arrived.
- One tap for one event. While the Watch is helping, the Lock Screen panel changes without a sound and the ordinary rest alert is
  not set, for the end of rest and for an overtake.
- The Watch gives up and discards after **15 minutes** without a word from the iPhone; the iPhone gives up on an answer after **10
  seconds** and says nothing about it.
- A message is at most **1 KB**, sent on change and never more than once a second. Apple allows 100 KB in ten seconds.
- An iPad shows none of this: Apple mirrors a Watch workout to an iPhone only. Nothing is shown in its place.
- `.heartRate` only in the files `HeartRateQueryScanTests` names. Heart readings are not written to the draft, the server, the log
  or the trial record.

## Pictures to draw first
One sheet, `design/concepts/train/11-watch-beside-iphone.png`:
- **Watch, 46 mm:** lifting page (clock, heart rate, the next set's name in two lines); rest with the time round the edge;
  "Ready"; a record; run page (heart rate, zone, distance); paused; "Waiting for iPhone"; no heart rate; wrist down. 40 mm: the
  longest name.
- **iPhone:** lifting with the heart chip while a set is on, not only at rest; the run's road and numbers views with heart rate
  and zones, and the same two without; the chip's three states (joining, reading, tap to ask again).
- **iPad:** none. The sheet goes to Ollie before the release, and no task waits for his answer.

## Review focus
1. Health ends up holding two workouts because the helper's session was saved. Task 3.
2. The Watch walks out of range during rest: it still taps, and the iPhone's number disappears within 10 seconds. Tasks 3 and 4.
3. The iPhone's app is ended and starts again half way: it takes the same helper back, or lets it go. Task 4.
4. An old picture of the workout arrives after a newer one, and rest restarts. Task 2.
5. Rest ends and the wrist is tapped twice: by us, and by the iPhone's panel or alert, which Apple passes on to the Watch. Task 5.

## Files
New:
- `Sources/IronroadCore/Train/BesideMessage.swift`: the two messages and the reader
- `Apps/Shared/Train/BesideLink.swift`: the protocol and its scripted version
- `Apps/iOS/Train/PhoneBesideLink.swift`: asks the Watch, receives the mirrored session
- `Apps/watchOS/Train/WatchBesideSession.swift`, `WatchBesideScreen.swift`: the helper and its page
- Tests of the same names in `Tests/IronroadCoreTests/`, `AppsTests/iOS/`, `AppsTests/watchOS/`

Changed:
- `Apps/iOS/IronroadApp.swift` (the mirroring handler, set at launch), `Apps/watchOS/IronroadWatchAppDelegate.swift`
  (`handle(_:)`)
- `Apps/watchOS/Train/WatchWorkoutSession.swift`, `WatchTrainHost.swift`; the iPhone's workout, rest and run screens; slice 11's
  `RestEndVoice.swift`, `RestEndAnnouncer.swift` and the caller of `RunPanelPacing`; `HeartRateQueryScanTests.swift`; both privacy
  documents; `releases.json`

## Tasks
### Task 1: Read this plan again against the code of that day
- [ ] Claim the node, open the draft pull request, and correct this plan in its first commit. Check each:
  - Slice 6's `HeartRateSource`, `HeartZones.zone(beats:reference:constants:)`, `HeartZoneClock`, `SessionHeartRateSource` and
    `TrialRecord`, and slice 8's `WatchWorkoutKeeping` and `RestTap`. The zones and their clock are slice 6's: this slice only
    gives them readings.
  - Slice 6's `AppleWorkoutRecorder` holds an `HKWorkoutSession` on the iPhone. **Whether an iPhone may hold that and a mirrored
    Watch session at once is not proved** in Apple's headers or here. Task 3 finds out first; its fallback is written there.
  - Slice 11 is in before this one. `RestEndAnnouncer` has taken `LocalRestAlert`'s place in the store's `Services` and owns it;
    `RestEndVoice.choose` picks panel, notice or none; `RunPanelPacing` alerts on `tookTheLead` alone. The record is slice 4's
    `announcement`.
  - `parts` has no name for this slice. It uses `watch`, as slice 8 does, unless the programme has since given it one.
  - `CardioAwardStore.maximumHeartRate` and `restingHeartRate` are still where the iPhone keeps the player's two figures.
- [ ] `./scripts/test.sh` passes on the untouched branch. Draw the sheet, `python3 tools/art/validate_art.py`, send it to Ollie,
  go on. Commit.

### Task 2: The rules both ends share
**Files:** `BesideMessage.swift`, `BesideReaderTests.swift`. **Produces:**
```swift
public struct BesideState: Codable, Equatable, Sendable {          // iPhone to Watch: the whole picture, every time
    public static let version = 1
    public let v: Int; public let workoutID: String; public let revision: Int
    public enum Kind: String, Codable, Sendable { case lift, run, walk, row, ride }
    public let kind: Kind; public let startedAt: Date; public let pausedAt: Date?; public let activeSeconds: Double
    public struct Rest: Codable, Equatable, Sendable { public let startedAt: Date; public let endsAt: Date }
    public let rest: Rest?; public let next: String?; public let metres: Double?
    public let records: Int; public let overtakes: Int             // counts, so one that is missed is not replayed late
    public let ended: Bool }
public struct BesidePulse: Codable, Equatable, Sendable {          // Watch to iPhone
    public let v: Int; public let workoutID: String; public let beatsPerMinute: Int; public let at: Date }
public struct BesideReader: Sendable {
    public enum Tap: Equatable, Sendable { case record, overtake }
    public private(set) var state: BesideState?
    public mutating func take(_ data: Data) -> [Tap] }
```
An unknown `v`, another workout's ID or a revision not above the last is ignored. The first state a Watch sees never taps for what
is already counted. The Watch gives `rest` to slice 3's `RestRoad` and slice 8's `RestTap`.
- [ ] Failing `BesideReaderTests`: revision 7 then 6 keeps 7; records 0 then 1 taps once, and 1 again taps none; joining at
  records 3 taps none; two overtakes in one message tap once; `v` 2 is ignored; a state with a 200-character name is under 1,024
  bytes.
- [ ] `./scripts/test.sh --scratch-path "$SCRATCH/swiftpm" --filter BesideReaderTests`, expecting "cannot find 'BesideReader' in
  scope". Implement, run, read the count, commit.

### Task 3: The Watch helps, and leaves nothing behind
**Files:** `WatchBesideSession.swift`, `IronroadWatchAppDelegate.swift`, `AppsTests/watchOS/WatchBesideSessionTests.swift`.
**Consumes:** `WatchWorkoutKeeping`, `WatchTrainPresentation`. **Produces:**
```swift
@MainActor protocol BesideHelping: AnyObject {
    func asked(_ kind: BesideState.Kind) async -> Bool             // false when a workout of its own is on
    func received(_ data: Data); func linkLost(at: Date); func tick(now: Date) }
// WatchWorkoutKind gains `row, ride`, both indoors. WatchWorkoutKeeping gains the mirroring, so .heartRate and Apple's session stay in one file:
//     func mirror(received: @escaping (Data) -> Void, lost: @escaping () -> Void) async throws; func send(_ data: Data) async
```
`handle(_ workoutConfiguration:)` calls `asked`. It starts the session, mirrors it (`startMirroringToCompanionDevice`), sends
`BesidePulse` (`sendToRemoteWorkoutSession(data:)`), and on `ended`, on 15 minutes' silence, or on any error calls
`discardWorkout()`.
- [ ] **First, one hour, thrown away:** a paired iPhone and Watch simulator, a session on each, mirroring on. Write in the pull
  request what `HKError` or success came back. If the two cannot live together, the run (not the lift) uses a second `BesideLink`
  over `WCSession.sendMessageData` for both directions, through the one existing delegate in `ConnectionSettings.swift`, with the
  same messages.
- [ ] Failing tests with a scripted Apple session that records each call: `ended`, 15 minutes of silence, session failure and the
  app leaving each call discard once and finish never; silence of 14 minutes 59 seconds does not; own workout up returns false and
  starts nothing; Health refused shows the page with clock and rest and "No heart rate. Allow it in the Health app."; rest set and
  then the link lost still taps once at `endsAt`; a helper is never in `WatchKeptLifts` and calls no server route.
- [ ] Run with the Watch test command in slice 8's plan, device `sh-train-watch-beside Watch`. Implement, run, commit.

### Task 4: The iPhone asks, listens and forgets
**Files:** `BesideLink.swift`, `PhoneBesideLink.swift`, `IronroadApp.swift`, `AppsTests/iOS/PhoneBesideLinkTests.swift`.
**Produces:**
```swift
@MainActor protocol BesideLink: HeartRateSource {
    enum State: Equatable, Sendable { case none, asking, helping, lost }
    var state: State { get }
    func ask(_ state: BesideState) async; func send(_ state: BesideState) async; func end(_ state: BesideState) async }
@MainActor final class ScriptedBesideLink: BesideLink {}
```
`ask` runs only on an iPhone with a paired Watch that has Ironroad, using `HKHealthStore.startWatchApp(toHandle:)`.
`workoutSessionMirroringStartHandler` is set in `IronroadApp.init`, because iOS may start the app in the background to deliver it.
- [ ] Failing tests: no paired Watch never asks; ten seconds with no answer is `.none`, with nothing said; a pulse taken 11 s ago
  is not shown though it arrived now; a pulse for another workout is dropped; a disconnect keeps the last number until it is 10 s
  old, then none; a new store with a draft on disk takes a mirrored session with its ID and sends the whole state; with no draft
  it answers `ended`; two STARTs in a second ask once; Save returns before `end` does; a second device's workout never sees a
  pulse.
- [ ] Run the iPhone test command in slice 11's plan with this node's names. Implement, write link changes to the trial record,
  commit. Merge pull request 1; nothing calls it yet.

### Task 5: What the iPhone shows, and one tap for one event
**Files:** the workout, rest and run screens, the rest alert, the overtake alert's caller, `PhoneBesideScreensTests.swift`.
- The chip shows the newest of the Watch's reading and a strap's (`SessionHeartRateSource`); the Watch wins while both are fresh.
  With neither it is absent. It is green at rest once the reading is at or below the one at the start of the last set. Tapping it
  while `.lost` asks again.
- Zones need the player's maximum heart rate. Without it the number shows and the bars do not. Time with no reading belongs to no
  zone, so after a gap the five add up to less than the clock.
- **The end of rest:** `RestEndVoice.choose` gains `watchIsHelping: Bool`, and true gives `.none`. `RestEndAnnouncer` asks it
  again at each change of `state`: helping cancels the alert that was set, and lost sets one, panel or ordinary, for the time
  left. The panel still turns to "Rest is over". If the iPhone is asleep when the link goes it cannot; the Watch still taps from
  the date it holds.
- **An overtake:** while helping, `RunPanelPacing.next` is given `appIsActive: true`, so the panel updates and does not alert.
- [ ] Failing tests: `RestEndVoiceTests`, with the Watch helping and 2 s, 30 s or 150 s left, panel shown or not, is `.none` each
  time, and with it not helping every case of slice 11's stands; helping at the start of rest leaves no pending alert and no panel
  alert; lost with 40 s left leaves one, 40 s away; `tookTheLead` while helping with the app away changes the panel and alerts
  nothing; a run with no Watch has no empty space where the heart was; the chip at 118 with the last set begun at 120 is green,
  and at 121 is not; on an iPad width the chip is absent; preview XP is the same with and without readings, because distance
  decides it.
- [ ] Run, implement, compare each state with the boards and sheet, commit.

### Task 6: What the Watch shows
**Files:** `WatchBesideScreen.swift`, `WatchTrainHost.swift`, `AppsTests/watchOS/WatchBesideScreenTests.swift`.
- One page, no buttons that change the workout. It is the workout host's page, so slice 8's rules for arrivals hold. Its back
  control hides the page and keeps helping; TRAIN brings it back. A person can then start their own Watch workout: that lets the
  helper go first.
- [ ] Failing tests: Ready for 2 seconds, then the next name; a haptic at the end of rest once, and none if the state arrived 6 s
  after; a record and an overtake tap once each; "Waiting for iPhone" when the link reports it is gone, never from silence alone,
  because a locked iPhone has nothing to say during a set; a paused run does not count; the longest name at 162 points.
- [ ] Run, implement, compare, commit.

### Task 7: Drive both, and ship
- [ ] On a paired iPhone 17 Pro and Watch simulator with simulated heart rate, against the practice server: a lift with three
  rests, the Watch app ended in the second; a run with a pause, the iPhone app ended and opened again. After each: **one** workout
  in Health, **one** on the server, and none on the Watch.
- [ ] Privacy policy and audit: the Watch sends heart rate to your own iPhone during a workout; it is not kept there or sent on.
- [ ] The programme's "Done, for every slice", items 4 to 8; `make app-check-full` once on the branch.

## Server, storage and release notes
- No server change, migration, route or pinned count. The switch is `parts.watch`, owner only until slice 17: off means the iPhone
  never asks.
- Nothing new is stored.
- App only. An older Watch app never answers, which is the ordinary "no Watch" case.
- `releases.json`: "With your Watch on, your iPhone shows heart rate and your wrist feels rest end."

## Hands-on list (slice 17's plan already holds most of it; add what is missing)
1. Does START on a locked-away or asleep Watch open the page, and how many seconds until the first number.
2. A run on the iPhone with the Watch helping: do both sessions live for thirty minutes, and does Health hold one workout.
3. Leave the iPhone on a bench and walk 30 metres off during rest: one tap at the end, and the number returns on the way back.
4. The iPhone locked and the Watch helping: is the wrist tapped once, not twice, at the end of rest and at an overtake.
5. After the helper's session is thrown away, do its heart readings stay in Health? [ASSUMPTION] They do, because the Watch
   records them itself; nothing here depends on it.
6. Battery left on both after an hour.

## Left for later
- "Carry on here", logging a set from the Watch page during an iPhone workout, heart rate on iPad, a chest strap.
- Switching the helper off by itself while keeping Watch workouts on: a second switch only if Ollie misses it.
