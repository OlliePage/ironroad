# Train 07: Race the ghost

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a run or walk becomes a race along a painted road against a ghost of your own.

**After it, a player can** pick last time, their usual, their best, any past run or a set pace; see the ghost beside them on the
road, pass it, watch the next level come up the strip and burst into fireworks; and change the ghost while paused.

**Architecture:** the ghost, the gap, the strip and the whole scene are pure functions of active time and metres in
`Sources/IronroadCore/Train/`. One SwiftUI `Canvas` draws the scene from a `JourneyFrame`, so any moment can be photographed
without playing the ones before it. The server gains only a wider history. Slices 13, 14 and 15 reuse the ghost, the scale and the
frame.

**Spec and programme links:** [design](../specs/2026-12-27-train-in-ironroad-design.md), Running.
[Programme](2026-12-27-train-0-programme.md), row 7. Boards: `design/concepts/train/02-run-and-timed-hold.png`,
`02b-run-paused-and-finished.png`, `02c-pick-any-past-run.png`, `05-ipad.png`.

**Roadmap node:** `sh-train-ghost` (new; area `shell`, size L; depends on `sh-train-run`). **Pull requests:** 7a scale, rules and
server history (Tasks 2, 4, 5, 6); 7b screens and release (3, 7 to 13).

## Constraints

- The gap is always **you minus the ghost**: plus and green when you are in front.
- The ghost runs on active time, so it waits while you are paused. A smoothed figure may glide; it never goes backwards, and the
  saved distance, the XP and the gap in writing always use slice 6's real metres.
- The switch has two parts, road and numbers. There is no dead map button; slice 16 adds the third.
- iPad: road and numbers in its own layout, distance typed, **no ghost and no "Run with" choice** until slice 15. With no live
  distance its road moves at the set pace, or at 6:00 per km (walk 10:42), and shows no metres.
- An iPhone run with no distance source (indoors, location refused) has no ghost either; the numbers view opens and the switch is
  absent.
- Ghost names are ours: "Last time", "Your usual", "Your best 5 km", "9 December", "5:30 /km", "Just ahead".
- Figures for running and walking only: 5 s per km a press, 9 m head start. Rowing and cycling set theirs in 14 and 15.
- A 30 frames a second ceiling. Drawing stops when paused, asleep or behind another page.

## Pictures to draw first

| Device | Undrawn states |
|---|---|
| iPhone | The contact sheet of Task 2. "Set a pace" editor. First ever run (only Set a pace and Nobody). History with none, and with no set distance (no "Nearest"). "Nobody" with its own chart. Walking on the road. Both road and numbers with the two-part switch. "Looking for you" on the road. Set-up with no signal. Paused with Just ahead chosen (no Slower or Faster) |
| iPad | Road and numbers with no ghost, wide, tall and narrow. Paused with no ghost controls |

Art pieces from `design/concepts/train/art/`, cleaned to the checklist: `far.png` 536×180, `ground.png` 268×66, `stride.png`
864×56 (12 of 72×56), `run-paused.png` 72×56, `stone.png` 60×84, `fireworks.png` 4080×120 (34 of 120×120). The ghost is the same
figure in grey tint. **There is no walking figure:** draw a walk strip of 12 of 72×56 in the same style, pass it
through the checklist, and put it first on the sheet Ollie is sent.

## Review focus

1. A ghost shorter than today's run, or with an app-closed gap in its track: it carries on at its average, with no jump. Task 5.
2. GPS wandering 1 or 2 m either side of the ghost must not flash "You're in front" again and again. Task 6, `noFlicker`.
3. A level predicted at 820 m that slides away as you slow must never pass you unfired, or fire twice. Task 8,
   `eachLevelFiresOnce`.
4. The ghost changed three times in one pause: one 9 m start, not three; changed back to what it was: no change at all. Task 10.
5. History with 600 runs and a name of 40 letters, on 375 points. Tasks 4 and 9.

## Files

New in `Sources/IronroadCore/Train/`: `GhostScale.swift`, `Ghost.swift`, `GhostChoices.swift`, `GhostGap.swift`,
`JourneyFrame.swift`, `RunStrip.swift`, `LevelStones.swift`.
New in `Apps/Shared/Train/`: `JourneyScene.swift` (the Canvas; the Watch uses it in 13), `RunHistoryCache.swift`.
New in `Apps/iOS/Train/`: `TrainGhostPicker.swift`, `TrainRunHistory.swift`, `TrainRunRoad.swift`, `TrainRunStrip.swift`,
`TrainGapChart.swift`, `TrainGhostControls.swift`; in `Apps/iOS/Pad/`: `PadTrainRoad.swift`. New tool:
`tools/art/ghost_scale_sheet.py`.
Changed: slice 6's `RunBody.swift`, `LiveRun.swift`, `RunPreview.swift`, `TrainRunSetUp.swift`, `TrainRunNumbers.swift`,
`TrainRunPaused.swift`, `TrainRunFinish.swift`, `PadTrainRun.swift`, `SQLiteActivityTrackStore.swift`,
`ActivityTrackRoutes.swift`; an asset catalogue for the pieces.

## Tasks

### Task 1: Read this plan again against that day's code

- [ ] Slice 6 as built: `RunBody` (`figures`, `highestXP`, `highestTotal`), `RunDraft`, `ActivityTrackSubmission`, the three
  routes, `RunPreview.nextLevel`, pace now, the two finish figures, `RunDistanceFilter`'s smoothing (it moves in steps on fixes
  with no speed).
- [ ] Slice 3's road-before-dawn scene: if it already loads `far` or a pixel Canvas, use that loader. Slice 2's level banner and
  slice 4's record pop-up: the rule for what may appear over a workout still lets a message pass over the badge.
- [ ] The names of older tables read in Task 4: `workout_set.distance_metres`, `workout_set.duration_seconds`, `diary_outing`, and
  `activityByTemplateID` in `Sources/HevyKit/HevyActivityAdapter.swift`.
- [ ] Correct the plan in place, commit, claim `sh-train-ghost`.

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
}
```
- [ ] Failing test `GhostScaleTests`, width 402, you in front: 2 m gives −15.6, 14 m −79.3, 60 m −166.2 and off screen, 175 m
  −212.8 and off screen; the same behind you with the sign changed; 47 m on, 48 m off, at widths 208, 375, 402 and 1194; never
  falls as the gap grows from 0 to 5,000.
- [ ] `swift test --filter GhostScaleTests`, expect "cannot find 'GhostScale' in scope". Implement, pass.
- [ ] `ghost_scale_sheet.py` draws the real art at 2, 14, 60 and 175 m, in front and behind, at iPhone 402×440, iPad 1194×440 and
  Watch 208×248: 24 cells, each with badge or marker. Look at it: two figures must be told apart at 2 m, and 2, 14 and 40 must
  read as near, clear and far. Change the three constants if not, and the test with them. Show Ollie the sheet with Task 3's
  pictures.
- [ ] Commit "The ghost's own scale".

### Task 3: The pictures

- [ ] Draw the table above, pass `python3 tools/art/validate_art.py`, send Ollie one sheet with Task 2's before the release. No
  task waits for an answer; a change he asks for is made when it comes.

### Task 4: Every past run in the history

`GET /activities/history` also returns runs that came before slice 6: Hevy sets with a running or walking exercise (through
`activityByTemplateID`, never a name) and Apple Health outings in `diary_outing`. Their `id` is `set-<workout>-<n>` or
`outing-<uuid>`, and they have no `recordID`, which slice 6's app already allows. The same run in two tables is one row: starts
and ends within 2 s, and distances within 5% when both have one; `activity_record` wins, then Hevy, then the diary. No route is
added and no migration.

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
    public let activeSeconds: Double, distanceMetres: Double      // its whole run; gives the average
    public var joined: Join?                   // atActiveSeconds, atMetres: where a changed ghost was put down
    public func metres(atActiveSeconds t: Double, you: Double) -> Double
    public var secondsPerKilometre: Double
}
public struct GhostOffer: Sendable, Equatable {
    public let kind: GhostKind, name: String, detail: String, secondsPerKilometre: Double?, recordID: String?
}
public enum GhostChoices {
    public static func offer(from history: [RunHistoryItem], plannedMetres: Double?) -> [GhostOffer]
}
```
Rules. Even: `t × average speed`. Recorded: straight lines between the 10-second points from (0, 0), the last being
(activeSeconds, distanceMetres); past the end it carries on at its average. Joined at (t₀, m₀): `m₀ + own(t) − own(t₀)`. Just
ahead: `you + 4` always, no overtake, no pace. A past run with no track moves at its average and its row says "average pace".
Offers, for the chosen kind of outing: **Last time**, the newest. **Your usual**, the last ten runs' whole time over whole
distance; from two runs up. **Your best N km**, the fastest average within 5% of the set distance; absent with no set distance or
no match. **History**, from two runs. **Set a pace**, starting at the usual, else 6:00 per km (walk 10:42). **Nobody.** First
choice is last time, else Set a pace.

- [ ] Failing tests `GhostTests`: even 5:30 pace is 1,000 m at 330 s; track [30, 50] with 60 m in 25 s gives 15 at 5 s, 40 at 15
  s, 60 at 25 s and 84 at 35 s; an app-closed straight stretch is even; joined at 600 s and 1,809 m stays continuous at 600 and
  adds only its own metres after; Just ahead at any time is 4. `GhostChoicesTests`: 47 runs, set 6 km, best is from 5.7 to 6.3 km;
  one run gives no usual; none gives Set a pace and Nobody; walks never appear for a run; name "Your best 6 km" for 6 and "Your
  best 6.5 km" for 6.5.
- [ ] `swift test --filter 'GhostTests|GhostChoicesTests'`, expect missing types. Implement, pass, commit.

### Task 6: The gap, passing, and the chart

**Produces:** `GhostGap`, a value fed each reading: `gap`, `isInFront: Bool?`, `event: .passed?`; `GapChart.points(yours:ghost:)
-> [Double]` and `GapChart.scale(_:) -> Double`. At START nobody leads. The first gap of 3 m either way sets who leads, with no
event; after that the lead changes only when the gap reaches 3 m on the other side. `.passed` is you passing a ghost that led, and
shows "You're in front" for 3 s; being passed changes `isInFront`, turns the badge orange and is no event. No lead is set in the
first 10 active seconds. A ghost changed while paused leads from the moment it joins. The chart has one point each 10 s, thinned
to 120, above the dotted line when in front, and its half-height is `max(20, 1.2 × largest gap)` rounded up to
10. With Nobody it draws pace over the last 30 s against this run's average.

- [ ] Failing tests: `noFlicker`, gaps 1, −1, 2, −2, 1 give no event; −5, 2, 3 gives one, at 3; 5, 8 gives
  none, because you never trailed; 3, −3, 3 gives one, at the last; −9 then 3 after a changed ghost gives one; scale for a
  largest gap of 5 is 20, of 46 is 60, of 175 is 210; 3 hours gives 120 points with first and last kept.
- [ ] Run, implement, commit. Open 7a, merge, release the server.

### Task 7: The road

**Produces:** `JourneyFrame(yourMetres:ghostMetres:walking:paused:size:stones:burst:)`, all numbers in whole art pixels, and
`JourneyScene`, which only draws it with `.interpolation(.none)` in a `TimelineView` at 30 a second. Scale: a drawing shown at 2
on iPhone, 3 on iPad from 900 points wide, 1 on Watch. The ground moves 29 art pixels a metre, wrapping at 268; hills at a
twenty-fifth of that, wrapping at 536; stride drawing `floor(metres / 2.2 × 12) mod 12`, so feet hold the ground at any speed. The
ghost's stride follows its own metres, and it is drawn behind you at 55% strength. Between readings your drawn metres run on at
pace now for at most 3 s, then hold; when a reading is behind the drawing, the drawing waits for it.

- [ ] Failing tests `JourneyFrameTests`: at 0 and 2.2 m the same drawing; at 1.1 m drawing 6; ground at 10 m is 22 (290 mod 268);
  a frame at 4,180 m equals one built after 4,179 m; drawn metres never fall over 600 s of a scripted run with gaps; paused uses
  `run-paused`.
- [ ] Implement. The road page, top to bottom as on the board: the road with the switch; XP and "62 in 820 m" over the strip;
  distance, with heart and zones on its right while fresh; Time, Pace /km and the last split ("Km 4"), pace and split green when
  faster than the ghost's average and orange when slower; the chart of Task 6 (`TrainGapChart`) with "Last time, 5:38 /km" under
  it; Pause and FINISH. All of it fits 375 by 667 without scrolling: the chart gives way first.
- [ ] Photograph 0, 2, 14, 46 and 60 m at 402 and 375 points beside the board. Badge over the ghost's head: "Last time
  +14 m", moves aside while "You're in front" shows, a long name slides. Off screen: at that edge, above the heads, arrow, small
  figure, name, signed gap.
- [ ] A 60-second run on the simulator holds under 10% of one processor. Commit.

### Task 8: The strip, level stones and fireworks

**Produces:** `RunStrip` (`end`, `you`, `ghost`, `kilometres`, `levels`, each 0 to 1) and `LevelStones` (`mutating func
update(metres:preview:) -> [LevelPassed]`). With a set distance the strip ends there. Without one it ends at the next level, at
least 1 km on, and redraws when you reach it. Levels ahead come from `RunPreview` scored at the average pace so far, worked out
each 10 s. **Which skill:** with no set distance but a ghost that was a whole run, the predicted finish is that run's active time;
with a set pace, Just ahead or Nobody it stays slice 6's rule. When the skill changes, the old one's unpassed stones leave the
strip and nothing already fired is taken back. A level is passed when that skill's shown XP, which never falls (`highestXP`),
reaches it; its stone then turns green for good. If the stone is still ahead of you it is moved to you. A stone stands on the road
only within the screen's own metres. Fireworks: three small bursts, 2.35 s, behind the figures, fixed in the sky above the stone,
or above the roadside where there is none. Two levels at once play one after the other. In the numbers view only the marker turns
green. It is a preview; the banner waits for Save.

- [ ] Failing tests: `eachLevelFiresOnce` on a run that slows from 5:00 to 8:00 per km with the level 40 XP off: one event, at the
  reading that crosses; two skills at one reading give two, in the preview's order; a jump over two levels of one skill gives one,
  naming the last; no distance: end is 1,000 at the start, redraws once at the level; relaunch from disk fires none again;
  no distance with a 33-minute ghost shows Endurance at 100 s, and with a set pace Conditioning.
- [ ] Implement, photograph the fireworks at 0.4, 1.2 and 2.2 s, commit.

### Task 9: Choosing the ghost

- [ ] Set-up gains "Run with" (`train.run.with`) in the order of Task 5, each row with name, small line and pace, and one gold
  mark. Set a pace: − and + 5 s from 2:30 to 15:00 per km, with the finish time for the set distance ("33:00 for 6 km"). History
  opens the app's own panel, not a system sheet: title, "47 runs", then Newest, Fastest, Nearest 6 km (only with a set distance);
  month headings under Newest only; equal ones newest first; a rosette on the best. Picking one closes it and that run takes
  History's place in the list.
- [ ] The whole history is fetched in pages of 200, at most 1,000, and kept on disk per account and kind. START never waits for
  it: the chosen track is fetched when chosen and copied into the run's envelope. No signal and no copy: that ghost moves at its
  average pace.
- [ ] Tests on the view values: the three orders on one fixture of 12; 600 rows open without a visible stall; a removed run that
  was picked last week falls back to last time; other account, empty cache. Commit.

### Task 10: Changing it while paused

- [ ] Paused replaces the chart with Slower, the ghost's pace, Faster, and a row: Last time, Usual, Best, Just ahead (only those
  on offer). Slower or Faster turns any ghost into a set pace from its average, 5 s a press. Just ahead reads "With you" and has
  neither. Nothing moves until RESUME. If the choice then differs from the one at the pause, the new ghost joins 9 m in front of
  you, once. Otherwise it is untouched and the gap is kept.
- [ ] Failing tests on `LiveRun`: gap +14, press Faster twice, RESUME: "5:28 /km −9 m" from 5:38; Faster then Slower: still "Last
  time +14 m"; three different choices in one pause: −9 m; Just ahead: −4 m, no pace; a second pause can put Last time back, which
  joins 9 m in front; closed and opened while paused keeps the choice. Implement, commit.

### Task 11: Numbers, finish, and the iPad

- [ ] Numbers: strip on top, "+14 m" and the ghost's name in place of slice 6's Average, splits green when faster than the ghost's
  pace. The choice of road or numbers is remembered on the device.
- [ ] Finish: "Last time" is always the newest earlier run of that kind, whichever ghost was raced: its metres at today's active
  time, against today's distance. Test: raced a 5:30 pace, last time 5:38 average for 6 km, today 6,000 m in 2,008 s gives +59 m
  (the board's +58 is a drawing). No earlier run: the figure is absent.
- [ ] iPad `PadTrainRoad`: road across the top, figures and buttons below, wide; tall and narrow as on iPhone; the switch under
  the top right corner. No ghost, badge, chart or ghost controls. Same three window sizes as slice 6's Task 15.

### Task 12: A whole race, driven

- [ ] `Tests/iOSUITests/TrainGhostTests.swift` on the practice server with a scripted run and a planted earlier run with a track:
  pick last time, fall 20 m behind, pass it once, cross a level, pause, change to 5:30, RESUME at −9 m, close and open the app,
  finish, save. Then race that saved run and see its own track followed, not its average. Once with `simctl location` for real GPS
  code.
- [ ] Every state photographed beside its board on iPhone 17 Pro and iPad. `make app-check-full` once, one review, the eight
  points of "Done".

### Task 13: Release

- [ ] Server (7a), then the app. Send Ollie the road at 2, 14 and 60 m from the released build.

## Server, storage and release notes

No migration, no new route, pinned counts unchanged. The history answer gains older rows without a `recordID`, which slice 6's app
decodes and uses only for its "Last time" figure (Task 4 tests it). `RunBody` gains optional `ghost`, `ghostAtPause`,
`firedLevels` and `showsRoad`; an envelope written by slice 6 still opens. The switch is still `parts.run`. Line for
`releases.json`: "Race a ghost of yourself: last time, your best, any past run or a pace you set."

## Hands-on list

Added to slice 17's plan: is the ghost's distance easy to judge at a glance while running; does the road move like the ground
under you; is 9 m the right start; does "You're in front" come at the right moment with real GPS; is the road readable in
sunlight; battery used in an hour with the screen on.

## Left for later

Ghost on the Lock Screen: 11. On the wrist, with buzzes: 13. River and rowing figures: 14. Road, treadmill, iPad's ghost: 15. The
map as third view: 16. Racing a friend: not planned.
