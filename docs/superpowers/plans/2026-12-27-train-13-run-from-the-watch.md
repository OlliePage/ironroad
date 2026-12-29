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
and [slice 7](2026-12-27-train-07-race-the-ghost.md) for every rule not repeated here. Boards: `WatchRun`, `WatchRunPlain` and
`WatchPause` in `design/contract/train/`.

**Roadmap nodes** (area `shell`; `releaseExemption` as on the other Train nodes), one for each pull request, because `claim.py` will not
claim a node again once it is merged:
1. `sh-train-watch-run-adapters` (M; depends on `sh-train-ghost` and `sh-train-watch`): the route and the adapters, Tasks 1 to 4.
   Released `dark`, switched off by "`watchRun` is not in `IRONROAD_TRAIN_PARTS`".
2. `sh-train-watch-run` (L; depends on the first): the screens and the release, Tasks 5 to 10. It **absorbs `sh-watch-live-cardio`**
   (Task 9).

**Slice 14a may be built beside this slice; 14b and 14c start once this one has merged,** because they change `JourneyFrame`,
`JourneyScene` and `ActivityTrackRoutes.swift`.

## As the code was on 28 December 2026
Read against master at `853bd0eba`, before the first edit. Where a task below says otherwise, this is what is built.
- **One branch, one pull request:** `claude/sh-train-watch-run`, the two cards in turn. The lead joins and releases it.
- Everything a run is made of already sits in `app/sources/Shared/Train/` or the package, but for the road's drawing: `JourneyScene.swift`,
  `MedalArt.swift` (the ghosts' colours) and `TrainRunAssets.xcassets` move to `app/sources/Shared/`. So no picture is copied into
  `WatchArt.xcassets`, which the iPhone and its widget also carry and where every name would stand twice.
- `JourneyScene` needs no `framesPerSecond`: it draws one moment, and whoever shows it says how often. On the wrist it leaves the
  badge to the page, because its own is of the iPhone's size.
- The road is drawn on whole pixels. The board's hills are two thirds of their size and its stone nine tenths; the app has the hills
  at half and the stone at one. You stay in the middle when you pause, where the board moves you 20 points aside.
- Lifting sends with `WatchTrainKeys.client`, a `SkillsAPIClient` with this Watch's own key, and not with `WatchActions.send`. A run
  does the same. `RunSender` already has the claims, `.pending`, a track refused and the waits; nothing of it is written again.
- There is no `RunHistoryCache`: slice 7's is `RunsToRace`, up to 1,000 runs, with the tracks on the disk. The Watch asks it for 200.
- `GhostChoices.offers` names the best by its distance ("Your best 6 km"), and lists any past run (`history`), which the Watch leaves out.
- `FrontWords` last 1.5 s on the iPhone. The Watch keeps its own 3 s from the moment of the pass.
- There is no `WatchTrainList.swift`, `WatchTrainProof.swift` or `WatchTrainArrivalTests.swift`: the list is `WatchTrain.listed`, the states
  are in `WatchTrainPractice.swift` and the tests in `WatchTrainTests.swift`.
- `openToAWatch` holds 16 routes. A server with `watchRun` and without `run` must still answer the history, a track and the figures.
- Slice 12 is not built, so there is no helper to let go of.
- Location with the wrist down: `CLBackgroundActivitySession.h` in the watchOS 27.3 SDK says that a session is active only for "an app
  which includes Location in its UIBackgroundModes". The Watch bundle names it, and the release check asks for it.
- `MedalWatch` and `MedalWatchWon` came after the medals, as card `sh-train-watch-medals` (slice 23 of the contract).

Decided while it was built:
- **Whose copy of a run is sent.** The Watch passes over any workout in Health that Ironroad recorded itself (Apple's external ID and an
  Ironroad source), in `WatchOutingReader`. A list of what was recorded here would have been too late: Health can hand the copy over
  before the run is sent, and the server pays whichever reaches it first.
- **The gap is judged when the wrist measures.** Health gives a distance every few seconds. Told every second, the ghost would seem to
  go by between two readings and be passed again at the next, with a tap each time. `RaceState` compares both at the moment of the
  reading, and draws the road on at your pace for up to six seconds.
- **START asks for Health and location first,** and only then starts the clock and writes the run down.
- **The distance can be typed** when nothing measured the run, and also when what measured it stopped for good (the app was closed and
  Apple no longer had the session). It opens at the distance that was set, or at what was measured.
- **To pause:** a touch on the page brings up one wide PAUSE button for four seconds, so that a wet sleeve cannot stop a run. Both side
  buttons together do it at once. The board shows neither.
- **The trial record stays on the Watch.** Slice 8 built no way to bring it to the iPhone, and this slice adds none. Since then
  `sh-train-watch-record` has (slice 8, Task 5a).
- `WatchRunSending.swift` was not needed: `LiveRun` and `RunSender` do all of it. The page's own model is `WatchRun.swift`. The practice
  server and the states are in `WatchRunPractice.swift`, and the tests of Tasks 3, 4, 6, 7 and 8 in `WatchRunTests.swift`.

## Constraints
- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and timings
  from `source/`. Where this plan and a board differ, the board wins. A fresh agent who built none of it compares each screen; the
  builder never records a verdict.
- **The Watch does not wait for the iPhone's settings.** A run recorded here is sent whether or not "Recorded workouts" is on, and
  is kept when changes are off, exactly as slice 8 keeps a lift.
- **One run, one payment.** Every device that finds the Health copy sends the same workout ID and is told `duplicate`.
- **One distance figure.** On the Watch it is Apple's own total for this workout, read from the session's builder: shown, raced,
  saved, paid and tracked. Nothing here adds up GPS points. `distanceSource` is `watch`.
- The route goes to Apple Health only, and only if location was allowed. A refusal costs the route, nothing else. No coordinate
  enters a log, the trial record, a fixture or the server.
- New words go in slice 6's `RunCopy`, so the copy test reads them.
- **Three taps, no more:** the end of rest and a record (slice 8), and passing the ghost. Being passed, a level and a kilometre
  are silent.
- No level-up banner from a live figure. The fireworks on the road are the only nod, as on the iPhone. No sound.
- The road draws at one point per art pixel, at most 15 frames a second on the Watch; still while paused or with the wrist down.
- With the wrist down: distance, clock to the minute, gap. Everything holds at 40 mm (162 points wide).
- The four named ghosts cannot be changed to while paused on the Watch; the crown sets a pace. No map on the Watch.
- Medals ([plan](2026-12-28-train-medals.md)): boards `MedalWatch` and `MedalWatchWon`, by the switches last set on the iPhone, with no edge tabs. After the XP, board `KinWatch`: the coin, "9 Kinetics" and the bar, from the server's receipt, with no forge.

## Pictures to draw first
Drawn on the canvas first, so that they join the contract under slice 13 (source, picture, what must be there), and gathered on one
sheet, `design/concepts/train/14-watch-run-states.png`, at 46 mm unless said. Sent to Ollie as they are made; the work goes on.
- **Starting:** RUN and WALK above the routines in TRAIN; set-up (outdoors or indoors, how far, "Run with"); "Looking for you".
- **Road page:** Nobody; ghost off screen with its arrow; "You're in front"; fireworks at a stone and with no stone; no heart
  rate; no live distance.
- **Numbers page:** no heart rate; no maximum heart rate (figures, no bars). **Paused:** with Nobody. **Wrist down:** both pages.
- **Finish:** the four figures with "XP waiting"; indoors asking for the distance; saved with bars; kept with no signal.
- **40 mm:** road page with the longest ghost name, numbers page, finish.

## Review focus
1. The Watch, the iPhone and `WatchOutingStore` all find the same run. Tasks 4 and 8.
2. Finish pressed, Health slow, the app killed before its answer. One ID in the end. Task 3.
3. A treadmill run where the wrist measured nothing: the server refuses an outing with no distance. Tasks 2 and 7.
4. The gap wobbles at zero for a minute: one tap, not ten. Task 5.
5. No signal at START, and the ghost picked has no track on the Watch. Task 6.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **Watch screens this slice builds:** `WatchPause`, `WatchRun`, `WatchRunPlain`.
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 13. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files
New, in `app/sources/watchOS/Train/`: `WatchRunRecorder.swift`, `WatchDistanceSource.swift`, `WatchRouteReader.swift`,
`WatchRunSending.swift`, `WatchRunSetUp.swift`, `WatchRunRoadPage.swift`, `WatchRunNumbersPage.swift`, `WatchRunPaused.swift`,
`WatchRunFinish.swift`. New in `app/sources/Shared/Orchestration/`: `WatchHeartReference.swift`. Tests of the same names in
`app/tests/watchOS/`, and `app/tests/watchOSUITests/WatchRunUITests.swift`.

Changed: slice 8's `WatchWorkoutSession.swift`, `WatchTrainHost.swift`, `WatchTrainList.swift`, `WatchRoutineListScreen.swift`,
`WatchTrainProof.swift` and `WatchTrainArrivalTests.swift`; `WatchOutingStore.swift`; `WatchNotificationCoordinator.swift` (one
haptic); `app/sources/Shared/ConnectionSettings.swift`; slice 7's `JourneyScene.swift` (`framesPerSecond`); slice 6's `RunCopy.swift` and
`ActivityTrackRoutes.swift`; `QAServerConfiguration.swift`, `practice_world.py` and `fly.toml` (the part); `WatchKeyRouteTests.swift`,
`PlayerRouteAccessTests.swift`, `LocationScanTests.swift`; `project.yml`; both privacy documents; the release checks; `releases.json`;
the decision texts in Task 9.

## Tasks
### Task 1: Read this plan again against the code of that day
- [x] Claim `sh-train-watch-run-adapters`, open the draft pull request, and correct this plan in its first commit. Check each:
  - Slices 6 and 7 as built: `LiveRun`, `RunBody`, `RunSaveStep`, `RunSender` and how it is given a client, `WorkoutRecorder`,
    `WorkoutRecorderSave`, `RaceDistanceSource`, `HeartZones`, `HeartZoneClock`, `GhostChoices.offer`, `GhostGap`, `LevelStones`,
    `JourneyScene`. **All must compile for the Watch.** If one sits in `app/sources/iOS/Train/`, move it to `app/sources/Shared/Train/` in a
    commit of its own first.
  - `openToAWatch` in `WatchKeyRouteTests` holds 16 routes after slice 8, without `POST /activities/track`.
  - `WatchBounds` still refuses an outing whose score does not come from distance (`method_not_allowed`), one over 48 hours, and
    one over 30 days old.
  - Whether slice 12 is in: `WatchBesideSession` must let go before a run starts here.
  - Whether Ollie's Watch needs location for a true outdoor distance. [ASSUMPTION] Apple uses GPS for an outdoor workout by
    itself, and location is wanted for the route alone. Slice 17 checks it on a measured course.
  - Location with the wrist down needs `location` in the Watch bundle's `UIBackgroundModes`, by Apple's own header (above).
- [ ] `./tools/scripts/test.sh` passes on the untouched branch. Draw the states, `python3 tools/art/validate_art.py`, send them to Ollie,
  go on. Commit.

### Task 2: The track route opens to a Watch
**Files:** `ActivityTrackRoutes.swift`, the two route tests, `game/tests/IronroadServerTests/ActivityTrackRouteTests.swift`.
**Produces:** `POST /activities/track` registered `.appWrite, watch: .ordinary`. It replays nothing, so it uses none of the 60
replays a day.
- [ ] Failing tests: the route joins `openToAWatch`, both titles that count the routes say seventeen, `opened.count == 17`,
  `watchCosts` has it as `.ordinary`; a Watch key posting a track for its own run gets 201 and for another player's record 404; a
  body with `distanceSource` `watch` is stored and read back; an indoor run of 5,000 m typed at the finish passes `POST
  /activities/health` with a Watch key.
- [ ] Slice 8's `PT WatchKeyRouteTests` with this node's `N`, expecting 16 against 17. Implement, run,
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
  active time and thirty flat points; the two-button event pauses once and resumes once; Health refused, location refused and both refused each finish
  with a saved run; `.noAnswer` posts no outing and `.refused` posts one; killed at each `RunSaveStep`, a new store ends with one
  submission of identical bytes; `recover` false carries on from the last 10 s on disk with no distance source, and the finish
  asks for the distance. `LocationScanTests` names `WatchRouteReader.swift`.
- [ ] Release checks: a Watch bundle without the location sentence is refused. Implement, `tools/scripts/regenerate-project.sh`, run
  with slice 8's `WT` and this node's `N`. Write session state, reading gaps and save steps to the Watch's own trial record, as slice 6
  does on the iPhone; slice 8 already sends that file there. Commit.

### Task 4: Sending it once
**Files:** `WatchRunSending.swift`, `WatchOutingStore.swift`, `WatchRunSendingTests.swift`, `WatchOutingStoreTests.swift`.
**Produces:** what `RunSender` is given: a client built on `WatchActions.send` for `POST /activities/health`, `POST /diaries/outings`
and `POST /activities/track`; `willSend`, which calls slice 8's `claimResult(workoutID:)` with the activity's ID before anything is
sent; and `received`, which releases that claim and claims the other if the receipt names another activity. Also `WatchOutingStore`'s
new `var recordedHere: @MainActor () -> Set<String>`, the workout IDs Ironroad holds.
- Limits and waits are the table in slice 8's Task 3. At Save the run moves to slice 6's unsent file, named by its `runID`, which stays
  until `trackSent`. It never holds the place of the next workout. The track is tried again after no
  answer, 429 or 5xx; any other refusal, 404 included, drops the track and keeps the run, as in slice 6.
- **Asked, not paid:** a receipt whose `linkState` is `.pending` has no result coming. The claim is released and the finish shows
  the Watch's own "Same activity?" question.
- `WatchOutingStore` skips an ID in `recordedHere`: it would only be told `duplicate`, and would spend a replay.
- [ ] Failing tests: a Watch run read by all three readers makes one paying record and one result; skipped here, and sent by the
  iPhone first, the Watch's own send is `duplicate` and still shows its result; changes off keeps the run and says why; account
  changed: it waits for its owner; a `.pending` receipt shows the question and waits for no pour; a track refused with 404 is
  dropped and the run is done; 429 waits 60 s; `WatchOutingFiles.clear` leaves it; a run saved with no signal, then a lift started and
  saved, then signal: both arrive once.
- [ ] Run, implement, commit. Merge pull request 1 with `parts[.watchRun]` off, release its node `dark`.

### Task 5: The race on the wrist
**Files:** `WatchRunRoadPage.swift`, `WatchRunNumbersPage.swift`, `WatchHeartReference.swift`, `ConnectionSettings.swift`, the
coordinator. **Produces:** `WatchOutcomeHaptic.overtake` (`.directionUp`), and
```swift
public struct WatchHeartReference: Codable, Equatable, Sendable {      // application context key "heartReference", optional
    public let maximum: Double; public let resting: Double?
    public var isValid: Bool { get } }                                 // maximum 100...240; resting nil or 30...120 and below maximum
```
- `JourneyScene` gains `framesPerSecond` (30 unless said), and is given 15 here and none while paused or with the wrist down. The
  road's drawings in `app/sources/iOS/TrainRunAssets.xcassets` (slices 6 and 7) go into `WatchArt.xcassets` under the same names; the Watch
  gets no others. A walk uses the runner's figure, its stride driven by the walk's own metres.
- Road page: `JourneyScene` on top across the full width, with the strip below, the badge, stone, distance, heart
  rate, "62 in 820 m", pace. Numbers page: distance and heart rate over the five bars, their times, then time, pace and ghost.
  Crown or swipe between them.
- The iPhone sends its two heart figures with the connection. Without them the numbers page has no bars. The bars use slice 6's
  `HeartZones.zone(beats:reference:constants:)` and `HeartZoneClock`, whose five times always add up to the run's clock.
- With no live distance the rule is the iPhone's: the road moves at the set pace, else at 6:00 a kilometre (10:42 walking), with no
  ghost, badge or metres, and the finish asks for the distance.
- `GhostGap`'s `.passed` plays one light tap and shows "You are past it" in the badge for 3 s, and being passed plays two heavy taps and shows "Your ghost is past you", then the name and gap return. That is
  the Watch board's time; the iPhone's words leave sooner.
- The rest of slice 6's rules hold: no reading older than 10 s, and an overtake is not repeated by a relaunch.
- Works with no scoring figures: distance, race and zones carry on, and the XP and level places say "XP waiting".
- [ ] Failing tests: gaps −5, 2, 3 tap once, at 2; 1, −1, 2, −2 never; being passed never; a relaunch does not tap for an old pass; a
  reading 11 s old is hidden; a context without `heartReference` parses as today (`WatchConnectionTransfer.parse`), and 400 or 20 is
  dropped; 60 s before the first reading and 30 s with none later leave the five zone times equal to the clock; XP falls on
  screen as the run does (`docs/product/2026-12-28-no-soft-landings.md`); `LevelStones` fires once and opens no banner; "Your best 10.5 km +104 m" is whole at 162 points.
- [ ] Run, implement, mend against the boards at 46 and 40 mm. A 60-second run holds under 10% of one processor in the simulator.
  Commit.

### Task 6: Starting one
**Files:** `WatchRoutineListScreen.swift`, `WatchRunSetUp.swift`, `WatchTrainList.swift`, `WatchRunSetUpTests.swift`.
- RUN and WALK stand above the routines when `parts[.watchRun]` is on. The launcher's TRAIN is there if either Watch part is on.
- One page: Outdoors or Indoors; how far, by the crown, 1 to 42 km in whole kilometres, or No distance; "Run with": Last time, Your
  usual, Your
  best, A set pace, Nobody (those `GhostChoices.offer` gives); START. All remembered per kind, so the usual run is two taps. Any other
  past run is picked on the iPhone; on the Watch that is version 2. START writes the envelope first and then asks for permission.
- The newest 200 rows of `GET /activities/history` and the two tracks on offer are fetched when TRAIN opens and kept by slice 7's
  `RunHistoryCache`.
- [ ] Failing tests: no signal and a kept track races as it was run; a run with no track moves at its average and says so; no history
  offers a set pace and Nobody, one run no usual, and two runs Your usual; indoors never asks for location; START twice makes one run;
  START during a lift is not offered, TRAIN shows the lift; a helper from slice 12 lets go before the session starts.
- [ ] Run, implement, mend against its boards, commit.

### Task 7: Pause and finish
**Files:** `WatchRunPaused.swift`, `WatchRunFinish.swift`, tests.
- Paused (8): "Paused 0:42", the ghost's pace by the crown, from 2:30 to 15:00 per km, crown up is faster; RESUME; Finish.
  The crown's stops are the multiples of 5 s and the ghost's own pace, as on the board: 5:38, 5:35, 5:30. A changed ghost is slice 7's
  rule: at each step it slides to 9 m in front, in about half a second, and turning back to its own pace puts it back with its own gap.
  No badge shows while paused, as drawn; RESUME keeps the ghost where it is and the badge returns with its new pace. A ghost left alone runs on
  through the pause, and "its own gap" is the one it has by then (slice 7's race clock). A Just ahead
  ghost never occurs here.
- Finish: distance, time, average pace, "Last time" as slice 7 works it out; Save workout, Keep going, Discard (asks once). With
  no distance, the crown types it in 0.1 km steps from the set distance, and Save waits until it is above 0.
- After Save: slice 8's finish page, with the run's skills, then the box. Closing it calls `releaseClaim(workoutID:)`. No signal:
  "Saved on this Watch. It will be sent when there is signal."
- [ ] Failing tests: −9 m at 5:30 after two steps from 5:38, before and after RESUME, and untouched after two steps there and back;
  three minutes on the finish,
  then Keep going, adds a pause of three minutes; typed 5.0 km sends 5,000 and an empty track; typed for 100 s says "Check the
  distance"; Discard leaves no Health workout and no file; the box opens once.
- [ ] Run, implement, mend against its boards, commit.

### Task 8: Nothing plays twice
**Files:** slice 8's `WatchTrainArrivalTests.swift` and, if a test asks for it, the coordinator's `claimResult(workoutID:)` and
`releaseClaim(workoutID:)`.
- [ ] Failing tests: the result of a run saved here plays here, and neither the notice nor the next opening plays it again; the
  same run's notice on the iPhone opens in the ordinary quiet way; slice 6's "Same activity?" question about it waits for the end
  of a workout; each of slice 8's six arrivals mid-run leaves distance and clock going.
- [ ] Run, implement, commit.

### Task 9: The written rule that forbids it
- [ ] `docs/product/2026-09-06-grill-session-decisions.md`, decision 25: a dated note under Guards. "Superseded on the Watch, <date>:
  three taps on the wrist and a badge that counts live replace 'no haptics' and 'updates on wrist-raise'. No sound, and no level-up
  from a live figure, both stand." Slices 11a, 8 and 12 have already dated notes there, for the Lock Screen, for lifting and for
  helping the iPhone: add to them, do not replace them. The same in one line at `HANDOVER.md:3914`,
  `docs/product/2026-09-06-ironroad-pitch.md:275`, `ironroad-app-spec.md:894` and
  `research/2026-09-06-grill-session-decisions.md:246`.
- [ ] `sh-watch-live-cardio` becomes `out`, its title gains ", superseded" and its summary "Built as part of sh-train-watch-run."
  Take it out of the `depends` of `go-companions`, its one dependant, and put nothing in its place: the new node is exempt from
  the release gate. Run `python3 tools/roadmap/build_tech_tree.py`.
- [ ] Privacy policy and audit: the Watch now records runs, reads heart rate and distance during one, keeps the route in Apple
  Health, and sends the distance every ten seconds. `git grep -n "wrist-raise"` finds no line outside dated plans and the roadmap
  that states the old rule without its note. Commit.

### Task 10: Drive it and ship
- [ ] The practice server's own parts gain `watchRun`. `WatchRunUITests` by slice 8's `check_train.py watch`, iPhone simulator **shut
  down**, each ending with one run in the Log: 3 km scripted
  against last time, passing it once; the app killed at 1 km; the server stopped at Save; Health refused; indoors with a typed
  distance. Then the iPhone opened with "Recorded workouts" on: still one.
- [ ] Do the steps in "The contract for this slice". Then the programme's "Done, for every slice", items 4 and 6 to 9.

## Server, storage and release notes
- No migration or new route. Slice 6's track route opens to a Watch key: 16 to 17. `playerRoutes.count` is unchanged.
- `IRONROAD_TRAIN_PARTS` in `fly.toml` gains `watchRun`, owner only until slice 17. Off hides RUN and WALK; a run in progress or kept
  still finishes and sends.
- Server first, then the app, then the switch. An older Watch ignores the new context key, and an older iPhone does not send it.
- `releases.json`: "Run or walk from your Watch: race your ghost, feel it when you pass, and see your zones."

## Hands-on list (slice 17's plan already holds most of it; add what is missing)
1. Three measured kilometres outdoors with the iPhone at home: distance within 2%, with location allowed and again refused.
2. Is the badge readable at a glance while running; is the tap felt; does the picture keep up when the wrist comes up.
3. A treadmill: how far out is the wrist's distance.
4. Battery after an hour with the road showing. The Action button and both buttons together to pause.
5. The same run read afterwards by iPhone, iPad and Watch pays once.

## Left for later
- Splits, any past run and "Just ahead" on the wrist. A Watch joined to a gym machine by itself. Starting a run from the Action
  button.
- "Carry on here" between Watch and iPhone, and a map of a Watch run anywhere but the iPhone (slice 16 draws it from the saved
  route).
