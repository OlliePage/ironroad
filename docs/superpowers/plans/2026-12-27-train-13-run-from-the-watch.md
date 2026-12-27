# Train 13: Run from the Watch

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement
> this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a run or walk recorded, raced, saved and paid from the Watch, with the iPhone at home.

**After it, a player can** start a run on the wrist, race the ghost along the road, feel the moment they pass it, see their heart
rate and zones, change the ghost's pace with the crown while paused, save, and watch the XP land.

**Architecture:** the run itself is slice 6's `LiveRun` and `RunSender`, and the race is slice 7's `Ghost`, `GhostGap`, `RunStrip`
and `JourneyScene`, all unchanged. The Watch supplies three adapters: Apple's session (from slice 8), the distance Apple measures
on the wrist, and the sender through `WatchActions`. The rest is Watch screens. One more server route opens to a Watch's key.

**Spec and programme links:** [programme](2026-12-27-train-0-programme.md), row 13 (it wins);
[design](../specs/2026-12-27-train-in-ironroad-design.md), "Running" and "Watch"; [slice 6](2026-12-27-train-06-record-a-run.md)
and [slice 7](2026-12-27-train-07-race-the-ghost.md) for every rule not repeated here. Board:
`design/concepts/train/04b-watch-finish-and-run.png` (6, 7, 8).

**Roadmap node:** `sh-train-watch-run` (new; area `shell`, L; depends on `sh-train-ghost` and `sh-train-watch`; `releaseExemption`
as there). It **absorbs `sh-watch-live-cardio`** (Task 9). **Pull requests:** 1. the route and the adapters (Tasks 2 to 4). 2. the
screens and the release (Tasks 5 to 10).

## Constraints
- **The Watch does not wait for the iPhone's settings.** A run recorded here is sent whether or not "Recorded workouts" is on, and
  is kept when changes are off, exactly as slice 8 keeps a lift.
- **One run, one payment.** Every device that finds the Health copy sends the same workout ID and is told `duplicate`.
- **One distance figure.** On the Watch it is Apple's own total for this workout, read from the session's builder: shown, raced,
  saved, paid and tracked. Nothing here adds up GPS points. `distanceSource` is `watch`.
- The route goes to Apple Health only, and only if location was allowed. A refusal costs the route, nothing else. No coordinate
  enters a log, the trial record, a fixture or the server.
- **Three taps, no more:** the end of rest and a record (slice 8), and passing the ghost. Being passed, a level and a kilometre
  are silent.
- No level-up banner from a live figure. The fireworks on the road are the only nod, as on the iPhone. No sound.
- The road draws at one point per art pixel, at most 15 frames a second on the Watch; still while paused or with the wrist down.
- With the wrist down: distance, clock to the minute, gap. Everything holds at 40 mm (162 points wide).
- The four named ghosts cannot be changed to while paused on the Watch; the crown sets a pace. No map on the Watch.

## Pictures to draw first
One sheet, `design/concepts/train/12-watch-run-states.png`, at 46 mm unless said. It goes to Ollie before the release, and no task
waits for his answer.
- **Starting:** RUN and WALK above the routines in TRAIN; set-up (outdoors or indoors, how far, "Run with"); "Looking for you".
- **Road page:** Nobody; ghost off screen with its arrow; "You're in front"; fireworks at a stone and with no stone; no heart
  rate; walking.
- **Numbers page:** no heart rate; no maximum heart rate (figures, no bars). **Paused:** with Nobody. **Wrist down:** both pages.
- **Finish:** the four figures with "XP waiting"; indoors asking for the distance; saved with bars; kept with no signal.
- **40 mm:** road page with the longest ghost name, numbers page, finish.

## Review focus
1. The Watch, the iPhone and `WatchOutingStore` all find the same run. Tasks 4 and 8.
2. Finish pressed, Health slow, the app killed before its answer. One ID in the end. Task 3.
3. A treadmill run where the wrist measured nothing: the server refuses an outing with no distance. Tasks 2 and 7.
4. The gap wobbles at zero for a minute: one tap, not ten. Task 5.
5. No signal at START, and the ghost picked has no track on the Watch. Task 6.

## Files
New, in `Apps/watchOS/Train/`: `WatchRunRecorder.swift`, `WatchDistanceSource.swift`, `WatchRouteReader.swift`,
`WatchRunSending.swift`, `WatchRunSetUp.swift`, `WatchRunRoadPage.swift`, `WatchRunNumbersPage.swift`, `WatchRunPaused.swift`,
`WatchRunFinish.swift`. New in `Apps/Shared/Orchestration/`: `WatchHeartReference.swift`. Tests of the same names in
`AppsTests/watchOS/`, and `Tests/watchOSUITests/WatchRunUITests.swift`.

Changed: slice 8's `WatchWorkoutSession.swift`, `WatchTrainHost.swift`, `WatchTrainList.swift` and `WatchRoutineListScreen.swift`;
`WatchOutingStore.swift`; `WatchNotificationCoordinator.swift` (one haptic); `Apps/Shared/ConnectionSettings.swift`; slice 6's
`ActivityTrackRoutes.swift`; `WatchKeyRouteTests.swift`, `PlayerRouteAccessTests.swift`, `LocationScanTests.swift`; `project.yml`;
both privacy documents; the release checks; `releases.json`; the decision texts in Task 9.

## Tasks
### Task 1: Read this plan again against the code of that day
- [ ] Claim the node, open the draft pull request, and correct this plan in its first commit. Check each:
  - Slices 6 and 7 as built: `LiveRun`, `RunBody`, `RunSaveStep`, `RunSender` and how it is given a client, `WorkoutRecorder`,
    `WorkoutRecorderSave`, `RaceDistanceSource`, `HeartZones`, `HeartZoneClock`, `GhostChoices.offer`, `GhostGap`, `LevelStones`,
    `JourneyScene`. **All must compile for the Watch.** If one sits in `Apps/iOS/Train/`, move it to `Apps/Shared/Train/` in a
    commit of its own first.
  - `openToAWatch` in `WatchKeyRouteTests` holds 16 routes after slice 8, without `POST /activities/track`.
  - `WatchBounds` still refuses an outing whose score does not come from distance (`method_not_allowed`), one over 48 hours, and
    one over 30 days old.
  - Whether slice 12 is in: `WatchBesideSession` must let go before a run starts here.
  - Whether Ollie's Watch needs location for a true outdoor distance. [ASSUMPTION] Apple uses GPS for an outdoor workout by
    itself, and location is wanted for the route alone. Slice 17 checks it on a measured course.
  - Whether location goes on arriving with the wrist down on `workout-processing` alone, or the Watch bundle also needs `location`
    in its background modes. [ASSUMPTION] It needs it: slice 6 adds it on the iPhone for the same call. Read Apple's page, then
    try a simulated route with the Watch app in the background. The release check in Task 3 then asks for whichever is true.
- [ ] `./scripts/test.sh` passes on the untouched branch. Draw the sheet, `python3 tools/art/validate_art.py`, send it to Ollie,
  go on. Commit.

### Task 2: The track route opens to a Watch
**Files:** `ActivityTrackRoutes.swift`, the two route tests, `Tests/IronroadServerTests/ActivityTrackRouteTests.swift`.
**Produces:** `POST /activities/track` registered `.appWrite, watch: .ordinary`. It replays nothing, so it uses none of the 60
replays a day.
- [ ] Failing tests: the route joins `openToAWatch`, both titles that count the routes say seventeen, `opened.count == 17`,
  `watchCosts` has it as `.ordinary`; a Watch key posting a track for its own run gets 201 and for another player's record 404; a
  body with `distanceSource` `watch` is stored and read back; an indoor run of 5,000 m typed at the finish passes `POST
  /activities/health` with a Watch key.
- [ ] `./scripts/test.sh --scratch-path "$SCRATCH/swiftpm" --filter WatchKeyRouteTests`, expecting 16 against 17. Implement, run,
  commit.

### Task 3: Apple's session, distance and route
**Files:** `WatchWorkoutSession.swift`, `WatchRunRecorder.swift`, `WatchDistanceSource.swift`, `WatchRouteReader.swift`,
`project.yml`, `LocationScanTests.swift`. **Produces:**
```swift
@MainActor final class WatchRunRecorder: WorkoutRecorder { init(session: any WatchWorkoutKeeping) }
@MainActor final class WatchDistanceSource: RaceDistanceSource { let kind = ActivityDistanceSource.watch }
protocol RouteReading: AnyObject { func fixes() -> AsyncStream<[RouteFix]>; func stop() }   // .refused ends the stream
// WatchWorkoutKeeping gains: func distance() -> AsyncStream<DistanceReading>
```
- `.running` or `.walking`; `.outdoor` or `.indoor`. Share adds `workoutRoute`; read adds `distanceWalkingRunning`. Metadata as
  slice 6: `runID` as the external UUID, and indoor or not. The Watch adds no distance samples of its own: Apple's are already
  there.
- The total never falls: a lower reading is ignored. No new reading for 15 s while moving is `lost`; the figure and the ghost's
  race hold.
- Both side buttons pressed together is Apple's pause (`HKWorkoutEventTypePauseOrResumeRequest`): it does what Pause and RESUME
  do.
- Finish pauses the session. Save ends it with slice 8's `finish(at:)`, waits up to 10 s, and follows slice 6's steps: `.refused`
  or `.noAnswer` sends `runID`, and after `.noAnswer` no diary outing is posted, because Health's own copy may still arrive. On
  opening again after a crash it looks in Health for `runID` before saving a second time.
- Location, asked at the first outdoor START: "Ironroad uses your location while you record an outdoor run or walk, to draw your
  route. The route stays in Apple Health and is never sent to your server."
- [ ] Failing `WatchRunRecorderTests`, scripted session: readings 10, 25, 24, 40 give 10, 25, 25, 40; 5 minutes paused adds no
  active time; the two-button event pauses once and resumes once; Health refused, location refused and both refused each finish
  with a saved run; `.noAnswer` posts no outing and `.refused` posts one; killed at each `RunSaveStep`, a new store ends with one
  submission of identical bytes; `recover` false carries on from the last 10 s on disk with no distance source, and the finish
  asks for the distance. `LocationScanTests` names `WatchRouteReader.swift`.
- [ ] Release checks: a Watch bundle without the location sentence is refused. Implement, `scripts/regenerate-project.sh`, run
  with the Watch test command in slice 8's plan (device `sh-train-watch-run Watch`), commit.

### Task 4: Sending it once
**Files:** `WatchRunSending.swift`, `WatchOutingStore.swift`, `WatchRunSendingTests.swift`, `WatchOutingStoreTests.swift`.
**Produces:** what `RunSender` is given: a client built on `WatchActions.send` for `POST /activities/health`, `POST
/diaries/outings` and `POST /activities/track`; `willSend`, which claims the activity's result on slice 8's coordinator; and
`received`, which moves the claim if the receipt names another activity. Also `WatchOutingStore`'s new `var recordedHere:
@MainActor () -> Set<String>`, the workout IDs Ironroad holds.
- Limits and waits are the table in slice 8's Task 3. A run's envelope stays until `trackSent`. The track is tried again after no
  answer, 429 or 5xx; any other refusal, 404 included, drops the track and keeps the run, as in slice 6.
- **Asked, not paid:** a receipt whose `linkState` is `.pending` has no result coming. The claim is released and the finish shows
  the Watch's own "Same activity?" question.
- `WatchOutingStore` skips an ID in `recordedHere`: it would only be told `duplicate`, and would spend a replay.
- [ ] Failing tests: a Watch run read by all three readers makes one paying record and one result; skipped here, and sent by the
  iPhone first, the Watch's own send is `duplicate` and still shows its result; changes off keeps the run and says why; account
  changed: it waits for its owner; a `.pending` receipt shows the question and waits for no pour; a track refused with 404 is
  dropped and the run is done; 429 waits 60 s; `WatchOutingFiles.clear` leaves it.
- [ ] Run, implement, commit. Merge pull request 1 with `parts.watchRun` off.

### Task 5: The race on the wrist
**Files:** `WatchRunRoadPage.swift`, `WatchRunNumbersPage.swift`, `WatchHeartReference.swift`, `ConnectionSettings.swift`, the
coordinator. **Produces:** `WatchOutcomeHaptic.overtake` (`.directionUp`), and
```swift
public struct WatchHeartReference: Codable, Equatable, Sendable {      // application context key "heartReference", optional
    public let maximum: Double; public let resting: Double?
    public var isValid: Bool { get } }                                 // maximum 100...240; resting nil or 30...120 and below maximum
```
- `JourneyScene` gains `framesPerSecond` (30 unless said), and is given 15 here and none while paused or with the wrist down. The
  road's drawings from slice 7's catalogue go into `WatchArt.xcassets` under the same names; the Watch gets no others.
- Road page (board 04b, 6): `JourneyScene` on top across the full width, with the strip below, the badge, stone, distance, heart
  rate, "62 in 820 m", pace. Numbers page (7): distance and heart rate over the five bars, their times, then time, pace and ghost.
  Crown or swipe between them.
- The iPhone sends its two heart figures with the connection. Without them the numbers page has no bars. The bars use slice 6's
  `HeartZones.zone(beats:reference:constants:)` and `HeartZoneClock`.
- `GhostGap`'s `.passed` plays the haptic once and shows "You're in front" for 3 s, then the badge returns.
- The rest of slice 6's rules hold: no reading older than 10 s, and an overtake is not repeated by a relaunch.
- Works with no scoring figures: distance, race and zones carry on, and the XP and level places say "XP waiting".
- [ ] Failing tests: gaps −5, 2, 3 tap once, at 3; 1, −1, 2, −2 never; being passed never; a relaunch does not tap for an old
  pass; a reading 11 s old is hidden; a context without `heartReference` parses as today (`WatchConnectionTransfer.parse`), and
  400 or 20 is dropped; XP never falls on screen over a slowing run; `LevelStones` fires once and opens no banner; "Your best 10.5
  km +104 m" is whole at 162 points.
- [ ] Run, implement, compare with the board at 46 and 40 mm. A 60-second run holds under 10% of one processor in the simulator.
  Commit.

### Task 6: Starting one
**Files:** `WatchRoutineListScreen.swift`, `WatchRunSetUp.swift`, `WatchTrainList.swift`, `WatchRunSetUpTests.swift`.
- RUN and WALK stand above the routines when `parts.watchRun` is on. The launcher's TRAIN is there if either Watch part is on.
- One page: Outdoors or Indoors; how far, by the crown, 1 to 50 km in halves, or No distance; "Run with": Last time, Your best, A
  set pace, Nobody (those `GhostChoices.offer` gives); START. All remembered per kind, so the usual run is two taps. Older runs
  are picked on the iPhone. START writes the envelope first and then asks for permission.
- The newest 200 rows of `GET /activities/history` and the two tracks on offer are fetched when TRAIN opens and kept by slice 7's
  `RunHistoryCache`.
- [ ] Failing tests: no signal and a kept track races as it was run; a run with no track moves at its average and says so; no
  history offers a set pace and Nobody; indoors never asks for location; START twice makes one run; START during a lift is not
  offered, TRAIN shows the lift; a helper from slice 12 lets go before the session starts.
- [ ] Run, implement, compare, commit.

### Task 7: Pause and finish
**Files:** `WatchRunPaused.swift`, `WatchRunFinish.swift`, tests.
- Paused (8): "Paused 0:42", the ghost's pace by the crown, 5 s per km a step from 2:30 to 15:00, crown up is faster; RESUME;
  Finish. The rule for a changed ghost is slice 7's, once, 9 m in front. A Just ahead ghost never occurs here.
- Finish: distance, time, average pace, "Last time" as slice 7 works it out; Save workout, Keep going, Discard (asks once). With
  no distance, the crown types it in 0.1 km steps from the set distance, and Save waits until it is above 0.
- After Save: slice 8's finish page and its `claimResult`, with the run's skills, then the box. No signal: "Saved on this Watch.
  It will be sent when there is signal."
- [ ] Failing tests: −9 m after two steps and RESUME, and untouched after two steps there and back; three minutes on the finish,
  then Keep going, adds a pause of three minutes; typed 5.0 km sends 5,000 and an empty track; typed for 100 s says "Check the
  distance"; Discard leaves no Health workout and no file; the box opens once.
- [ ] Run, implement, compare, commit.

### Task 8: Nothing plays twice
**Files:** slice 8's `WatchTrainArrivalTests.swift` and the coordinator's "shown elsewhere" mark.
- [ ] Failing tests: the result of a run saved here plays here, and neither the notice nor the next opening plays it again; the
  same run's notice on the iPhone opens in the ordinary quiet way; slice 6's "Same activity?" question about it waits for the end
  of a workout; each of slice 8's six arrivals mid-run leaves distance and clock going.
- [ ] Run, implement, commit.

### Task 9: The written rule that forbids it
- [ ] `docs/product/2026-09-06-grill-session-decisions.md`, decision 25: a dated note under Guards. "Superseded on the Watch,
  <date>: three taps on the wrist and a badge that counts live replace 'no haptics' and 'updates on wrist-raise'. No sound, and no
  level-up from a live figure, both stand." Slice 11a has already dated a note there for the Lock Screen: add to it, do not
  replace it. The same in one line at `HANDOVER.md:3914`, `docs/product/2026-09-06-ironroad-pitch.md:275`,
  `ironroad-app-spec.md:894` and `research/2026-09-06-grill-session-decisions.md:246`.
- [ ] `sh-watch-live-cardio` becomes `out`, its title gains ", superseded" and its summary "Built as part of sh-train-watch-run."
  Take it out of the `depends` of `go-companions`, its one dependant, and put nothing in its place: the new node is exempt from
  the release gate. Run `python3 tools/roadmap/build_tech_tree.py`.
- [ ] Privacy policy and audit: the Watch now records runs, reads heart rate and distance during one, keeps the route in Apple
  Health, and sends the distance every ten seconds. `git grep -n "wrist-raise"` finds no line outside dated plans and the roadmap
  that states the old rule without its note. Commit.

### Task 10: Drive it and ship
- [ ] `WatchRunUITests` on the practice server, iPhone simulator **shut down**, each ending with one run in the Log: 3 km scripted
  against last time, passing it once; the app killed at 1 km; the server stopped at Save; Health refused; indoors with a typed
  distance. Then the iPhone opened with "Recorded workouts" on: still one.
- [ ] The programme's "Done, for every slice", items 4 to 8; `make app-check-full` once on the branch.

## Server, storage and release notes
- No migration or new route. Slice 6's track route opens to a Watch key: 16 to 17. `playerRoutes.count` is unchanged.
- `IRONROAD_TRAIN_PARTS` gains `watchRun`, owner only until slice 17. Off hides RUN and WALK; a run in progress or kept still
  finishes and sends.
- Server first, then the app, then the switch. An older Watch ignores the new context key, and an older iPhone does not send it.
- `releases.json`: "Run or walk from your Watch: race your ghost, feel it when you pass, and see your zones."

## Hands-on list (slice 17's plan already holds most of it; add what is missing)
1. Three measured kilometres outdoors with the iPhone at home: distance within 2%, with location allowed and again refused.
2. Is the badge readable at a glance while running; is the tap felt; does the picture keep up when the wrist comes up.
3. A treadmill: how far out is the wrist's distance.
4. Battery after an hour with the road showing. The Action button and both buttons together to pause.
5. The same run read afterwards by iPhone, iPad and Watch pays once.

## Left for later
- Splits, any past run, "Your usual" and "Just ahead" on the wrist. Rows and rides on the Watch. Starting a run from the Action
  button.
- "Carry on here" between Watch and iPhone, and a map of a Watch run anywhere but the iPhone (slice 16 draws it from the saved
  route).
