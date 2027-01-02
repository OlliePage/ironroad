# Race by heart rate: plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** approved by Ollie on 29 December 2026, with all three recommendations below. Tasks 1 and 2 are in version 70.2, and 3 and 4 in
version 76.1. Tasks 5 and 6 were built on `claude/sh-train-heart-race-screens`, 1 January 2027. Task 8 is built for every gym machine on
`claude/sh-train-heart-race-run`, 2 January 2027, and is not released.

**Goal:** a gym bike that shares nothing with an app still gives a race against your last ride, moved by how hard your heart is working.

**After it, a player can** press START on a gym bike with their Watch on, see last time's ride beside them on the road, pass it by working
harder, and be told at the finish who worked harder. Release 1 is the gym bike on the iPhone. Release 2 is a rowing machine, and a treadmill
when the iPhone counts no steps, and on all three your heart moves you with nobody to race.

## For Ollie

**Read with it:** [No soft landings](../../product/2026-12-28-no-soft-landings.md), which binds this plan; [Train 07](2026-12-27-train-07-race-the-ghost.md),
whose road and ghost it uses; [Train 15](2026-12-27-train-15-treadmill-and-bicycle.md), the gym bike; and the Precor note and the hardware index of
29 December 2026, which are on `claude/sh-train-machines-nearest` (pull request 796) and not yet on master.

**What it is.** Today a ride on a machine that tells us nothing has a moving road and nobody on it. With this, your heart rate moves you,
and the heart rate of an earlier ride moves the ghost. It asks "did I work harder than last time?" and never "did I go further?".

**Where it stands among the others.** It is the last resort, not the first. A machine's own distance, GPS and steps all win over it, because
they can show that you got faster and heart rate cannot. A workout is raced by one measure from START to the end.

**Your equaliser is kept, and it is the point.** Heart rate is placed between your resting rate and your maximum, as Ironroad's zones
already are. A fitter you has to work as hard as before to draw level, and a less fit you can win.

**What it does not do.** It pays no XP of its own and changes no XP rule. It wins no medal, goes on no distance record, and shows no
kilometres, because it has none.

### Three things that Ollie decided

**Yes to all three** (Ollie, 29 December 2026), the first with every reading kept in place of one in ten seconds, which he asked for.

1. **May the iPhone keep heart rate from these workouts?** It keeps none today, and the ghost cannot exist without it. *Recommended: yes, on
   the iPhone alone, every reading for the whole ride, never sent to the server and never in a backup.* The privacy policy changes to say so.
2. **How far in front is a win?** Heart rate moves by a few beats from day to day for the same work, so a very close finish does not say who
   worked harder. *Recommended: a win needs 3 per cent of the time, which is about 3 beats a minute, or 54 seconds in half an hour. Anything
   closer is a tie, and by your rule a tie is the ghost's.* The page says before START what it takes to win. Without a yes, one tenth of a
   second wins, as in every other race.
3. **Does this go before the belt-speed treadmill race?** The Precor note of 29 December 2026 puts belt speed first. *Recommended: yes.* A
   treadmill run is already measured by steps when the iPhone is carried, and a gym bike has nothing.

## The rule

**Speed.** `share` is `CardioXP.intensityPercent` on heart-rate reserve: (rate - resting) / (maximum - resting). `usual` is the kit's
`usualSpeed`, 25 km/h for a ride.

| Share of reserve | Speed on the road |
|---|---|
| up to 20% | stands |
| 20 to 30% | rises evenly from nothing to 30/70 of usual |
| 30 to 100% | usual x share / 70 |
| above 100% | as at 100%, until the maximum is found to be higher |

- **No zones in it.** By MyZone's points, or by ours, one beat over a border would make you at least a quarter faster at once.
- **It rises to the very top.** MyZone's red pays no more than its yellow. Ollie chose otherwise for XP (decision 38), and the road follows that.
- **It stands below 20%,** so that sitting on the bike before you begin gets you nowhere.
- **Example,** resting 55 and maximum 190 (made-up figures, used in every test here): 150 beats is 70.4% and 25.1 km/h; 155 is 26.5 km/h.
  Five beats more for 30 minutes is 95 seconds in front at the end.

**These metres are for the drawing alone.** The road, the ghost's scale and passing are slice 7's, which count in metres, so this race has metres
inside. No player ever sees one, and none is saved, sent, paid or ranked. **The gap is told in seconds:** "Last time +12 s" is how long ago,
or how far off, the ghost is at the place where you are.

**What spoils it, and what is done**

| Trouble | What happens |
|---|---|
| The heart answers late, and falls slowly after | Nothing is corrected. It suits steady rides. A short sprint barely shows |
| It creeps up over a long ride at the same work | The ghost's did too. A ghost shorter than today's ride goes on at its average, as in slice 7 |
| You stop, and your heart is still fast | A pause earns nothing, for you or for the ghost, and the race clock goes on |
| Heat, coffee, a bad night | It counts as effort. Decision 2 keeps a few beats of it from winning |
| No reading for a while | Nobody gets away from anybody (`RaceState.cutOff`). When it is back, the gap is filled in a straight line |
| Maximum or resting rate changes later | The ghost keeps beats and not speed. Both are worked out by today's two figures |

## Constraints

- **One measure for each race.** `RunBody.raceBy` is set once and never changes. A distance typed at the finish never moves the result.
- **Heart races race heart races,** each kind of workout its own. The server is told `nobody` as the winner, so the score of distance races
  ("Ghost 3, you 1") never has one in it.
- **The rows are Last time, Your hardest, any past ride, and Nobody.** "Your hardest" is the ride with the greatest road over the time that is set, or
  the highest average with none set. No set pace, no Just ahead, no medals, no level stones and no strip, because each of them is a distance.
- **The target is a time or nothing.** With a distance set, the race goes by the time ridden and the target is left out of the result.
- `.heartRate` stays in the three files that `HeartRateQueryScanTests` names. This work reads `HeartRateReading` from `LiveRun` and never Health,
  but for Task 5, which asks `HealthKitWorkoutClient`.
- "treadmill" is a banned word in `DisplayCopyPolicy` at the strict tier. New words go in `RunCopy` and `GhostWords`.
- No migration, no new route, no server change. No accessibility work; `.accessibilityIdentifier` only.
- Releases, tests and the 30 minutes a day are as `AGENTS.md` says.

## Review focus

1. **The inside metres get out:** to `distance`, the track, Health, the server, the Watch, the Lock Screen or a medal. Task 3, `noMetresLeave`.
2. **Heart rate gets out by another door.** The race kept in `RunBody` holds a ghost made of it, and an unsent run is copied into the backup.
   Task 2, `aBackupHasNoHeart`.
3. **A pause after a hard stretch earns road.** Task 1, `aPauseEarnsNothing`.
4. **The Watch is out of reach for two minutes, or the app is closed.** The race goes on, and nobody is told of a turn that did not happen. Task 3.
5. **The picture says one winner and the finish another.** Both are worked out by one sum from the two traces. Task 4, `theFinishIsTheRoad`.
6. **No maximum heart rate is known, or no Watch is worn.** The ride is what it is today. Task 3, `noHeartIsToday`.

## Roadmap nodes and pull requests

| Node | Size | Holds | Released |
|---|---|---|---|
| `in-train-heart-trace` | S | Tasks 1 and 2 | `dark`, "nothing races it until `sh-train-heart-race`" |
| `sh-train-heart-race` | M | Tasks 3 to 7 | Release 1, the gym bike |
| `sh-train-heart-race-run` | M | Task 8 | Release 2, the treadmill and the rowing machine |

Only `sh-train-heart-race` is on the roadmap now, as `designed`. The other two are added when they are claimed.

## Files

New in `game/sources/IronroadCore/Train/`: `HeartRoad.swift` (speed), `HeartTrace.swift` (what is kept, its road and its gaps),
`HeartRaceResult.swift`. Changed there: `Ghost.swift`. New in `app/sources/Shared/Train/`: `HeartTraceFiles.swift`, `HeartRacesToRace.swift`.
Changed: `RunBody.swift`, `RunBody+Race.swift`, `BesideRace.swift`, `GhostWords.swift`, `RunCopy.swift`, `LiveRun.swift`,
`LiveWorkoutFiles.swift`, `RunSender.swift`, `RaceFinish.swift`, `RunPresentation.swift`, `ExercisePage.swift`, `TrainRunRace.swift`,
`TrainRunFinish.swift`, `HealthKitWorkoutClient.swift`, `PlayerTraces`, the two privacy documents, `releases.json`.

## Tasks

### Task 0: Read this again against that day's code

**Done 31 December 2026.** Every reader of `body.race` was read, and the design was changed for it: see "As built" in Task 3. Not one of them
needs to know of a heart race.

- [x] Correct every name above. Read every reader of `body.race`, `race.isMeasured` and `raceWinner`, and list each one in Task 3 with what
  it does for a heart race. On 29 December 2026 they were in `BesideRace`, `RaceResult`, `RunBody+Race`, `RaceFinish`, `RunSender`,
  `RunsToRace`, `RunPresentation`, `WatchRun`, `WatchRunPresentation`, `WatchRunRoadPage`, `InkedMapView`, `InkedMapCorner`,
  `TrainRunNumbers`, `TrainRunRace` and `PadTrainRow`.
- [x] Ollie's three answers: yes to all, above.

### Task 1: The rule and the trace

**Produces:**
```swift
public enum HeartRoad {
    /// Metres a second. For the drawing alone: never shown, saved, sent or paid.
    public static func speed(beats: Double, reference: CardioXP.HeartRateReference, constants: CardioXP.Constants, usual: Double) -> Double
}
public struct HeartTrace: Codable, Sendable, Equatable {
    public struct Reading: Codable, Sendable, Equatable { public let raceSeconds: Double; public let beats: Double }
    public private(set) var readings: [Reading]        // each as it came, by the time it was measured and not by when it arrived
    public private(set) var pauses: [ClosedRange<Double>]      // in race time
    public mutating func hear(_ reading: HeartRateReading, clock: ActiveClock)
    /// Of the time that was not paused, how much has a reading. 0 to 1.
    public var heard: Double { get }
    /// The total at every second of race time, for a ghost's `track`, with gaps filled.
    public func road(reference: CardioXP.HeartRateReference, constants: CardioXP.Constants, usual: Double) -> [Double]
    public var averageBeats: Double? { get }
}
```
**Every reading is kept,** and nothing is averaged (Ollie asked for it, 29 December 2026). The Watch sends the iPhone one a second at most, and only when it has a new
one, so the trace is as fine as the Watch is. How often a real Watch measures is written down at Task 7. The ten seconds of a run's track are there
to keep down what the server gets, and this goes to no server. Between two readings the heart goes in a straight line, and `road` adds up each
second of it that was not paused.
`Ghost` steps by ten seconds today. It gains `stepSeconds`, 1 for a heart race and 10 when missing, so that every other ghost stays as it is. Before the first reading and after the last, the nearest one holds for 60 seconds, and beyond that nothing is
earned. A trace is raced again only if `heard` is 0.8 or more and it lasts five minutes.

- [x] Failing `HeartRoadTests`, resting 55, maximum 190, usual 25 km/h: 82 beats 0; 88.75 is 1.488 m/s; 95.5 is 2.976; 122.5 is 4.960;
  150 is 6.981; 155 is 7.349; 176.5 is 8.929; 185 is 9.553; 190 and 200 are 9.921. It never falls as beats rise by one from 40 to 200, and one beat never adds more
  than 0.23 m/s.
- [x] Failing `HeartTraceTests`: 150 for 1,800 s is 12,566 m and 155 is 13,228 m, to the metre. `aPauseEarnsNothing`: 170 beats, then a
  pause of 120 s with beats falling to 95, earns nothing in it. A gap of 120 s between 150 and 160 is the straight line. 70 s with nothing
  after the last reading earns 60 s. `heard`, the active time with a
  reading no more than 10 s old, is 0.838 with 300 s of 1,800 missing. Readings that arrive late or out of order land at the time they were measured, and one heard
  twice counts once. A jump from 130 to 160 in 5 s is in the road at those 5 s. Encode, decode, carry on.
- [x] Failing `GhostTests`: a ghost with a step of 1 is right at 0.5, 1 and 1.5 s and at its end; every test of a ten-second ghost still passes; one
  kept by an older app decodes with a step of 10.
- [x] `swift test --package-path game --filter 'HeartRoadTests|HeartTraceTests'`, see it fail, implement, pass, commit.

**As built** (29 December 2026, `in-train-heart-trace`): `hear(_:startedAt:)` takes the reading alone, and `follow(_:until:)` takes the length and
the pauses from the clock, which may change its mind about a pause. `road` answers with a `track` for each whole second and `metres` for the very
end. `canBeRaced` is the rule of 0.8 and five minutes. `Ghost` keeps its finer step only when it has one, so every other ghost is written as before.
Run on Linux, with the ghost, race and run-body tests, in a package of `IronroadCore` alone: 121 pass. The whole package was not run there, because
Swift 6.2 on Linux gives up on an expression in `SQLiteActivityTrackStoreTests` (line 203) and one in `JourneyFrameTests` (line 392), which this did not touch.

### Task 2: Keeping it on the iPhone

`HeartTraceFiles` keeps `heart-<runID>.jsonl` beside the run's route, one line for each reading and each pause, written as the ride goes on, so that a closed app
takes it up again. It is outside backups, as routes are. With the ride saved, it stays with its kind, start, race time and active time.
The newest 100 are kept, which is about 5 MB if each is an hour with a reading every second. It goes when the ride is discarded, when that workout is deleted from the Log on this iPhone, and with the account.
A workout deleted elsewhere takes its trace at the next refresh of the Log.
`RunBody` never holds beats. The copy for a backup drops `race` when `raceBy` is `.heart`, because the ghost in it was made from beats.
Recording is for an indoor ride and a treadmill run or walk, from START, whenever a fresh reading comes, whether or not that workout is
being raced by heart. So release 2 begins with ghosts ready.

- [x] Failing `HeartTraceFilesTests`: written, app closed, carried on, no reading twice; the 101st puts out the oldest; discard, delete and account
  deletion each leave no file; two players on one iPhone never see each other's. `aBackupHasNoHeart`: the copy of an unsent heart race has no
  beats, zones, ghost or trace. `ActivityTrackSubmission` and the trial record are byte for byte what they are today.
- [x] Change the privacy policy, `PrivacyCopy` and the audit's "Kept: no reading". Commit. Merge as `dark`.

**As built** (29 December 2026, `in-train-heart-trace`): two files for each workout, in `HeartRides` under the player's short name, out of every backup:
the readings, `<runID>.jsonl`, and `HeartRide`, `<runID>.json`, which is written at Save and is all that a list has to read. A workout that nobody
could be raced on goes at Save. One that was never saved goes at the next START. `LiveRun.Services.hearts` is set on an iPhone alone. The type is in
`Shared/Orchestration`, where the package tests reach it. `RunBody` has no `raceBy` yet, so what a backup's copy leaves out is in Task 3.
**Not built:** a workout deleted on another device keeps its readings on the iPhone. The privacy policy and the audit say so. It is in Task 3.

### Task 3: The race

**As built, 31 December 2026.** The race is `HeartRace`, which stands beside `RunBody` and is no part of it. The plan was to keep it in
`RunBody.race` and to stop its inside metres at every door: the finish, Health, the server, the backup, the Watch, the Lock Screen and Rook.
Beside the run there is nothing to stop. `body.race` is the empty road that it is today, and the run keeps one new thing, `heartRider`: which ride
is raced, with no heart rate in it. A closed app makes the race again from the readings on the iPhone. What follows was planned with `raceBy`; its
rules hold.

Three rules that the plan had left open:

- **Too little heard is no race.** With a reading for less than 80 per cent of your own ride nobody wins, because nobody knows who worked harder.
- **Under five minutes with no time set is no race.** With a time set, stopping early is the ghost's win, however early.
- **"Your hardest" is the ride with the highest average heart rate,** whatever time is set. That can be said in one line and is read from no file.

`RunBody` gains `raceBy: RaceMeasure?` (`.distance`, `.heart`; nil in a run from an older build is distance) and `reachHeartRace`, which gives
`RaceState.read` the road's total and never touches `metres`, `track` or `typedMetres`. The ghost is an ordinary `Ghost` whose `track` is the old
trace's road. No levels are given to it.

A race goes by heart when all of these are so: an indoor ride; no distance source, or one that has said `notShared`; a maximum heart rate is
known; and a reading is heard within 60 seconds of START. Otherwise the ride is what it is today. A reading older than
`HeartRateReading.freshSeconds` cuts the race off, as a lost machine does.

The Watch that helps an iPhone keeps showing heart rate and time: `BesideState.Race` stays nil. The Lock Screen shows time and heart rate, and
no gap. Both can come later.

- [x] Moved from Task 2: the backup's copy of an unsent run has no heart race in it. It has none anywhere, and drops `heartRider` too.
- [ ] Moved to Task 6, with the bike's page: when the bike's page asks the server for
  anything, a ride that the server no longer has takes its readings with it; then the two privacy documents lose their sentence about another device.
- [x] Failing `HeartRaceTests`: 155 against a trace of 150 is 95 s in front after 1,800 s, within 1 s, and has passed once. The very same beats as
  last time tell no turn. After a gap of 120 s the race is within 1 s of where it would have been without one. A Wattbike, which sends watts
  and no distance, is raced by heart and still paid by watts.
- [x] `noMetresLeave`: after 1,800 s of a heart race `distance` is nil, `track` is empty, the submission, the figures for Health, `BesideState` and the
  panel's state have no distance, and the winner sent is `nobody`. With 14 km typed, only what is typed today is sent, and the result is the same.
- [x] `noHeartIsToday`: no maximum, no reading, or a first reading at 61 s gives the ride of today, and START has waited for nothing.
- [x] Implement, pass, commit.

### Task 4: The finish

`HeartRaceResult` works both roads out again from the two traces, at the end of your ride. It is hard, as `RaceResult` is: a tie is the ghost's, and
so is a ride stopped before the time that was set. By decision 2 a tie is anything under 0.03 of the race's time.
The words, in the manner of `GhostWords`: "You worked harder. You won by 1:35." / "Your ghost worked harder. It won by 1:35." / "You were 0:38 in
front. Under 0:54 is a tie, and a tie is the ghost's." Below them, average heart rate then and now, amber where it is less. The winner's page, the
ghost's party and the thrashing are those of every other race, with seconds where they have metres. RACE IT AGAIN stands there too.
The result stays on the iPhone, beside the trace, with a score of its own for heart races.

**As built:** `RaceResult.heart` in place of a `HeartRaceResult`, so that the finish that every other race has can show it. The score is in
`HeartTraceFiles.score`, beside the readings. The page that shows it is in Task 6.

- [x] Failing `HeartRaceResultTests`: 153 against 150 for 1,800 s is 57 s and your win; 152 is 38 s and the ghost's; 150
  against 150 is the ghost's. Stopped at 1,500 of 1,800 s is the ghost's, however hard. `theFinishIsTheRoad`: over 200 made-up pairs the gap at the
  finish is within 1 s of the last one on the road. (60 pairs, because 200 took minutes.)
- [x] Implement, pass, commit.

### Task 5: A ghost for the first ride

Apple Health may hold heart rate for older indoor rides, though not for certain. When there is no kept trace, or an older ride is picked, the app asks
`HealthKitWorkoutClient` for the readings inside that one workout, makes a trace in memory and keeps nothing. Refused or thin (`heard` under
0.8), the ride is not offered. The list of rides comes from Health on the iPhone, because the server's history leaves out a ride with no distance.

- [x] Failing tests on a scripted Health: a ride with a reading every 5 s is offered; one with 60% heard is not; refused gives Nobody. The scan
  test still names three files.

**As built, 1 January 2027.** The newest 20 indoor rides of the past year, and only with Workouts on under Apple Health, which is the player's yes to
it. One that this iPhone kept as well is there once. A race against one of them is made again from Health after a closed app.

- [x] **The proof, before any screen is finished.** **Taken away, 1 January 2027.** Ollie: "There's no such thing as a URL. It should be on the app, or
  it's not." He judges the rule by racing on a real bike (Task 7), and the constants of Task 1 change after that if they have to. What it was: opened by the link `ironroad://heart-races`, as the
  world's run is, because Ollie's iPhone has builds from TestFlight and a DEBUG page is in none of them. The page races each of the player's last ten indoor rides against each other and lists
  who wins and by how much. It is looked at on Ollie's iPhone and nothing from it is written down here, because this repository is public.
  If rides that Ollie calls equal often differ by more than the 3 per cent, change the constants in Task 1 first. If Health has none, the
  proof waits for two rides at the gym.

### Task 6: The pictures and screens

Drawn on the canvas first, so that they join the contract, and sent to Ollie as they are made: the bike's page with "Race by heart rate" and
its rows; the same with no Watch heard; the ride in front, behind, cut off and paused; the finish won, lost, lost by a tie and thrashed. The ride page has the
road, the gap in seconds, time, heart rate and zones, and the chart of the gap in seconds. It never has a distance.
On the bike's page, when no machine is joined: "No distance from this bike? Your heart rate moves you. Win by 0:54." If no Watch or strap is heard: "Wear your
Watch to race."

**As built, 1 January 2027.** The pictures are the app's own pages with made-up hearts (`WrittenHearts`), in
`docs/qa/captures/2027-01-01-heart-race-first-pictures`, and Ollie said yes to them that day. There is no chart of the gap: the zones are there, and under them
the gap, your average and its average. RACE IT AGAIN takes up the same ride and the same time. A race that nobody can judge says why in one line. The
pages are not in `contract.json`.

- [x] Build, and the words pass `DisplayCopyPolicy`.

### Task 7: Release 1

- [ ] One short check on the simulator: a ride, the app closed part way, finish, save, then a second ride against the first.
- [ ] `releases.json`: "On a gym bike with your Watch on, race your last ride by how hard your heart works."
- [ ] On a real bike Ollie tries: two steady rides of 15 minutes on different days, one pause, and the iPhone locked for five minutes. How
  far apart the readings came, unlocked and locked, is read off the trace on the iPhone. Asked
  after: did the road feel as if it followed you, and was the winner the right one?

### Task 8: Every gym machine that will not connect, release 2

It was to wait until Ollie had raced twice on a bike. On 2 January 2027 he asked for it, and for more than the treadmill:

> "The gym machines, if it can't connect, then we've already made a solution, which is that we run it based on heart rate, and we use heart
> rate to propel the characters, and the user will be having a heart rate monitor they can attach, usually their Apple Watch, for example."

So a machine that is not joined, and says nothing of how far, is run on heart rate:

- **The gym bike, the rowing machine and the treadmill,** for a run and for a walk. Each goes at its own kit's usual speed, and each races its own kind.
- **With nobody to race as well.** The first of its kind, or with Nobody chosen, your heart moves you alone. There is no gap, no win and no result.
  The same happens when no heart was heard in the first minute, or the ghost has been deleted: the race is off, and your heart moves you from then on.
- **Anything that measures still comes first:** the machine's own distance, then steps. When `StepDistanceSource` says `refused`, after 45 seconds of
  nothing, and no metre has been counted, the workout goes by heart from START, with the trace that has been kept since.
- **One measure to the end.** A run that has had one counted metre never changes over. One that has gone five minutes by heart with no step counted
  stays by heart, so that a few steps to the door with the iPhone in hand do not take the race away.
- **START is never a dead end.** It asks about a machine only when one that can be joined is beside you (`sh-train-machines-nearest`). Otherwise it goes
  straight on, and the list says that your heart rate moves you.
- **The monitor** is the Watch. Where the Watch is silent it is a strap or earphones paired with the iPhone, which Apple's own workout session on the
  iPhone hears (`SessionHeartRateSource`, `WatchFirstHeart`). There is nothing more to join in Ironroad.
- **On the iPhone only,** as release 1 is, and once the player's highest heart rate is known.

- [x] `HeartAloneTests`, `HeartRaceTests` and `HeartTraceFilesTests`: the rule on all four, with and without somebody to race.
- [x] `LiveRunTests`: an iPhone on the shelf goes by heart at 45 s with no jump; one step counted, and it never does; nothing of it is kept in the run
  or sent. The typed distance is saved and paid as today. Runs and walks each race their own kind.

## Not in this plan

Runs outdoors, the Watch by itself, the iPad, medals for effort, racing by a Wattbike's watts, and any change to XP. Watts would
be a better measure than heart rate where a bike sends them, and could use the same seam later.
