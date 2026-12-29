# Train 06: Record a run

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ironroad records a run or a walk itself, saves it to Apple Health, and is paid for it once.

**After it, a player can** press Run, set off with the iPhone locked in a pocket, see distance, pace, splits and XP, pause,
finish, and watch the XP land. On an iPad, or indoors, they do the same with a clock and type the distance at the end. Lifts
logged on the iPhone or iPad now reach Apple Health too.

**Architecture:** a pure run (clock, distance filter, splits, preview, save steps) in `game/sources/IronroadCore/Train/`. A live run in
`app/sources/Shared/Train/` drives it and writes it to disk. Apple's session, GPS and heart rate sit behind three protocols, each with a
scripted version. The finished run goes through today's `POST /activities/health`; a separate route then keeps its distance track.

**Spec and programme links:** [design](../specs/2026-12-27-train-in-ironroad-design.md), Running, Finishing and Saving.
[Programme](2026-12-27-train-0-programme.md), row 6. Boards: `design/concepts/train/02-run-and-timed-hold.png` (numbers view),
`02b-run-paused-and-finished.png`, `02c-pick-any-past-run.png` ("How far" and START only), `05-ipad.png`.
"Slice 1's" and "slice 2's" names below are those of plans 01 and 02.

**Roadmap nodes,** one for each pull request, because `claim.py` will not claim a node again once it is released:
`in-train-track` (6a; area `ingest`, M; depends on `sh-train-finish`), `sh-train-run-recorder` (6b; `shell`, L; after it) and
`sh-train-run` (6d; `shell`, L; after that, and the node later slices depend on). 6a and 6b are released as `dark`, switched off by
"`run` is not in `IRONROAD_TRAIN_PARTS`".

**Pull requests, merged in order:** 6a the server (Tasks 3 to 5). 6b the recorder, with no screen (6 to 11, and 13). 6c lifts to
Apple Health (12), under its own node `sh-train-lifts-health`, released by itself. 6d the screens and the run's release (14 to 17). **Beside slice 3** only 6a and Core work may be done: Tasks 3 to 5, 7,
8 and 13, with Task 6's new files. The changes to the draft, the store and the host in Task 6, and all that lean on them, wait until
3b has merged.

## Constraints

- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and
  timings from `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict.
- Ollie said yes on 27 December 2026 to saving workouts to Apple Health and to keeping a run's distance every ten seconds on the
  server. This widens decision 16 by the distance track and nothing else.
- No latitude, longitude, altitude or heart rate leaves the device, or enters a log, the trial record, a fixture or a test name.
- Recording appears on iOS 26 and later (`HKWorkoutSession(healthStore:configuration:)` and `HKLiveWorkoutBuilder` start there on
  iPhone and iPad). On iOS 18 to 25 the Run tile is absent. The deployment target stays 18.
- `workout-processing` is never added to the iPhone's background modes. `location` is.
- One distance figure: the number on screen, the one in Health, the one paid and the one in the track are the same.
- **No live distance** (indoors, location refused, an iPad) is the same page on iPhone and iPad: the clock, Pause and FINISH, with a
  fresh heart rate and its zones if there is one. No distance, pace, split, XP or next level, and none shows as 0 or a dash. The
  distance is typed at the finish.
- After Save a run never holds the place of the next workout: it waits in a file of its own until the server has it.
- No ghost, road, strip or view switch here. They are slice 7. No map. No Lock Screen panel (slice 11). Heart rate from a Watch is
  slice 12; here it comes only from a strap or earphones joined to that iPhone or iPad. With none, nothing stands in its place.
- Copy: "Outdoor run", "Indoor run", "Outdoor walk", "Indoor walk"; "XP waiting"; "Looking for you"; "How far did you go?".

## Pictures to draw first

Drawn on the canvas first so that they join the contract, and sent to Ollie as they are made. The work goes on; a change Ollie asks
for is made when it comes.

| Device | Undrawn states |
|---|---|
| iPhone | Set-up: the kind on the "How far" line and its panel of four, a set distance and "No distance". Numbers view with no ghost, no heart rate and no strip. "Looking for you" before the first fix. Clock only, no distance source. Paused with no ghost controls. Finish asking for the distance. Finish with "XP waiting" and no signal. Discard question. Location refused, Health refused (one line each on set-up) |
| iPad | Set-up. Clock view wide, tall and narrow, and wide with no heart rate. Paused. Finish asking for the distance. After saving |
| Both | The finish when Ironroad's own run must wait for "Same activity?". Settings row "Send trial record" |

Art pieces: `far.png` 536×180, `ground.png` 268×66 and `run-paused.png` 72×56 from `design/concepts/train/art/`, cleaned to the
checklist, for the finish picture only. They go in a new catalogue, `app/sources/iOS/TrainRunAssets.xcassets`, as `TrainRunFar`,
`TrainRunGround` and `TrainRunPaused`. Slice 7 adds the rest there. Slice 3's `TrainAssets.xcassets` is not touched.

## Review focus

1. Standing at a crossing for three minutes: GPS wander must add nothing. Tasks 7 and 8. (That the XP figure
   must not tick down was overruled on 28 December 2026: `docs/product/2026-12-28-no-soft-landings.md`.)
2. The app dies between Health's save and the server's answer. The same run must be sent once, under one ID. Task 9,
   `resumesFromEveryStep`.
3. The first fix is 60 m wrong and the second is right. No first-second jump. Task 7, `theFirstFixIsNeverDistance`.
4. A Watch app and Ironroad both record the same run, with ends 20 seconds apart. Asked, not paid twice, and the finish says so
   when Ironroad's copy came second. Task 3; Task 9, `asksInsteadOfPouring`.
5. Finish pressed, two minutes reading the screen, then Keep going. Those two minutes are a pause. Task 6, `finishIsAPause`.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `RunDoneRun`, `RunDoneWalk`, `RunPick`, `RunPlain`, `RunSavedRun`, `RunSavedWalk`.
- **iPad screens this slice builds:** `PadRunDone`, `PadRunPlain`.
- **Lines that fall due now on screens already built:** `Train` (run-tile).
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 6. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files

- New in `game/sources/IronroadCore/Train/`: `ActivityTrack.swift`, `ActiveClock.swift`, `RunBody.swift`, `RunDistanceFilter.swift`,
  `RunSplits.swift`, `RunPreview.swift`, `HeartZones.swift`, `RunSaveStep.swift`, `TrialRecord.swift`, and `WorkoutRecording.swift`
  (`DistanceReading`, `HeartRateReading`, `WorkoutRecordingKind`, `WorkoutRecorderState`, `RecordedFigures`, `SavedWorkout`,
  `WorkoutRecorderSave`). `RunHistoryItem` and `RunHistoryPayload` are in `ActivityTrack.swift`.
- New in `game/sources/IronroadPersistence/`: `SQLiteActivityTrackStore.swift`.
- New in `game/sources/IronroadServer/`: `ActivityTrackRoutes.swift`, `ActivityTrackStore.swift` (protocol).
- New in `app/sources/Shared/Train/` (the Watch builds these too): `WorkoutRecorder.swift`, `RaceDistanceSource.swift`,
  `HeartRateSource.swift` (protocols), `ScriptedRun.swift` (all three scripted), `LiveRun.swift`, `RunSender.swift`,
  `RecordedRuns.swift`, `RouteFile.swift`, `TrialRecordFile.swift`, `ActivityTrackClient.swift`.
- New in `app/sources/iOS/Train/`: `AppleWorkoutRecorder.swift`, `GPSDistanceSource.swift`, `SessionHeartRateSource.swift`,
  `LiftHealthWriter.swift`, `TrainRunSetUp.swift`, `TrainRunNumbers.swift`, `TrainRunPaused.swift`, `TrainRunFinish.swift`,
  `TrainRunProof.swift` (DEBUG: the figures behind each state name of `--ironroad-train-state`).
- New in `app/sources/iOS/Pad/`: `PadTrainRun.swift`. New in `app/sources/Shared/Orchestration/`: `RunCopy.swift`. New: `TrainRunAssets.xcassets`.
- Changed in 6a: `game/sources/IronroadCore/ActivityMatching.swift`, `ActivityReceipts.swift`;
  `game/sources/IronroadPersistence/SQLiteActivityIdentity.swift`, `SQLiteHealthActivityStore.swift`, `SQLiteActivityReceipts.swift`,
  `SQLiteWorkoutHistoryStore.swift` (the badge of a recorded run), `Database.swift`, `AccountTableManifest.swift`;
  `game/sources/IronroadServer/WebhookRouter.swift`, `ServerStores.swift`, `ServerComposition.swift`;
  `docs/product/2026-09-06-grill-session-decisions.md` (decision 16).
- Changed in 6b: slice 1's `LiveWorkoutDraft.swift`, `LiveWorkoutFiles.swift`, `LiveWorkoutStore.swift`, `LiveWorkoutHost.swift`;
  `app/sources/iOS/PhoneOutcomeInbox.swift` (what it is given), `app/sources/iOS/Pad/PadWindow.swift` (recovery), `app/sources/iOS/SettingsScreen.swift`,
  `app/sources/iOS/Pad/PadSettingsDetail.swift`; `project.yml`; `tools/scripts/prepare_testflight.py`; `tools/scripts/verify-push-build-metadata.py`;
  `game/tests/IronroadCoreTests/HeartRateQueryScanTests.swift`; `docs/product/2026-12-22-privacy-policy.md`,
  `2026-12-22-privacy-audit.md`.
- Changed in 6c: slice 1's `TrainPage.swift`, `TrainScreen.swift`, `app/sources/iOS/Pad/PadTrainPage.swift`, `TrainPlace.swift` (the Run
  tile and set-up) and `WorkoutLogCopy.swift` (the tile's word), `LiveWorkoutStore.swift` (a lift accepted goes to
  `LiftHealthWriter`); `DisplayCopyPolicy.swift` and `DisplayCopyRegistryTests.swift`; `QAServerConfiguration.swift`,
  `tools/qa/practice_world.py` and `fly.toml` (the switch); `releases.json`.

## Tasks

### Task 1: Read this plan again against that day's code

- [ ] Slice 1: `LiveWorkoutDraft` and its `Reading`, `LiveWorkoutFiles`, `LiveWorkoutStore`, `LiveWorkoutHost`,
  `WorkoutCoverPolicy`, `TrainPlayerFigures`, `GET /train/figures`, `LogBadge`, `TrainParts`, `IRONROAD_TRAIN_PARTS`. Slice 2:
  `claimResult`, `releaseClaim`, `isRecordedHere` and its `recordedRuns`, `owesPour`, `WorkoutFinishSummary`, `WorkoutPourScreen`,
  `closeFinish`.
- [x] The migration is v97 (v95 is slice 1's, v96 is `decay-speed`; slice 5 takes the next free number) and the pinned route count
  in `PlayerRouteAccessTests.swift` and `WatchKeyRouteTests.swift` goes from 95 to 98 here. Slice 5 comes later. If the order of
  merging has changed, the numbers follow it.
- [x] `SQLiteHealthActivityStore.answerToARepeat`, `resolveActivity`, `readMatchCandidates`, `rematchLeftoverRecords` and
  `sameOuting` still behave as Task 3 says. `ScoringVersion.supported(id:)` still knows the version the server stamps.
- [ ] If slice 8 merged first, it took `HeartRateSource`, `HeartRateReading`, `SavedWorkout` and `WorkoutRecorderSave` word for word
  from Task 6: use its files.
- [ ] Correct the plan in place, commit it, claim `in-train-track`. Each later branch claims its own node.

### Task 2: The pictures

- [ ] Draw the table above on the canvas, pass `python3 tools/art/validate_art.py`, add each with its source, picture and what must be
  there to `contract.json` under slice 6, add its name to `--ironroad-train-state`, and send them to Ollie. No task waits for an answer.

### Task 3: Two Apple Health recordings of one run ask first

**Files:** `ActivityMatching.swift`, `SQLiteActivityIdentity.swift`, `SQLiteHealthActivityStore.swift`, `ActivityReceipts.swift`,
`SQLiteActivityReceipts.swift`; tests `game/tests/IronroadCoreTests/ActivityMatchingTests.swift`,
`game/tests/IronroadPersistenceTests/SQLiteHealthActivityStoreTests.swift`.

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

- [x] Failing tests. `sharedTime`: 30:00 against 28:30 inside it gives 1.0; 1,800 s each, 90 s apart gives exactly 0.95 and asks;
  91 s apart does not. Store: run A 5,000 m paid, copy B 20 s later at each end and 5,100 m comes back `.recorded` with `linkState
  == .pending`, no skill total changed and one open question; answering "same" leaves totals unchanged; answering "separate" adds
  B's XP; after "separate", a third copy C asks too; a walk at the same times is recorded and paid; deleting A then rematches B and
  pays it once.
- [x] Three existing `SameOutingTests` change on purpose, and their names say so: `howFarApartTheTimesMayBe` (2.1, −2.1 and 3 s now
  ask), `howFarApartTheDistancesMayBe` and `aCorrectedDistance` (the second is stored but asked about, not paid), and
  `whichOfTwoIsMeant`, which must answer "separate" before it deletes the second ride.
- [x] Copy test: with one Hevy record, `questionDetail` is unchanged. With both from Health it is a new
  `questionDetailTwoApps`, "Two apps recorded something like this. It counts once until you choose.", chosen where
  `SQLiteActivityReceipts.swift` builds the question.
- [x] Run `swift test --filter 'ActivityMatchingTests|SameOutingTests'`. Expect "type 'ActivityMatching' has no member
  'sharedTime'".
- [x] Implement, run again, run `swift test --filter ActivityIdentityTests`, commit "Ask when two Health recordings share a run".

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
`metres[i]` is the total `(i + 1) × 10` seconds after START, to 0.1 m. **Changed on 28 December 2026 (Ollie):** this is race time, which does
not stop for a pause, so a pause is the same figure repeated and a ghost of this run stands still there. `endedAt` is when the race ended: the
Finish press, or the moment of the last Pause when nobody ran after it. A typed run sends an empty list and still gets
its row, for the badge. Reasons: `invalid_step`, `too_many_points`, `not_rising`, `wrong_length` (list not empty and more than one
away from `floor((endedAt − startedAt) / 10)`), `past_the_distance` (last point above distance × 1.05), `invalid_figures`.

- [x] Failing test `ActivityTrackTests`: one valid case, one per reason, 4,320 points accepted and 4,321 refused, and the longest
  body encodes to fewer than 65,536 bytes.
- [x] `swift test --filter ActivityTrackTests`, expect "cannot find 'ActivityTrackSubmission' in scope". Implement, pass, commit.

### Task 5: Its table and three routes

**Migration** `v97-activity-track`:
```sql
CREATE TABLE activity_track (user_id TEXT NOT NULL REFERENCES account(user_id), record_id TEXT NOT NULL, run_id TEXT NOT NULL, activity_type TEXT NOT NULL,
  started_at REAL NOT NULL, active_seconds REAL NOT NULL, race_seconds REAL NOT NULL, distance_metres REAL NOT NULL, is_indoor INTEGER NOT NULL,
  distance_source TEXT NOT NULL, step_seconds INTEGER NOT NULL, metres_json TEXT NOT NULL, body_sha256 TEXT NOT NULL,
  received_at REAL NOT NULL, PRIMARY KEY (user_id, record_id))
```
| Route | Scope | Answers |
|---|---|---|
| `POST /activities/track` | `.appWrite`, no Watch until slice 13 | 201 and 200 have no body. 201; same body again 200; another body for that record 409 `track_conflict`; no such run 404 `record_not_found`; track and record more than 5% apart when both have a distance 422 `distance_disagrees` |
| `GET /activities/history?kind=running&limit=100&before=<id>` | `.read` | newest first: `{"items":[{"id","recordID","title","startedAt","activeSeconds","raceSeconds","distanceMetres","hasTrack","source"}],"next":null}` |
| `GET /activities/track/:recordID` | `.read` | the submission's `activeSeconds`, `raceSeconds`, `distanceMetres`, `stepSeconds`, `metres`; 404 when there is none |

The run is found by `recordID`, else by `sameOuting` on activity, both ends and distance, and the track is stored under the ID it
was found by. That matters when a run was sent under `runID` but Health's copy had come first: the run was answered `duplicate`
and `health-<runID>` was never stored.

**As built (28 December 2026).** The routes are inside Train's switch: 503 while `run` is off, 403 `logging_unavailable` for anyone but
the owner. A track that is not valid is 400 `activity_track_invalid` with its reason; a body with any other key is 400
`invalid_request`. `ActivityTrackSubmission.init` rounds `metres` to 0.1. `next` is left out on the last page. In the history
`recordID` is the record that has the track, which is not always the one that pays, and `hasTrack` is false for a typed run, whose
track has no points. The route tests are in `TrainRouteTests`. `ActivityTrackClient.swift` moves to 6b, where it is first called.

**Produces,** in `ActivityTrack.swift`, and in `ActivityTrackClient.swift` the three calls:
```swift
public struct RunHistoryItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String, recordID: String?, title: String, startedAt: Date, activeSeconds: Double, raceSeconds: Double, distanceMetres: Double
    public let hasTrack: Bool, source: String        // source: the word slice 1's badge uses. Slice 15 adds isIndoor: Bool?
}
public struct RunHistoryPayload: Codable, Sendable, Equatable { public let items: [RunHistoryItem], next: String? }
public struct ActivityTrackPayload: Codable, Sendable, Equatable {
    public let activeSeconds: Double, raceSeconds: Double, distanceMetres: Double, stepSeconds: Int, metres: [Double]
}
extension SkillsAPIClient {
    func activityHistory(kind: ActivityType, limit: Int, before: String?) async throws -> RunHistoryPayload
    func activityTrack(recordID: String) async throws -> ActivityTrackPayload
    func saveActivityTrack(_ track: ActivityTrackSubmission) async throws
}
```
History has one row per activity, that of the record that pays. It leaves out deleted and pending records and any with no distance
or no time. `id` is the row's own; `recordID` is optional in the app's type from the start, because slice 7 adds older runs that
have none. `limit` is 1 to 200. `kind`, and a track's `activity`, may be any `ActivityType`; the app asks for running and walking
here. A stored track also sets slice 1's source badge to Ironroad.

- [x] Failing tests. `SQLiteActivityTrackStoreTests`: the five answers above; two players with the same record ID never see each
  other; deleting the workout removes it from history; a pending double is absent; a track naming an unknown record with the times
  of a stored one is kept under the stored one's ID, and one with other times is 404; paging gives each run once, two that began
  together included. `TrainRouteTests`: status codes, a body of 65,537 bytes refused, an unknown query item refused as other GETs do.
- [x] Add `.account("activity_track")` after `activity_settlement` in `AccountTableManifest`, the ledger test's row, three routes
  to both pinned counts, `UnconfiguredWriteRouteTests`, `OperatorSummaryTests` and `TwoPlayersTests` where they list routes or
  tables.
- [x] Check that slice 1's test still holds: `GET /train/figures` with no `ids` and `run` alone on is 200 with an empty list.
- [x] Add a dated line under decision 16 in the decisions file: Ollie, 27 December 2026, the distance every ten seconds too.
- [x] Run `swift test --filter 'ActivityTrack|TrainRoute|MigrationLedger|MigrationPortability|PlayerRouteAccess|WatchKeyRoute'`,
  expect no such table and 404. Implement in the shape of `XPForecastRoutes.swift` (`registerActivityTrackRoutes`). Pass, then
  `./tools/scripts/linux-migration-gate.sh --work-dir <scratch>`, `./tools/scripts/test.sh`, commit, merge 6a, release the server, release
  `in-train-track` as `dark`.

### Task 6: The run on disk, and the three protocols

**Produces:**
```swift
public struct ActiveClock: Codable, Sendable, Equatable {       // running spans only; dates, never a ticking counter
    public init(startedAt: Date); public mutating func pause(at: Date); public mutating func resume(at: Date)
    public func activeSeconds(at: Date) -> Double; public func raceSeconds(at: Date) -> Double; public var isPaused: Bool; public func pausedFor(at: Date) -> Double?
}
public struct RunBody: Codable, Sendable, Equatable {           // the body of slice 1's envelope, kind "run"
    public let runID: UUID, activity: ActivityType, isIndoor: Bool, plannedMetres: Double?
    public var clock: ActiveClock, distanceSource: ActivityDistanceSource, metres: Double?, track: [Double], splits: [RunSplit]
    public var zones: HeartZoneClock     // Task 8's type, made here; on disk, so the five still add up after the app was closed
    public var finishPressedAt: Date?, typedMetres: Double?, highestXP: [Skill: Double], highestTotal: Double, save: RunSaveStep
    public var figures: TrainPlayerFigures?                     // read at START and again at Finish; nil while neither got through
}
public struct RunDraft: Codable, Sendable, Equatable {          // slice 1's envelope with another body
    public var schemaVersion: Int, kind: String, deviceID: String, revision: Int, updatedAt: Date, body: RunBody
}                                                               // LiveWorkoutDraft.Reading gains `case run(RunDraft)`
// WorkoutRecording.swift, in Core
public struct SavedWorkout: Codable, Sendable, Equatable { public let id: String, start: Date, end: Date }
public enum WorkoutRecorderSave: Codable, Sendable, Equatable { case saved(SavedWorkout), refused, noAnswer }  // noAnswer: 10 s went by
public struct WorkoutRecordingKind: Sendable, Equatable { public let activity: ActivityType, isIndoor: Bool }
public enum WorkoutRecorderState: Sendable, Equatable {
    public enum Loss: String, Sendable { case refused, anotherApp, failed }
    case idle, running, paused, lost(Loss)
}
public struct RecordedFigures: Sendable, Equatable {
    public let clock: ActiveClock                                      // gives the active time, and each ten-second step its real time
    public let metres: Double?, track: [Double], routeFile: URL?       // metres nil: nothing measured or typed; no file, no route
}
public struct DistanceReading: Sendable, Equatable {
    public enum Signal: String, Sendable { case looking, good, lost, refused }     // slice 14 adds notShared
    public let metres: Double, at: Date, signal: Signal                // metres: the total since START
}
public struct HeartRateReading: Sendable, Equatable { public let beats: Double, at: Date; public func isFresh(at: Date) -> Bool } // 10 s
// app/sources/Shared/Train
@MainActor protocol WorkoutRecorder: AnyObject {
    var state: WorkoutRecorderState { get }
    func start(kind: WorkoutRecordingKind, workoutID: String, at: Date) async      // never throws
    func pause(at: Date); func resume(at: Date)
    func finish(_ figures: RecordedFigures, at: Date) async -> WorkoutRecorderSave // within 10 s
    func discard() async; func recover() async -> Bool
}
@MainActor protocol RaceDistanceSource: AnyObject {
    var kind: ActivityDistanceSource { get }
    func readings() -> AsyncStream<DistanceReading>
    func start(from metres: Double, at: Date) async; func pause(at: Date); func resume(at: Date); func stop()
}
@MainActor protocol HeartRateSource: AnyObject { func readings() -> AsyncStream<HeartRateReading> }
```
Slices 8, 12, 13 and 14 use these names. **One live workout on a device:** a run uses the same draft file as a lift, from START to
Save and no longer. With a run live, starting a lift brings the run forward, and the reverse. `run` at a newer `schemaVersion` is
still `leftAlone`. **Race time (Ollie, 28 December 2026):** `raceSeconds` counts from START and does not stop for a pause; `RunBody.track` has one
point for each ten seconds of it, so points go on, flat, while paused and are filled in after the app was closed. When a run is finished without
running again after a pause, the race ended at that pause, and the points after it are dropped. A race of more than twelve hours sends no points.
Pace, splits, zones and XP stay on active time. The new files above may be made beside slice 3; the four changed ones wait for 3b.

- [ ] Failing tests `ActiveClockTests`: 0 to 600 s, paused 600 to 648, resumed, at 700 gives 652 active and 700 race; a clock moved back never
  goes below its last answer; `finishIsAPause`: Finish at 700, Keep going at 820, at 830 gives 662 active and 830
  race; paused at 600 and finished at 900 is a race of 600. `RunBodyTests`: round trip; an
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
then Endurance). No live distance means no XP figure until a distance is typed. No `figures`: "XP waiting", no number. The shown
total is `max(now, highestTotal)` and each skill `max(now, highestXP)`. When the skill shown changes from Conditioning to
Endurance, `highestXP` starts again but `highestTotal` does not, or the run would be counted under both. The finish shows the true
figures.

- [ ] Failing tests with no multipliers: 3,000 m in 1,080 s has base 3,780; 60 s more standing still computes 3,581 but shows
  3,780, and the finish figure is 3,581. A 5 km plan at 6:00 pace shows Endurance at 100 s. No plan at 3 m/s: Conditioning and no
  Endurance at 599 s, the reverse at 601 s, and the total neither falls nor rises by more than 1% as it moves. 3,000 m typed for
  100 s is `.invalid` and returns "check the distance".
- [ ] `HeartZones.zone(beats: Double, reference: CardioXP.HeartRateReference, constants: CardioXP.Constants) -> Int` is
  `max(1, CardioXP.band(...))`, and `HeartZoneClock` (`Codable, Sendable, Equatable`; `seconds: [Double]`, `mutating func add(_
  duration: Double, zone: Int?)`) keeps five sums that **always add up to the active time**. It is given every active second from
  START. `nil`, no fresh reading, counts in the last zone there was, or in zone 1 before the first reading. `HeartZonesTests`:
  maximum 190 and resting 60, 80 beats is zone 1, 150 is 2, 165 is 4, 178 is 5; 20 s of nil, 60 s in zone 3 and 10 s of nil give
  20, 0, 70, 0, 0, which is 90; a round trip through JSON goes on where it stopped. No maximum heart rate, or no reading in the whole
  run: the zones are left out. Every later slice uses this pair.
- [ ] Run, implement, commit.

### Task 9: The live run and its save steps

**Produces:** `LiveRun` (`@MainActor`, no screen): `start`, `pause`, `resume`, `finish`, `keepGoing`, `type(metres:)`, `save`,
`discard`. It writes the envelope at START, every 10 seconds while running, and on every press, before any call to Apple or the server.
`RunSaveStep`: `running, finished, saving, healthAnswered(WorkoutRecorderSave), submissionWritten(Data), accepted(recordID),
trackSent, done`. `RunSender` does each next step and writes it down before starting the one after. It is given its client and two
closures, `willSend(activityID)` and `received(HealthActivityReceiptPayload)`, so the Watch can use it without an inbox:

1. Finish press: freeze `finishPressedAt`, pause session and clock. Keep going resumes both. The run is still the draft.
2. Save: write the envelope, step `saving`, to its own unsent file named by `runID`; remove the draft; clear the workout. The place is
   free at once, so another workout can start. Then `recorder.finish`, given ten seconds. `refused` or `noAnswer`: carry on without
   Health.
3. Write the exact bytes of `HealthActivitySubmission`: workout ID is Health's, or `runID` when there is none; dates are Health's,
   or ours; active seconds and metres always ours; `heartRateBaseXP` nil; `formulaVersion` the server's.
4. Call `willSend`, then `POST /activities/health`; 200 and `duplicate` both count as accepted.
5. `POST /activities/track`. No answer, 429 and 5xx are tried again. Any other refusal, 404 included, is written to the trial
   record and the track is dropped, so nothing is tried for ever.
6. Delete the unsent file and the route file.

Unsent runs lie beside slice 1's unsent lifts, one file each, and are sent the same way: after Save, on becoming active and on each
`workoutCoordinator.cycleFinished`, oldest first, one at a time. TRAIN shows them in the same list with slice 1's sentence. A launch
that finds both a draft and an unsent run with its `runID` removes the draft. `LiveWorkoutFiles` gains:
```swift
func unsentRuns(scope: String) throws -> [RunDraft]; func writeUnsent(_ run: RunDraft, scope: String) throws
func removeUnsentRun(_ runID: UUID, scope: String) throws
```

**The finish** uses slice 2's claim, not slice 1's quiet opening. `willSend` claims `ActivityAwards.activityID(foundingRecordID:)`
of the record about to be sent; if the receipt names another activity (`duplicate`), that one is claimed instead. The page is
given a `WorkoutFinishSummary` made from the run (`sets` and `setsBeaten` 0, `skills` in the preview's order), then the ordinary
refresh brings the result and it pours as a lift does: one skill at a time, with one banner for each skill that rose (programme).
`RecordedRuns`, a short list per account on this device, holds each ID claimed, which is
the result's `workoutID`. It is given to the inbox as slice 2's
`recordedRuns: () -> Set<String>`, which `isRecordedHere(_:)` asks: every Health activity has the same shape of ID, so the ID alone
cannot say.

**Asked, not paid.** A receipt with `linkState == .pending` has no XP and no result is coming. The finish releases the claim and
shows today's "Same activity?" question (`PhoneActivityReceiptView`'s) with both answers and "Later". Nothing waits for a pour.

Diaries: also post the outing (`diarySubmitOutings`) with the same workout ID when there is one, or with `runID` only when Health
answered `refused`. After `noAnswer` nothing is posted, because Health's own copy may still arrive and would count twice. This
works with "Recorded workouts" off. Ironroad's own workout is skipped by `HealthWorkoutMapping`, on every device: the run is paid
only as it was sent here, and its copy in Health is never paid or asked about. The diaries still read the copy.

- [ ] Failing tests in `app/tests/iOS/LiveRunTests.swift` with `ScriptedRun` and a fake client: a 6 km run writes 200 points for
  2,000 s; `resumesFromEveryStep` stops after each step, rebuilds from disk and ends with one accepted submission of identical
  bytes; Health refused sends `health-<runID>`; Health answering at 11 s still sends `runID` once; no signal keeps the unsent file
  and shows "XP waiting"; `anUnsentRunHoldsNothingUp`: a run saved with the server stopped, then START of a lift works and a
  second run too, then the server is back and all arrive; files as left between writing and removing give one run; `willSend`
  comes before the request, and a receipt naming another activity moves the claim; `asksInsteadOfPouring` for a `.pending`
  receipt; a track answered 503 is sent again and one answered 404 is dropped and the run is `done`; START and Finish each ask for
  figures, and a failed second read keeps the first; Discard leaves no file and calls `recorder.discard()`; a changed account
  cannot send the other player's run.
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
  `GPSDistanceSource.swift` and `AppleWorkoutRecorder.swift`, and no file under `game/sources/` names latitude.
- [ ] Implement, `tools/scripts/regenerate-project.sh`, `./tools/scripts/test.sh`, `make app-check`. Update both privacy documents: Ironroad
  now writes workouts it recorded, and the track goes to the server. `PrivacyInfo.xcprivacy` needs no location entry, since none
  is collected.

### Task 11: A run that outlives the app

- [ ] Failing tests: relaunching with a running envelope restores clock, metres and track to the last 10 s without a tap; missing
  track points are filled by a straight line, and the closed time joins the last heart zone; `recover` returning false carries on
  with GPS alone; a crash after Finish goes on at the save step; a draft whose Finish was pressed 12 h ago, and Save never, is
  offered as "Save or discard", never sent by itself.
- [ ] `RouteFile` (Application Support, excluded from backup): the first line is the first fix's place in degrees, then one
  `RouteFix` a line, from which the adapter makes Apple's locations again. It exists because Apple loses an unfinished route when
  the app dies. Discard and `done` delete it. Entry: `IronroadSceneDelegate.scene(_:willConnectTo:options:)` in `PadWindow.swift`,
  with `shouldHandleActiveWorkoutRecovery` and `recoverActiveWorkoutSession`; the background activity session is made again first.
  A crash between Health's save and our writing of its ID: look in Health for our `runID` before saving again.
- [ ] Commit. With Task 13 done, merge 6b and release `sh-train-run-recorder` as `dark`. Nothing in the app starts a run yet.

### Task 12: Lifts to Apple Health (6c, a release of its own)

- [ ] `LiftHealthWriter.save(_:)` uses `HKWorkoutBuilder` (iOS 18), `.traditionalStrengthTraining`, the workout's start and end
  and its Ironroad ID as the external UUID, after the server accepts the lift, on the device it was logged on. Tests: a repeat
  finds the external UUID and saves nothing; refused Health leaves the lift saved and shows nothing;
  `HealthWorkoutMapping.workout(from:)` returns nil for it, so it is never paid as cardio. Asked at the first START of a lift only
  if the player has not been asked before.

### Task 13: The trial record

- [ ] `TrialRecord` keeps the newest 2,000 lines and at most 256 KB. Each workout's lines start with a header, then one line for each
  event, `seconds since START, event`:
  ```swift
  public struct TrialRecordHeader: Codable, Sendable, Equatable {      // device: the model, "iPhone18,1", never its given name
      public let build: String, device: String, system: String, kind: String, startedAt: Date
  }
  ```
  Events: session state, app asleep or awake, age of last reading, reading gap over 15 s, link dropped, each save step and its answer.
  Tests: a file always opens with a header that decodes to build, device, system and kind; line 2,001 drops the oldest event, and a
  header goes only with its last event; the enum has no case that can hold a coordinate or a heart rate.
- [ ] Settings, Workout diagnostics, both devices: a `ShareLink`, "Send trial record", given a **list** of files, because slice 8 adds
  the Watch's beside this one. The row shows while `parts[.run]` is on.

### Task 14: iPhone screens

- [ ] Set-up (`train.run.setup`), board `RunPick`: "How far" at the top with − and + in whole kilometres from 1 to 42, and one step
  below 1 is "No distance". The kind, "Outdoor run", is a button at the right of that line and opens the app's own panel with the
  four; the board has no other room for it once slice 7's six rows are in. All remembered per kind. START at the foot.
- [ ] Numbers, board `RunPlain`: "Run" or "Walk" at the top left, distance, five zones and heart only while
  `HeartRateReading.isFresh`, Time, Pace, Average, XP and "62 in 820 m", split bars (longer when faster; green when as fast as
  this run's average, amber when slower), Pause, FINISH. Paused: still figure, "Paused 0:48", RESUME, Finish. Finish, boards
  `RunDoneRun` and `RunDoneWalk`: still picture, four figures (distance, Time, Pace, and "Last time" only if history has one:
  today's metres less what that run's average gives in the same time), typed distance when there is no source (starts at the set
  distance), SAVE WORKOUT, Keep going, Discard. After a pause the time says both, "33:48 running, 35:48 in all". Then slice 2's pour, or the question of Task 9. Leaving the finish runs slice 2's
  `finishClosed`. The Run tile needs `parts[.run]` and iOS 26.
- [ ] Every fixed sentence goes into `RunCopy`. A second table registered under the name `workoutLog` would replace slice 1's, so it
  registers as `trainRun`, a new name in the `workoutLog` tier's context set in `DisplayCopyPolicy` and in the required list of
  `DisplayCopyRegistryTests`. Slices 7, 13, 14, 15 and 16 add their words to it.
- [ ] Unit tests on the view values: a run's finish has no tile about sets; 100.05 km, a 3:04:09 clock and 1,234,567 XP fit 375
  points; indoors never asks for location; with no live distance the page holds what Constraints say and no figure that is 0 or a
  dash. Photograph TRAIN with `run` on and `lift` off too, which slice 1's `showsTrain` allows.

### Task 14b: Kinetics at the finish

Ollie, 28 December 2026: "It looks like we've completely forgotten kinetics in this whole interaction". The approved boards are `KinForge` and `KinShort`;
the rules are in [Race your medals](../specs/2026-12-28-medal-ghosts-design.md), "Kinetics at the finish". The order is XP, forge, chest.
The forge is `sh-forge-muscle-blows`'s own `PhoneKineticsForgeView`, on master since `e00acc4c3`. It gains one option, off by default, so the lifting finish stays as it is:
start at the first blow. The run's finish has just counted the XP, and the forge would count it again.

The forge's builder left these notes. They come from reading the code; none of it has been built or run.

- **Showing it.** Pass `awards`, `totalXP`, `receipt` and `onContinue`; `PhoneWorkoutOutcomeScreen.swift` is the example. On iPhone it is full screen and the host puts Skip in its own
  toolbar; with `isWide` it also takes `close` and `skip`. Blows go smallest first and equal ones keep the order passed, so pass a run's skills as Conditioning, Calves, Quads,
  Hamstrings, Endurance. A receipt that makes no coin ends on "Effort carried forward".
- **The option.** In `ForgeEngine.init` set `effortAlpha` to 0, leave out `countUp()` and set `phase` to `.ready`, or the counting page shows as it fades. In the view, call `forge.begin()`
  the first time `isRunning` turns true, so it still waits for its pictures; `begin()` does nothing once forging.
- **No stall.** `ForgeScene` draws the large pictures early, in `readyPictures`, only while `phase` is `.counting`, which this option skips: call it in the first moments of forging too, before the
  first blow lands. Load `ForgeArt.shared` off the main thread while the run's own finish is up. Without the early drawing the forge stalled for 168 ms, which a still picture does not
  show: film it and look at the gaps between frames.

- [ ] Failing tests on the finish's view values, from the server's `KineticsForgeReceipt` and nothing else: 1,500 XP carried and 36,420 won reads "Next Kinetic", "1,500 / 4,000 XP", then
  "9 Kinetics", "1,920 / 4,000 XP"; 900 carried and 2,428 won keeps "Next Kinetic" and ends at "3,328 / 4,000 XP"; no receipt gives no card and no forge; opened again from the Log, no forge.
- [ ] Build: the card under the skills, "Forge your effort", the forge full screen, "View rewards" back to the finish, then "Open the chest". With no chest the card takes the full width. The forge plays
  once, by `pendingForgeIDs` as today; the lifting finish is untouched. iPad: the forge's own wide layout. Photograph beside the boards. Commit.

### Task 15: iPad screens

- [ ] `PadTrainRun` in slice 1's full-window host. Running is board `PadRunPlain` without a live distance: the clock large across
  the window, "Time" under it, Pause and FINISH side by side at the foot, 66 high, with no empty half. Tall and narrow use the
  iPhone's column. Distance is typed at the finish and location is never asked for. A fresh heart rate and its zones
  stand where the board draws them; with none, the clock takes the room and no place is left empty. The big
  distance and the split bars come with a machine in slice 15. The finish has picture left (the road with your runner), XP and
  buttons right. Test at 1194×834, 834×1194 and 507×834: no text cut, both buttons on screen.

### Task 16: A whole run, driven

- [ ] `app/tests/iOSUITests/TrainRunTests.swift` on the practice server, by slice 0's whole-workout runner; the QA default of
  `IRONROAD_TRAIN_PARTS`, and `practice_world.py`'s, become `lift,run`. Scripted: start 5 km, pause, resume, stop the server,
  Finish, Save, see "XP waiting", start the server, see the pour; the Log has one run with Ironroad's badge. Once more with the
  app closed at 1 km. On iPad: type 3.00 km. Then real GPS code: `xcrun simctl location <device> start --speed=3 …` round an
  invented loop near 0,0 for 600 s, app killed at 300 s: distance within 3% of the loop, and the track agrees.
- [ ] Do the steps in "The contract for this slice". The programme's short check, one review of the branch, the points of the
  programme's "Done".

### Task 17: Release

- [ ] Server first (already out from Task 5), then the app, then `IRONROAD_TRAIN_PARTS = "lift,run"` in `fly.toml` and a deploy; it
  is on for the owner only. Release `sh-train-run`. Send Ollie one run's card.

## Server, storage and release notes

One migration, one table, three routes. No new server variable: `run` joins the list in
`IRONROAD_TRAIN_PARTS`. Task 3 changes what every player sees today, so its line ships with 6a; the other two with 6c. Lines for
`releases.json`:
- "Two recordings of the same run now ask which to count, instead of paying twice."
- "Go for a run or walk in Ironroad on iPhone: distance, pace, splits and XP, saved to Apple Health."
- "Lifts you log in Ironroad now count towards your rings in Apple Health."

Way back: taking `run` out of the list hides the tile. Runs already saved stay, and an unsent one on disk still sends.

## Hands-on list

Added to slice 17's plan: 3 km outdoors with the iPhone locked, against a measured course (within 2%); standing still for three
minutes; a tunnel or tall buildings; a phone call and music during a run; a run finished with no signal; force-quit at 1 km; the
run beside a Watch workout of the same run (question asked once); whether Apple's rings move without a Watch; heart rate from
earphones or a strap; battery used in an hour.

## Left for later

The ghost, road, strip and older runs in history: slice 7. Lock Screen: 11. Heart rate from the Watch: 12. Machines and the iPad's
own race: 14 and 15. Climb, automatic pause and laps: version 2.
