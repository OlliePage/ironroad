# Train 06: Record a run

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ironroad records a run or a walk itself, saves it to Apple Health, and is paid for it once.

**After it, a player can** press Run, set off with the iPhone locked in a pocket, see distance, pace, splits and XP, pause,
finish, and watch the XP land. On an iPad, or indoors, they do the same with a clock and type the distance at the end. Lifts
logged on the iPhone or iPad now reach Apple Health too.

**Architecture:** a pure run (clock, distance filter, splits, preview, save steps) in `Sources/IronroadCore/Train/`. A live run in
`Apps/Shared/Train/` drives it and writes it to disk. Apple's session, GPS and heart rate sit behind three protocols, each with a
scripted version. The finished run goes through today's `POST /activities/health`; a separate route then keeps its distance track.

**Spec and programme links:** [design](../specs/2026-12-27-train-in-ironroad-design.md), Running, Finishing and Saving.
[Programme](2026-12-27-train-0-programme.md), row 6. Boards: `design/concepts/train/02-run-and-timed-hold.png` (numbers view),
`02b-run-paused-and-finished.png`, `02c-pick-any-past-run.png` ("How far" and START only), `05-ipad.png`.
"Slice 1's" and "slice 2's" names below are those of plans 01 and 02.

**Roadmap node:** `sh-train-run` (new; area `shell`, size L; depends on slice 2's node). **Pull requests:** 6a server (Tasks 3 to
5), 6b recorder with no screen (6 to 13), 6c screens and release (14 to 17).

## Constraints

- Ollie said yes on 27 December 2026 to saving workouts to Apple Health and to keeping a run's distance every ten seconds on the
  server. This widens decision 16 by the distance track and nothing else.
- No latitude, longitude, altitude or heart rate leaves the device, or enters a log, the trial record, a fixture or a test name.
- Recording appears on iOS 26 and later (`HKWorkoutSession(healthStore:configuration:)` and `HKLiveWorkoutBuilder` start there on
  iPhone and iPad). On iOS 18 to 25 the Run tile is absent. The deployment target stays 18.
- `workout-processing` is never added to the iPhone's background modes. `location` is.
- One distance figure: the number on screen, the one in Health, the one paid and the one in the track are the same.
- No ghost, road, strip or view switch here. They are slice 7. No map. No Lock Screen panel (slice 11). Heart rate from a Watch is
  slice 12; here it comes only from a strap or earphones joined to the iPhone, and its place is empty otherwise.
- Copy: "Outdoor run", "Indoor run", "Outdoor walk", "Indoor walk"; "XP waiting"; "Looking for you"; "How far did you go?".

## Pictures to draw first

| Device | Undrawn states |
|---|---|
| iPhone | Set-up: Run or Walk, Outdoor or Indoor, a set distance and "No distance". Numbers view with no ghost, no heart rate and no strip. "Looking for you" before the first fix. Clock only, no distance source. Paused with no ghost controls. Finish asking for the distance. Finish with "XP waiting" and no signal. Discard question. Location refused, Health refused (one line each on set-up) |
| iPad | Set-up. Clock view wide, tall and narrow. Paused. Finish asking for the distance. After saving |
| Both | The finish when Ironroad's own run must wait for "Same activity?". Settings row "Send trial record" |

Art pieces: `far.png`, `ground.png` and `run-paused.png` from `design/concepts/train/art/`, cleaned to the checklist, for the
still finish picture only.

## Review focus

1. Standing at a crossing for three minutes: GPS wander must add nothing, and the XP figure must not tick down. Tasks 7 and 8.
2. The app dies between Health's save and the server's answer. The same run must be sent once, under one ID. Task 9,
   `resumesFromEveryStep`.
3. The first fix is 60 m wrong and the second is right. No first-second jump. Task 7, `theFirstFixIsNeverDistance`.
4. A Watch app and Ironroad both record the same run, with ends 20 seconds apart. Asked, not paid twice, and the finish says so
   when Ironroad's copy came second. Task 3; Task 9, `asksInsteadOfPouring`.
5. Finish pressed, two minutes reading the screen, then Keep going. Those two minutes are a pause. Task 6, `finishIsAPause`.

## Files

- New in `Sources/IronroadCore/Train/`: `ActivityTrack.swift`, `ActiveClock.swift`, `RunBody.swift`, `RunDistanceFilter.swift`,
  `RunSplits.swift`, `RunPreview.swift`, `HeartZones.swift`, `RunSaveStep.swift` (with `SavedWorkout`), `TrialRecord.swift`.
- New in `Sources/IronroadPersistence/`: `SQLiteActivityTrackStore.swift`.
- New in `Sources/IronroadServer/`: `ActivityTrackRoutes.swift`, `ActivityTrackStore.swift` (protocol).
- New in `Apps/Shared/Train/` (the Watch builds these too): `WorkoutRecorder.swift`, `RaceDistanceSource.swift`,
  `HeartRateSource.swift` (protocols), `ScriptedRun.swift` (all three scripted), `LiveRun.swift`, `RunSender.swift`,
  `RecordedRuns.swift`, `RouteFile.swift`, `TrialRecordFile.swift`, `ActivityTrackClient.swift`.
- New in `Apps/iOS/Train/`: `AppleWorkoutRecorder.swift`, `GPSDistanceSource.swift`, `SessionHeartRateSource.swift`,
  `LiftHealthWriter.swift`, `TrainRunSetUp.swift`, `TrainRunNumbers.swift`, `TrainRunPaused.swift`, `TrainRunFinish.swift`.
- New in `Apps/iOS/Pad/`: `PadTrainRun.swift`.
- Changed: `Sources/IronroadCore/ActivityMatching.swift`, `ActivityReceipts.swift`;
  `Sources/IronroadPersistence/SQLiteActivityIdentity.swift`, `SQLiteHealthActivityStore.swift`, `SQLiteActivityReceipts.swift`,
  `Database.swift`, `AccountTableManifest.swift`; `Sources/IronroadServer/WebhookRouter.swift`, `ServerStores.swift`,
  `ServerComposition.swift`; slice 1's `TrainRoutes.swift`, `LiveWorkoutDraft.swift`, `LiveWorkoutFiles.swift`,
  `LiveWorkoutStore.swift`, `LiveWorkoutHost.swift`; `Apps/iOS/PhoneOutcomeInbox.swift` (`isRecordedHere`),
  `Apps/iOS/Pad/PadWindow.swift` (recovery), `Apps/iOS/SettingsScreen.swift`, `Apps/iOS/Pad/PadSettingsDetail.swift`;
  `QAServerConfiguration.swift` and `fly.toml` (the switch); `docs/product/2026-09-06-grill-session-decisions.md` (decision 16);
  `project.yml`; `scripts/prepare_testflight.py`; `scripts/verify-push-build-metadata.py`;
  `Tests/IronroadCoreTests/HeartRateQueryScanTests.swift`; `docs/product/2026-12-22-privacy-policy.md`,
  `2026-12-22-privacy-audit.md`.

## Tasks

### Task 1: Read this plan again against that day's code

- [ ] Slice 1: `LiveWorkoutDraft` and its `Reading`, `LiveWorkoutFiles`, `LiveWorkoutStore`, `LiveWorkoutHost`,
  `WorkoutCoverPolicy`, `TrainPlayerFigures`, `GET /train/figures`, `LogBadge`, `IRONROAD_TRAIN_PARTS`. Slice 2: `claimResult`,
  `releaseClaim`, `isRecordedHere`, `owesPour`, `WorkoutFinishSummary`, `WorkoutPourScreen`, `closeFinish`.
- [ ] The next free migration number (v95 is slice 1's; v96 is the first guess here) and the pinned route count in
  `PlayerRouteAccessTests.swift` and `WatchKeyRouteTests.swift` (87 on 27 December 2026; slice 1 makes it 91, slice 5 raises it).
- [ ] `SQLiteHealthActivityStore.answerToARepeat`, `resolveActivity`, `readMatchCandidates`, `rematchLeftoverRecords` and
  `sameOuting` still behave as Task 3 says. `ScoringVersion.supported(id:)` still knows the version the server stamps.
- [ ] If slice 8 merged first, it took `HeartRateSource`, `HeartRateReading` and `SavedWorkout` word for word from Task 6: use its
  files.
- [ ] Correct the plan in place, commit it, claim `sh-train-run`.

### Task 2: The pictures

- [ ] Draw the table above, pass `python3 tools/art/validate_art.py`, send Ollie one sheet before the release. No task waits for
  an answer; a change he asks for is made when it comes.

### Task 3: Two Apple Health recordings of one run ask first

**Files:** `ActivityMatching.swift`, `SQLiteActivityIdentity.swift`, `SQLiteHealthActivityStore.swift`, `ActivityReceipts.swift`,
`SQLiteActivityReceipts.swift`; tests `Tests/IronroadCoreTests/ActivityMatchingTests.swift`,
`Tests/IronroadPersistenceTests/SQLiteHealthActivityStoreTests.swift`.

**Produces:**
```swift
extension ActivityMatching {
    /// Overlap divided by the SHORTER of the two windows. Nobody runs twice at once, so a short one inside a long one asks too.
    public static func sharedTime(_ a: ActivityRecord, _ b: ActivityRecord) -> Double   // 0...1
    public static let sameSourceShare = 0.95
    public static func sameSourceDouble(newcomer: ActivityRecord, standing: [Candidate]) -> Candidate?
}
```
Rule: both `.health`, same activity, different record IDs, share at least 0.95. The greatest share wins, then the smaller record
ID. Order in the store: same ID or `sameOuting` (two seconds, as today) answers `duplicate`; then this rule files the newcomer as
`pending` on the standing record's activity, unpaid; then today's `decide`. Standing records are `founding`, `linked` or
`separated`, since all three are paid or stand for a paid one; deleted and pending ones never count. They need a read of their
own, because `readMatchCandidates` leaves out records from the newcomer's own source. `rematchLeftoverRecords` calls the same
function. The two answers use today's route: "same" pays the activity once, by the richer record (the first one when they are
equal, as `payingRecord` rules today), and "separate" founds the second one's own activity.

- [ ] Failing tests. `sharedTime`: 30:00 against 28:30 inside it gives 1.0; 1,800 s each, 90 s apart gives exactly 0.95 and asks;
  91 s apart does not. Store: run A 5,000 m paid, copy B 20 s later at each end and 5,100 m comes back `.recorded` with `linkState
  == .pending`, no skill total changed and one open question; answering "same" leaves totals unchanged; answering "separate" adds
  B's XP; after "separate", a third copy C asks too; a walk at the same times is recorded and paid; deleting A then rematches B and
  pays it once.
- [ ] Three existing `SameOutingTests` change on purpose, and their names say so: `howFarApartTheTimesMayBe` (2.1, −2.1 and 3 s now
  ask), `howFarApartTheDistancesMayBe` and `aCorrectedDistance` (the second is stored but asked about, not paid), and
  `whichOfTwoIsMeant`, which must answer "separate" before it deletes the second ride.
- [ ] Copy test: with one Hevy record, `questionDetail` is unchanged. With both from Health it is a new
  `questionDetailTwoApps`, "Two apps recorded something like this. It counts once until you choose.", chosen where
  `SQLiteActivityReceipts.swift` builds the question.
- [ ] Run `swift test --filter 'ActivityMatchingTests|SameOutingTests'`. Expect "type 'ActivityMatching' has no member
  'sharedTime'".
- [ ] Implement, run again, run `swift test --filter ActivityIdentityTests`, commit "Ask when two Health recordings share a run".

### Task 4: The distance track

**Produces:** in `ActivityTrack.swift`
```swift
public enum ActivityDistanceSource: String, Codable, Sendable { case gps, typed, machine, watch }
public struct ActivityTrackSubmission: Codable, Sendable, Equatable {
    public static let stepSeconds = 10, maximumPoints = 4_320, maximumBodyBytes = 65_536
    public let recordID: String, runID: String, activity: ActivityType, startedAt: Date, endedAt: Date, activeSeconds: Double
    public let distanceMetres: Double, isIndoor: Bool, distanceSource: ActivityDistanceSource, stepSeconds: Int, metres: [Double]
    public func validate() -> String?      // nil, or the reason code
}
```
```json
{"recordID":"health-8f2b…","runID":"4d17…","activity":"running","startedAt":"…","endedAt":"…","activeSeconds":1800,
 "distanceMetres":5000,"isIndoor":false,"distanceSource":"gps","stepSeconds":10,"metres":[27.8,55.6]}
```
`metres[i]` is the total at `(i + 1) × 10` seconds of **active** time, to 0.1 m. A typed run sends an empty list and still gets
its row, for the badge. Reasons: `invalid_step`, `too_many_points`, `not_rising`, `wrong_length` (list not empty and more than one
away from `floor(activeSeconds / 10)`), `past_the_distance` (last point above distance × 1.05), `invalid_figures`.

- [ ] Failing test `ActivityTrackTests`: one valid case, one per reason, 4,320 points accepted and 4,321 refused, and the longest
  body encodes to fewer than 65,536 bytes.
- [ ] `swift test --filter ActivityTrackTests`, expect "cannot find 'ActivityTrackSubmission' in scope". Implement, pass, commit.

### Task 5: Its table and three routes

**Migration** (next free, `…-activity-track`):
```sql
CREATE TABLE activity_track (user_id TEXT NOT NULL, record_id TEXT NOT NULL, run_id TEXT NOT NULL, activity_type TEXT NOT NULL,
  started_at REAL NOT NULL, active_seconds REAL NOT NULL, distance_metres REAL NOT NULL, is_indoor INTEGER NOT NULL,
  distance_source TEXT NOT NULL, step_seconds INTEGER NOT NULL, metres_json TEXT NOT NULL, body_sha256 TEXT NOT NULL,
  received_at REAL NOT NULL, PRIMARY KEY (user_id, record_id))
```
| Route | Scope | Answers |
|---|---|---|
| `POST /activities/track` | `.appWrite`, no Watch until slice 13 | 201; same body again 200; another body for that record 409 `track_conflict`; no such run 404 `record_not_found`; track and record more than 5% apart when both have a distance 422 `distance_disagrees` |
| `GET /activities/history?kind=running&limit=100&before=<id>` | `.read` | newest first: `{"items":[{"id","recordID","title","startedAt","activeSeconds","distanceMetres","hasTrack","source"}],"next":null}` |
| `GET /activities/track/:recordID` | `.read` | the submission's `activeSeconds`, `distanceMetres`, `stepSeconds`, `metres`; 404 when there is none |

The run is found by `recordID`, else by `sameOuting` on activity, both ends and distance, and the track is stored under the ID it
was found by. That matters when a run was sent under `runID` but Health's copy had come first: the run was answered `duplicate`
and `health-<runID>` was never stored.

History has one row per activity, that of the record that pays. It leaves out deleted and pending records and any with no distance
or no time. `id` is the row's own; `recordID` is optional in the app's type from the start, because slice 7 adds older runs that
have none. `limit` is 1 to 200. `kind`, and a track's `activity`, may be any `ActivityType`; the app asks for running and walking
here. A stored track also sets slice 1's source badge to Ironroad.

- [ ] Failing tests. `SQLiteActivityTrackStoreTests`: the five answers above; two players with the same record ID never see each
  other; deleting the workout removes it from history; a pending double is absent; a track naming an unknown record with the times
  of a stored one is kept under the stored one's ID, and one with other times is 404; paging 250 runs by 100 gives 250 different
  IDs. `ActivityTrackRouteTests`: status codes, a body of 65,537 bytes refused, an unknown query item refused as other GETs do.
- [ ] Add `.account("activity_track")` after `activity_settlement` in `AccountTableManifest`, the ledger test's row, three routes
  to both pinned counts, `UnconfiguredWriteRouteTests`, `OperatorSummaryTests` and `TwoPlayersTests` where they list routes or
  tables.
- [ ] `GET /train/figures` answers with no `ids` too: the player's figures and an empty list, while `lift` or `run` is on. Slice 1
  answers 400 and looks only at `lift`. Failing `TrainRouteTests`: no `ids` with `run` alone on is 200; both off is 503.
- [ ] Add a dated line under decision 16 in the decisions file: Ollie, 27 December 2026, the distance every ten seconds too.
- [ ] Run `swift test --filter 'ActivityTrack|TrainRoute|MigrationLedger|MigrationPortability|PlayerRouteAccess|WatchKeyRoute'`,
  expect no such table and 404. Implement in the shape of `XPForecastRoutes.swift` (`registerActivityTrackRoutes`). Pass, then
  `./scripts/linux-migration-gate.sh --work-dir <scratch>`, `./scripts/test.sh`, commit, open 6a, merge, release the server.

### Task 6: The run on disk, and the three protocols

**Produces:**
```swift
public struct ActiveClock: Codable, Sendable, Equatable {       // running spans only; dates, never a ticking counter
    public init(startedAt: Date); public mutating func pause(at: Date); public mutating func resume(at: Date)
    public func activeSeconds(at: Date) -> Double; public var isPaused: Bool; public func pausedFor(at: Date) -> Double?
}
public struct RunBody: Codable, Sendable, Equatable {           // the body of slice 1's envelope, kind "run"
    public let runID: UUID, activity: ActivityType, isIndoor: Bool, plannedMetres: Double?
    public var clock: ActiveClock, distanceSource: ActivityDistanceSource, metres: Double?, track: [Double], splits: [RunSplit]
    public var finishPressedAt: Date?, typedMetres: Double?, highestXP: [Skill: Double], highestTotal: Double, save: RunSaveStep
    public var figures: TrainPlayerFigures?                     // read at START and again at Finish; nil while neither got through
}
public struct RunDraft: Codable, Sendable, Equatable {          // slice 1's envelope with another body
    public var schemaVersion: Int, kind: String, deviceID: String, revision: Int, updatedAt: Date, body: RunBody
}                                                               // LiveWorkoutDraft.Reading gains `case run(RunDraft)`
public struct SavedWorkout: Codable, Sendable, Equatable { public let id: String, start: Date, end: Date }
public enum WorkoutRecorderSave: Codable, Sendable, Equatable { case saved(SavedWorkout), refused, noAnswer }  // noAnswer: 10 s went by
public struct WorkoutRecordingKind: Sendable, Equatable { public let activity: ActivityType, isIndoor: Bool }
public struct HeartRateReading: Sendable, Equatable { public let beats: Double, at: Date; public func isFresh(at: Date) -> Bool } // 10 s
@MainActor protocol WorkoutRecorder: AnyObject {
    var state: WorkoutRecorderState { get }                            // idle, running, paused, lost(refused, anotherApp, failed)
    func start(kind: WorkoutRecordingKind, workoutID: String, at: Date) async      // never throws
    func pause(at: Date); func resume(at: Date)
    func finish(_ figures: RecordedFigures, at: Date) async -> WorkoutRecorderSave // within 10 s
    func discard() async; func recover() async -> Bool
}
@MainActor protocol RaceDistanceSource: AnyObject {
    var kind: ActivityDistanceSource { get }
    func readings() -> AsyncStream<DistanceReading>                    // total metres, at, signal: looking, good, lost, refused
    func start(from metres: Double, at: Date) async; func pause(at: Date); func resume(at: Date); func stop()
}
@MainActor protocol HeartRateSource: AnyObject { func readings() -> AsyncStream<HeartRateReading> }
```
`RecordedFigures` carries active seconds, metres, the 10-second distances and the route file. Slices 8, 12, 13 and 14 use these
names. **One live workout on a device:** a run uses the same draft file as a lift. With a run live, starting a lift brings the run
forward, and the reverse. `run` at a newer `schemaVersion` is still `leftAlone`.

- [ ] Failing tests `ActiveClockTests`: 0 to 600 s, paused 600 to 648, resumed, at 700 gives 652 active; a clock moved back never
  goes below its last answer; `finishIsAPause`: Finish at 700, Keep going at 820, at 830 gives 662. `RunBodyTests`: round trip; an
  unknown extra key is ignored; no `figures` key decodes as nil. `LiveWorkoutDraftTests` and `LiveWorkoutStoreTests`: `kind:
  "run"` version 1 now reads as `.run` (slice 1 expected `.leftAlone`), version 2 is left alone, and START of a lift changes no
  byte of it.
- [ ] `swift test --filter 'ActiveClockTests|RunBodyTests'`, expect missing types. Implement, with `ScriptedRun` playing a list of
  `(second, metres, signal)` and `(second, beats)` lines at any speed. Commit.

### Task 7: Distance from GPS that does not lie

**Produces:** `RunDistanceFilter` (pure value): `mutating func take(_ fix: RouteFix) -> DistanceReading`, `pause()`, `resume()`.
`RouteFix { at: Date, east: Double, north: Double, accuracy: Double, speed: Double? }`; the adapter turns degrees into metres
round the first fix, so the filter, its tests and the server hold no coordinates.

Rules, in order:
1. Use a fix only if its accuracy is 0 to 20 m and it is at most 10 s old.
2. Hold until two such fixes in a row agree, within the larger of the sum of their accuracies and 12 m/s. The total is still 0.
3. After that drop a fix further from the last one used than `12 m/s × the time between + both accuracies`.
4. The place is the **mean of the last five** fixes used; after a gap of 15 s the five start again. The anchor is the first place.
5. A reported speed under 0.5 m/s adds nothing.
6. At 20 m or more from the anchor, add the straight line and move the anchor. In between, the shown total includes the line so far
   only when the fix reports a speed. The shown total never falls.
7. No good fix for 15 s is `lost` and the figure holds. The return adds the straight line, by rules 3 and 6.
8. Pause keeps the shown total and clears the anchor and the five.

Adding up every step of `max(5, accuracy)` metres instead more than doubled the track test in a simulation (110 to 118% too far).
These rules came within 1.1% on 200 seeds, 3.2% when the noise drifts.

- [ ] Failing tests `RunDistanceFilterTests`, noise from a fixed seed (5 m standard deviation each way, a new draw each second,
  accuracy 5): `standsStill` 180 s adds 0 m with speeds near 0, and under 25 m with no speeds at all; `theFirstFixIsNeverDistance`
  with a first fix 60 m away gives 0 m at the second and third; 12 laps of a 400 m circle at 3 m/s give 4,800 m within 2%, with
  speeds and without; 1,800 m straight with no fixes for 100 s of it (300 m) is within 3%; one 200 m spike moves the total by under
  10 m; a pause while carried 500 m adds 0 m.
- [ ] `RunSplitsTests`: `RunSplits.add(metres:activeSeconds:)` finds the crossing by straight line between readings, so 990 m at
  330 s and 1,010 m at 336 s gives km 1 in 333 s; two crossings in one reading give two splits. Pace now is over the last 30
  active seconds, and is "–" until 15 s and 50 m.
- [ ] `swift test --filter 'RunDistanceFilterTests|RunSplitsTests'`, expect missing types. Implement. If a number above fails its
  test, change the number, not the test, and say so in the commit.

### Task 8: XP while running

**Produces:** `RunPreview.figures(for: RunBody, at: Date, player: <slice 1's player figures>) throws -> RunPreviewFigures`
(`total`, `bySkill`, `nextLevel: (skill, level, metresAway)?`). It calls `ActivityScoring.score(_:version:)` and
`WorkoutScoring.grade(...)` with the server's version and never multiplies XP per metre. Multipliers: weekend and comeback only; a
run uses no Energy and no drink. Evidence is `activity`, active seconds and metres; `showsConditioning` is decided by the
predicted finish: planned metres at the average pace so far, or, with no distance, the time so far (600 s or less Conditioning,
then Endurance). No live distance means no figure until one is typed. No `figures`: "XP waiting", no number. The shown total is
`max(now, highestTotal)` and each skill `max(now, highestXP)`. When the skill shown changes from Conditioning to Endurance,
`highestXP` starts again but `highestTotal` does not, or the run would be counted under both. The finish shows the true figures.

- [ ] Failing tests with no multipliers: 3,000 m in 1,080 s has base 3,780; 60 s more standing still computes 3,581 but shows
  3,780, and the finish figure is 3,581. A 5 km plan at 6:00 pace shows Endurance at 100 s. No plan at 3 m/s: Conditioning and no
  Endurance at 599 s, the reverse at 601 s, and the total neither falls nor rises by more than 1% as it moves. 3,000 m typed for
  100 s is `.invalid` and returns "check the distance".
- [ ] `HeartZones.zone(beats: Double, reference: CardioXP.HeartRateReference, constants: CardioXP.Constants) -> Int` is
  `max(1, CardioXP.band(...))`, and `HeartZoneClock` (`seconds: [Double]`, `mutating func add(_ duration: Double, zone: Int?)`)
  keeps five sums. `HeartZonesTests`: maximum 190 and resting 60, 80 beats is zone 1, 150 is 2, 165 is 4, 178 is 5; 60 s with a
  reading and 10 s without add to 60. No maximum heart rate: the zones are left out. Every later slice uses this pair.
- [ ] Run, implement, commit.

### Task 9: The live run and its save steps

**Produces:** `LiveRun` (`@MainActor`, no screen): `start`, `pause`, `resume`, `finish`, `keepGoing`, `type(metres:)`, `save`,
`discard`. It writes the envelope at START, every 10 active seconds, and on every press, before any call to Apple or the server.
`RunSaveStep`: `running, finished, healthAnswered(WorkoutRecorderSave), submissionWritten(Data), accepted(recordID), trackSent,
done`. `RunSender` does each next step and writes it down before starting the one after. It is given its client and two closures,
`willSend(activityID)` and `received(HealthActivityReceiptPayload)`, so the Watch can use it without an inbox:

1. Finish press: freeze `finishPressedAt`, pause session and clock. Keep going resumes both.
2. Save: `recorder.finish`, given ten seconds. `refused` or `noAnswer`: carry on without Health.
3. Write the exact bytes of `HealthActivitySubmission`: workout ID is Health's, or `runID` when there is none; dates are Health's,
   or ours; active seconds and metres always ours; `heartRateBaseXP` nil; `formulaVersion` the server's.
4. Call `willSend`, then `POST /activities/health`; 200 and `duplicate` both count as accepted.
5. `POST /activities/track`. No answer, 429 and 5xx are tried again. Any other refusal, 404 included, is written to the trial
   record and the track is dropped, so nothing is tried for ever.
6. Delete the envelope and the route file.

**The finish** uses slice 2's claim, not slice 1's quiet opening. `willSend` claims `ActivityAwards.activityID(foundingRecordID:)`
of the record about to be sent; if the receipt names another activity (`duplicate`), that one is claimed instead. The page is
given a `WorkoutFinishSummary` made from the run (`sets` and `setsBeaten` 0, `skills` in the preview's order), then the ordinary
refresh brings the result and it pours. `RecordedRuns`, a short list per account on this device, holds each activity ID sent, and
`isRecordedHere` asks it: every Health activity has the same shape of ID, so the ID alone cannot say.

**Asked, not paid.** A receipt with `linkState == .pending` has no XP and no result is coming. The finish releases the claim and
shows today's "Same activity?" question (`PhoneActivityReceiptView`'s) with both answers and "Later". Nothing waits for a pour.

Diaries: also post the outing (`diarySubmitOutings`) with the same workout ID when there is one, or with `runID` only when Health
answered `refused`. After `noAnswer` nothing is posted, because Health's own copy may still arrive and would count twice. This
works with "Recorded workouts" off. Ironroad's own workout is not skipped by `HealthWorkoutMapping`: any device that finds it
sends the same ID and is told `duplicate`.

- [ ] Failing tests in `AppsTests/iOS/LiveRunTests.swift` with `ScriptedRun` and a fake client: a 6 km run writes 200 points for
  2,000 s; `resumesFromEveryStep` stops after each step, rebuilds from disk and ends with one accepted submission of identical
  bytes; Health refused sends `health-<runID>`; Health answering at 11 s still sends `runID` once; no signal keeps the envelope
  and shows "XP waiting"; `willSend` comes before the request, and a receipt naming another activity moves the claim;
  `asksInsteadOfPouring` for a `.pending` receipt; a track answered 503 is sent again and one answered 404 is dropped and the run
  is `done`; START and Finish each ask for figures, and a failed second read keeps the first; Discard leaves no file and calls
  `recorder.discard()`; a changed account cannot send the other player's run.
- [ ] `SQLiteHealthActivityStoreTests`: a run sent under `runID`, then Health's copy with the same times and another ID, answers
  `duplicate`; and the other way round, where the track sent next is found by its times.
- [ ] `make app-check`, expect a build failure naming `LiveRun`. Implement, pass, commit.

### Task 10: Apple's side

**`AppleWorkoutRecorder`** owns the session on the device where START was pressed; nothing else ends it. Configuration `.running`
or `.walking`, `.outdoor` or `.indoor`. `HKLiveWorkoutDataSource.disableCollection(for:)` turns off Apple's own walking and
running distance, and ours is added as samples at finish, so Health shows our figure. The route comes from `seriesBuilder(for:
HKSeriesType.workoutRoute())` on the workout builder, never a route builder of its own. Metadata: `HKMetadataKeyExternalUUID` =
`runID`, `HKMetadataKeyIndoorWorkout`. Finish: add samples and route, `stopActivity(with: finishPressedAt)`, `end()`,
`endCollection`, `finishWorkout`. Discard: `discardWorkout()` and `end()`.

**`GPSDistanceSource`**: `CLLocationUpdate.liveUpdates(.fitness)` with a `CLBackgroundActivitySession` held from START to Finish.
Each good fix goes to the filter and to `RouteFile`. It maps `authorizationDenied`, `accuracyLimited` and `insufficientlyInUse` to
`refused`; then the clock runs on and the finish asks for the distance. Used on iPhone, outdoors only. `isIdleTimerDisabled` is on
while the run is on screen and not paused.

**Permission** is asked at the first START, never at launch: Health write (workout, route, walking and running distance, active
energy) plus read of heart rate and of our own route (slice 16 draws it), by a request of its own so that
`HealthKitFirstRunAuthorizer`'s pinned sets stay; then location, When In Use. A no to either starts the run anyway. Strings in
`project.yml`:
- Health update: "Ironroad saves the lifts, runs and walks you record in it to Apple Health, so they count towards your rings. It
  never changes or deletes anything already there."
- Health share: today's words, plus "For a run you record here your server also gets your distance every ten seconds, never your
  route."
- Location: "Ironroad uses your location while you record an outdoor run or walk, to measure how far you have gone and draw your
  route. The route stays in Apple Health and is never sent to your server."

- [ ] Failing tests: `prepare_testflight.py` refuses a build without the `location` mode or string, with `workout-processing` on
  the iPhone, or with "never changes your records" (that sentence stops being true). `HeartRateQueryScanTests` takes a named list:
  the workout client and `SessionHeartRateSource.swift`. New scan `LocationScanTests`: `CoreLocation` is imported only in
  `GPSDistanceSource.swift` and `AppleWorkoutRecorder.swift`, and no file under `Sources/` names latitude.
- [ ] Implement, `scripts/regenerate-project.sh`, `./scripts/test.sh`, `make app-check`. Update both privacy documents: Ironroad
  now writes workouts it recorded, and the track goes to the server. `PrivacyInfo.xcprivacy` needs no location entry, since none
  is collected.

### Task 11: A run that outlives the app

- [ ] Failing tests: relaunching with a running envelope restores clock, metres and track to the last 10 s without a tap; missing
  track points are filled by a straight line; `recover` returning false carries on with GPS alone; a crash after Finish goes on at
  the save step; an envelope finished 12 h ago is offered as "Save or discard", never sent by itself.
- [ ] `RouteFile` (Application Support, excluded from backup): the first line is the first fix's place in degrees, then one
  `RouteFix` a line, from which the adapter makes Apple's locations again. It exists because Apple loses an unfinished route when
  the app dies. Discard and `done` delete it. Entry: `IronroadSceneDelegate.scene(_:willConnectTo:options:)` in `PadWindow.swift`,
  with `shouldHandleActiveWorkoutRecovery` and `recoverActiveWorkoutSession`; the background activity session is made again first.
  A crash between Health's save and our writing of its ID: look in Health for our `runID` before saving again.
- [ ] Commit; open 6b with 6 to 13.

### Task 12: Lifts to Apple Health

- [ ] `LiftHealthWriter.save(_:)` uses `HKWorkoutBuilder` (iOS 18), `.traditionalStrengthTraining`, the workout's start and end
  and its Ironroad ID as the external UUID, after the server accepts the lift, on the device it was logged on. Tests: a repeat
  finds the external UUID and saves nothing; refused Health leaves the lift saved and shows nothing;
  `HealthWorkoutMapping.workout(from:)` returns nil for it, so it is never paid as cardio. Asked at the first START of a lift only
  if the player has not been asked before.

### Task 13: The trial record

- [ ] `TrialRecord` keeps the newest 2,000 lines and at most 256 KB: `seconds since START, event`. Events: session state, app
  asleep or awake, age of last reading, reading gap over 15 s, link dropped, each save step and its answer. Test: line 2,001 drops
  the first; the enum has no case that can hold a coordinate or a heart rate. Settings, Workout diagnostics, both devices: a
  `ShareLink`, "Send trial record".

### Task 14: iPhone screens

- [ ] Set-up (`train.run.setup`): Run or Walk, Outdoor or Indoor, "How far" with − and + in half kilometres from 1 to 50, or No
  distance; remembered per kind. START. Numbers: title, distance, five zones and heart only while `HeartRateReading.isFresh`,
  Time, Pace, Average, XP and "62 in 820 m", split bars (green when faster than this run's average, orange when slower), Pause,
  FINISH. Paused: still figure, "Paused 0:48", RESUME, Finish. Finish: still picture, five figures ("Last time" only if history
  has one), typed distance when there is no source (starts at the set distance), SAVE WORKOUT, Keep going, Discard, then slice 2's
  pour, or the question of Task 9. Leaving the finish runs slice 2's `finishClosed`. The Run tile needs `parts.run` and iOS 26.
- [ ] Unit tests on the view values: a run's finish has no tile about sets; 100.05 km, a 3:04:09 clock and 1,234,567 XP fit 375
  points; indoors never asks for location. Photograph each state beside its picture.

### Task 15: iPad screens

- [ ] `PadTrainRun` in slice 1's full-window host: wide has figures left and splits right; tall and narrow use the iPhone's
  column. The clock runs live; distance is typed at the finish; no heart rate, no location question and none of their empty
  places. The finish has picture left, XP and buttons right. Test at 1194×834, 834×1194 and 507×834: no text cut, both buttons on
  screen.

### Task 16: A whole run, driven

- [ ] `Tests/iOSUITests/TrainRunTests.swift` on the practice server, by slice 0's whole-workout runner; the QA default of
  `IRONROAD_TRAIN_PARTS`, and `practice_world.py`'s, become `lift,run`. Scripted: start 5 km, pause, resume, stop the server,
  Finish, Save, see "XP waiting", start the server, see the pour; the Log has one run with Ironroad's badge. Once more with the
  app closed at 1 km. On iPad: type 3.00 km. Then real GPS code: `xcrun simctl location <device> start --speed=3 …` round an
  invented loop near 0,0 for 600 s, app killed at 300 s: distance within 3% of the loop, and the track agrees.
- [ ] `make app-check-full` once, one review of the branch, the eight points of the programme's "Done".

### Task 17: Release

- [ ] Server first (already out from Task 5), then the app, then `IRONROAD_TRAIN_PARTS = "lift,run"` in `fly.toml` and a deploy; it
  is on for the owner only. Send Ollie one run's card.

## Server, storage and release notes

One migration, one table, three routes, and `GET /train/figures` with no `ids`. No new server variable: `run` joins the list in
`IRONROAD_TRAIN_PARTS`. Task 3 changes what every player sees today, so its line ships with 6a. Lines for `releases.json`:
- "Two recordings of the same run now ask which to count, instead of paying twice."
- "Go for a run or walk in Ironroad on iPhone: distance, pace, splits and XP, saved to Apple Health."
- "Lifts you log in Ironroad now count towards your rings in Apple Health."

Way back: taking `run` out of the list hides the tile. Runs already saved stay, and an envelope on disk still sends.

## Hands-on list

Added to slice 17's plan: 3 km outdoors with the iPhone locked, against a measured course (within 2%); standing still for three
minutes; a tunnel or tall buildings; a phone call and music during a run; a run finished with no signal; force-quit at 1 km; the
run beside a Watch workout of the same run (question asked once); whether Apple's rings move without a Watch; heart rate from
earphones or a strap; battery used in an hour.

## Left for later

The ghost, road, strip and older runs in history: slice 7. Lock Screen: 11. Heart rate from the Watch: 12. Machines and the iPad's
own race: 14 and 15. Climb, automatic pause and laps: version 2.
