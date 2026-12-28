# Train 03: Rest and holds

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rest happens on the road before dawn, with what the next set needs beside you, and a timed hold has a ring that logs
itself.

**After it, a player can** watch the light rise while they rest, see what to add to the bar, read their own note or a checked
fact, be taken to the next set, and hold a plank with their hands on the floor. On iPhone and iPad.

**Architecture:** Every rule is a pure value in `IronroadCore`, worked out from slice 1's stored rest times: what shows now, how
light it is, which kit lies on the road, which plates to change, and which line to read. One view draws the road at any size,
from a tall or a wide painting. A hold is a stored start time and a target in slice 1's draft, so it survives a lock, a call or
a closed app. Facts are rows in the existing content file, compiled into the app by the existing check.

**Spec and programme:** [design](../specs/2026-12-27-train-in-ironroad-design.md) "Rest between sets", "Timed holds and
stretches", "iPad"; [programme](2026-12-27-train-0-programme.md) slice 3; boards `01b-rest.png`,
`05b-ipad-rest-is-the-sunrise.png` and the last frame of `02-run-and-timed-hold.png` in `design/concepts/train/`.

**Roadmap nodes,** one for each pull request, because `claim.py` will not claim a node again once it is merged:
`sh-train-rest-road` (new; area `shell`, M), `sh-train-holds` (new; `shell`, S) and `sh-train-rest-facts` (new; `shell`, S). The
first depends on slice 1's `sh-train-log-iphone`, the others on the first. `releaseExemption` as on the other Train nodes.

**Pull requests:** 3a the road (Tasks 1 to 6). 3b the ring (Tasks 7 and 8). 3c the facts (Tasks 9 and 10). **Two releases:** the
road when 3a is in, with notes alone; then the ring, with whatever facts are checked by then. Task 11 is done for each.

## Constraints

- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and
  timings from `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict.
- **What the contract already settles.** On `Stretch` the guided list ("4 of 8", the sides, "Then", Skip) and the level card are
  later work. On the iPad's rest the exercise's name has its own line. Heart rate is listed under slice 12. Nothing else differs:
  where this plan and a board disagree, the board wins.
- **Rest never covers a choice.** The road opens by itself 2 seconds after a set, once for each rest. Never over an open panel,
  never over a record pop-up (slice 4), never after the last set, and never when the player left the table showing.
- **Ready** shows for 2 seconds when the clock ends. On iPad, where the road covers the sets, the set then opens by itself; a
  tap goes there sooner. On iPhone the set is already on the page, so the road stays, in daylight, saying Ready, until the set
  is logged.
- Clocks come from stored times, never from a counter. The end of rest makes no sound; the locked-phone alert is slice 1's. A
  finished hold has the app's small celebration, which sounds only with the Sound switch on.
- One bar: **20 kg**. Plates **20, 10, 5, 2.5 and 1.25 kg**, the five that are drawn. There is no picture of a 25 or a 15.
- A trap bar, an EZ bar and a Smith machine have bars of other or unknown weights, so they get a clear road and no plate
  sentence.
- One line for each rest, never the same one twice in a workout, and nothing when nothing fits. It slides in 8 seconds after rest
  starts, over 0.9 seconds, stays still, and is gone 22 seconds before the end. None in a rest under 45 seconds.
- Heart rate is absent until slice 12, which brings it to iPhone and iPad alike.
- A ring is for a hold inside a lifting workout. No stretch list, no left and right sides, no Flexibility, no Stretch tile.
- **A run, row or ride inside the workout** keeps slice 1's distance card, as `RestSprint` draws it: the distance and START NOW. On the
  road START NOW calls slice 1's `startClock(at:)`, which ends the rest, so the road closes and the table shows the clock running, with
  DONE. The rest after it opens the road as usual. On iPad the road holds no set: a tap goes to the sets, where START NOW is.
- No sentence contains an exercise's name.

**Names.** Slice 1 was planned but not built when this was written. `LiveWorkout` with its `Block`, `SetRow`, `Rest`,
`RowReference` and `current`, `LiveWorkoutStore`, `LiveWorkoutScorer`, `TrainExerciseFigures`, `RestClockBar`, `LiveSetTable`,
`LiveWorkoutHost`, `TrainPlace`, `WorkoutFill` and `WorkoutLogCopy` are its plan's names. If the code uses another, use the
code's.

## Pictures to draw first

Drawn on the canvas first so that they join the contract, and sent to Ollie as they are made. The work goes on; a change Ollie
asks for is made when it comes. Only Tasks 5 and 8 need the drawings.

Rest, iPhone (402 by 874): (1) the same rest with no line on the strip; (2) the next set a hold; (3) an
exercise with no picture and a name of two lines; (4) a first set, "20 + 10 + 1.25 each side"; (5) the table with the clock
along the foot at "Ready"; (6) 375 by 667.

Rest, iPad: (7) Ready, wide; (8) tall, 834 by 1194; (9) one column, 507 wide; (10) the sets with the clock along the foot.

The ring, both devices: (11) before it starts, with last time's figure; (12) getting into place; (13) holding, with the mark;
(14) after Hold longer; (15) a first-time hold with no XP figure; (16) an exercise with no picture.

**Moving pieces, all approved concept art in `design/concepts/train/art/`,** cleaned to the checklist and put in a new catalogue
`Apps/iOS/TrainAssets.xcassets`, drawn with no smoothing:

| Piece | Files | One frame | Where, in the painting's own pixels |
|---|---|---|---|
| Tall road, nine lights | `rest-phone0` to `rest-phone8` | 201 × 300 | whole |
| Wide road, nine lights | `rest-ipad0` to `rest-ipad8` | 398 × 278 | whole |
| Loaded bar | `rest-phone-bar`, `rest-ipad-bar` | 155 × 36, 167 × 39 | (34, 231), (126, 211) |
| Dumbbells | `rest-phone-db`, `rest-ipad-db` | 115 × 37, 126 × 40 | (53, 228), (145, 212) |
| Figure sitting | `rest-phone-sit`, `rest-ipad-sit` | 49 × 65, 50 × 86 | (145, 158), (300, 156) |
| Figure stretching | `rest-phone-stand`, `rest-ipad-stand` | 46 × 84, 62 × 113 | (94, 151), (262, 136) |

Each kit file is nine frames stacked top to bottom, one for each light, in the same order as the roads. The places were read off
boards 01b and 05b by matching the pieces against them, and agree to the pixel.

## Review focus

1. The weight panel is open when the road is due, and closes at 40 seconds. Task 2, `neverOverAPanel`.
2. The app is away when rest ends, and comes back a minute later. Task 2, `backAfterwards`.
3. +15 at Ready, or on the table's bar after rest has ended. Task 2, `moreRestAfterTheEnd`.
4. A weight the plates cannot make, or one lighter than the bar. Task 1, `whatTheBarCannotHold`.
5. The app is closed during a hold, past its target. Task 7, `theTargetLogsItselfWhileClosed`.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **iPhone screens this slice builds:** `RestCable`, `RestDumb`, `RestRoadEnd`, `RestRoadMid`, `RestRoadStart`, `RestSprint`,
  `Stretch`.
- **iPad screens this slice builds:** `PadRestEnd`, `PadRestMid`, `PadRestStart`.
- **Lines that fall due now on screens already built:** `Hit` (clock-opens-road); `PadSetsDumbbell` (clock-goes-to-road).
- [ ] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 3. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files

New, no screen (`Sources/IronroadCore/Train/`, tests in `Tests/IronroadCoreTests/`): `LiftKit.swift` (what an exercise is loaded
with), `PlateRule.swift` (what goes on the bar, and what changes), `RestRoad.swift` (what shows, and how light),
`RestLine.swift`, `RestFact.swift`, `HoldClock.swift`.

New, in the apps: `Apps/iOS/TrainAssets.xcassets`; in `Apps/iOS/Train/`: `RestRoadScreen.swift`, `RestRoadScene.swift`,
`RestSetPanel.swift`, `HoldRing.swift`, `RestRoadProof.swift` (debug only); `Apps/iOS/Pad/PadTrainRest.swift`;
`AppsTests/iOS/RestRoadScreenTests.swift`, `HoldRingTests.swift`; `Tests/iOSUITests/IronroadTrainRestTests.swift`.

Changed:
- `LiveWorkout.swift` (four optional fields, `moveRest`), `LiveWorkoutStore.swift`, `LiveWorkoutHost.swift`, `TrainPlace.swift`,
  `LiveWorkoutScreen.swift`, `RestClockBar.swift`, `TypedEntryPanel.swift`, `PadTrainWorkout.swift`, `WorkoutLogCopy.swift`
- `Sources/IronroadContent/ContentFile.swift`, `ContentChanges.swift`; `Sources/IronroadCore/Content/ContentDocument.swift`,
  `ContentChecker.swift`; `content/ironroad-content.sqlite` and the generated `BuiltInContent.swift`;
  `docs/operations/content.md`, `HANDOVER.md` (the paragraph at line 2289 that gives the file's version)
- `tools/qa/check_train.py` and its test, with `qa/practice/short-rests.json` (new)
- `Apps/Shared/releases.json`, `docs/art/decision-log.md`, `design/concepts/train/README.md`, the generated Xcode project

## Tasks

`PKG`, `APP`, `UI` and `$S` are slice 1's commands, with `N` set to this node's ID. A filter that matches nothing exits 0, so
read the count each time.

### Task 1: What is on the bar

**Files:** `LiftKit.swift`, `PlateRule.swift`, `LiftKitTests.swift`, `PlateRuleTests.swift`. **Consumes:**
`TrainExerciseFigures.mark`, which slice 1 fills from `CanonicalLiftMovements`, and its `entryKind`. **Produces:**

```swift
public enum LiftKit: String, Codable, Sendable {
    case barbell, dumbbells, clear, stretching
    public static func of(templateID: String, title: String, mark: String?, entryKind: LiftEntryKind) -> LiftKit
    public static func isOneDumbbell(templateID: String) -> Bool
}
public enum PlateRule {
    public static let barKilograms = 20.0
    public static let plates = [20, 10, 5, 2.5, 1.25]
    public struct Load: Equatable, Sendable {
        public let eachSide: [Double]      // heaviest first, as many of each as it takes
        public let leftOver: Double        // of the whole weight; 0 when the plates make it exactly
        public let isLighterThanBar: Bool
    }
    public static func load(_ total: Double, bar: Double = barKilograms) -> Load
    public enum Advice: Equatable, Sendable {
        case eachSide([Double]), add(Double), takeOff(Double), justTheBar, inEachHand(Double)
    }
    /// Beside the weight on the rest road. `previous` is the last set logged for this block, nil before its first.
    public static func advice(kit: LiftKit, oneDumbbell: Bool, weight: Double?, previous: Double?) -> Advice?
}
```

- **Kit.** `.distance` stretches. Otherwise mark `BB` is a barbell and `DB` a pair of dumbbells. With no mark at all, the word
  "barbell" or "dumbbell" in the title decides, in any case, so a custom exercise works. Everything else is clear.
- **One end only.** Six `BB` entries load one end of the bar, so they are clear: template IDs `923874CA`, `D7D7FCCE`,
  `983274DD`, `C732C341`, `1837BA23`, `08A2974E`. They stand as IDs in one private set with that reason.
- **One dumbbell.** "In each hand" is false for `724CDE60`, `F1E57334`, `F3717B0E`, `3D0C7C75`, `67280085`, `026FD047`,
  `8347DFD1`, `7593855D`, `05293BCA`, `F6948F17`, `DA5430FC`, `D1CD146F`, `72297E8C` and `5DA40761`, and, after reading all 67 `DB`
  rows and their pictures, for `3765684D`, `6127A3AD`, `FAB6EB2F` and `937292AB`, which are done with one at least as often. They
  still show the pair, as the design says, and have no sentence.
- **For the screens:** `LiveWorkout.nextKit` and `nextAdvice` put both together for the next set; `WorkoutLogCopy.advice(_:)` words it.
- **Sums** in whole hundredths of a kilogram, never in `Double`: `perSide = (total - bar) / 2`, then from the heaviest plate
  down.
- **Advice** for a barbell: nothing when either weight leaves something over or is lighter than the bar; before the block's
  first set, the plates, or `.justTheBar`; after that the difference on each side, and nothing when it has not changed.

- [ ] Failing `LiftKitTests`: `5046D0A9` with mark `BB` and a title that does not say so is `.barbell`; each of the six is
  `.clear`; no mark and "My BARBELL thing" is `.barbell`; marks `EZ`, `TB`, `SM`, `MC`, `CB`, `KB` and nil with a plain title
  are `.clear`; `.distance` is `.stretching` whatever the mark; a hold with no mark is `.clear`. `theTable`: over
  `CanonicalLiftMovements`, each read as `.weighted`, 66 entries are `.barbell` and 67 `.dumbbells`.
- [ ] Failing `PlateRuleTests`:
  - `loads`: 82.5 is `[20, 10, 1.25]`; 20 is `[]`; 142.5 is `[20, 20, 20, 1.25]`; each has `leftOver` 0.
  - `whatTheBarCannotHold`: 80.5 is `[20, 10]` with 0.5 left; 81 with 1 left; 15 is lighter than the bar; none of the three
    gives advice.
  - `advice`: 82.5 after 80 is `.add(1.25)`; 60 after 80 is `.takeOff(10)`; 80 after 80 is nil; 82.5 first is
    `.eachSide([20, 10, 1.25])`; 20 first is `.justTheBar`; dumbbells at 28 are `.inEachHand(28)` and one dumbbell is nil; a
    clear road and a missing weight are nil.
- [ ] `PKG LiftKitTests` and `PKG PlateRuleTests` fail to compile. Implement, run, commit.

### Task 2: What shows, and how light it is

**Files:** `RestRoad.swift`, `LiveWorkout.swift`, `RestRoadTests.swift`, `LiveWorkoutTests.swift`. **Produces:**

```swift
public enum RestFace: String, Codable, Sendable { case road, table }
public enum RestRoad {
    public static let secondsBeforeOpening = 2.0, secondsReady = 2.0
    public static let lineAfter = 8.0, lineGoneBefore = 22.0, shortestRestWithLine = 45.0
    public enum Phase: Equatable, Sendable { case starting, resting(secondsLeft: Int), ready, over }
    public static func phase(startedAt: Date, endsAt: Date, now: Date) -> Phase
    public static func light(startedAt: Date, endsAt: Date, now: Date) -> Double     // 0 night, 1 day
    public static func showsLine(startedAt: Date, endsAt: Date, now: Date) -> Bool
    // each also as (_ rest: LiveWorkout.Rest, now: Date). Slices 8, 11 and 12 have only the two dates
    public static func blend(_ light: Double) -> (lower: Int, upper: Int, mix: Double)   // of the nine paintings, 0...8
    public struct Moment: Equatable, Sendable {
        public var phase: Phase; public var face: RestFace; public var isShown: Bool; public var hasOpened: Bool   // for this rest
        public var isBlocked: Bool            // a panel is open, or slice 4's pop-up is up
        public var carriesTheSet: Bool        // the road's own page has the next set on it: one column yes, two columns no
    }
    public static func showsRoad(_ moment: Moment) -> Bool
    public static func faceAfterLeaving(_ moment: Moment) -> RestFace     // .table while resting, else moment.face
}
// `Moment` has a public init, its members in that order. LiveWorkout, all optional so that a draft from slice 1 still reads
public var restFace: RestFace?                // nil means .road
public var restLine: RestLine?; public var linesShown: [String]?       // Task 3
public var hold: HoldClock?                                            // Task 7, which adds it
```

- `phase`: `.ready` from `endsAt` for 2 seconds, then `.over`. Before that, `.starting` for 2 seconds from `startedAt`, then
  `.resting`, its seconds rounded up.
- `light` is `(now - startedAt) / (endsAt - startedAt)`, held between 0 and 1, and 1 when `endsAt` is not after `startedAt`.
  After +15 it steps back a little, which is true.
- `showsLine` is false for a rest whose whole length is under 45 seconds, else true from `startedAt + 8` until `endsAt - 22`.
- With no rest there is no road: START NOW and Undo shut it.
- `showsRoad`, when it is up: true, except `.over` where the page does not carry the set. When it is not up: true only while
  `.resting`, with `face == .road`, not opened before in this rest, and not blocked.
- A tap on the clock along the foot opens the road and sets the face to `.road`; on a page of two columns only until Ready ends,
  since the road there has no set on it. The chevron, and in two columns a tap anywhere on the road, sets the face to `.table`
  while the clock is still running. At Ready the same tap only goes to the set sooner, and when the set opens by itself nobody
  tapped: neither is a choice, so the face stays and the next rest opens as usual.
- `moveRest(by:now:)`: +15 counts from `max(endsAt, now)`, so at Ready, or after, it gives 15 seconds from now. A −15 that would
  pass now sets `endsAt = now`, so Ready shows as at any other end; after the end it changes nothing. If slice 1 cleared the rest
  there, change it and its own "−15 twice" test.
- `carriesTheSet` is the road's own page, not the workout's: `TrainPageLayout.make(size:)` of the whole window it fills. A window
  744 wide lifts in one column beside the rail, but its road has two.

- [ ] Failing `RestRoadTests`, rest from 18:00:00 to 18:02:30:
  - `phases`: 18:00:01 `.starting`; 18:00:02 `.resting(secondsLeft: 148)`; 18:01:15.5 `.resting(secondsLeft: 75)`; 18:02:30 and
    18:02:31.9 `.ready`; 18:02:32 `.over`. A rest of 1 second goes `.starting`, `.ready`, `.over`.
  - `lights`: 0 at 18:00:00, 0.5 at 18:01:15, 1 at 18:02:30 and after, and 1 for a rest that ended as it began. `blend(0.5)` is
    4, 5, 0; `blend(0.3)` is 2, 3 and 0.4 to 1e-9; `blend(1)` is 8, 8, 0.
  - `lines`: false at 18:00:07.9, true at 18:00:08 and 18:02:07.9, false at 18:02:08; a rest of 44 seconds never, one of 45 at 8 s.
  - `neverOverAPanel`: resting and blocked is false; unblocked at 40 seconds is true; a panel opened while the road is up leaves
    it.
  - `onceForEachRest`: `hasOpened` and not shown is false. `theChoiceStands`: `face == .table` is false.
  - `leavingAtReadyIsNoChoice`: `faceAfterLeaving` is `.table` while `.resting`, and still `.road` at `.ready`.
  - `backAfterwards`: `.ready` or `.over`, not shown, is false, with either page.
  - `theSetOpensByItself`: shown and `.ready` is true on both pages; shown and `.over` is false in two columns and true in one.
- [ ] Failing `LiveWorkoutTests`: `moreRestAfterTheEnd`: `moveRest(by: 15, now: 18:02:31)` ends at 18:02:46; at 18:02:00 it ends
  at 18:02:45. `lessRest`: `moveRest(by: -15, now: 18:02:20)` ends at 18:02:20 and its phase is `.ready`; at 18:00:30 it ends at
  18:02:15; at 18:02:31 it stays 18:02:30. A slice 1 draft without the new fields still reads (`LiveWorkoutDraftTests.oldDraft`). Logging the last
  set leaves `rest == nil` (slice 1's `restLength`).
- [ ] `PKG RestRoadTests` fails to compile. Implement, run both, commit.

### Task 3: The line on the strip

**Files:** `RestLine.swift`, `RestFact.swift`, `LiveWorkoutStore.swift`, `RestLineTests.swift`, `LiveWorkoutStoreTests.swift`.
**Produces:**

```swift
public struct RestFact: Codable, Equatable, Sendable { public let id: String; public let muscle: Skill?; public let text: String }
public enum RestFacts { public static let builtIn: [RestFact] }         // empty until Task 9
public struct RestLine: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case note, history, fact }   // history is slice 4's
    public let id: String; public let kind: Kind; public let text: String
    public static func choose(note: String?, history: [RestLine] = [], muscles: [Skill], facts: [RestFact],
                              shown: Set<String>, day: Int) -> RestLine?
}
```

- The first that fits and has not been shown: the player's note; a history line; a fact for a main muscle; a fact for any
  muscle.
- The note is `Block.notes` of the **next** set's exercise, with line breaks and runs of spaces turned into one space. Its ID is
  `note:` and its text, so the same words on two exercises show once. Nothing left after trimming is no note.
- `muscles` are the next exercise's skills with its largest share, in `Skill` order. A distance row has none, so it gets a fact
  for any muscle.
- Facts for one muscle stand in the file's order, starting `day % count` along, where `day` is the workout's start in whole days
  since 1970 in the player's time zone. Otherwise three facts would greet every session in the same order.
- `LiveWorkout.chooseRestLine(facts:timeZone:)` does it, and `LiveWorkoutStore.change` calls it whenever the rest is another one;
  the facts are its `Services.restFacts`. The store chooses as a rest of 45 seconds or more starts, and keeps the line in the draft, so a closed app shows the same one. Undo takes away the
  rest but not the memory of the line.
- Headings: "Your note" for a note, "Did you know?" for the others: `WorkoutLogCopy.heading(_:)`.

- [ ] Failing `RestLineTests`: a note comes before a fact; the same note is not chosen twice; "Elbows in.\n Slow." reads "Elbows
  in. Slow."; three triceps facts on day 1 give the second, then the third, then the first, then one for any muscle, then nil;
  muscles `[.chest, .triceps]` with every chest fact shown give a triceps one; `muscles: []` gives one for any muscle; nothing
  gives nil.
- [ ] Failing store test: rest begins, a second store opens the folder, and `restLine` is equal; the next rest's line has
  another ID.
- [ ] `PKG RestLineTests` fails to compile. Implement, run it and `APP LiveWorkoutStoreTests`, commit.

### Task 4: The pictures

- [ ] Clean the pieces in the table above, make `TrainAssets.xcassets`, draw the sixteen states, run
  `python3 tools/art/validate_art.py`, add rows to the README and the decision log as `proposed`, add each to
  `contract.json` under slice 3 and its name to `--ironroad-train-state`, and send them to Ollie. The work goes on.

### Task 5: The road

**Files:** `RestRoadScene.swift`, `RestRoadScreen.swift`, `RestSetPanel.swift`, `PadTrainRest.swift`, `RestRoadProof.swift`,
`LiveWorkoutHost.swift`, `LiveWorkoutScreen.swift`, `RestClockBar.swift`, `TrainPlace.swift`, `RestRoadScreenTests.swift`.
**Produces:**

```swift
struct RestRoadLayout: Equatable {
    enum Painting: Equatable { case tall, wide }
    let painting: Painting; let scale: CGFloat; let origin: CGPoint        // the painting's top left corner in the view
    static func make(size: CGSize) -> RestRoadLayout
    func frame(of piece: CGRect) -> CGRect
}
```

- **Fitting.** Wide when the scene is at least as wide as it is high, tall otherwise. It fills the view, stands on the foot and
  is cut at the top. The tall one is centred. The wide one is centred, but slides left until its right-hand figure is whole:
  `x = max((398 - v) / 2, min(398 - v, 356 - v))`, not below 0, where `v` is the view's width in painting pixels. No device is
  asked for.
- **Light.** The two nearest paintings and the same two frames of each piece, crossed by `mix`. Redrawn once a second.
- **One column** (board 01b): the scene, then the strip, then slice 1's framed panel for the next set, at the same height as on
  the table, so logging is one tap and the panel does not move. Its corner holds the advice: "Add 1.25 each side", "Take off 10
  each side", "20 + 10 + 1.25 each side", "Just the bar", "28 in each hand". Beneath, the XP so far, and "Last set" when it is.
  A hold shows slice 1's own entry there, and a distance its card with START NOW.
- **Two columns** (board 05b): the whole window, `WorkoutFill.window`, so the rail is covered and `tabKeys` are off. The clock
  very large, −15 and +15 large, then "82.5 kg × 8", the name on up to two lines, "Set 4 of 4" and the advice. The strip runs
  along the foot. A tap anywhere but the buttons goes to the sets.
- The strip is see-through and comes and goes by `RestRoad.showsLine`, on the board's curve (0.9 s, `0.2, 0.8, 0.2, 1`). Two lines at most, a long note ending in "…"; the note
  stands whole under the exercise on the table. With no line there is no strip.
- The clock is `m:ss`, and "Ready". The bar along the foot of the table now also says "Ready", then slice 1's "Rest over".
- Whether it opened for this rest is kept in `TrainPlace` by `rest.after`, not on disk. So a set logged from the road starts a new
  rest: the table shows for 2 seconds, with that row's flash, and the road opens again. A panel in `TrainPlace.panel` blocks it.
- `LiveWorkoutHost` stays one view with one place in the tree. Shrinking the workout during a rest shows slice 1's bar, and
  coming back shows whichever the rule says.

- [ ] Failing `RestRoadScreenTests`:
  - `fits`: 402 × 600 is tall, scale 2, origin (0, 0); 1194 × 834 is wide, scale 3, origin (0, 0); 834 × 1194 is tall; 834 × 834
    is wide, scale 3, origin x −234; 375 × 393 is tall with the bar and the figure wholly inside.
  - `everythingIsOnThePage`: each proof state at 375 × 667, 402 × 874, 507 × 834, 834 × 1194 and 1194 × 834: no text is cut but
    a note, no control is outside, and the longest captured title is read back whole. `recognizedLines(test:name:)` takes an
    `XCTestCase`, so this test has a class of its own in the same file, `RestRoadFitTests`.
  - `thePanelDoesNotMove`: at 402 × 874 the rep strip's frame is the same on the table and on the road.
  - `wordsFit`: "20 + 20 + 10 + 5 + 2.5 + 1.25 each side" takes two lines at most beside a weight button reading "137.5 kg".
- [ ] `APP RestRoadScreenTests` fails to compile. Implement, run `scripts/regenerate-project.sh`, register the fixed words in
  `WorkoutLogCopy`, run it with `APP RestRoadFitTests` and `PKG 'ScanTests|DisplayCopy'`. Compare the start, middle and end with
  the boards at full size, on both devices, and mend. Commit.

### Task 6: Rest, used

**Files:** `IronroadTrainRestTests.swift`, slice 0's `tools/qa/check_train.py` and its test, `qa/practice/short-rests.json` (new).

- [ ] Slice 0's eight practice routines rest for 60 seconds or more and have no short hold, and other tests pin them. So add
  `short-rests.json` in the same shape: one routine with a barbell lift, a dumbbell lift, a 10-second hold and a
  sprint of 100 m, exercises from the practice list, 20-second rests but 60 after the dumbbell lift, the last exercise not the hold. `check_train.py phone` gains `--routines <file>`, which it
  sends through `PUT /dev/hevy/routines` in place of the eight; one test in `test_check_train.py` that the named file is what is
  sent.
- [ ] `testTheRoadOpensAndTheSetIsOneTap`, on the practice server with that routine: log a set; the road is shut straight after
  the tap and open within 5 seconds (the exact 2 is `RestRoadTests`'); log the next set from the road on iPhone. Press the
  chevron; the next rest leaves the table showing; tap the clock; the road is back and the rest after opens by itself. Open the
  weight panel at once after a set: the road waits until it is closed.
- [ ] `testTheSetOpensByItself`, iPad: at the end "Ready" shows, then the sets, with no touch, and the next rest opens the road
  again. −15 until nothing is left brings Ready at once. (+15 at Ready is `moreRestAfterTheEnd`: two seconds are too few for a
  screen test to hit.)
- [ ] `testRestSurvivesAClosedApp`: in the 60-second rest, terminate while the line shows and launch: the right time left and the same
  line.
- [ ] `testStartNowEndsTheRest`, both devices: START NOW during the rest before the sprint (from the road on iPhone, from the sets on
  iPad): no rest clock, the time counts up; DONE logs it and the next rest opens the road.
- [ ] Turn the iPad and drag the window 1210, 834, 744, 600 in the middle of a rest. Do the steps in "The contract for this
  slice" for every screen but the ring's, on both devices. One review, then merge 3a.

### Task 7: The clock of a hold

**Files:** `HoldClock.swift`, `LiveWorkout.swift`, `LiveWorkoutStore.swift`, `HoldClockTests.swift`,
`LiveWorkoutStoreTests.swift`, slice 1's `RestAlertTests.swift`. **Consumes:** `LoggedSet` and `TrainExerciseFigures.lastSets`;
`RestAlerting.set(endsAt:title:body:)`. **Produces:**

```swift
public struct HoldClock: Codable, Equatable, Sendable {
    public static let secondsToGetReady = 5, longerBy = 15, usualSeconds = 30, longestSeconds = 3_600
    public let row: LiveWorkout.RowReference; public let startedAt: Date; public private(set) var targetSeconds: Int
    public init(row: LiveWorkout.RowReference, tappedAt: Date, targetSeconds: Int)     // startedAt is five seconds after the tap
    public enum Phase: Equatable, Sendable { case gettingReady(Int), holding(elapsed: Int, left: Int, fill: Double), done }
    public func phase(at now: Date) -> Phase
    public var endsAt: Date { get }
    public mutating func holdLonger(now: Date)                       // only before the end
    public static func target(_ row: LiveWorkout.SetRow, last: LoggedSet?) -> Int    // the routine's, else last time's, else 30
    public static func mark(last: Double?, targetSeconds: Int) -> Double?                 // 0...1 round the ring
}
// LiveWorkoutStore
func startHold(); func holdLonger(); func stopHold(); func settleHold()
```

- **At the target the hold logs itself**, with the target's seconds, and rest starts from that moment. Hands are on the floor:
  nobody can press a button in a plank. `settleHold()` runs each second while the ring shows, on `load()`, and when the app
  comes forward, and logs at `endsAt`, not at the time it looked.
- **Hold longer** adds 15 seconds, as often as wanted, up to an hour. **Stop** logs the whole seconds held so far; under one
  second, or while getting ready, it logs nothing and puts the ring back.
- Stop and Hold longer are written to the draft before the screen moves, like every other change. Undo, Remove set, a change of
  type, bringing another exercise forward, Finish and Discard end a running hold and log nothing.
- **Away during a hold.** Slice 1 sets its alert only for a rest already running, and this rest has not begun. So with a hold
  running as the app goes to the background, the alert is set for the hold's end plus the rest that follows it; none when it is
  the workout's last set, and it is cancelled on return like the other.
- `mark` is `last / target`, and nil without a last time or when last time was longer than the target. "Last time 1:00" is
  always written beneath, so nothing is hidden.
- The seconds can still be typed instead, as in slice 1.

- [ ] Failing `HoldClockTests`, tapped at 18:00:00 with target 45: `startedAt` 18:00:05; 18:00:02 is `.gettingReady(3)`;
  18:00:22 is `.holding(elapsed: 17, left: 28, fill: 17/45)`; 18:00:50 is `.done`; `holdLonger` at 18:00:40 gives 60 and
  `endsAt` 18:01:05, and at 18:00:50 changes nothing. `mark`: 40 of 45 is 8/9; 45 of 45 is 1; 60 of 45 is nil. `target`: the
  routine's 45, else last time's 50, else 30.
- [ ] Failing store tests: `theTargetLogsItselfWhileClosed`: start a hold, open a new store over the folder at 18:03:00: one row
  logged with 45 seconds at 18:00:50, and a 90-second rest that ended at 18:02:20. `stopEarly`: 18:00:22 logs 17. `aFalseStart`:
  18:00:03 logs nothing and `hold == nil`. `loggedOnce`: two `settleHold()` calls leave one row. `anUndoEndsTheHold`. In
  `RestAlertTests`, `aHoldLeftRunningStillAlerts`: the same hold, background at 18:00:22, sets one alert for 18:02:20; as the last
  set it sets none; coming back cancels it.
- [ ] `PKG HoldClockTests` fails to compile. Implement, run it with `APP LiveWorkoutStoreTests` and `APP RestAlertTests`, commit.

### Task 8: The ring

**Files:** `HoldRing.swift`, `TypedEntryPanel.swift`, `LiveWorkoutScreen.swift`, `PadTrainWorkout.swift`, `HoldRingTests.swift`,
`IronroadTrainRestTests.swift`.

- Before: the exercise's picture inside an empty ring, the target, "Last time 0:45", **Start**, and "Type it instead", which brings back slice 1's strip of seconds. The same
  panel stands on the rest road, so a hold after a rest is one tap too.
- Getting ready: "Get into place" and 5 to 1. Holding: the ring fills clockwise in green, a white mark for last time, the time
  **left** in the middle as the board draws it, the main skill's icon and "+80", then Stop and HOLD LONGER. On iPhone it fills
  the workout's page; on iPad the right-hand pane, with the exercises still beside it. No picture: the plain icon.
- XP so far: a copy of the workout with `.hold(seconds: elapsed)` logged, read by `LiveWorkoutScorer`, less today's total. It is
  asked at each whole second, and never falls. Where the scorer says `.waiting`, a first time for example, no figure shows.
- The ring closing plays `celebrate(.small)`, then slice 1's row flash and "+80".
- The board's level card is left out: the session road already shows the levels in reach. So are Skip, "4 of 8", the sides and
  "Then".

- [ ] Failing `HoldRingTests`: at 0, 17 and 45 seconds the drawn fill is 0, 17/45 and 1; XP over 1 to 45 seconds never falls,
  and at 45 equals what the row shows once logged; a first-time hold draws no figure; each state at 375 × 667, and in
  `TrainPageLayout.make(size:).work` for pages 640 and 1,043 wide, has every control inside. (640 is the whole page at which two
  columns begin, so the pane itself is about 400.)
- [ ] `testAHoldLogsItself`, with Task 6's routine: on both devices, start the 10-second hold, touch nothing: the row reads 0:10
  and rest is running. Then Hold longer once gives 0:25; Stop early; close the app in the middle and come back after the end.
  Start one with the seconds typed.
- [ ] `APP HoldRingTests` fails to compile. Implement, commit. Do the steps in "The contract for this slice" for the
  ring's screens, and its gate for the whole slice. One review, then merge 3b.

### Task 9: Facts in the content file

**Files:** `ContentFile.swift`, `ContentDocument.swift`, `ContentChecker.swift`, `ContentChanges.swift`, `RestFact.swift`,
`ContentFileTests.swift`, `ContentChangesTests.swift`, `BuiltInContentTests.swift`,
`Tests/IronroadCoreTests/RestFactCheckTests.swift` (new). **Produces:** file version **5**:

```sql
CREATE TABLE rest_fact (
  id          TEXT PRIMARY KEY,
  position    INTEGER NOT NULL,
  muscle      TEXT,                 -- a lifting skill, or blank for any
  text        TEXT NOT NULL,
  citation_id TEXT NOT NULL REFERENCES citation(id),
  evidence    TEXT NOT NULL         -- the page, table or sentence that says so, the figure, and the date it was read
)
```
```swift
public struct RestFactRow: Codable, Sendable, Equatable { id, position, muscle: String?, text, citationID, evidence }
// ContentDocument: public var restFacts: [RestFactRow], by decodeIfPresent. Not in publishKeys, so a live publish does not carry them
// ContentChecker: restFactProblems(in:), called from problems(in:)
```

- `create` makes the table and `upgrade` adds it to versions 1 to 4. `write` deletes and inserts it before `citation` goes.
  `RestFacts.builtIn` decodes `BuiltInContent.json` once, and START reads it off the main thread.
- The check refuses: an ID that is not lower-case words with hyphens, or is used twice; an empty text or evidence; a text over
  **70** characters, which is what two lines hold beside "Did you know?" at 402 points; a text that does not end in a full stop;
  a muscle that is not one of the eleven lifting skills; a citation that is not in `citation`; the same text twice; and wording
  the `workoutLog` tier refuses.
- `ContentChanges.report` adds "Rest facts changed. They reach players with the next app release; live diary publishing does not
  carry them."

- [ ] Failing tests: a row round-trips through `write` and `read`; `upgradesFromEveryOlderVersion`, whose arguments are
  `1..<ContentFile.fileVersion`, covers 4 (its `makeOldFile` starts from today's file and drops the later tables, so `rest_fact`
  joins that list, or adding the table fails as already there); `publishJSONHasOnlyPublishKeys` still has five keys; an old
  document decodes with `restFacts == []`; one test for each refusal; the report's line shows for a changed fact and not for a
  diary edit; `RestFacts.builtIn` equals the file's rows in order.
- [ ] `PKG ContentFileTests` fails to compile. Implement. Run `python3 tools/content/content.py check`, which upgrades the file
  and rewrites `BuiltInContent.swift`. Run all of `PKG IronroadContentTests` and `PKG RestFactCheckTests`. Update `content.md`
  and HANDOVER. Commit.

### Task 10: About forty facts, each read at its source

Two are checked already and go in with Task 9:

| ID | Muscle | Text | Source |
|---|---|---|---|
| `triceps-largest` | triceps | Your triceps are the biggest muscle in your upper arm. | Holzbaur 2007, J Biomech 40:742, table 2: 372 cm³ against 144 cm³ each for biceps and brachialis |
| `heart-rate-first-minute` | blank | Your heart rate falls fastest in the first minute of rest. | PMC10048507 as its citation; PMC5407206 named in `evidence` |

The aim is three for each of the eleven lifting skills and seven for any muscle: forty. Where to look first, **none of it
checked** [ASSUMPTION]:

| Muscles | Where to read | What may be there |
|---|---|---|
| shoulders, biceps, forearms, back, chest | the same Holzbaur paper's tables | shares of the arm's muscle volume |
| glutes, quads, hamstrings, calves | Handsfield 2014, J Biomech, 35 leg muscles measured by MRI | the largest single muscle; soleus against gastrocnemius; the largest of the four quads |
| any lifting skill | the 148 papers already in `citation` | what a reviewed exercise was measured to do |
| core, forearms, calves | open anatomy texts and reviews on PubMed Central | how many muscles, what each does, fibre types |
| any | reviews of rest length, sleep, fluids and getting stronger | what recovers in the first minutes; why early gains come before growth |

- For each: open the source itself, not a page that quotes it; find the sentence or figure; write `evidence` with where it is
  and the day it was read; add the `citation` row if new. If the source cannot be read, or says less than the sentence does, the
  fact is not used.
- Plain words, UK English, "your", and no advice: a fact never says to lift more, rest longer or eat something.
- A second person or session reads every row against its source before it merges, and strikes out what does not hold.

- [ ] Add the rows in batches, each with `python3 tools/content/content.py check` clean and the two files committed together.
- [ ] A test in `BuiltInContentTests`: every fact's citation and evidence are present, and no muscle has more than four. Print
  the count for each muscle; do not demand a number. Merge 3c once, with
  whatever is checked by then; more facts later are ordinary content work under a node of their own.

### Task 11: Ship

- [ ] The release lines, the programme's short check,
  `python3 tools/art/validate_art.py`. Release the app by the runbook. On the released app, do one short workout with a barbell,
  a dumbbell and a hold, with Ollie's yes or in Ollie's own hands, because it writes real XP.
- [ ] Release the nodes that are merged, run `tools/roadmap/shipped.py`, tear down the workspace.

## Server, storage and release notes

- No migration, no route, no change to a pinned count. The content file goes from version 4 to 5. The server compiles the facts
  too and never uses them, so it needs no deploy.
- The draft gains four optional fields. An older app reads the draft and drops them; a hold in progress is then lost, the sets
  are not.
- Switch: slice 1's `lift` part. App-only release.
- `releases.json`: "Rest on the road before dawn, with what your next set needs waiting beside you." and "A timed hold now has a
  ring that fills as you hold, and logs itself when you are done."

## Hands-on list (copy to slice 17's plan)

Can the light be read across a gym without the number, on iPhone and iPad? Is Ready long enough to look up? A plank: is five
seconds enough to get down, and is the ring readable from the floor? Do the plate words match the bar in front of you?

## Left for later

- Lines from the player's own history (slice 4, through `history:`). The record pop-up holding the road back (slice 4, through
  `isBlocked`).
- The drawn bar (slice 5) uses `PlateRule.load`. Choosing your gym's plates, 15 and 25 kg plates, and the weights of other bars:
  version 2.
- Heart rate beside the clock and turning green (slice 12). The Watch's rest (slice 8) and the Lock Screen's (slice 11) use
  `RestRoad.phase(startedAt:endsAt:now:)`.
- The guided stretch list and Flexibility (`sh-train-stretches`, after 1.0).
