# Train 17: Tried, mended, 1.0

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** every part of Train that a simulator cannot prove is tried by Ollie on real devices and machines, mended, and tried again.

**What this slice is now.** Ollie tries every part as it is released (programme, "Releases"), so most of the table below is crossed off before this
slice starts. This is the last look: what nobody has tried yet, the machines, and the whole app once through. The two pages shrink to match.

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
   `aGapIsReportedNotFilled`, `aCutLastLineIsDropped`.
2. **A workout that failed to save and was sent again later.** It counts once. Task 4, `aReplayedSavePaysOnce`.
3. **The machine's screen and Ironroad round differently.** "Matches" means within one step of the machine's own display. Task 2,
   `matchesTheConsole`.
4. **A mend for one machine breaks another.** Every recording ever kept is replayed for every change. Task 2, `everyRecordingStillPasses`.
5. **The owner-only rule comes off for too much, or for too little.** Lifts wait for `sh-train-friends`, but a second player's run needs its
   scoring figures. Task 6, `aSecondPlayerGetsNoLifting`, `aSecondPlayersRunIsPriced`.
6. **The scheduled rest card is switched on because a simulator liked it.** It is tried on Ollie's own locked iPhone first. Task 4.

## Files

New: `Tests/IronroadCoreTests/TrialReplay.swift`, `TrialReplayTests.swift`; `Tests/Fixtures/train/<visit>/*.jsonl`;
`docs/operations/<date>-train-visit-1.md` and `-visit-2.md` (results; the date is the day of the visit). Changed: the adapter at fault each
time; slice 1's `TrainService.parts(for:)` and the guard on `GET /train/figures` in `TrainRoutes.swift`; `project.yml` line 20; `Package.swift` if the fixtures must be kept
out of a bundle; `Apps/Shared/releases.json`; `HANDOVER.md`; the roadmap.

## The page for the first visit

Sent to Ollie as one page to keep on the iPhone. The order matters: what most else leans on comes first.

**Before you leave.** Charge the iPhone, the Watch and, if you are taking it, the iPad. Update Ironroad on each from TestFlight and open it
once with the iPhone beside the Watch. Keep one loot box unopened and one lamp. Pick a routine with a barbell lift, a dumbbell lift and a
timed hold. Take ordinary earphones. When Ironroad first asks about Apple Health, location or Bluetooth, say yes. If anything goes
wrong, take a picture of the screen and carry on; you do not have to work out why. (The timed rest card's line in part 3 is on the page
only if slice 11 shipped that card switched off. If it did not, the line comes out.)

| | Do this | You should see | If not |
|---|---|---|---|
| **1. The Watch by itself** (at home, 15 minutes) | Switch the iPhone off, not just to Aeroplane Mode. On the Watch open Ironroad, then Settings, then Refresh server status. Then once more with the Watch's Wi-Fi off, if it has a mobile plan | "Last read succeeded", and the time beneath it is now, both times | Skip 5 and 7 |
| | Still off: do one light set of anything from TRAIN on the Watch, finish, save. Open your box, wear something, take it off, rub the lamp | Its XP, then the chest. Each finishes on the Watch | Skip 5 |
| | In the Watch's Settings app, not Control Centre, turn off Wi-Fi and mobile. Do one more set and save. Turn them back on and open Ironroad | "Kept", then its XP | Take a picture |
| **2. A run in your pocket** (30 minutes) | iPhone on. Start an outdoor run of 5 km against Nobody, lock the iPhone, put it away. Play music. Stand still for one minute at a crossing | On the locked screen: distance and time, still moving. No distance added while you stood | Skip 7. Do the rest |
| | Unlock it half way. Look at the road, the numbers and the map. Pause, wait, Resume. Finish and save | The map is the way you came. XP, levels, chest | Picture of each |
| **3. Lifting** (30 minutes) | Start your routine on the iPhone. Leave the Watch in your bag. After the first set, lock the iPhone and put it on the bench | One alert when rest ends | Carry on |
| | Press Log set on the locked screen: once holding it up to your face, once with it flat on the bench | The set is logged both times | Say which |
| | Swipe Ironroad away in the middle. Open it again. Change a weight, swap one exercise, do the timed hold | Every set still there. The bar shows the right plates | Picture |
| | In Ironroad's Settings, Workout diagnostics, turn on "Try the timed rest card". Lock the iPhone for three rests of two minutes: leave the first alone; in the second press +15 s; in the third swipe Ironroad away before it ends, and press Log set on the card | Each time one card, never two. It lights and sounds once, within 3 seconds of zero, and the +15 moves it. Log set works | Turn it off again and say what it did |
| | Save. Note the XP waiting before Save and the XP after | The same number | Write both down |
| **4. The Watch beside the iPhone** (10 minutes) | Put the Watch on. Start a short workout on the iPhone. Rest with your arm down | Heart rate on the iPhone. One tap on the wrist when rest ends | Carry on |
| | Walk away from the iPhone for a minute and come back | Heart rate goes, then returns. No old figure stays | Picture |
| **5. The Watch alone, in the gym** (10 minutes) | iPhone off. Two exercises on the Watch: turn the crown for weight and reps, swap one | A tap when rest ends. Easy to press between sets | Tell me what was fiddly |
| **6. A first look at the machines** (15 minutes) | iPhone on. Concept2: press Menu, then Connect. On the iPhone choose Row and tap the one that shows its number. Row a minute, stop, row again. Walk away until it drops, come back. Save | The boat moves with you and carries on after the drop | Picture of the list |
| | One treadmill and one bike the same way. Take a picture of each machine's name and of its screen at the end | The machine in the list. If it is not there, that is the answer I am after | Try one other make |
| **7. The Watch on the way home** (15 minutes) | iPhone off, in your bag. Run or walk on the Watch against Last time. Raise your wrist now and then | The badge counts, one tap if you overtake. Afterwards one workout in the Log | Picture |

**At the end.** Switch everything on and open Ironroad on each. On the iPhone: Settings, Workout diagnostics, Send trial record. It
sends the Watch's as well. Tell me anything that annoyed you, even if it worked. If you have only an hour, do 1, 3 and 6 and keep 2 and 7 for another day.

**At home that week,** in any order: log one workout in Hevy and in Ironroad at the same time, and see that it asks. Go for a five-minute walk
with Apple's Workout app and the iPhone off, then open Ironroad on the Watch. Run the same road as in part 2 again, against Last time.
Leave a workout open and the iPhone locked for an hour, then press Log set. Rest once with the iPad across the room.
If you have a bicycle, ride for half an hour with the iPhone locked in a pocket.

## The page for the second visit

First, whatever I list from the first visit. Then on a Concept2 rower, a treadmill and a bike, on the machines that connected before:

| Do this | It passes when |
|---|---|
| Choose the workout, stand by the machine, tap it once in the list | It is joined, with nothing to type and nothing in the iPhone's own Bluetooth settings |
| 1,000 m on the rower, 1 km on the treadmill, 3 km on the bike, against a set pace | The figure moves when you do, stops when you stop, and reaches the finish when the machine does |
| Half way, walk out of reach until it says Reconnecting, then come back | It joins again by itself, and the distance you missed is there |
| Finish. Take a picture of the machine's screen before touching it, then save | Ironroad's distance and the machine's are the same, to the last figure the machine shows |

Do the rower and the treadmill once more on the iPad. Then send the trial record again.

## Hands-on list

Everything the slices left for a real device, and where it is tried. H = at home that week, no visit.

| Slice | What only a real device can show | Where |
|---|---|---|
| 1 | A real session from START to Save; the preview equal to the saved XP; the same lift also in Hevy: one question, one payment; START and Save with no signal; an hour with the screen awake: battery | 3; H |
| 2 | The pour, the banner and the taps at arm's length; Sound off stays silent; the phone pocketed straight after Save | 3 |
| 3, 11 | One alert at the end of rest, never two, and none if you came back first; the dawn readable across a gym, on iPad too; a hold timed with hands on the floor | 3; H |
| 4 | A real record named rightly, and none for a warm-up | 3 |
| 5, 9, 10 | A sweaty thumb on the strip and on + and − (does holding run too fast?); the bar read at arm's length; Hevy switched off keeps its workouts out; a routine made on the iPhone is on the Watch next time it opens; your own exercise pays | 3, 5; H |
| 6 | Thirty minutes locked with music; three minutes still adds nothing; a tunnel; a call part way; force-quit at 1 km; within 2 per cent of a measured course; finished with no signal; Health shows one workout and the rings move; heart rate from earphones or a strap | 2; H |
| 7, 16 | The road smooth and readable in sunlight; the ghost's distance judged at a glance; is 9 m the right start; the overtake on time; the map drawn from a real route, then followed on a second run; a Watch run's route followed; the iPad's corner square pressed while moving | 2, 7; H; visit 2 |
| 8 | A whole workout with the iPhone off; kept with no signal; crown and tick with wet hands; not thrown off the screen by a notice; another app's workout started in the middle; the Watch restarted in the middle; Health refused, then allowed; heart rate within 10 s | 1, 5; H |
| 11 | Log set locked, in view and flat; after an hour locked; after swiping away; before the first unlock after a restart; zero on the clock; the scheduled rest card, if it shipped switched off; an overtake lights the screen once, silent with Sound off; beside music and a call; on the iPad's Lock Screen and in the Watch's Smart Stack | 2, 3; H |
| 12 | The iPhone wakes the Watch, and how fast; one tap at the end of rest or an overtake, not two; loss and return at 30 metres; one workout in Health, not two; a lift on the iPad with the iPhone locked in a pocket: its heart rate comes, for an hour | 4; H |
| 13 | Distance on the wrist over a measured course, with location and without; on a treadmill; badge and taps; both buttons to pause; an hour's battery; the same run read by iPhone, iPad and Watch pays once | 7; H |
| 14, 15 | The four checks on each machine; the words Menu and Connect, and the four digits; ErgData open first; the last person's metres left on the monitor; joined while moving; intervals; Menu part way; a paused belt; a bike paid from its watts; an outdoor ride in a pocket; five minutes locked keeps the link; let go after Save; a rower that is not a Concept2; iPad joined; the Watch beside the iPhone shows the boat and the bicycle keeping up | 6; H; visit 2 |
| First Watch release | An Apple Workout walk with the iPhone off arrives and pays once; box, gear and lamp on the Watch | 1; H |
| All | iPad mini tall and wide, beside another app; an hour of road on the iPhone and Watch: heat and battery; double tap cannot be tried on a first Ultra | H |

## Tasks

### Task 1: Read this plan again against the code of that day

- [ ] Copy every "Hands-on list" from plans 00 to 16 into the table above; add what is missing, drop what a simulator or a release has since proved, and
      give each H line that needs Ollie a place on the page.
- [ ] Check in the released build that one press of "Send trial record" on the iPhone shares two files, its own and the Watch's (slice 8 sends
      it when a workout ends and when the app opens), and that each workout in them opens with slice 6's header: build, device, system and
      kind of workout. Read the built names of `TrialRecord`, `TrialRecordFile` and slice 14's `MachineRawLog` into Task 2.
- [ ] Did slice 11 ship the scheduled rest card switched off? Then Ollie must be able to turn it on for one evening: a row in Workout
      diagnostics, "Try the timed rest card", off unless pressed, shown to the owner only. Add it in this pull request if slice 11 did not.
      If the simulator had already ruled the card out, take its line off the page.
- [ ] Read every sentence quoted on the two pages in the app itself and correct the page to match.
- [ ] Check what has worked in ordinary use already: calls made with the Watch's own key since Server v42, saves, and any trial records sent.
      Cross those lines off with the date. Read-only.
- [ ] The club is David Lloyd in Bristol. Read what slices 14 and 15 found about its machines and name the best treadmill, bike and rower to
      try first, by make, on the page.
- [ ] Claim `qa-train-replay`, open the draft pull request, commit the corrected plan.

### Task 2: Replay a record

**Consumes:** slice 6's trial record (a `TrialRecordHeader` for each workout, then `seconds since START, event`), its distance track
(`stepSeconds` 10, `metres`) and `RunDistanceFilter`; slice 14's raw line `{"t":12.25,"c":"pm5General","h":"5046…"}`, parsers and `MachineOdometer`. **Produces**, for tests only:

```swift
struct TrialReplay {
    init(record: URL, startedAt: Date, track: URL?, machine: URL?) throws   // the one workout of the file; a cut last line is dropped
    let header: TrialRecordHeader                                           // build, device, system, kind, startedAt
    func gaps(longerThan seconds: Double) -> [ClosedRange<Double>]
    func distanceScript() -> [(atActiveSeconds: Double, metres: Double)]     // from the track; the record itself holds no metres
    func machineFrames() -> [(atSeconds: Double, characteristic: String, bytes: [UInt8])]
}
func matchesConsole(savedMetres: Double, shown: Double, stepMetres: Double) -> Bool    // abs(saved - shown) <= step
```

- [ ] **Failing tests:** `aGapIsReportedNotFilled` (readings at 0, 10, 20, 95, `longerThan: 30`, give one gap, 20...95).
      `aCutLastLineIsDropped`. `aFileOfTwoWorkouts` (each start gives its own header and lines). `matchesTheConsole` (rower step 1 m: 1,000.4 against 1,000 passes, 1,001.2 fails; treadmill step 10 m: 1,004
      against 1,000 passes, 1,012 fails). `everyRecordingStillPasses` runs each machine file in `Tests/Fixtures/train/` through parser and
      odometer and checks the figure that Claude wrote in its first line from the photograph of the console.
      `noRecordingNamesAPersonOrMachine`: every heart-rate byte is 255 (Concept2's format) or 0 (the common one), and no field but `t`, `c` and `h`
      follows the first line.
- [ ] Run `./scripts/test.sh --scratch-path <task folder> --filter TrialReplayTests`. Expect `cannot find 'TrialReplay' in scope`. Implement, run,
      read the count, commit. With the page rehearsed (Task 3), merge and release `qa-train-replay` as `done`.

### Task 3: The first visit

- [ ] Release what is on master. Confirm on the live server that all six `parts` are on for the owner, and that build and server match.
- [ ] Rehearse the page on the simulators with the scripted sources, every step in order, and mend the wording. Send it to Ollie as a private
      page that opens on the iPhone. Ask for a day; carry on with everything else meanwhile.
- [ ] When the record arrives, write `docs/operations/<date>-train-visit-1.md`: each step passed, failed or not tried, with the evidence. Commit
      the blanked machine recordings as fixtures. Tell Ollie the outcome in a few plain sentences.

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

- [ ] `aReplayedSavePaysOnce` on the practice server: the exact bytes of each saved workout sent twice, and for a run its Health copy after them,
      leave one award.
- [ ] A fault on a screen, not an adapter: `capture`, `pair`, a fresh checker's `record`, then `gate --slice` with the slice that built it.
- [ ] **The scheduled rest card** is switched on for everybody, with the ordinary alert as its fallback, only if on Ollie's locked iPhone it lit
      and sounded within 3 seconds of zero, moved with +15, worked after the app was swiped away, Log set worked on it, and there were never
      two cards. One failure, or no try: it stays off, the ordinary alert goes on speaking, and the trial row is removed before 1.0. Either
      way write what silent mode and Focus did to it.
- [ ] Release the mends together by the runbook. Say to Ollie what works now that did not.

### Task 5: The second visit

- [ ] Rewrite the second page: only what failed or was not tried, then the three machines by name. Send it.
- [ ] Write the results as in Task 3. Each machine needs all four checks from one unbroken recording, and the photograph of its screen. Release the
      nodes of slices 14 and 15 (`sh-train-machines`, `sh-train-treadmill-bike`, and `sh-train-river` and `sh-train-treadmill`, which went out with them) from "waiting for the machines" only then.
- [ ] Anything that fails returns to Task 4. If the club has no machine that can pass, put the question in Constraints to Ollie.

### Task 6: 1.0

- [ ] Claim `qa-train-hands-on`. **Failing tests.** Server: `theOwnerHasEveryPart`; `aSecondPlayerGetsNoLifting`: `parts(for:)` gives a second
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
