# Train 16: The inked map

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** the map becomes the third view of every run, row and ride, and the finish picture of an outdoor one.

**After it, a player can** see where they are on a drawn map while they move. An outdoor route is the road they really took, an
indoor run or ride follows the painted road, and a row follows a dashed course on the water. The part covered soaks in as red ink.

**Architecture:** a pure layout in `game/sources/IronroadCore/Train/` turns a course and a page size into a road, bridges, scenery and
level mountains, the same every time for the same input. A painter turns that into two still pictures, the land under the ink and
the scenery over it. The live view draws only what changes: ink, reached rocks, ghost, marker and badge. Nothing goes to the server.

**Spec and programme links:** [design](../specs/2026-12-27-train-in-ironroad-design.md), Running ("Map", "Three views"), Rowing and
iPad. [Programme](2026-12-27-train-0-programme.md), row 16. Boards: `design/concepts/train/02-run-and-timed-hold.png` (2nd screen),
`05-ipad.png` (5th to 9th), `07-row-and-ride.png` (6th and last), `02b-run-paused-and-finished.png`.

**Roadmap nodes,** one for each pull request, because `claim.py` will not claim a node again once it is released: `sh-train-map-layout`
(16a; area `shell`, M; depends on `sh-train-map-proof` and `sh-train-treadmill-bike`), `sh-train-map-painter` (16b; `shell`, M; after it)
and `sh-train-map` (16c; `shell`, L; after that). 16a and 16b are released as `dark`, switched off by "no screen draws the map yet".

**Pull requests, merged in order:** 16a layout and progress, no screen (Tasks 2, 3). 16b painter and art (4). 16c the view, the finish, the
release (5 to 7).

## The look is approved (28 December 2026)

At about 20:46 on 28 December 2026, after the "Held" note below was written at 20:43, Ollie was shown
`design/concepts/train/map-proof/sheet.png`, twenty made-up runs drawn as maps, was asked "Do these run maps look like maps somebody drew?" and
answered **"Yes"**, told that a builder would start that night. So "Do not build this slice yet" below is over, and the maps are being built.

That "Yes" settled the look. How the level mountains scale was a second question, answered at 21:04 and recorded next.

## Held: how level mountains scale (28 December 2026)

**Answered by 21:04 the same evening: "One per skill". Build the mountains as "Decided" below says.** First shown the maps, Ollie did not say whether they look hand drawn, and asked instead: "So those red
mountains are when there are level-ups in that specific run. How does this scale and generalise? What if there are no levels to be had?
What if the user would level up 5 times, or 15 times, or 25 times? How does it scale?"

**Decided by Ollie.** Shown one run with 0, 1, 5, 15 and 25 levels, on two routes, and asked "Should the run map use one mountain per
skill, as drawn, or shall I try another way?", Ollie answered **"One per skill"**. Pictures: `design/concepts/train/map-proof/levels-ring.png`
and `levels-city-blocks.png`, by `docs/handover/2026-12-28-train/tools/draw_map_levels.py`. So:

- One red mountain for each skill that gains a level on the run, however many levels. No levels, no red mountain.
- Taller the more levels it gained: 46 units high plus 30 times the square root of the levels, 150 at most. Go by height, not width, because
  the drawings differ in shape.
- Named with the skill and the range, "Calves" over "47 to 49"; one level shows only the level reached, "48".
- Five at most without a cap: a run pays Endurance, Conditioning, Calves, Quads and Hamstrings (`ActivityScoringRules.swift`), other
  activities fewer.

**Decided by Claude, to finish the rule:**
- The mountain stands beside the place of the skill's first level. While it waits it is brown and names the next level; at the first level
  it turns red, and its range counts up from there. Leave room for the widest range (168 by 62 units) from the start.
- During a run its place and height stay as first laid, from the levels expected by the end of the lap. The finish picture is laid again
  from the levels really gained.
- Place the skill with most levels first. Five mountains fitted on nineteen of the twenty proof routes, and four on "hairpins up a hill".
  One with no room is left out of the map; the strip and the finish page still show its levels.
- On a rock too low to carry its name (about 90 units or less), the name goes under its foot. In the pictures it hides much of the rock.

## Constraints
- **What the proof taught** (`tools/art/run_map_layout.py`, reviewed 27 December 2026). The board `RunMap` still wins on looks: its red is
  brushed, with the paper showing through, and its trees keep a trace of green; the proof's red is flat and its road one even width.
  A run with no movement (one point, or one repeated) divides by zero in `road()`: give it a plain answer and a test. Where a later lap joins
  road already drawn the position hops, 43 units a lap on a track: the runner's mark must glide. Two strands crossing at a very narrow angle
  are drawn as one short stretch. The land is slow to lay out: do it once for a run and keep it, and time it early.
- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and timings from
  `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict.
- Runs alone: it edits the run, row and ride screens of slices 6, 7, 14 and 15.
- **The road is laid first and the scenery goes round it** (Ollie). Never a line laid over a finished picture. Never blank
  parchment: Ollie has rejected both.
- Ink keeps to the road's width, and passes behind trees and between bridge rails. Lettering uses the app's own font.
- While moving, levels stand on the land only where the way ahead is known: the painted road, the water, or a route being followed. On
  a new route only the strip shows them. On a finished route the levels passed stand where they were passed, as sheet 02b draws.
- The map never supplies distance or XP. It draws the metres `RaceDistanceSource` gives. With no live distance there is no map and no map
  part on the switch, on iPhone and iPad alike.
- No latitude or longitude in `game/sources/`, a log, the trial record, the server or a fixture. Routes here are slice 6's `RouteFix`, in
  metres from a first point. Test routes are invented.
- No map on the Watch.
- **The proof decides.** Slice 0's Task 7 drew twenty routes with `tools/art/run_map_layout.py` for Ollie. Where the approved script's
  numbers differ from this page, the script's win, and Task 2's tests take them.
- **If the proof was not approved,** and Ollie says so in words, real routes are held back and every workout, outdoors too, follows the
  painted road by distance. One constant does it: `InkedMapRule.drawsRealRoutes = false`. All tasks still ship but for the route course
  in 2, the follower in 3 and the route reader and finish map in 5; those stay on the roadmap as their own card.
- Medals ([plan](2026-12-28-train-medals.md)): board `MedalMap`. Each stands at its true place on the route, stacked by `MarkerStack`; on a new route only those behind you.

## Pictures to draw first
Drawn with the real layout once Task 4 can, by hand before. Each passes the art checklist and goes on the canvas, so that it joins the
contract before its screen is built, and is sent to Ollie as it is made. The work goes on; a change Ollie asks for is made when it comes.

| Device | Undrawn states |
|---|---|
| iPhone | New outdoor route at 0.3 km and at 4 km, no levels. Following a known route. The moment that route is left. Second pass over the same road, in deeper ink. The second lap with no distance set. Finish picture for four invented routes, one of them a straight line |
| iPad | Portrait and a narrow window: map above, figures below. A corner square looking at the edge of the page |
| Watch | none |

Art starts from slice 0's `design/concepts/train/map-proof/pieces.json`, painted afresh where a piece is too soft: 6 mountains, 6 level
mountains with room for a name (each rock in brown and in red), 5 trees, 3 tree clumps, 3 rocks, 2 reed beds, 2 islands, 1 lake edge
set, 1 river set, 1 footbridge in two layers (deck, near rail), 6 pieces of low ground (grass, hatching, track), flag, parchment. Each is
at least twice its largest point size: mountains 440 pixels wide, trees 160. Every generated piece has its `.prompt.txt`.

## Review focus
1. Out and back, or laps of a track with GPS noise: one road, deeper ink the second time. Task 2, `secondPassReusesTheRoad`,
   `aNoisyTrackIsOneRoad`.
2. A new route runs into a mountain drawn earlier: it gives way, and nothing jumps. Task 2, `growingOnlyRemoves`.
3. A level's place moves as you slow (slice 7 works it out every 10 s): its mountain stays put and still turns red. Task 2,
   `aMovedLevelKeepsItsMountain`.
4. The distance passes the planned finish, or none was set. Task 3, `progressPastTheEnd`.
5. Health locked or refused, or no route here: the place picture, no message, Save not held up. Task 5, `missingRouteShowsThePlace`.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `RideMap`, `RowMap`, `RunMap`, `RunNear`.
- **iPad screens this slice builds:** `PadRideMap`, `PadRowMap`, `PadRunGhost`, `PadRunMap`.
- **Lines that fall due now on screens already built:** `PadRide` (corner-map); `PadRow` (corner-map); `PadRun` (corner-map);
  `RunDoneRun` (map-parchment, map-ink, map-levels); `RunDoneWalk` (map-part).
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 16. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files
New, rules, in `game/sources/IronroadCore/Train/`: `MapCourse.swift` (courses, cleaning, progress), `MapRoad.swift` (page and road),
`MapLand.swift` with `+Water` and `+Growing` (the country), `MapGeometry.swift`, `MapDrawing.swift`, `MapDrawingShapes.swift` (written by
`tools/art/inked_map_shapes.py`), `LevelMountain.swift`, `InkedMapLayout.swift` (all of it together), `RouteFollower.swift`, with
`game/tests/IronroadCoreTests/{MapCourseTests,InkedMapLayoutTests,LevelMountainTests,RouteFollowerTests,MapRules}.swift` and
`game/tests/Fixtures/train-map/demo-routes.json` (slice 0's twenty, printed once from `demo_routes()`).
New, app: `app/sources/Shared/Train/SavedRouteReading.swift` (protocol, scripted version); in `app/sources/iOS/Train/`: `HealthRouteReader.swift`,
`InkedMapPainter.swift`, `InkedMapView.swift`, `InkedMapCorner.swift`; `app/sources/iOS/InkedMapAssets.xcassets`;
`app/tests/iOS/InkedMapPainterTests.swift`, `app/tests/iOS/InkedMapViewTests.swift`, `app/tests/iOSUITests/IronroadTrainMapTests.swift`.
Changed: slice 6's `ScriptedRun.swift` (plays a route too), `GPSDistanceSource.swift` (gives its origin), `TrainRunFinish.swift`,
`TrainRunPaused.swift`;
slice 7's `RunBody` field `showsRoad`, `TrainRunRoad.swift` and its view switch, `PadTrainRoad.swift`; slice 14 and 15's kits;
`RunCopy.swift`
(any new sentence, under its `trainRun` name), `TrainRunProof.swift` (this slice's state names); `LocationScanTests.swift`;
`Package.swift` if
the fixture must be kept out of a bundle; the Health share sentence in `project.yml`; both privacy documents; `releases.json`; the
project by
`tools/scripts/regenerate-project.sh`.

## Tasks
### Task 1: Read this plan again against the code of that day
- [ ] Names. The names above come from the plans of slices 6, 7, 13, 14 and 15. Write the built ones into this file: `RouteFix`,
  `RouteFile`,
      `ScriptedRun`, `LevelStones`, `RunPreview.nextLevel`, `JourneyKit`, the view switch, the finish picture, the iPad race layout.
- [ ] Route. Confirm that slices 6 and 13 save the route to Health and that `RouteFile` keeps the fixes and the first point's place. Slice 6
      deletes that file once the run is sent: check the finish page still has the fixes in memory after Save.
- [ ] Reading. Slice 6 already asks to read our own route, `HKSeriesType.workoutRoute()`, when a run first starts. Check that this also
      covers a route saved by the Watch app, which may count as another app's. Only if it does not does Task 5 ask again.
- [ ] Proof. Read Ollie's words in `design/concepts/train/README.md`. Copy the script's final numbers into Task 2, or take the
  fallback above.
- [ ] Switch. Slice 7 has two parts, with a live distance or without one, on both devices. Find how the choice is remembered
      (`showsRoad`); old values must still load.
- [ ] iPad. Measure the corner's room at 1194 by 834, 834 by 1194 and 507 by 834. Confirm slice 15's layout for a joined treadmill.
- [ ] Claim `sh-train-map-layout`, open the draft pull request, commit the corrected plan. Each later branch claims its own node.

### Task 2: Courses and the layout
**Built on 28 December 2026** under these names, in `game/sources/IronroadCore/Train/`; they replace the ones first written here.
**Consumes:** `RouteFix`, `ActivityType`, `Skill`, `LevelPassed`, `LevelAhead`. **Produces:**
```swift
MapCourse.route(_ fixes:, runMetres:, activity:, isWhole:) -> MapCourse?   // nil when a finished run never moved; one place when a new one has not yet
MapCourse.paintedRoad(lapMetres:, repeats:), .water(lapMetres:, repeats:)  // ground 1,000 m across, whatever the lap is
LevelMountain.all(start: [Skill: Int], passed: [LevelPassed], ahead: [LevelAhead]) -> [LevelMountain]    // the whole rule of "one per skill"
    // .tall, .peak, .isReached(at: level), .levels(at: level) -> "48" or "47 to 49"
InkedMapLayout.make(course:, height:, peaks: [MapPeak], seed:, previous:) -> InkedMapLayout
    // .page, .way (points, metres, passes, pieces(upTo:)), .roads, .patches, .point(atMetres:), .looksTheSame(as:)
    // .country: water, bridges, peaks: [StandingPeak], mountains, trees, rocks, islands, reeds, heather, standing (furthest first)
MapDrawing.all, SceneryPiece { drawing, foot, width, isFlipped }          // the shapes are written by tools/art/inked_map_shapes.py
```
**Decided while building:**
- The land knows only a `MapPeak`: an id, a place, a height and room for a name. Everything about levels is in `LevelMountain`.
- The joining of a later pass takes 16 m of ground, or 24 units if that is more, and spreads the jump over the steps on each side. The mark
  moved 43 units at once on the track before; now never more than 9.
- Where two roads meet at a narrow angle, `patches` fills the slivers between them with road.
- On a growing page the lake keeps 330 units and a mountain 105 from where the runner is, so that the road seldom meets them. A lake the
  road does run into goes, with its rivers; a river stays if a bridge will do.
- The painted country is laid by the same rules from one fixed seed, with the lake put where the board has it. It is not placed by hand.
- A mountain that must be smaller to find room is still no lower than one with fewer levels.
- Tried in Python with Swift's own dice before writing it: five mountains found room on all twenty routes for a first ever run. Five skills
  with one level each also fit, but for one on the spiral.

**Cleaning.** Drop a fix worse than 30 m, one nearer than 10 m to the last kept, and one needing more than 12 m/s from it (25 for
`.cycling`), by the fixes' own times. If the three good fixes after the first agree with each other but not with it, the first goes.
Thin to 600
points, then two rounds of corner cutting. `metres` are scaled to `runMetres`, so the line ends where the run does whatever GPS adds up to.
**Page.** Road 16 units wide; margin 120. A growing route's page covers 0.5, 1, 2, 4, 8, 16, 32, 64 or 128 km, the smallest that holds the
route both ways, centred on it when made and kept until the road reaches the margin. A finished or followed route fits exactly.
Road within 24 units, or 16 m of ground if that is more, of earlier road for 80 units or more is the same road.
**Scenery.** Slice 0's order and clearances: road, level mountains, water, large mountains, trees, rocks, low ground; a mountain clears the
road by 16 units; a tree's foot by 20, and it may hide at most 48 units of road; water meets the road only under a bridge of 90 units or
less, or is not placed. Candidates stand on a seeded grid fixed to the ground, its spacing a fixed share of the page step above, so the
finish shows much of the land that was run through. `previous` on the same page may lose pieces and gains none but a bridge. A level
mountain once laid stays where it is, whatever its `atMetres` says later. The seed is the first eight bytes of the workout's ID, never
`hashValue`, which changes at each launch.

- [ ] **Failing tests** (`MapCourseTests`, `InkedMapLayoutTests`):
  - `cleaningDropsNoise` and its neighbours: a 1,000 m line with 60 fixes within 4 m of its middle stays within 20 m of 1,000. A first fix 400 m off goes. A
    900 m tunnel is one straight piece. A bicycle at 18 m/s keeps its fixes; a run at 18 m/s does not.
  - `theRoadIsNeverCovered`: for slice 0's twenty routes, a seed each and 25 levels, all its rules hold, no square of 200 units is empty, and
    the mark never jumps.
  - `secondPassReusesTheRoad`: 2,000 m out and back: `pass == 1` pieces measure 1,000 m within 5 per cent, and 1,000 to 2,000 has
    `pass == 2`.
  - `aNoisyTrackIsOneRoad`: 12 laps of 400 m with up to 8 m of noise: `pass == 1` pieces measure under 600 m.
  - `growingOnlyRemoves`: a 5 km route in 25 parts; on one page every new scenery list is a subset of the last, no foot moved.
  - `sameSeedSameLand`: two calls are equal; another seed differs.
  - `levelsStandBesideTheirDistance`: painted road of 6,000 m, levels at 2,500 and 5,000 stand within 180 units of those points,
    clear of the
    road, on the page, names not overlapping. With `isWhole == false` there are none.
  - In `LevelMountainTests`, `oneMountainASkill`: 25 levels in five skills make five mountains, 3 levels of Calves make one, and none make none. More levels is never
    lower. `aSmallRockIsNotHiddenByItsName`. A skill with no room is left out, and the one with most levels never is.
  - `aMovedLevelKeepsItsMountain`: the same level at 2,500 then 2,900 with `previous` given: same foot.
  - `waterCourseStaysOnWater`: every point lies inside the lake's outline. No test of the clock: this Mac is shared. Time it on the phone.
- [ ] Run `./tools/scripts/test.sh --scratch-path <task folder> --filter 'MapCourseTests|InkedMapLayoutTests|LevelMountainTests'`. Expect `cannot find 'MapCourse' in
      scope`. A filter that matches nothing also passes, so read the count.
- [ ] Implement. The painted road and the water course are closed loops from the flag. Commit.

### Task 3: Progress, and following a known route
**Consumes:** Task 2. **Produces:**
```swift
public struct MapProgress: Equatable, Sendable { public let marker: Double, inked: ClosedRange<Double>, lap: Int }
extension MapCourse { public func progress(metres: Double) -> MapProgress }
public struct RouteFollower: Sendable {
    public enum State: Equatable, Sendable { case deciding, following(metresAlong: Double), newRoute }
    public init(known: MapCourse); public mutating func take(_ fix: RouteFix) -> State }
public enum MapLap { public static func metres(activity: ActivityType, planned: Double?) -> Double }
```
A planned distance is one lap that does not repeat. With none, a lap is 2,000 m rowing, 20,000 m cycling, 5,000 m for anything else, and it
repeats: the land dries, the ink starts again from the flag, and the levels of the new lap are laid. Following begins when the ghost has a
route that can be read here, the start is within 100 m of its start, and 200 m have been covered within 60 m of it in its direction;
until then it is
drawn as a new route. Its place is looked for only from 50 m behind to 200 m ahead of the last, so an out-and-back keeps to its own leg.
It ends for good after 30 s more than 100 m away; the page becomes a new route's and the level mountains go.

- [ ] **Failing tests:** `progressPastTheEnd`: 5,000 planned, 5,300 m gives marker 5,000, all inked, lap 1; none planned: 5,000 is
  still lap 1
      and all inked, 5,300 gives marker 300, lap 2. `followsAfterTwoHundredMetres`. `reverseIsANewRoute`.
      `aWrongTurnForTwentySecondsStillFollows`. `leavingIsForGood`. `farStartIsANewRoute` (150 m away). `outAndBackKeepsToItsLeg`.
- [ ] Run with `--filter 'MapProgressTests|RouteFollowerTests'`, see them fail to build, implement, run, commit. Merge 16a, release its
      node as `dark`.

### Task 4: The painter
**Built on 28 December 2026** as `app/sources/iOS/Train/InkedMapPainter.swift`. **Produces:**
```swift
struct InkedMapPictures { let land: CGImage, ink: CGImage?, over: CGImage, layout: InkedMapLayout }
actor InkedMapPainter { static let shared; func pictures(for layout: InkedMapLayout, size: CGSize, scale: CGFloat) throws -> InkedMapPictures }
enum InkedMapArt { static func name(of drawing: MapDrawing), name(of peak: StandingPeak, isReached: Bool), picture(_ name:) }
```
`land` holds parchment, water, road, bridge decks and rock, with the level mountains brown; `ink` is the whole way in brushed red, which the
screen shows as far as somebody has got; `over` holds trees and near rails on clear ground. The red mountains are pictures of their own, laid
on the brown ones as they are reached. One page is kept, plus the one it replaces during a 0.4 s fade. The longest side is capped at 2,400
pixels. Rows are drawn furthest first.

**Decided while building:**
- The pieces are turned into ink once, by `tools/art/inked_map_art.py`, into `app/sources/iOS/InkedMapAssets.xcassets` (3 MB). The app only lays
  them down and draws lines, so a page is quick to make and looks the same on every device.
- The road of a new route is not in `land`: it is only where somebody has run, so the screen draws it as it grows. A new picture is made only
  when a piece of land has gone.
- On the lake the course ahead is a row of brown dots and the part rowed is red dashes, as `RowMap` has them.
- Every stroke was tried in Python first, against the approved sheet and the board `RunMap`: red brushed with paper showing through, and
  trees that keep a trace of green.

- [ ] **Failing tests:** `inkPassesBehindTrees` (a pixel under a tree's middle is opaque in `over`, and the road beside it clear);
  `railsAreOver`;
      `aPageIsMadeOnce` (two asks, one drawing); `everyPieceExists` (each kind and variant has art at twice its size).
- [ ] Make the simulators `sh-train-map-painter iPhone` (iPhone 17 Pro) and `sh-train-map-painter iPad` (iPad Pro 11-inch (M5)): each branch
      names its simulators and its build folder after its own node, or teardown cannot find them. Run, on one line, `xcodebuild test
      -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=sh-train-map-painter iPhone' -derivedDataPath
      "$HOME/Library/Caches/ironroad-sh-train-map-painter" -only-testing:IronroadTests/InkedMapPainterTests`. See it fail, implement, run.
- [ ] Paint slice 0's twenty routes (`TEST_RUNNER_INKED_MAP_SHEET=<folder>` with the painter's tests) and hold them against `map-proof/sheet.png`; one picture against board 02 at full size.
      `python3 tools/art/validate_art.py` prints "all rows pass". Draw the undrawn states of the table with it, put them on the
      canvas and add
      each with its source, picture and what must be there to `contract.json` under slice 16. Commit, merge 16b, release its node as `dark`.

### Task 5: The map on iPhone and at the finish
**Written on 28 December 2026** under these names, which replace the ones first written here. **Consumes:** Tasks 2 to 4, `RaceState`, `RouteFile`.
```swift
protocol SavedRouteReading { func route(of run: RunHistoryItem, from origin: RoutePlace) async -> [RouteFix]? }   // HealthRouteReader; nil: none, refused, locked
RunMap.update(_ body:, at:, routeFile:, ghostRun:, size:, scale:) async    // .page: pictures, course, levels, isOver; held by RunDesk, so it outlives the view
MapLevels.read(_ body:, from:, to:, at:)                                   // where each skill stands, and the mountains to make room for on this lap
MapMarks.dots(_ activity:, upTo:), .badge(width:, height:, beside:, reach:, in:, avoiding:)
RunDesk.followMap(still:, size:, scale:), RunMap.show(_ body:, at:, width:, isStill:)     // every other second, while FollowsMap says it is seen
InkedMapView(page:, activity:, runners:, sizes:, isOver:); LiveMap; TrainRunMap (iPhone); RunFinishPicture (the finish)
RunView { road, map, figures }                                             // RunDesk.view, remembered; `showsRoad` is now read from it
```
**Decided while building:**
- The way there is to the map is the desk in the environment. A page given none has only the road and the figures, which is how the wide iPad
  stands until Task 6.
- `HealthRouteReader` asks for no permission. Slice 6 asks only to *write* routes, on the iPhone and on the Watch; the note in Task 1 that it asks
  to read them was wrong. Apple lets an app read what it saved itself, and nothing else without the player's leave. A route that the Watch app
  recorded may count as another app's; then the map is a new route's. To read it, the iPhone would have to ask to read `HKSeriesType.workoutRoute()`:
  Apple's own Health sheet, once more, with one switch for workout routes, over the sentence in `project.yml`. Ollie decides that.
- Medals that run along are coins at their own places, and step off the road where they would cover you or each other: straight up in front of you,
  straight down behind, by the strip's own rule (`MarkerStack`) at the sizes of `MedalMap`. On a road that runs down the page a step up can end
  behind you or on another coin, which the board would do; the app goes one step further. A ghost that holds a medal is its coin, with no dot.
- Held, the strip stays, as on `RunNear`. With medals to switch as well the map slides up by 76, as on `MedalMap`, and nothing scrolls.
- The map is brought up to the run every 2 s, less often if that takes long, and nothing is drawn while nobody moves. Whoever moves goes there in
  a step for each point of the screen, eight at most: one or two at a run's own pace. Nothing runs while the app is not in front of the player
  (the iPhone locked, another app) or while the road or the figures alone are shown.

- The switch gains its middle part, `train.view.map`, on every screen that has a live distance. A remembered "map" without one opens
  the road, on
  iPhone and iPad alike, and keeps the memory. On the board `RunMap` the map is 318 high like the road; under it the chart is about 104 high
  with no caption.
- `HealthRouteReader` reads a `health-<uuid>` record's route and measures it from the live run's origin, so that both lie on the
  same ground;
  with no origin, from its own first point. Any other record ID, and any refusal, is nil. If Task 1 found that slice 6's question is
  not enough,
  it is asked again when the map is first opened or a ghost with a Health ID is first raced, never at launch. `project.yml`'s Health share
  sentence gains: "It reads the routes of your runs to draw them. They stay on your devices."
- Ink is a stroke 10 units wide in a road of 16: red at 78 per cent, deeper on a second pass; on water it fills the dashes. It moves
  with each
  new distance and eases over 1 s. On a growing route the view also draws the road under the ink, since the land is from before.
  White-centred
  dots mark kilometres on a run, 1,000 m on a row, 5 km on a ride; above 12, every second or fifth one.
- You are a gold square 18 points across. The ghost is a pale round mark 14 points across, `#CFE0EE` with a 2-point `#33414E` rim,
  beneath your square, at
  its own metres on this road by the same `progress`. On a new route a ghost in front has no place to stand, so only
  the badge shows it. The badge flips side and stays 8 points inside the page.
- A level passed, by `LevelStones` and never by the marker's place: its red rock and flag are drawn over the brown one. No fireworks here.
  Paused: the land stays light, the time's label says Paused and the ghost's controls stand below, as sheet 02b shows.
- A new route starts with the marker mid-page on low ground. The land is drawn again only for a new page or when the road takes a piece
  away, at most once in 5 s, off the main thread.
- Finish: the map when there is a real route of at least 200 m, with a flag at its start and an open ring at its end if that is over
  60 m from
  the start. A run that was following a known route keeps that page: the part covered is red and the rest stays pale
  (`RunDoneWalk`). Everything
  else, machines included, keeps the picture of the place. A run still in hand uses its own fixes; Health is asked only after a
  relaunch, for 2 s
  at most, and Save never waits for it.
- [ ] **Failing tests:** `InkedMapViewTests`: `missingRouteShowsThePlace` (nil, and a reader that never answers),
  `aMachineFinishShowsThePlace`,
      `aShortWalkOnAKnownRouteLeavesTheRestPale`, `rememberedMapWithoutDistance` (the road, 402 and 1194 wide),
      `badgeStaysOnThePage` (375 and
      402 wide, a 40-letter name, all four corners), `twoRoutesShareOneGround` (a known route starting 80 m east of today's lies 80 m east).
      `LocationScanTests` names `HealthRouteReader.swift`. Screen test `IronroadTrainMapTests/testMapSoaksInAndFinishes` on the
      practice server
      with a scripted route: start, choose the map, reach a level, pause, resume, finish, save; again with the app closed half way:
      the same land
      on return.
- [ ] See them fail (Task 4's command with this node's names, `sh-train-map iPhone` and `ironroad-sh-train-map`, and
      `-only-testing:IronroadTests/InkedMapViewTests`, then `IronroadUITests/IronroadTrainMapTests`), implement, run,
      update the privacy policy and audit (routes are read on the device and never sent), commit.

### Task 6: The iPad's corner square, swap and other widths
**Written on 28 December 2026.** `InkedMapCorner(run:, desk:, map:)` is the square, and `PadTrainMap` the map with its column. `PadTrainRow` has them both,
because it is the page of everything measured on a wide iPad.

**Decided while building:**
- Wide is 1,100 points, not 900: that is where `PadTrainRow` begins, and any narrower there is no room for the ghost's buttons on the road.
  A narrower window has the iPhone's order and no square.
- In a window lower than 720 the road is too low for the square. The switch is then alone at the top, and the map is reached by it.
- The square and the full map share one picture, made for the full map, so that a swap draws nothing new.
- The square shows the road at 15 pictures a second and with no words. A ghost out of sight to the right has its tab at the side of the square.
- Held on the map, the ghost's buttons go to the upper part of it while you stand where they would cover you.
- `WorldMapCamera` is not used: holding a page at its edges is one line.
- Where the column is too low the zone bars are lower, as on an iPad mini, and then left out.
- The iPad measures no distance by itself, so today this is for a row on a machine, and for a ride and a treadmill once those can be joined.

- Only while a machine gives a live distance. At 900 points wide or more, road view: map square 206 points a side, top right, looking at
  a page drawn 540 points wide, centred on the marker and held at the edges. The switch sits beneath, each part 66 by 48. Pressing
  the square swaps:
  map full size with XP and the next level beneath it, and a side column 247 wide holding the road in the same square, the switch,
  distance, time, pace (or the kit's own figures), Pause and FINISH. While there is a reading, the heart and its number
  stand between distance and time and the five zone bars above Pause, as `PadRunMap` draws them; with none, no gap is left.
  Paused on the full map (`PadRunGhost`): the ghost's controls lie in one panel 520 wide across its lower part, clear of your square
  and badge.
- The numbers view has no square; the switch sits at the top right. Below 900 wide: the iPhone's order, no square. Width decides,
  never the device.
- [x] One journey, `IronroadTrainMapTests/testTheSquareSwapsTheRoadAndTheMap`, on an iPad: there and back by the square, which keeps its place;
      held on the map with a quicker ghost; no square over the figures. The other cases of this list are seen on the boards and are not tests.
      Not run yet.

### Task 7: Review and release
**Left to the lead.** When the map draws, and when it does not, is written (Task 5). Nothing below has been run.

- [ ] A scripted run of 60 minutes with the map open, under Instruments: no growth in memory after the first page, under 5 per cent
  of one core
      between redraws, no more than one land drawing every 5 s.
- [ ] Do the steps in "The contract for this slice", on iPhone and iPad.
- [ ] One review of the branch, the programme's short check, merge, release by the runbook, release `sh-train-map`,
      `shipped.py`, teardown.

## Server, storage and release notes
- No migration, route or server switch; pinned counts stay. The app alone: `make update`. The map shows wherever `parts[.run]` or
  `parts[.machines]` is on. `RunBody` gains an optional `view`; `showsRoad` is still read from older envelopes.
- `releases.json`: "See your runs, rows and rides on a drawn map that inks in as you go." With the fallback the same line is true.

## Hands-on list
In slice 17's table: a real outdoor route drawn while running, then followed on a second run; a route from the Watch; the map in
sunlight at arm's
length; an hour's battery with the map open; the corner square pressed while running on a treadmill.

## Left for later
The map on a finished workout's page in the Log. A route picked from a list and followed without a ghost. Final painted pieces in place of
cleaned concept art. A map on the Watch. Fireworks on the map.
