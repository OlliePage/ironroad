# Train 17: Tried, mended, 1.0

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** every part of Train that a simulator cannot prove is tried by Ollie on real devices and machines, mended, and tried again.

**What this slice is now.** Ollie tries every part as it is released (programme, "Releases"), so most of the table below is crossed off before this
slice starts. This is the last look: what nobody has tried yet, the machines, and the whole app once through. The two pages shrink to match.

**Read again on 28 December 2026** against the code of the release being joined that evening. What had moved:

- **The trial record held runs and walks only.** The same evening lifts were added (`sh-train-lift-record`): when each set was logged and from where, rests, holds, refused
  presses and what saving answered, and no weights, reps or names. What was lifted is still only in the Log and in what Ollie says.
- **The Watch's record could not leave the Watch.** Slice 8's Task 5a had not been built. It was, the same evening (`sh-train-watch-record`): the iPhone's
  "Send trial record" now shares two files, its own and the Watch's. The iPad's shares the iPad's.
- **A run's times began again from 0** if the app was closed and opened during it. Mended with this task. Builds 3638 and before still did it, and the
  replay refuses such a record by name.
- **The track runs by the race's clock,** which does not stop for a pause, and not by active time.
- **A fault in how far a run went cannot be replayed from the record,** because it holds no place and so nothing to put through `RunDistanceFilter`. What is
  replayed is the presses, the gaps and the distance that came out.
- **No app writes a machine's recording yet,** and none exists. Its half of the replay goes with the first app that does (`sh-train-machines`).
- **Released today or tonight:** lifting and running on iPhone, iPad and Watch, and the Lock Screen. The Watch beside the iPhone (12), machines (14, 15) and the map (16)
  are not, so they are not on the first page. The scheduled rest card was never built (11), so its line, its trial row and its mend are out.

**After it, a player can** trust all of it: the version is 1.0, and a treadmill, a bike and a Concept2 rower are known to work.

**Architecture:** Ollie's part is one page to follow and one button to press. The trial record, kept since slice 6, tells Claude what
happened. Each fault becomes a test that replays it, then a change to one adapter, not to a screen. The second visit is for the machines
and for whatever failed the first time.

**Spec and programme links:** [design](../specs/2026-12-27-train-in-ironroad-design.md), "Acceptance criterion" under Rowing;
[programme](2026-12-27-train-0-programme.md), rule 3 and "Ollie's acceptance rule for machines"; the older [phone-off
evening](2026-12-26-watch-phone-off-test-evening.md), whose steps 1, 2, 8 to 12 and 14 are folded in here.

**Roadmap nodes,** one for each pull request: `qa-train-replay` (new; area `quality`, S; depends on the nodes of slices 1 to 16; released
`done`) for the replay reader and the page; `sh-train-mend-<what>` (new, made with `claim.py --new` when the fault is known), one for each
fault mended; and last `qa-train-hands-on` (depends on the first and on every mend) for version 1.0. **Pull requests** in that order.

## Constraints

- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. A mend that changes a screen needs a fresh
  checker's verdict on it again, never the mender's own.
- Each release's note asks Ollie to try its own lines, and nothing waits for the answer. A line passed is crossed off here with its build and date.
  What is left makes one visit, a mend and one more visit. That is the plan, not a limit: a machine that fails on the second goes back to Task 4.
- The machine rule is Ollie's and is not softened here. If the club has no treadmill or bike that shares its distance, show what was found
  and ask what counts, with this recommendation: prove each on one machine elsewhere, or release 1.0 with that kind of machine still
  marked "waiting". Until Ollie answers, the version stays where it is; the mends go out regardless.
- The trial record holds no heart rate and no location. Machine recordings have the heart-rate field blanked before they are written, and
  carry no name or serial number.
- No test message reaches anyone else, and nothing is deleted from Ollie's Log or Apple Health without Ollie saying so.
- A mend may be released between the visits by the ordinary route. The part it belongs to can be turned off first, on the server.

## Pictures to draw first

TRAIN with no lifting on it (Task 6), on iPhone and iPad, unless slice 6 has already added it to the contract. It is drawn on the canvas first,
pinned and added to `contract.json` under slice 6 with its device and what must be there, and sent to Ollie without stopping the work. A
screen that a mend adds goes the same way.

## Review focus

1. **The record is empty, cut short or from two builds.** The replay names the gap and the build; it never invents readings. Task 2,
   `aGapIsReported`, `aCutLastLineIsDropped`, `timesBeginAgain`.
2. **A workout that failed to save and was sent again later.** It counts once. Task 4, `aReplayedSavePaysOnce`.
3. **The machine's screen and Ironroad round differently.** "Matches" means within one step of the machine's own display. With slices
   14 and 15, `matchesTheConsole`.
4. **A mend for one machine breaks another.** Every recording ever kept is replayed for every change. With slices 14 and 15, `everyRecordingStillPasses`.
5. **The owner-only rule comes off for too much, or for too little.** Lifts wait for `sh-train-friends`, but a second player's run needs its
   scoring figures. Task 6, `aSecondPlayerGetsNoLifting`, `aSecondPlayersRunIsPriced`.

## Files

New: `Tests/IronroadCoreTests/TrialReplay.swift`, `TrialReplayTests.swift`; `docs/operations/train-gym-visit.html`; from the first visit on,
`Tests/Fixtures/train/<visit>/` (`record.txt`, `track.json`, later `*.jsonl`), named in `exclude` for `IronroadCoreTests` in `Package.swift`;
`docs/operations/<date>-train-visit-1.md` and `-visit-2.md` (results; the date is the day of the visit). Changed: the adapter at fault each
time; slice 1's `TrainService.parts(for:)` and the guard on `GET /train/figures` in `TrainRoutes.swift`; `project.yml` line 20; `Apps/Shared/releases.json`; `HANDOVER.md`; the roadmap.

## The page for the first visit

[`docs/operations/train-gym-visit.html`](../../operations/train-gym-visit.html): one page to keep on the iPhone, sent to Ollie as a private page. Written again on
29 December for the release with Server v57, because the first visit never happened. Ten things in the order of one visit, from before leaving to home again, each with what to do, what
should happen, and "Worked" or "Did not", which that iPhone remembers. Four are marked as never tried on the real thing: the gym bike, the Watch on a ride, the treadmill, and
the medals on the map. A button copies the answers.

**Left off it, with the reason:** the iPad, the rower and a minute out of the machine's reach (ten things at most; the rower and the reach are below); the medals on
the Watch (only in a run started on the Watch); planning for tomorrow and everything marked H below (another day, no gym).

## The page for the second visit

Once slices 12 and 14 to 16 are released. First, whatever failed on the first visit, and the Watch beside the iPhone: heart rate on the iPhone, one tap at
the end of rest, and no old figure after a minute out of reach. Then on a Concept2 rower, a treadmill and a bike, on the machines that connected before:

| Do this | It passes when |
|---|---|
| Choose the workout, stand by the machine, tap it once in the list | It is joined, with nothing to type and nothing in the iPhone's own Bluetooth settings |
| 1,000 m on the rower, 1 km on the treadmill, 3 km on the bike, against a set pace | The figure moves when you do, stops when you stop, and reaches the finish when the machine does |
| Half way, walk out of reach until it says Reconnecting, then come back | It joins again by itself, and the distance you missed is there |
| Finish. Take a picture of the machine's screen before touching it, then save | Ironroad's distance and the machine's are the same, to the last figure the machine shows |

Do the rower and the treadmill once more on the iPad. Then send the trial record again.

## Hands-on list

Everything the slices left for a real device, and where it is tried. Read again from the lists of plans 00 to 16 on 28 December 2026. **1 to 5** is a part of
the first page. **H** is another day, with no gym. **2nd** waits for a release and goes on the second page. The programme's rule still holds: a line that
passes is crossed off here with its build and date.

| Slice | What only a real device can show | Where |
|---|---|---|
| 1 | A real session from START to Save; the preview equal to the saved XP | 2 |
| 1 | The same lift also in Hevy: one question, one payment; START and Save with no signal; an hour with the screen awake: battery | H |
| 2 | The pour, the banner and the taps at arm's length | 2 |
| 2 | Sound off stays silent; the phone pocketed straight after Save | H |
| 3, 11 | One alert at the end of rest, never two; a hold timed with hands on the floor, five seconds enough to get down, the ring read from there; the plate words match the bar | 2 |
| 3 | The dawn readable across a gym on iPad, and Ready long enough to look up | 3 |
| 4 | A real record named rightly, its buzz felt | 2, if one falls |
| 5, 9 | A sweaty thumb on the strip and on + and − (does holding run too fast?); the bar read at arm's length; swap with one hand | 2 |
| 5, 9 | Hevy switched off keeps its workouts out; a routine made on the iPhone is on the Watch next time it opens | H |
| 6 | Fifteen minutes locked with music; a minute still adds nothing; the distance against one that is known | 1 |
| 6 | Thirty minutes locked; a tunnel; a call part way; force-quit at 1 km; within 2 per cent of a measured course; finished with no signal; heart rate from earphones or a strap | H |
| 6, 8 | Apple's Fitness has each workout once, and the rings move | At home |
| 7 | The road smooth and readable in sunlight; the ghost's distance judged at a glance; is 9 m the right start; the overtake on time | 1 |
| 8 | A whole workout with the iPhone off; heart rate on the rest page within ten seconds; the crown with wet hands; the tap when rest ends, wrist down | 4 |
| 8 | Not thrown off the screen by a notice; another app's workout started in the middle; the Watch restarted in the middle; Health refused, then allowed; an hour's battery | H |
| 11 | Log set locked, in view and flat; after swiping Ironroad away; one press, one set, with the count last chosen (`nt-train-lock-press`); an overtake lights the screen once | 1, 2 |
| 11 | Log set after an hour locked, and before the first unlock after a restart; an overtake silent with Sound off; the Dynamic Island beside music and a call; the panel in the Watch's Smart Stack | H |
| 11 | The panel on the iPad's Lock Screen | 3 |
| 12 | The iPhone wakes the Watch, and how fast; one tap at the end of rest or an overtake, not two; loss and return at 30 metres; one workout in Health, not two; a lift on the iPad with the iPhone locked in a pocket: its heart rate comes, for an hour; battery on both | 2nd |
| 13 | Distance on the wrist; the badge read and the tap felt while running; the page there as the wrist comes up; both buttons to pause; pays once whichever device reads it | 5 |
| 13 | Three measured kilometres, with location and without; on a treadmill; an hour's battery | H |
| 14, 15 | The four checks on each machine; the words Menu and Connect, and the four digits; ErgData open first; the last person's metres left on the monitor; joined while moving; intervals; Menu part way; a paused belt; a bike paid from its watts; five minutes locked keeps the link; let go after Save; a rower that is not a Concept2; iPad joined; the Watch beside the iPhone shows the boat and the bicycle keeping up; an outdoor ride in a pocket | 2nd |
| 16 | The map drawn from a real route, then followed on a second run; a Watch run's route followed; the map in sunlight; the iPad's corner square pressed while moving | 2nd |
| First Watch release | An Apple Workout walk with the iPhone off arrives and pays once; box, gear and lamp on the Watch. Its own page: the phone-off evening | H |
| All | iPad mini tall and wide, beside another app; an hour of road on the iPhone and Watch: heat; double tap cannot be tried on a first Ultra | H |

## Tasks

### Task 1: Read this plan again against the code of that day

- [x] Every "Hands-on list" of plans 00 to 16 is in the table above, less what a simulator has since proved (own exercises, records' figures, warm-ups).
- [x] "Send trial record" and the header: see "Read again" at the top. The built names are in Task 2.
- [x] The scheduled rest card was never built. Its lines are out.
- [x] Every sentence quoted on the page was read in the app's own words (`WorkoutLogCopy`, `RunCopy`, `RaceWords`, `SettingsCopy`).
- [ ] What has worked in ordinary use already: calls made with the Watch's own key since Server v42, saves, and any trial records sent. Read-only, by whoever
      may read the live server. Not done on 28 December: the builders did not touch it that night.
- [ ] With slices 14 and 15: the club is David Lloyd in Bristol. Name on the second page the best treadmill, bike and rower to try first, by make.
- [x] `qa-train-replay` claimed, draft pull request open, this plan corrected.

### Task 2: Replay a record

**Consumes:** `TrialRecord`, `TrialRecordHeader` and `TrialEvent` (a header for each workout, then `seconds since START, event`), and the run's track as
`GET /activities/track/:recordID` gives it (`ActivityTrackPayload`: `stepSeconds` 10, by the race's clock). **Produces**, for tests only:

```swift
struct TrialReplay {
    static func read(_ text: String) throws -> [TrialReplay]                 // every workout in the file; a cut last line is dropped, any other unknown line refused
    let header: TrialRecordHeader; var events: [Event]                       // build, device, system, kind, startedAt; (seconds, TrialEvent)
    func gaps(_ source: TrialEvent.Source = .distance, longerThan least: Int = 15) -> [ClosedRange<Double>]   // the quiet before Finish included
    func run(_ track: ActivityTrackPayload) throws -> RunBody                // the run as the app had it: its presses and its readings
}
```

- [x] Written, with `TrialReplayTests`: `aFileOfThreeWorkouts`, `aCutLastLineIsDropped`, `onlyItsOwnWords` (a place, a distance or a heart rate is refused),
      `aGapIsReported`, `aRunIsPlayedAgain`, `keptGoing`, `timesBeginAgain`.
- [x] Every line is timed from its own run's START and goes under that run, after the app was closed, or another run has begun, as well
      (`TrialRecord.add(_:at:of:)`, in `sh-train-watch-record`).
- [ ] Run once in the sweep, `--filter TrialRe`. Then merge and release `qa-train-replay` as `done`.

**To make a test of a fault:** put the record in `Tests/Fixtures/train/<visit>/record.txt` and the server's answer for the track in `track.json`, read them off the disk as
`MachineRecording` does, and say in the test what should have been: `gaps()` for readings that stopped, `run(_:)` for time, distance, splits and XP.

**With the first app that writes a machine's recording** (`MachineRawLog`, `{"t":12.25,"c":"pm5General","h":"5046…"}`): a reader of its lines, `matchesTheConsole` (within one step of the
machine's own display: rower 1 m, treadmill 10 m), `everyRecordingStillPasses` and `noRecordingNamesAPersonOrMachine` (every heart-rate byte 255 or 0; no field but
`t`, `c` and `h`). Until there is one, those tests would read nothing and always pass.

### Task 3: The first visit

- [ ] Release what is on master. Confirm on the live server that `lift,run,lockScreen,watch,watchRun` are on for the owner, and that build and server match.
- [ ] Rehearse the page on the simulators with the scripted sources, every step in order, and mend the wording. Send it to Ollie as a private
      page that opens on the iPhone. Ask for a day; carry on with everything else meanwhile.
- [ ] When the record arrives, write `docs/operations/<date>-train-visit-1.md`: each step passed, failed or not tried, with the evidence. Commit
      what is replayed as fixtures. Tell Ollie the outcome in a few plain sentences.

### Task 4: Mend

Take faults in the order of the page, because later ones often come from earlier ones. For each: read the record, write the replay test that
fails the same way, change the adapter, run every recording, one pull request.

| If the record shows | Change this first |
|---|---|
| Readings stop within a minute of locking | `GPSDistanceSource` and `AppleWorkoutRecorder`: which session starts first, and whether both are held to Finish. The screens stay |
| Metres while standing still | `RunDistanceFilter`'s numbers: the 20 m step from the anchor, the mean of five fixes, and the worst accuracy allowed (20 m). Never a shorter step: 5 m steps more than doubled the distance |
| Log set asks for Face ID or does nothing | The panel's button opens Ironroad at the set instead; its label says so |
| No heart rate, or an old one shown | Slice 12's link: how it asks the Watch again. A reading over 10 s old must be hidden already; if it was not, mend that first |
| Two workouts in Health, or two payments | Turn that part off on the server, correct the record with Ollie, then mend who owns the session |
| Machine listed but not joined | The Concept2 page's words first, then the 10 s allowed for joining |
| Machine never listed | Not a fault of the code until a second make fails too. Note the console, tell Ollie |
| Distance right but the figure jumps or lags | The gliding between readings, never the saved figure |
| Over 30 per cent of battery in an hour [ASSUMPTION: the limit is Claude's] | Road at 15 pictures a second instead of 30, on that device |

- [x] `aReplayedSavePaysOnce` on the practice server (`TwoPlayersTests`, 28 December, `qa-train-second-player`): the exact bytes of a lift, a run and
      its track sent twice, and then Health's copy of the run, under the run's own ID and under another. No row of the player's changes after the
      first sending, and there is one award for each.
- [ ] A fault on a screen, not an adapter: `capture`, `pair`, a fresh checker's `record`, then `gate --slice` with the slice that built it.
- [ ] Release the mends together by the runbook. Say to Ollie what works now that did not.

### Task 5: The second visit

- [ ] Rewrite the second page: only what failed or was not tried, then the three machines by name. Send it.
- [ ] Write the results as in Task 3. Each machine needs all four checks from one unbroken recording, and the photograph of its screen. Release the
      nodes of slices 14 and 15 (`sh-train-machines`, `sh-train-treadmill-bike`, and `sh-train-river` and `sh-train-treadmill`, which went out with them) from "waiting for the machines" only then.
- [ ] Anything that fails returns to Task 4. If the club has no machine that can pass, put the question in Constraints to Ollie.

### Task 6: 1.0

- [x] The two server rules and their tests, on 28 December under a card of their own (`qa-train-second-player`), written and not yet run. Still to do
      here: photograph TRAIN as that player sees it. **As built:** `aSecondPlayerGetsNoLifting` and `aSecondPlayersRunIsPriced` are steps of
      `TwoPlayersTests`' `nothingCrosses`, because two players who both have a run and a weight are there already. With `run` on, two more things
      open to a second player, each only on their own records: the runs to race with their tracks, and medals. The asking for the runs, walks and
      rides of all the years before Ironroad (`wantsOlderOutings`) stays the owner's, because the privacy policy says Ironroad looks back to the first
      scored session, or 30 days if there is none. The
      practice server leaves `lockScreen` off, so the parts there are `run`, `watchRun` and `machines`.
- [ ] Claim `qa-train-hands-on`. The rules, as they were asked for. Server: `theOwnerHasEveryPart`; `aSecondPlayerGetsNoLifting`: `parts(for:)` gives a second
      player `run`, `lockScreen`, `watchRun` and `machines` true, `lift` and `watch` false, and `POST /train/workouts` and `GET /train/figures`
      with `ids` still answer them 403. `aSecondPlayersRunIsPriced`: `GET /train/figures` with no `ids` answers any player who has `run`,
      `watchRun` or `machines` 200, with their own totals, multipliers and body mass and an empty list, and `RunPreview` gives their run a
      figure; a player with none of the three gets 403. Slice 1 already shows TRAIN for any part, so its test for `run` alone only has to go
      on passing. Lifting for friends needs `sh-train-friends`. Nobody else can meet this until sign-in is switched on. Implement, run, and
      photograph TRAIN as that player sees it.
- [ ] Every line of the hands-on table is passed, or carries its reason and a node. Update `HANDOVER.md`, `sh-train-in-ironroad`'s summary, and the
      privacy audit's list of permissions against what the finished app asks for. Check that decisions 16 and 25 in
      `docs/product/2026-09-06-grill-session-decisions.md` say what slices 6, 11 and 13 made true.
- [ ] `project.yml` line 20: `MARKETING_VERSION: 1.0.0`; run `scripts/regenerate-project.sh`. An archive that passes `scripts/prepare_testflight.py`
      must read 1.0.0 in all six bundles. The build number carries on: `next_number` in `scripts/testflight_upload.py` counts across versions.
- [ ] Do the steps in "The contract for this slice": every screen of slices 1 to 16 looked at once more on the build that becomes 1.0, with
      `gate --slice 16 --photos <photos>`, and no line left `differs`.
- [ ] One review, the programme's short check, merge, release server then app, live check, `shipped.py`, teardown. Then tell Ollie it is 1.0, and
      what is not in it.

## Server, storage and release notes

- No migration or route; pinned counts stay. Two server rules change (Task 6): which parts a second player has, and who may read the player's
  own figures. Apps since slice 1 show TRAIN for any part that is on, so the server may go out first. The way back is the same rule put back, and any `parts` switch turned off.
- Release lines: one for each mend a player would notice, dated its own day. For 1.0: "Version 1.0: lift, run, row and ride, all recorded in
  Ironroad."

## Left for later

A friend's lifting (`sh-train-friends`), stretches that pay Flexibility (`sh-train-stretches`) and the personal-best bonus
(`pr-personal-record-bonus`). Version 2: a Watch joined straight to a machine, carrying a workout on from another device, changing a workout after
Save, the Watch counting reps. Bikes that send only power, such as some Wattbikes, would pay but not race.
