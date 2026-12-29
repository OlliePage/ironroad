# Train 07: Race the ghost

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a run or walk becomes a race along a painted road against a ghost of your own.

**After it, a player can** pick last time, their usual, their best, any past run or a set pace; see the ghost beside them on the
road, pass it, watch the next level come up the strip and burst into fireworks; and change the ghost while paused.

**Architecture:** the ghost, the gap, the strip and the whole scene are pure functions of race time and metres in
`game/sources/IronroadCore/Train/`. One SwiftUI `Canvas` draws the scene from a `JourneyFrame`, so any moment can be photographed
without playing the ones before it. The server gains only a wider history. Slices 13, 14 and 15 reuse the ghost, the scale and the
frame.

**Spec and programme links:** [design](../specs/2026-12-27-train-in-ironroad-design.md), Running.
[Programme](2026-12-27-train-0-programme.md), row 7. Boards: `design/concepts/train/02-run-and-timed-hold.png`,
`02b-run-paused-and-finished.png`, `02c-pick-any-past-run.png`, `05-ipad.png`.

**Roadmap nodes,** one for each pull request, because `claim.py` will not claim a node again once it is released:
`in-train-run-history` (7a; area `ingest`, M; depends on `sh-train-run`; released as `dark`, switched off by "nothing races a past run
until the ghost") and `sh-train-ghost` (7b; `shell`, L; after it, and the node later slices depend on).

**Pull requests, merged in order:** 7a scale, rules and server history (Tasks 2, 4, 5, 6); 7b screens and release (3, 7 to 13).

## Constraints

- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and
  timings from `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict.
- The gap is always **you minus the ghost**: plus and green when you are in front.
- **A ghost runs the run as it was run** (Ollie, 28 December 2026: "It should actually trace the run rather than just linearly get the correct time").
  Its sprints, slow stretches and stops come where they came. Only a run nobody has points for keeps an even pace, and its row says so.
- **The race clock never stops** (Ollie, the same day), for you or for the ghost. It starts at START. Where the earlier run was paused the ghost
  stands; while you are paused it runs on. Otherwise sprints with long rests between them would win. Time on the screen, pace and splits still
  leave pauses out. A smoothed figure may glide; it never goes backwards, and the
  saved distance, the XP and the gap in writing always use slice 6's real metres.
- The switch has two parts, road and numbers. There is no dead map button; slice 16 adds the third.
- **A run with no live distance** (indoors, location refused, an iPad until slice 15) is one rule on iPhone and iPad. No ghost, badge,
  chart, XP line, strip or metres. The road still moves, at the pace chosen under "Set a pace" if that was the choice, else at 6:00 per
  km (walk 10:42), and nothing on the screen calls that a distance. The two-part switch stays. "Run with" is not offered indoors or on
  an iPad, because there would be nobody to see. The distance is typed at the finish.
- A walk uses the runner's figure and strip, its stride driven by the walk's own metres (the design). No walking figure is drawn.
- Ghost names are ours: "Last time", "Your usual", "Your best 5 km", "9 December", "5:30 /km", "Just ahead".
- Figures for running and walking only: a press goes to the next multiple of 5 s per km, `round(pace / 5 ± 1) × 5` as on the
  board, so 5:38 goes to 5:35 and then 5:30, or slower to 5:45; a changed ghost starts 9 m in front. They sit in `JourneyKit`;
  rowing and cycling add
  their own kits in 14 and 15.
- A 30 frames a second ceiling. Drawing stops when asleep or behind another page, and when paused once the ghost is out of sight; its badge then
  counts once a second at the edge.
- **Changed on 28 December 2026** for [medals](2026-12-28-train-medals.md), which come straight after this slice: Tasks 2, 4, 5, 7, 8 and 9. Medals
  themselves are not built here. `Medals`, `MedalKind` and `MedalEffort` are already in `game/sources/IronroadCore/Train/`.
- **The road and the strip must agree** (Ollie, that day). Whoever has passed the level on the strip has passed its stone on the road, and one list
  of metres, worked out once for each frame, feeds the road, badge, strip, numbers and chart.

## Pictures to draw first

Drawn on the canvas first so that they join the contract, and sent to Ollie as they are made. The work goes on; a change Ollie asks
for is made when it comes.

| Device | Undrawn states |
|---|---|
| iPhone | First ever run (only Set a pace and Nobody). History with no set distance (no "Nearest"). The road with no live distance, running and paused. "Looking for you" on the road. Set-up indoors, and with no signal. Paused on the road with Just ahead chosen ("With you" between Slower and Faster). `RunPause` and `PadRunPause` again, with the ghost running on. A ghost standing still while you run. The finish after a pause, with both times |
| iPad | The road with no live distance, tall and narrow, and paused with no ghost controls |

The contact sheet of Task 2 goes to Ollie beside them but is not a screen, so it does not join the contract.

Art pieces: slice 6's `app/sources/iOS/TrainRunAssets.xcassets` already holds `TrainRunFar`, `TrainRunGround` and `TrainRunPaused`. From
`design/concepts/train/art/`, cleaned to the checklist, this slice adds `TrainRunStride` (`stride.png` 864×56, 12 of 72×56),
`TrainRunStone` (`stone.png` 60×84) and `TrainRunFireworks` (`fireworks.png` 4080×120, 34 of 120×120) to the same catalogue. The ghost
is the same figure in grey tint. Slice 13 copies them for the Watch under the same names.

## Review focus

1. A ghost shorter than today's run, or with an app-closed gap in its track: it carries on at its average, with no jump. Task 5.
2. GPS wandering 1 or 2 m either side of the ghost must not flash "You are past it" again and again. Task 6, `noFlicker`.
3. A level predicted at 820 m that slides away as you slow must never pass you unfired, or fire twice. Task 8,
   `eachLevelFiresOnce`.
4. The ghost changed three times in one pause: one 9 m start, not three; the one in use chosen again: no change at all. Task 10.
5. History with 600 runs and a name of 40 letters, on 375 points. Tasks 4 and 9.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `PickDone`, `PickFast`, `PickHist`, `PickNear`, `PickNobody`, `PickPace`, `PickRun`, `Run`,
  `RunBehind`, `RunFar`, `RunGhost`, `RunPass`, `RunPause`.
- **Lines that fall due now on screens already built:** `PadRunPlain` (switch-top-right); `RunPick` (six-choices, best-by-its-name,
  row-shape, one-chosen, ghost-figure, history-row, distance-follows); `RunPlain` (ghost-gap, split-colours, strip-here-too).
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 7. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files

New in `game/sources/IronroadCore/Train/`: `GhostScale.swift`, `Ghost.swift`, `GhostChoices.swift`, `GhostGap.swift`,
`JourneyKit.swift`, `JourneyFrame.swift`, `RunStrip.swift`, `LevelStones.swift` (with `LevelPassed`).
New in `app/sources/Shared/Train/`: `JourneyScene.swift` (the Canvas; the Watch uses it in 13), `RunHistoryCache.swift`.
New in `app/sources/iOS/Train/`: `TrainGhostPicker.swift`, `TrainRunHistory.swift`, `TrainRunRoad.swift`, `TrainRunStrip.swift`,
`TrainGapChart.swift`,
`TrainGhostControls.swift`; in `app/sources/iOS/Pad/`: `PadTrainRoad.swift`. New tool: `tools/art/ghost_scale_sheet.py`.
Changed: slice 6's `RunBody.swift`, `LiveRun.swift`, `RunPreview.swift`, `TrainRunSetUp.swift`, `TrainRunNumbers.swift`,
`TrainRunPaused.swift`,
`TrainRunFinish.swift`, `PadTrainRun.swift`, `SQLiteActivityTrackStore.swift`, `ActivityTrackRoutes.swift`, `RunCopy.swift` (every
new fixed sentence, under its `trainRun` name), `TrainRunProof.swift` (this slice's state names), `TrainRunAssets.xcassets`;
`releases.json`.

## Tasks

### Task 1: Read this plan again against that day's code

- [ ] Slice 6 as built: `RunBody` (`figures`, `highestXP`, `highestTotal`), `RunDraft`, `ActivityTrackSubmission`, `RunHistoryItem`, the
  three routes, `RunPreview.nextLevel`, pace now, the two finish figures, `RunDistanceFilter`'s smoothing (it moves in steps on fixes
  with no speed).
- [ ] Slice 3's road-before-dawn scene: if it already loads `far` or a pixel Canvas, use that loader. Slice 2's level banner and
  slice 4's record pop-up: the rule for what may appear over a workout still lets a message pass over the badge.
- [ ] The names of older tables read in Task 4: `workout_set.distance_metres`, `workout_set.duration_seconds`, `diary_outing`, and
  `activityByTemplateID` in `game/sources/HevyKit/HevyActivityAdapter.swift`.
- [ ] Correct the plan in place, commit, claim `in-train-run-history`; `sh-train-ghost` is claimed on 7b's branch.

### Task 2: The ghost's own scale, on one sheet

At the ground's true size an iPhone shows under 10 metres, so a ghost 14 m back would be off the screen. The gap is squeezed
instead: `offset = 0.62 × width × gap / (gap + 30)`, on the ghost's side of you. You stand at half the width. When the offset
passes `0.38 × width` (just under 48 m, at any width) the ghost is off the screen and the edge marker takes its place.

**Produces:**
```swift
public enum GhostScale {
    public static let halfway = 30.0, reach = 0.62, edge = 0.38
    /// Points from you; minus is behind. gap = you minus the ghost.
    public static func offset(gap: Double, width: Double) -> Double
    public static func isOnScreen(gap: Double) -> Bool
    /// A level's stone: `offset` to 48 m, then straight on at the slope it has there, so it slides in from about 130 m.
    public static func stoneOffset(gap: Double, width: Double) -> Double
}
```
- [ ] Failing test for the stone: the same as `offset` at 2, 14 and 48 m; at 402 wide, 130 m ahead is 254 from you; it never falls as the gap grows.
Changed on 28 December, when the app was compared with the boards (`sh-train-run-mend`): on iPhone and iPad it is now
`offset = 0.437 × width × gap / ∛(gap³ + 38.2³)`, which has 9 m at 41 points and 14 m at 63 as boards `Run` and `RunPause` do, and 29 m
and 36 m where `MedalRun` has them. It still leaves the screen between 47 and 48 m. The Watch keeps the sum above. The stone is drawn at the
runners' own size with its foot at the ghost's, and a ghost level with you is one drawing on, not four.

- [ ] Failing test `GhostScaleTests`, width 402, you in front: 2 m gives −15.6, 14 m −79.3, 60 m −166.2 and off screen, 175 m
  −212.8 and off screen; the same behind you with the sign changed; 47 m on, 48 m off, at widths 208, 375, 402 and 1194; never
  falls as the gap grows from 0 to 5,000.
- [ ] `swift test --filter GhostScaleTests`, expect "cannot find 'GhostScale' in scope". Implement, pass.
- [ ] `ghost_scale_sheet.py` draws the real art at 2, 14, 60 and 175 m, in front and behind, at iPhone 402×318, iPad 1194×430 and
  Watch 208×248: 24 cells, each with badge or marker. Look at it: two figures must be told apart at 2 m, and 2, 14 and 40 must
  read as near, clear and far. Change the three constants if not, and the test with them. Show Ollie the sheet with Task 3's
  pictures.
- [ ] Commit "The ghost's own scale".

### Task 3: The pictures

- [ ] Draw the table above on the canvas, pass `python3 tools/art/validate_art.py`, add each with its source, picture and what must be
  there to `contract.json` under slice 7, add its name to `--ironroad-train-state`, and send them to Ollie. No task waits for an answer.

### Task 4: Every past run in the history

`GET /activities/history` also returns runs that came before slice 6: Hevy sets with a running or walking exercise (through
`activityByTemplateID`, never a name) and Apple Health outings in `diary_outing`. Their `id` is `set-<workout>-<n>` or
`outing-<uuid>`, and they have no `recordID`, which slice 6's app already allows. The same run in two tables is one row: starts
and ends within 2 s, and distances within 5% when both have one; `activity_record` wins, then Hevy, then the diary. No route is
added and no migration. Two devices' copies of one run are two rows in `diary_outing` itself, under different IDs, and are one effort by the
same rule (medals plan, Task 2b): otherwise one run takes gold and silver.

The read behind it is `readActivityEfforts(kind: MedalKind, in: Database, for: UserID) throws -> [MedalEffort]`, every effort of that kind, which medals use
too; the route pages it. A Hevy workout of several sets gives one effort for each set, never their sum: five 1 km intervals are not a 5 km run.

- [ ] Failing tests in `SQLiteActivityTrackStoreTests`: one run in all three tables gives one row with `hasTrack` true; a Hevy
  treadmill set of 3,000 m in 1,000 s is there; one with no distance is not; a deleted workout's set is not; a rowing set is not;
  a walk only under `kind=walking`; 600 runs page through with no repeat; another player's never appear. Slice 6's answer still
  decodes in its app.
- [ ] `swift test --filter SQLiteActivityTrackStoreTests`, expect missing rows. Implement with the query pattern in
  `SQLiteXPForecastStore.pastSessions`. The slowest page of 200 stays under 50 ms on a copy of the live data. Commit.

### Task 5: The ghost

**Produces:**
```swift
public enum GhostKind: Codable, Sendable, Equatable { case lastTime, usual, best, past(id: String), setPace, justAhead }
public struct Ghost: Codable, Sendable, Equatable {
    public let kind: GhostKind, name: String
    public let track: [Double]                 // empty: even pace
    public let raceSeconds: Double, distanceMetres: Double        // its whole run, pauses and all; gives the average
    public let headStartMetres: Double                            // the kit's: 9 for running and walking
    public var joined: Join?                   // atRaceSeconds, atMetres: where a changed ghost was put down
    public func metres(atRaceSeconds t: Double, you: Double) -> Double
    public func isStanding(atRaceSeconds t: Double) -> Bool       // draw it standing, not in a frozen stride
    public static func track(from samples:startedAt:raceSeconds:distanceMetres:) -> [Double]   // for a run from another app
    public var secondsPerKilometre: Double
}
public struct GhostOffer: Sendable, Equatable {
    public let kind: GhostKind, name: String, detail: String, secondsPerKilometre: Double?, recordID: String?
}
public enum GhostChoices {
    public static func offer(from history: [RunHistoryItem], plannedMetres: Double?, activity: ActivityType) -> [GhostOffer]
}
```
Rules. Even: `t × average speed`. Recorded: straight lines between the 10-second points from (0, 0), the last being
(raceSeconds, distanceMetres); past the end it carries on at its average. Joined at (t₀, m₀): `m₀ + own(t) − own(t₀)`. Just
ahead: `you + headStartMetres` always (the board's −9 m), no overtake; its pace is yours, read "With you". A past run with no track
moves at its average and
its row says "average pace". Offers, for the chosen kind of outing: **Last time**, the newest. **Your usual**, the last ten runs'
whole time over whole distance; from two runs up. **Your best N km** is `Medals(_:kind:).offer(planned:)`'s `best`, by that offer's `distance`: 6 km set gives
"Your best 6 km" when one has been run. Nothing here ranks runs itself, so this row and the medals never talk of different distances. No rosette in History. **History**, from two runs. **Set a pace**, starting at the one
last set on this device, else the usual, else 6:00 per km (walk 10:42). **Nobody.** First choice is last time, else Set a pace.

**`Ghost` is built** (28 December 2026, `in-train-true-ghost`), with `GhostTests`; `GhostChoices` is not. The pace beside a run, and "Your usual", are
worked out from `raceSeconds`.

**A run from another app** is traced too when Apple Health kept its distances. When such a run is chosen the app reads them from Health and gives
them to `Ghost.track(from:)`, which answers with nothing when they do not add up to the run. Read them with `HKQuantitySeriesSampleQuery` limited to that
workout, because Apple condenses the samples of older workouts into series. The kinds are walking and running distance, and in slices 14 and 15 rowing
and cycling. They join the app's one Health request, and a refusal means an even pace. Nothing read here is sent to the server. Try it on a
real Watch run before relying on it: Apple's page was read, the query was not run.

- [x] `GhostTests` (built). Also: an early sprint, a sprint half way and a slow start are each where they were; a pause stands still; even 5:30 pace is 1,000 m at 330 s; track [30, 50] with 60 m in 25 s gives 15 at 5 s, 40 at 15
  s, 60 at 25 s and 84 at 35 s; an app-closed straight stretch is even; joined at 600 s and 1,809 m stays continuous at 600 and
  adds only its own metres after; Just ahead at any time is 9.
- [ ] Failing `GhostChoicesTests`: the board's 47 runs with 6 km set
  give "Your best 6 km", 23 July, 5:33; with 10 km set, their quickest 10 km as "Your best
  10 km"; a 400 m run at 3:00 is not a best; one run of 6,480 m alone is "Your best 6.5 km"; one run gives no usual; none gives Set
  a pace and Nobody; walks never appear for a run.
- [ ] `swift test --filter GhostChoicesTests`, expect missing types. Implement, pass, commit.

### Task 6: The gap, passing, and the chart

**Produces:** `GhostGap`, a value fed each reading: `gap`, `isInFront: Bool?`, `event: .passed?`; `GapChart.points(yours:ghost:)
-> [Double]` and `GapChart.scale(_:) -> Double`. At START nobody leads. The first gap of 3 m either way sets who leads, with no
event. `.passed` comes at the crossing: it is armed once you have been 3 m or more behind, fires at the first reading of 0 or more, and is
not armed again until you are 3 m behind once more. `isInFront` turns true with it, and false at 3 m behind. It
shows "You are past it" as board `RunPass` moves it: grown to full size by 225 ms, held to 1,050 ms, then up and fading, gone by 1,500
ms, with the badge hidden meanwhile. Being passed is an event of its own since 29 December 2026, `GhostTurn.itPassed`: "Your ghost is past you", with two heavy taps. No turn is told within 20 seconds of the last. The gap's sign and colour follow the gap
itself. No lead is set in the
first 10 seconds. A ghost changed while paused leads from the moment it joins. One that goes by while you are paused is no event; catching it again is. The chart has one point each 10 s, thinned
to 120, above the dotted line when in front, and its half-height is `max(20, 1.2 × largest gap)` rounded up to
10. With Nobody it draws pace over the last 30 s against this run's average.

- [ ] Failing tests: `noFlicker`, gaps 1, −1, 2, −2, 1 give no event; −5, 2, 3 gives one, at 2; −5, 1, −2, 1 gives one, at
  the first 1; 5, 8 gives none, because you never trailed; 3, −3, 3 gives one, at the last; −9 then 3 after a changed ghost gives
  one; scale for a
  largest gap of 5 is 20, of 46 is 60, of 175 is 210; 3 hours gives 120 points with first and last kept.
- [ ] Run, implement, commit. Merge 7a, release the server, release `in-train-run-history` as `dark`.

### Task 7: The road

**Produces:**
```swift
public struct JourneyKit: Sendable, Equatable {                 // what differs between kinds. Slices 14 and 15 add cases and kits only
    public enum Figure: Sendable { case runner }
    public enum Ground: Sendable { case road }
    public let figure: Figure, ground: Ground, pace: PaceUnit, drawings: Int, metresPerCycle: Double
    public let splitMetres: Double, headStartMetres: Double, usualSpeed: Double          // metres a second
    public static let running, walking: JourneyKit              // the same but for usualSpeed: 6:00 and 10:42 per km
}
public enum PaceUnit: Sendable, Equatable { case perKilometre }  // its words, its press (to the next multiple of 5 s), and back to metres a second
public struct JourneyGhost: Sendable, Equatable { public let metres: Double, isMain: Bool, medal: Medal? }   // this slice only makes the main one
JourneyFrame(yourMetres:ghosts: [JourneyGhost], kit:yourCycles: Double? = nil, paused:size:stones:burst:)   // yourCycles nil: from the metres
```
`JourneyFrame` holds whole art pixels, and `JourneyScene` only draws it with `.interpolation(.none)` in a `TimelineView` at 30 a
second. Scale: a drawing shown at 2 on iPhone, 2.5 on iPad from 900 points wide (the board's 180×140 runner), 1 on Watch. The
ground moves 29 art pixels a metre, wrapping at 268; hills at a twenty-fifth of that, wrapping at 536; stride drawing
`floor(metres / 2.2 × 12) mod 12`, so feet hold the ground at any speed. The ghost's stride follows its own metres and is four
drawings on, so that you are out of step even when level. While `isStanding` is true it is drawn standing (`run-paused`), never in a frozen stride. It is drawn behind you at 55% strength. Between readings your drawn
metres run on at pace now for at most 3 s, then hold; when a reading is behind the drawing, the drawing waits for it.

- [ ] Failing tests `JourneyFrameTests`: at 0 and 2.2 m the same drawing; at 1.1 m drawing 6; level with the ghost the two
  drawings differ; `.walking` at the same metres is the same frame as `.running`; `yourCycles: 0.5` is drawing 6 at any metres;
  ground at 10 m is 22 (290 mod 268); a frame at 4,180 m equals one built after 4,179 m; drawn metres never fall over 600 s of a
  scripted run with gaps; paused uses `run-paused` for you while the ghost still runs; a ghost at its own pause uses `run-paused` while you run.
- [ ] Implement. The road page, top to bottom as on board `Run`: the road, 318 high, with the switch at its top right; XP and "62
  in 820 m" over the strip; distance, with heart and zones on its right while fresh; Time, Pace /km and the last split ("Km 4"),
  pace and split green when as fast as the ghost's average or faster and amber when slower, whoever is in front; the chart of Task
  6 (`TrainGapChart`) with "Last time, 5:38 /km" under it; Pause and FINISH. With no live distance only the road, the switch,
  Time, a fresh heart rate and the two buttons are there, on iPhone as on iPad: test that the road has moved while `metres` is
  nil. All of it fits 375 by 667 without scrolling: the chart gives way first.
- [ ] Photograph 0, 2, 14, 46 and 60 m at 402 and 375 points. Badge over the ghost's head: "Last time
  +14 m", moves aside while "You are past it" shows, a long name slides. Off screen: at that edge, above the heads, arrow, small
  figure, name, signed gap.
- [ ] A 60-second run on the simulator holds under 10% of one processor. Commit.

### Task 8: The strip, level stones and fireworks

**Produces:** `RunStrip` (`end`, `you`, `ghost`, `kilometres`, `levels`, each 0 to 1) and `LevelStones` (`mutating func
update(metres:preview:) -> [LevelPassed]`), with `public struct LevelPassed: Equatable, Sendable { public let skill: Skill; public
let level: Int; public let atMetres: Double }`. With a set distance the strip ends there. Without one it ends at the next level, at
least 1 km on, and redraws when you reach it. Levels ahead come from `RunPreview` scored at the average pace so far, worked out
each 10 s. **Which skill:** with no set distance but a ghost that was a whole run, the predicted finish is that run's active time;
with a set pace, Just ahead or Nobody it stays slice 6's rule. When the skill changes, the old one's unpassed stones leave the
strip. A level is passed when that skill's shown XP reaches it; its stone then turns green, and is ahead again if the XP falls
below it (28 December 2026, `docs/product/2026-12-28-no-soft-landings.md`; until then nothing fell). If the stone is still ahead of you it is moved to you. A stone stands on the road
by `GhostScale.stoneOffset`, at the foot of the wall behind the runners and at 78% of its size, as board `MedalRun` draws it. Fireworks: three small bursts, 2.35 s, behind the figures, fixed in the sky above the stone,
or above the roadside where there is none. Two levels at once play one after the other. In the numbers view only the marker turns
green. "62 in 970 m" becomes "62 waiting" in green. It is a preview; the banner waits for Save.

- [ ] Failing tests: `eachLevelFiresOnce` on a run that slows from 5:00 to 8:00 per km with the level 40 XP off: one event, at the
  reading that crosses; two skills at one reading give two, in the preview's order; a jump over two levels of one skill gives one,
  naming the last; no distance: end is 1,000 at the start, redraws once at the level; relaunch from disk fires none again;
  no distance with a 33-minute ghost shows Endurance at 100 s, and with a set pace Conditioning.
- [ ] Implement, photograph the fireworks at 0.4, 1.2 and 2.2 s, commit.

### Task 9: Choosing the ghost

- [ ] Set-up gains "Run with" (`train.run.with`) in the order of Task 5, each row 58 high (not the board's 70, to leave room for medals) with name, small line and pace, and one gold
  mark. Set a pace: − and + 5 s from 2:30 to 15:00 per km, with the finish time for the set distance ("33:00 for 6 km"). History
  opens the app's own panel, not a system sheet (boards `PickHist`, `PickFast`, `PickNear`): title, "47 runs", then Newest,
  Fastest, Nearest 6 km (only with a set distance); month headings under Newest only; Fastest is grouped by `MedalKind.distance`, the set one first; equal ones newest first; no rosette. Picking one closes it and that run takes History's place in the list; pressing it opens History again.
- [ ] The whole history is fetched in pages of 200, at most 1,000, and kept on disk per account and kind. START never waits for
  it: the chosen track is fetched when chosen and copied into the run's envelope. No signal and no copy: that ghost moves at its
  average pace.
- [ ] Tests on the view values: the three orders on one fixture of 12; 600 rows open without a visible stall; a removed run that
  was picked last week falls back to last time; other account, empty cache. Commit.

### Task 10: Changing it while paused

- [ ] Paused replaces the chart with Slower, the ghost's pace, Faster, and a row: Last time, Usual, Best, Just ahead (only those
  on offer), the one in use filled. Slower or Faster turns any ghost into a set pace, from its average to the next multiple of 5 s, and
  then none of the four is filled. Just ahead reads "With you" and keeps both; they start from your present pace (over the last 30 s).
  As on boards `RunGhost` and `PadRunPause`, each choice or press slides the ghost at once with its badge to 9 m in front of you, stopping
  within 450 ms; you do not move, so another press changes its pace and not the 9 m. RESUME keeps what is there. Choosing the ghost in use
  at the pause, or the one the run began with, slides it back untouched to its own place, which is where it has got to by now. A ghost you change
  to waits at 9 m until RESUME, which is when it joins.
- [ ] Failing tests on `LiveRun`: gap +14, press Faster once from 5:38: "5:35 /km −9 m"; twice: "5:30 /km −9 m", before and after
  RESUME; Faster
  then Slower: "5:40 /km −9 m" and none filled, then Last time 42 s into the pause: "Last time −110 m"; three different choices in one pause: −9 m; Just
  ahead: −9 m and "With you", then Faster at a present pace of 4:55 is "4:50 /km −9 m"; a second pause can put Last time back, which
  stands where its own track has it; closed and opened while paused keeps the
  choice. Implement, commit.

### Task 11: Numbers, finish, and the iPad

- [ ] Numbers, board `RunPlain`: XP and strip on top, "+14 m" and the ghost's name in place of slice 6's Average (which stays with
  Nobody), splits green when as fast as the ghost's pace or faster, else amber. The choice of road or numbers is remembered on the
  device.
- [ ] Finish: "Last time" is always the newest earlier run of that kind, whichever ghost was raced: its metres at today's race
  time, against today's distance. Who won the race itself has its own line and page: see "The ghost wins" at the foot of this plan. Test: raced a 5:30 pace, last time 5:38 average for 6 km, today 6,000 m in 2,008 s gives +59 m
  (the board's state is given its +58 as it stands). No earlier run: the figure is absent.
- [ ] iPad `PadTrainRoad`, boards `PadRun` and `PadRunPause`: the road edge to edge, 430 high, the time beneath, Pause and FINISH side
  by side at the foot, 66 high; tall and narrow as on iPhone. The switch is faint at the top right, 48 high, each part 66 wide. No
  ghost, badge, chart or ghost controls yet. Same three window sizes as slice 6's Task 15.

### Task 12: A whole race, driven

- [ ] `app/tests/iOSUITests/TrainGhostTests.swift` on the practice server with a scripted run and a planted earlier run with a track:
  pick last time, fall 20 m behind, pass it once, cross a level, pause and see it run on, change to 5:30, RESUME at −9 m, close and open the app,
  finish, save. Then race that saved run and see its own track followed, not its average, standing still where it was paused. Once with `simctl location` for real GPS
  code.
- [ ] Do the steps in "The contract for this slice", on iPhone 17 Pro and iPad. The programme's short check, one review, the points
  of "Done".

### Task 13: Release

- [ ] The server is out since Task 6; now the app. Release `sh-train-ghost`. Send Ollie the road at 2, 14 and 60 m from the released
  build.

## Server, storage and release notes

No migration, no new route, pinned counts unchanged. The history answer gains older rows without a `recordID`, which slice 6's app
decodes and uses only for its "Last time" figure (Task 4 tests it). `RunBody` gains optional `ghost`, `ghostAtPause`,
`firedLevels` and `showsRoad`; an envelope written by slice 6 still opens. The switch is still `parts[.run]`. Line for
`releases.json`: "Race a ghost of yourself: last time, your best, any past run or a pace you set."

## Hands-on list

Added to slice 17's plan: is the ghost's distance easy to judge at a glance while running; does the road move like the ground
under you; is 9 m the right start; does "You are past it" come at the right moment with real GPS; is the road readable in
sunlight; battery used in an hour with the screen on.

## Left for later

Ghost on the Lock Screen: 11. On the wrist, with buzzes: 13. River and rowing figures: 14. Road, treadmill, iPad's ghost: 15. The
map as third view: 16. Racing a friend: not planned.

## The ghost wins (29 December 2026, card `nt-ghost-wins`)

Ollie, 00:00: "your ghost can beat you and thrash you. And it can celebrate at the end and cheer and make you feel motivated to do
better next time. By losing, there is tremendous lessons to learn by not always winning all the time and by actually falling over and
getting up again. And you have corrupted my app by making sure the user can never fall over and hides the fact of losing."

- **Who won** (`RaceResult`): whoever was first at the distance that was set, or in front at the end where none was. Stopped before the
  distance or the time that was set, the race is lost, also from in front: the ghost runs on. A tie is the ghost's. The race's clock
  runs through a pause, as the ghost does.
- **A thrashing** is 5% of the time of the race and at least ten seconds, for either of you.
- **Its page** (`RaceEnd.moment`, `GhostParty`, `GhostPartyPage`, `WatchGhostScreen`) comes first after Save, before the medal, the XP, the forge and
  the chest: for a ghost that won, for a win over a ghost that has beaten you before, and for a ghost that was changed on the way.
  The first win over one that never beat you has a line and no page. "Just ahead" cannot be beaten or lose, and has a line.
- **Changed on the way** (slowed, quickened or somebody else's place taken): no win for you, "NO WIN", and it does not count in the score.
- **A medal that ran along** and was home before you has the page when your own ghost was beaten. The score stays that of your own ghost.
- **The score** is each exercise's own, indoors and outdoors apart, worked out from the runs that are kept (`GhostScore`), and the
  same on every device. Who won goes up once, in a header beside the run's track (`X-Ironroad-Race`), so a server from before it takes no
  notice and saves the run, and comes back with the list of runs (`RunHistoryItem.wonBy`). The first word about a run stands. What a device
  had kept from before goes up the first time the server can take it (`POST /activities/races`). A run of which nobody knows who won counts by
  its pace against the run before it. A deleted run takes its race with it.
- **RACE IT AGAIN** (`Rematch`) opens the page before START with the same run or pace and as far, once the finish is left. It waits on that
  device until START, or until somebody else is chosen.
- **The place**: with no medal the finish says "5th of 10 at 6 km", and "Down from gold last time" after a better one.
