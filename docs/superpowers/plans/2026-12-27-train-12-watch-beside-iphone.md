# Train 12: Watch beside iPhone

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement
> this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a workout started on the iPhone borrows the Watch: its heart rate comes to the iPhone, and the wrist feels rest end.

**After it, a player can** see their heart rate and the five zones on the iPhone while lifting or running, and on the iPad when their iPhone
is near, and put the device down between sets because the Watch taps when rest is over, at a record and at an overtake.

**Architecture:** at START the iPhone asks watchOS to open Ironroad on the paired Watch. The Watch runs an Apple workout session,
mirrors it to the iPhone, sends heart readings, and always throws its own session away. The iPhone sends one small picture of the
workout, whole each time, so a lost message is mended by the next. The Watch works out the end of rest from the stored date by
itself, so it taps even when the iPhone is asleep. Apple mirrors a Watch workout to an iPhone only, so an iPad's workout goes through the
player's iPhone nearby: the same two messages over Bluetooth, sealed, never through the server. Both links sit behind one protocol;
without it every screen looks as it did before this slice.

**Spec and programme links:** [programme](2026-12-27-train-0-programme.md), row 12, "Who saves" and "Heart zones";
[design](../specs/2026-12-27-train-in-ironroad-design.md), "Heart zones", "Watch"; the iPhone's and iPad's rest and run boards in
`design/contract/train/`, whose heart rate and zones are listed there under slice 12, and its `WatchRest`.

**Roadmap nodes** (area `shell`; `releaseExemption` as on the other Train nodes), one for each pull request, because `claim.py` will not
claim a node again once it is merged:
1. `sh-train-beside-link` (M; depends on `sh-train-run`, `sh-train-watch` and `nt-train-lock-screen-run`): rules, link and the
   adapters of iPhone and Watch, Tasks 1 to 4. Released `dark`, switched off by "no screen asks the Watch yet".
2. `sh-train-pad-beside` (M; depends on the first): the iPad's end, through the iPhone nearby, Task 4b. Released `dark` in the same way.
3. `sh-train-watch-beside` (M; depends on the second): the screens and the release, Tasks 5 to 7.

## Corrected against the code of 28 December 2026

Where this section and a task below differ, this section wins.

- **Dates in place of a count.** `BesideState.activeSeconds` said nothing of when it was counted, and changed every second. `countsFrom`
  takes its place: the time shown is the time since that instant, and `activeSeconds(at:)` works it out. `ActiveClock` gives it and `pausedAt`.
- **Who numbers the messages.** The link does, as each one goes out (`numbered`), so the numbers go up after the app has been closed too.
  A screen makes a `BesideState` from the `LiveWorkout` or the `RunBody` and leaves `revision` alone.
- **`BesideState.nothing`** (no workout ID, `ended`) is what an iPhone with no workout answers. A mirrored session does not say whose it is.
- **`BesideLinkState`** stands outside the protocol, because Swift has no types inside protocols. The protocol gains `latest`, and `heart(at:)`
  gives the reading while it is ten seconds old at most.
- **`WatchWorkoutKind` was never built.** The code says `WorkoutRecordingKind?`, where nil is a lift, and so do `asked` and `BesideState.recording`.
- **Health refused on the Watch.** Without leave to save workouts Apple gives no session, so there is no link and no page: the Watch does not help,
  and the iPhone hears nothing. Leave to read the heart is another question, whose answer Apple keeps from the app. With that refused the
  helper goes on, and its page says "No heart rate. Allow it in the Health app." when none has come for 30 seconds.
- **The helper has an Apple session of its own,** apart from the one the Watch's own workouts use. START on the Watch waits for the helper's
  to be thrown away first (`willStart`). It carries a mark where a workout's ID would be, so that after a crash it is known and thrown away.
- **Who is told what.** The link asks once for each workout. A Watch that shows itself late, or after the iPhone's app was closed, is told
  the workout in hand, or that there is none. `BesideHost.follow()` does this from the disk; Task 5 calls it after each change. `onWrite` and
  `moved` are one closure each and the Lock Screen's panel has both, so Task 5 has to share them.
- **When the iPhone is quiet at the end of rest (Tasks 5 and 6 as built).** Not merely while the Watch is `.helping`: nobody knows yet how soon
  a lost Watch is noticed, and an end that nobody tells is worse than two taps. The panel or the notice is set as without a Watch, and is
  taken back only when a reading was taken in the last ten seconds of the rest (`HeartRateReading.freshSeconds`, the same limit as for the
  figure on the page). An overtake goes by the same limit. A Watch that may not read the heart is never heard, so there are two taps.
- **What the trial must settle for it:** whether the iPhone, locked and in the background, is woken for the readings of a rest's last ten
  seconds; how often they come; how soon Apple says that a Watch has gone; and whether the notice, if both speak, is felt as a second tap.
- **`WatchBeside`** (iPhone and iPad) says when `BesideHost.follow()` is called. It adds itself to `onWrite` and `moved` after the panel. The Watch
  is asked once the app is in front with an unfinished workout, never by an app that iOS opened unseen.
- **The first asking shows nothing.** The grey heart with dots is only for asking again. A run has no grey heart: going on after a pause asks.
- **`WatchFirstHeart`** goes by the link's `latest` and not by its stream, which has one listener and may be the iPad's.
- **The heart during a set** stands between last time's XP and the total, on iPhone and iPad (`SetsHeart`). It is left out where it has no room.
- **On the Watch** `WatchBesideFace` chooses the page. TRAIN opens by itself when the iPhone asks, but not over a result or a page the player opened.
- **The iPhone's own workout comes first.** `ask` does nothing for another device's workout while the iPhone has one of its own, and `send`
  and `end` do nothing for any workout but the one the link holds. Task 4b's relay goes through these.
- **Nothing is sent only to say that the iPhone is still there.** Fifteen minutes with no change to the workout, a paused run for example, let
  the Watch go. The trial or a real workout may show that to be too soon.
- **The trial record** is one file with one writer on each device (`TrialRecordFile.shared`). The Watch's goes to its iPhone
  (`sh-train-watch-record`). Link changes are written on each device, each under the workout they are about, with no heart rate.
- **Checked against Apple's own pages, 28 December 2026** (`docs/operations/2026-12-28-watch-link-against-apple.md`). The Watch asks for
  Health as its app opens, before any workout. The Watch app names the `audio` background mode, which its taps need. The iPhone's notice
  of a rest is silent on the Watch only where the Watch taps for that rest itself. A request to mirror, or a message, that Apple never
  answers holds nothing up: the Watch looks every 15 seconds until it hears the iPhone, and the iPhone sends again after 5.
- **The trial** on paired simulators had not been held when this was written. What it must settle is in the pull request of
  `sh-train-beside-link`. Apple's part stands behind `WatchCalling` on the iPhone and `WatchWorkoutKeeping` on the Watch.

## Constraints
- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and timings
  from `source/`. Where this plan and a board differ, the board wins. A fresh agent who built none of it compares each screen; the
  builder never records a verdict.
- **The Watch never saves, posts or counts a workout it is helping with.** It ends with `discardWorkout()` in every path.
- **The iPhone never waits.** START, logging, rest and Save do not depend on the Watch being worn, awake, near or allowed.
- A Watch already doing its own workout is not disturbed: it answers nothing.
- A reading is shown for **10 seconds** (slice 6's rule), judged by the time it was taken, not when it arrived.
- One tap for one event. While the Watch is helping, the Lock Screen panel changes without a sound and the ordinary rest alert is
  not set, for the end of rest and for an overtake.
- The Watch gives up and discards after **15 minutes** without a word from the iPhone; the iPhone gives up on an answer after **10
  seconds** and says nothing about it.
- A message is at most **1 KB**, sent on change and never more than once a second. Apple allows 100 KB in ten seconds.
- **The iPad's reading comes through the player's own iPhone,** near and with the switch on (Task 4b). The iPhone passes messages on
  and keeps nothing.
  Its own workout always comes first. With no iPhone near, the iPad shows a strap's or earphones' reading if there is one, else no
  heart rate and no
  empty place for it.
- `.heartRate` only in the files `HeartRateQueryScanTests` names. Heart readings are not written to the draft, the server, the log
  or the trial record.

- New words go in `WorkoutLogCopy` for lifting and slice 6's `RunCopy` for moving, so the copy test reads them.

## Pictures to draw first
Drawn on the canvas first, so that they join the contract under slice 12 (source, picture, device, what must be there), and gathered on
one sheet, `design/concepts/train/13-watch-beside-iphone.png`. Sent to Ollie as they are made; the work goes on.
- **Watch, 46 mm:** lifting page (clock, heart rate, the next set's name in two lines); rest with the time round the edge;
  "Ready"; a record; run page (heart rate, zone, distance); paused; "Waiting for iPhone"; no heart rate; wrist down. 40 mm: the
  longest name.
- **iPhone:** the Settings row "Heart rate on your iPad", off, on and with Bluetooth refused; lifting with the heart chip while a
  set is on, not only at rest; the run's road and numbers views with heart rate
  and zones, and the same two without; the chip's three states (joining, reading, tap to ask again).
- **iPad:** only what the boards do not draw: rest and the run in a tall and a narrow window with heart rate and zones, and the same two
  without.

## Review focus
1. Health ends up holding two workouts because the helper's session was saved. Task 3.
2. The Watch walks out of range during rest: it still taps, and the iPhone's number disappears within 10 seconds. Tasks 3 and 4.
3. The iPhone's app is ended and starts again half way: it takes the same helper back, or lets it go. Task 4.
4. An old picture of the workout arrives after a newer one, and rest restarts. Task 2.
5. Another person's iPad in the same gym reads this heart rate. Task 4b, `anotherIPadReadsNothing`.
6. Rest ends and the wrist is tapped twice: by us, and by the iPhone's panel or alert, which Apple passes on to the Watch. Task 5.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **Lines that fall due now on screens already built:** `PadRestEnd` (heart-green); `PadRestMid` (heart-green); `PadRestStart`
  (heart-rate); `PadRunPlain` (zones-backdrop, zones-grow, heart-large); `RestCable` (heart-green); `RestRoadMid` (heart-chip);
  `Run` (heart); `RunPlain` (zones-backdrop, zones-grow, heart-large).
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 12. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files
New:
- `game/sources/IronroadCore/Train/BesideMessage.swift`: the two messages and the reader
- `app/sources/Shared/Train/BesideLink.swift`: the protocol and its scripted version
- `app/sources/iOS/Train/PhoneBesideLink.swift`: asks the Watch, receives the mirrored session
- `game/sources/IronroadCore/Train/NearbyParcel.swift`: sealing, cutting into pieces and joining again
- `app/sources/iOS/Train/PadBesideLink.swift` (the iPad's end), `NearbyRelay.swift` (the iPhone's), `NearbyKey.swift` (the shared key)
- `app/sources/watchOS/Train/WatchBesideSession.swift`, `WatchBesideScreen.swift`: the helper and its page
- Tests of the same names in `game/tests/IronroadCoreTests/`, `app/tests/iOS/`, `app/tests/watchOS/`

Changed:
- `app/sources/iOS/IronroadApp.swift` (the mirroring handler, set at launch), `app/sources/watchOS/IronroadWatchAppDelegate.swift`
  (`handle(_:)`)
- `app/sources/watchOS/Train/WatchWorkoutSession.swift`, `WatchTrainHost.swift`; the iPhone's workout, rest and run screens; slice 11's
  `RestEndVoice.swift`, `RestEndAnnouncer.swift` and the caller of `RunPanelPacing`; `WatchTrainProof.swift` and slice 1's own
  `--ironroad-train-state` list; `HeartRateQueryScanTests.swift`; both Settings screens; `project.yml`,
  `tools/scripts/prepare_testflight.py` with its test, and the baseline of
  `tools/scripts/verify-push-build-metadata.py`; both privacy documents; decision 25; `releases.json`

## Tasks
### Task 1: Read this plan again against the code of that day
- [ ] Claim `sh-train-beside-link`, open the draft pull request, and correct this plan in its first commit. Check each:
  - Slice 6's `HeartRateSource`, `HeartZones.zone(beats:reference:constants:)`, `HeartZoneClock`, `SessionHeartRateSource` and
    `TrialRecord`, and slice 8's `WatchWorkoutKeeping`, `WatchWorkoutKind` and `RestTap`. The zones and their clock are slice 6's:
    this slice only gives them readings.
  - Slice 6's `AppleWorkoutRecorder` holds an `HKWorkoutSession` on the iPhone. **Whether an iPhone may hold that and a mirrored
    Watch session at once is not proved** in Apple's headers or here. Task 3 finds out first; its fallback is written there.
  - Slice 11 is in before this one. `RestEndAnnouncer` has taken `LocalRestAlert`'s place in the store's `Services` and owns it;
    `RestEndVoice.choose` picks panel, notice or none; `RunPanelPacing` alerts on `tookTheLead` alone. The record is slice 4's
    `announcement`.
  - Slice 3's `RestRoad.phase` and `.light` take the two dates as well as a `LiveWorkout.Rest`. If only the second was built, add the
    date form there and let the old one call it: a helper Watch has no `Rest`.
  - `parts` has no name for this slice. It uses `parts[.watch]`, as slice 8 does.
  - Whether slices 14 and 15 are in. If they are, Task 5 also asks for a row and a ride; if not, those slices ask when they come.
  - `CardioAwardStore.maximumHeartRate` and `restingHeartRate` are still where the iPhone keeps the player's two figures.
- [ ] `./tools/scripts/test.sh` passes on the untouched branch. Draw the states, `python3 tools/art/validate_art.py`, send them to Ollie,
  go on. Commit.

### Task 2: The rules both ends share
**Files:** `BesideMessage.swift`, `BesideReaderTests.swift`. **Produces:**
```swift
public struct BesideState: Codable, Equatable, Sendable {          // iPhone to Watch: the whole picture, every time
    public static let version = 1
    public let v: Int; public let workoutID: String; public let revision: Int
    public enum Kind: String, Codable, Sendable { case lift, run, walk, row, ride }
    public let kind: Kind; public let isIndoor: Bool               // a lift and a row always; a run, walk or ride as it was set
    public let startedAt: Date; public let pausedAt: Date?; public let activeSeconds: Double
    public struct Rest: Codable, Equatable, Sendable { public let startedAt: Date; public let endsAt: Date }
    public let rest: Rest?; public let next: String?; public let metres: Double?
    public let records: Int; public let overtakes: Int             // counts, so one that is missed is not replayed late
    public struct Race: Codable, Equatable, Sendable {             // slices 14 and 15 fill it, on an iPhone only; nil for all else
        public struct Mark: Codable, Equatable, Sendable { public let skill: Skill, level: Int, atMetres: Double, isReached: Bool }
        public let plannedMetres, metresPerSecond, cadence: Double?
        public let ghostName: String?, ghostMetres, ghostMetresPerSecond: Double?
        public let levels: [Mark] }                                // four at most, the nearest
    public let race: Race?
    public let ended: Bool }
public struct BesidePulse: Codable, Equatable, Sendable {          // Watch to iPhone
    public let v: Int; public let workoutID: String; public let beatsPerMinute: Int; public let at: Date }
public struct BesideReader: Sendable {
    public enum Tap: Equatable, Sendable { case record, overtake }
    public private(set) var state: BesideState?
    public mutating func take(_ data: Data) -> [Tap] }
```
An unknown `v`, another workout's ID or a revision not above the last is ignored. The first state a Watch sees never taps for what
is already counted. The Watch gives `rest`'s two dates to slice 3's `RestRoad.phase(startedAt:endsAt:now:)` and
`.light(startedAt:endsAt:now:)`, and `endsAt` to slice 8's `RestTap.isDue`.
- [ ] Failing `BesideReaderTests`: revision 7 then 6 keeps 7; records 0 then 1 taps once, and 1 again taps none; joining at
  records 3 taps none; two overtakes in one message tap once; `v` 2 is ignored; a state with a 200-character name (cut to 80), a
  full `race` with
  four marks and a ghost's name of 60 is under 1,024 bytes; a state with no `race` key still reads.
- [ ] Slice 8's `PT BesideReaderTests` with this node's `N`, expecting "cannot find 'BesideReader' in
  scope". Implement, run, read the count, commit.

### Task 3: The Watch helps, and leaves nothing behind
**Files:** `WatchBesideSession.swift`, `IronroadWatchAppDelegate.swift`, `app/tests/watchOS/WatchBesideSessionTests.swift`.
**Consumes:** `WatchWorkoutKeeping`, `WatchTrainPresentation`. **Produces:**
```swift
@MainActor protocol BesideHelping: AnyObject {
    func asked(_ kind: WatchWorkoutKind) async -> Bool             // false when a workout of its own is on
    func received(_ data: Data); func linkLost(at: Date); func tick(now: Date) }
// WatchWorkoutKind gains `row, ride(indoor: Bool)`. A row is always indoors. WatchWorkoutKeeping gains the mirroring, so .heartRate and Apple's session stay in one file:
//     func mirror(received: @escaping (Data) -> Void, lost: @escaping () -> Void) async throws; func send(_ data: Data) async
```
`handle(_ workoutConfiguration:)` makes the kind from the configuration's activity and its indoor or outdoor place, and calls `asked`.
It starts the session, mirrors it (`startMirroringToCompanionDevice`), sends `BesidePulse` (`sendToRemoteWorkoutSession(data:)`), and
on `ended`, on 15 minutes' silence, or on any error calls `discardWorkout()`.
- [ ] **First, one hour, thrown away:** a paired iPhone and Watch simulator, a session on each, mirroring on. Write in the pull
  request what `HKError` or success came back. If the two cannot live together, the run (not the lift) uses a second `BesideLink`
  over `WCSession.sendMessageData` for both directions, through the one existing delegate in `ConnectionSettings.swift`, with the
  same messages.
- [ ] Failing tests with a scripted Apple session that records each call: `ended`, 15 minutes of silence, session failure and the
  app leaving each call discard once and finish never; silence of 14 minutes 59 seconds does not; own workout up returns false and
  starts nothing; Health refused shows the page with clock and rest and "No heart rate. Allow it in the Health app."; rest set and
  then the link lost still taps once at `endsAt`; a helper is never in `WatchKeptLifts` and calls no server route; an outdoor cycling
  configuration is `.ride(indoor: false)`, an indoor one `.ride(indoor: true)`, rowing `.row`.
- [ ] Run with slice 8's `WT` and this node's `N`. Implement, run, commit.

### Task 4: The iPhone asks, listens and forgets
**Files:** `BesideLink.swift`, `PhoneBesideLink.swift`, `IronroadApp.swift`, `app/tests/iOS/PhoneBesideLinkTests.swift`.
**Produces:**
```swift
@MainActor protocol BesideLink: HeartRateSource {
    enum State: Equatable, Sendable { case none, asking, helping, lost }
    var state: State { get }
    func ask(_ state: BesideState) async; func send(_ state: BesideState) async; func end(_ state: BesideState) async }
@MainActor final class ScriptedBesideLink: BesideLink {}
```
`ask` runs only on an iPhone with a paired Watch that has Ironroad, using `HKHealthStore.startWatchApp(toHandle:)` with a configuration
made from the state's `kind` and `isIndoor`.
`workoutSessionMirroringStartHandler` is set in `IronroadApp.init`, because iOS may start the app in the background to deliver it.
- [ ] Failing tests: no paired Watch never asks; ten seconds with no answer is `.none`, with nothing said; a pulse taken 11 s ago
  is not shown though it arrived now; a pulse for another workout is dropped; a disconnect keeps the last number until it is 10 s
  old, then none; a new store with a draft on disk takes a mirrored session with its ID and sends the whole state; with no draft
  it answers `ended`; two STARTs in a second ask once; Save returns before `end` does; a second device's workout never sees a
  pulse.
- [ ] Run slice 1's `APP` with this node's `N`. Implement, write link changes to the trial record on both ends (slice 8 already sends
  the Watch's to the iPhone), commit.

### Task 4b: The iPad, through the iPhone nearby
**Files:** `NearbyParcel.swift`, `NearbyKey.swift`, `NearbyRelay.swift`, `PadBesideLink.swift`, `project.yml`, the release scripts;
`NearbyParcelTests.swift`, `app/tests/iOS/NearbyRelayTests.swift`, `PadBesideLinkTests.swift`. **Produces:**
```swift
public enum NearbyParcel {                                         // CryptoKit's ChaChaPoly; a new nonce each time
    public static func pieces(_ message: Data, key: SymmetricKey, limit: Int) throws -> [Data]      // each: message number, piece, of how many
    public struct Joiner: Sendable { public init(key: SymmetricKey); public mutating func take(_ piece: Data) -> Data? } }  // nil: not whole, or not ours
@MainActor final class PadBesideLink: BesideLink {}                // Bluetooth central: writes BesideState, hears BesidePulse
@MainActor final class NearbyRelay { init(watch: any BesideLink, hasOwnWorkout: @escaping () -> Bool) }  // Bluetooth peripheral on the iPhone
```
- **The switch** is one row on the iPhone, Settings, Workouts: "Heart rate on your iPad", shown with `parts[.watch]` on and a Watch paired.
  On makes a key in the Keychain with `kSecAttrSynchronizable`, so that the player's own iPad gets it through iCloud Keychain, and asks for
  Bluetooth. Off deletes the key. The iPad looks only while a key is there, so nobody else is ever asked for Bluetooth.
- The iPhone advertises one service of our own, with no name, and `bluetooth-peripheral` joins its `UIBackgroundModes` so that it is
  found in a pocket.
  `NSBluetoothAlwaysUsageDescription`, one sentence for this and for slices 14 and 15: "Ironroad uses Bluetooth to pass your Watch's heart
  rate from your iPhone to your own iPad, and to read the gym machine you pick." Slice 14 adds its own mode and leaves the words.
- An iPad's state makes the relay `ask` the Watch as for a workout of the iPhone's own. It answers nothing while the iPhone or the
  Watch has a
  workout of its own, and lets the iPad go when one starts. Each pulse is passed on with its own time, so the 10-second rule holds.
- `ended`, or 15 minutes' silence, ends it, as in Task 3. The iPad's rest and records then tap the wrist by the same rules.
- **As built, 28 December 2026** (where it differs from the lines above, this wins):
  - The key is each player's own: its Keychain account is a hash of `accountScope`, so a family's shared iPad reads only the heart of the
    player signed in on it. No entitlement is needed: iPhone and iPad are one app with one Keychain group.
  - A parcel also holds when it was sealed, and opens for a minute. Its length goes up in steps of 256 bytes, or 99 beats could be told from 100.
  - The iPhone's first word to whoever listens is a sealed nothing. An iPad that can open it knows its own iPhone by it, and only then says
    anything. A stranger's iPhone is let go after five seconds. A reading is sent to the iPad whose workout it is and to no other.
  - `NearbyRadio` stands between the rules and Bluetooth, with `BluetoothHost` (iPhone), `BluetoothSeeker` (iPad) and a scripted one in the tests.
  - The iPad says `.helping` only once a reading has come, and `.lost` after 20 seconds without one, so it falls back to its own end-of-rest alert.
    Its state is said again every five minutes, for a long set. The iPhone asks a silent Watch again once a minute at most.
  - An iPad out of reach keeps the Watch for two minutes. The iPhone then ends that workout with its own ID, and asks again when the iPad is back.
  - The switch counts only on the iPhone where it was turned on. It is `NearbyHeart`; its row stands under the Lock Screen's.
  - The row is shown since `sh-train-pad-heart-shown` (28 December 2026), which also drew it: boards `SettingsHeartOff`, `SettingsHeartOn` and
    `SettingsHeartRefused`. An iPad that is looking when the switch goes off stops within a second of the key going.
- [ASSUMPTION] An iPhone woken by Bluetooth in the background may open the Watch app (`startWatchApp`). No simulator has Bluetooth, so the
  hands-on list proves it. If it may not, the row's second line says "Keep Ironroad open on your iPhone."
- [ ] Failing `NearbyParcelTests`: a message of 1,024 bytes in pieces of 180 joins again; out of order too; a piece lost gives nothing and
  the next message still joins; another key gives nothing. `NearbyRelayTests` and `PadBesideLinkTests` on a scripted radio:
  `anotherIPadReadsNothing`; an iPad shows a pulse 9 s old and not one 11 s old; the iPhone's own workout refuses, and starting one lets go;
  no key never starts the radio; a pulse for another workout is dropped; START, a set and Save on the iPad never wait for it; nothing is
  written on the iPhone.
- [ ] Failing test in `tools/scripts/tests/test_prepare_testflight.py` for the mode and the words. Implement, run, commit. Merge pull request 1,
  which nothing calls yet, and release its node `dark`.

### Task 5: What the iPhone shows, and one tap for one event
**Files:** the workout, rest and run screens, the rest alert, the overtake alert's caller, `PhoneBesideScreensTests.swift`.
- The chip shows the newest of the Watch's reading and a strap's (`SessionHeartRateSource`); the Watch wins while both are fresh.
  With neither it is absent. On iPhone and iPad alike, where each board draws it. It is green at rest once the reading is at or
  below the one at the start of the last set. Tapping it
  while `.lost` asks again.
- Zones need the player's maximum heart rate. Without it the number shows and the bars do not. They appear with the first reading. **The
  five always add up to the run's clock:** time below zone 1, and time before the first reading, counts in zone 1, and time without a
  reading later stays in the last zone. That is slice 6's `HeartZoneClock`; nothing here counts for itself.
- **The end of rest:** `RestEndVoice.choose` gains `watchIsHelping: Bool`, and true gives `.none`. `RestEndAnnouncer` asks it again at
  each change of `state`: helping cancels the alert that was set, and lost sets one, panel or ordinary, for the time left. The panel
  still stands at 0:00 beside the next set. If the iPhone is asleep when the link goes it cannot; the Watch still taps from the date
  it holds.
- **An overtake:** while helping, `RunPanelPacing.next` is given `appIsActive: true`, so the panel updates and does not alert.
- [ ] Failing tests: `RestEndVoiceTests`, with the Watch helping and 2 s, 30 s or 150 s left, panel shown or not, is `.none` each
  time, and with it not helping every case of slice 11's stands; helping at the start of rest leaves no pending alert and no panel
  alert; lost with 40 s left leaves one, 40 s away; `tookTheLead` while helping with the app away changes the panel and alerts
  nothing; a run with no Watch has no empty space where the heart was; the chip at 118 with the last set begun at 120 is green,
  and at 121 is not; on an iPad the chip and the zones stand at 1194×834, 834×1194 and 507×834 with a scripted link and are absent
  without one; 60 s before the first reading, 100 s in zone 3 and 30 s with none
  read 1:00 in zone 1 and 2:10 in zone 3, 3:10 in all; preview XP is the same with and without readings, because distance
  decides it.
- [ ] Run, implement, mend against the boards, commit.

### Task 6: What the Watch shows
**Files:** `WatchBesideScreen.swift`, `WatchTrainHost.swift`, `app/tests/watchOS/WatchBesideScreenTests.swift`.
- One page, no buttons that change the workout. It is the workout host's page, so slice 8's rules for arrivals hold. Its back
  control hides the page and keeps helping; TRAIN brings it back. A person can then start their own Watch workout: that lets the
  helper go first.
- [ ] Failing tests: Ready for 2 seconds, then the next name; a haptic at the end of rest once, and none if the state arrived 6 s
  after; a record and an overtake tap once each; "Waiting for iPhone" when the link reports it is gone, never from silence alone,
  because a locked iPhone has nothing to say during a set; a state from an iPad (no `race`) shows heart rate and time; a paused run
  does not count; the longest name at 162 points.
- [ ] Run, implement, mend against its boards, commit.

### Task 7: Drive both, and ship
- [ ] On a paired iPhone 17 Pro and Watch simulator with simulated heart rate, against the practice server: a lift with three
  rests, the Watch app ended in the second; a run with a pause, the iPhone app ended and opened again. After each: **one** workout
  in Health, **one** on the server, and none on the Watch.
- [x] Privacy policy and audit: the Watch sends heart rate to your own iPhone during a workout, and the iPhone passes it to your own
  iPad if you
  turn that on. It is kept on neither and never goes to the server.
- [ ] Add to slice 8's dated note under decision 25: "The same two taps, and one for passing the ghost, come while the Watch helps a
  workout started on the iPhone."
- [ ] Do the steps in "The contract for this slice", on the iPhone, the iPad and the Watch. The heart rate and zones on slice 3's,
  6's and 7's
  boards are this slice's lines, so those boards get a new verdict. Then the programme's "Done, for every slice", items 4 and 6 to 9.

## Server, storage and release notes
- No server change, migration, route or pinned count. The switch is `parts[.watch]`, owner only until slice 17: off means the iPhone
  never asks.
- Nothing new is stored but one key in the player's own Keychain.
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
7. A lift on the iPad with the iPhone locked in a pocket and the Watch on: does the Watch app open by itself, how long until the
   first number, does it
   last an hour, and is the wrist tapped at the end of rest. The same with the iPhone left at home: nothing is missing and nothing waits.

## Left for later
- "Carry on here", logging a set from the Watch page during an iPhone workout.
- Switching the helper off by itself while keeping Watch workouts on: a second switch only if Ollie misses it.
