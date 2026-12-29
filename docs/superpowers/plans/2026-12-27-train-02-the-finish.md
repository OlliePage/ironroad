# Train 02: The finish

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Save a workout and stay where you are: the server's result pours into your skills on the finish screen, once.

**After it, a player can** watch the XP pour in and the levels land after Save, see what else the workout brought, and open the
chest, on iPhone and iPad.

**Architecture:** The finish screen claims its workout in the result inbox before it sends anything, so nothing else can show
that result while the finish is up. The inbox hands the result to the finish instead of to a banner or the cover. A pure plan in
`IronroadCore` turns one result into timed steps, and one view draws any moment of it. If the finish was closed or the app died
first, the same view plays inside today's result cover, using the inbox's saved list of celebrations still owed.

**Spec and programme:** [design](../specs/2026-12-27-train-in-ironroad-design.md) "What each set gives back" and "Levels wait
until the workout is saved"; [programme](2026-12-27-train-0-programme.md) slice 2 and "Laid in slice 1" point 11; board
`design/concepts/train/03b-finish-and-level-up.png`.

**Roadmap nodes,** both on one branch, `claude/sh-train-finish`: `sh-train-result-claim`
(new; area `outcomes`, S; depends on slice 1's `sh-train-log-iphone`; released as `branch` after Task 2) and `sh-train-finish` (new; area `outcomes`, M; depends on the first). `releaseExemption` as on the other Train
nodes.

**Pull requests:** one for the whole slice, and one release after it.

## Constraints

- **The boards are a contract** (Ollie, 27 December 2026): `design/contract/train/README.md`. Take sizes, colours, words and
  timings from `source/`. A fresh agent who built none of it compares each screen; the builder never records a verdict.
- This slice runs alone: it owns `PhoneOutcomeInbox.swift`, `PhoneWorkoutOutcomeScreen.swift` and `PhoneRootScreen.swift` until
  it merges.
- Only the server's figures are celebrated. The preview is never mixed with them, and the last frame equals the server's totals.
- About 8 seconds. A tap anywhere goes to the end. Once for each result, on one device.
- A level's banner drops the moment the bar reaches the top, stays 2 seconds, and the pour stands still until it goes, then
  carries on from the same place (the programme; `Save.dc.html` plays it).
- Two levels in one skill: the bar runs through both, then one banner names the last. Never two banners for one skill.
- Workouts from Hevy and Apple Health keep today's result screen and today's forge, unchanged.
- The 10 October 2026 ruling stands on today's screen. No WORKOUT XP, TOTAL LEVEL or POWER tiles come back.
- "XP, 879 more than last time" only when the whole-number difference is 1 or more. Otherwise the line says "XP". Nothing is
  ever said about falling short.
- An exercise's name stands alone on its own lines and is never cut or joined to a figure.
- No bonus for a personal best, no heart rate, no Watch change. The Watch announces the result as it does today.
- Pet wins and the names of weekend or comeback bonuses are not drawn on the pour. Their XP is already in the server's figures, and
  the result opened from the Log still names what it names today.

**Names, as slice 1 was built.** The finish already outlives the workout: `LiveWorkoutStore.finish` holds what was saved,
`isSaved` and `saved` (`WorkoutOutbox.Saved`) say what became of it, `hasPage` keeps the host up and `leaveFinish()` closes it. So
Task 6 needs no `finished` or `closeFinish()` of its own; where it names them, read `finish` with `isSaved`, and `leaveFinish()`.
`SavedResult`, run by `TrainLifecycle` when `saved` changes, asks for the result and opens the cover with `openResult(id:)`: the claim
takes its place. `FinishPresentation.skills` already gives the rows in their order, and `FinishPresentation` the words. The 20 seconds
are `Services.resultWait`; after them the page says "XP on its way" and "Saved", and `SavedResult` goes on asking.

## Pictures to draw first

Drawn at 402 by 874 (iPhone) and 1194 by 834 (iPad), on the canvas first so that they join the contract, and sent to Ollie
as they are made. The work goes on; a change Ollie asks for is made when it comes.

1. iPhone: the pour and the parchment banner are drawn already (`Rush`, `RushUp`). Nothing more.
2. iPhone: collected, with a best whose name takes two lines; and with two bests.
3. iPhone: collected with no chest, no best and no last time, and only "Done".
4. iPhone: nine skills, and the separate line for a treadmill row inside the workout.
5. iPad, wide: pouring, the banner, and collected with the chest in the right-hand half.
6. iPad, tall and narrow: collected in one column.

Slice 1 already draws "XP on its way" and "Saved", the no-signal wording and "already in your Log".

Concept pieces used: none. The falling squares are drawn in code; `fireworks.png` belongs to the run (slice 7). The rosette
(`PhoneNewBestRosette`), the coins (`KineticsThreeCoins`), the Log's book and the chest are already in the app.

## Review focus

1. A push, a refresh and Save's own answer deliver the same result in any order. Task 1, `everyRouteGivesOneClaimedResult`.
2. The app dies, or the finish is closed, before the result arrives. Task 2, `aPourStillOwedSurvivesARelaunch`.
3. The iPad opens the result first. Task 1, `aResultSeenOnAnotherDeviceArrivesWithoutAPour`.
4. A lifting workout with a treadmill row: its XP is not in the result's total, and its level is not in the awards. Task 3,
   `aRowPaidByItselfHasItsOwnLine` and `aLevelWithNoAwardStillGetsItsBanner`.
5. The player leaves in the middle of a pour, by the iPad's rail, a link or a notice. Task 6, `aWayOutClosesTheFinish`.

## The contract for this slice

[How it works](../../../design/contract/train/README.md). The lists are in `design/contract/train/contract.json`; the pictures are
in `boards/`.

- **Screens this slice builds:** `Finish`, `Rush`, `RushUp`, `RushDone`, `RushDoneTwoBests`, `RushDonePlain`, `RushNine`, `PadRush`,
  `PadRushUp`, `PadRushDone`, `PadRushNarrow`.
- [x] Each of these opens in the DEBUG app with `--ironroad-train-state <name>`, as the real screen with the board's figures.
- [ ] `python3 tools/design/train_contract.py capture`, then `pair`, for slice 2. Mend until nothing differs. A fresh agent who
  built none of it then answers every line with `record`, and `gate` passes, which looks again at every screen built before.
- [ ] A screen drawn during this slice goes on the canvas and into the contract before it is built.

## Files

New:
- `game/sources/IronroadCore/Train/WorkoutPourPlan.swift`: the order, the times, and what any moment shows
- `game/sources/IronroadCore/Train/WorkoutFinishSummary.swift`: what only the phone knows (minutes, sets, last time)
- `app/sources/iOS/Train/WorkoutPourScreen.swift`: the pour and the collected page, for any width
- `app/sources/iOS/Train/WorkoutPourPieces.swift`: a skill's row, the gold squares, the tiles
- Built into `TrainFixture`, `TrainBoards` and `TrainLogBoards` instead of a `WorkoutPourProof.swift`: the figures behind each state name
- `game/tests/IronroadCoreTests/WorkoutPourPlanTests.swift`, `app/tests/iOS/PhoneClaimedResultTests.swift`,
  `app/tests/iOS/WorkoutPourScreenTests.swift`. The practice-server tests are in `IronroadJourneyTests`

Changed:
- `app/sources/iOS/PhoneOutcomeInbox.swift`: the claim, and which results are owed a pour
- `app/sources/iOS/PhoneWorkoutOutcomeScreen.swift`: plays the pour in place of the forge for a workout recorded here
- `app/sources/iOS/PhoneRootScreen.swift`: what runs when the finish closes; hands the finish the chest opener
- Slice 1's `FinishWorkoutScreen`, `LiveWorkoutHost`, `LiveWorkoutStore` and `WorkoutLogCopy`; slice 0's whole-workout runner in
  `tools/qa/`
- `app/sources/Shared/releases.json`, `docs/art/decision-log.md`, `design/concepts/train/README.md`, the generated Xcode project

## Tasks

`PKG`, `APP`, `UI` and `$S` are slice 1's commands, with `N` set to this branch's node. A filter that matches nothing exits 0, so read the
count each time.

### Task 1: The result inbox rule, with nothing drawn

**Files:** `PhoneOutcomeInbox.swift`, `app/tests/iOS/PhoneClaimedResultTests.swift`. **Consumes:** slice 1's `openResult(id:)`,
`shownElsewhere` and `isHeldByWorkout`; today's `accept`, `publishPage`, `evaluateLaunch`, `open(_:)`, `didRenderCanonical`,
`acknowledgeShown`, `presentFailure`, `invalidate`. **Produces:**

```swift
struct PhoneClaimedResult: Equatable {
    let outcome: WorkoutOutcomePayload
    let pours: Bool                       // false when another device had already opened it. Decided once, on arrival
}
// PhoneOutcomeInbox
@Published private(set) var claimedResult: PhoneClaimedResult?
func claimResult(workoutID: String)                            // before Save sends anything. One claim at a time
func fetchClaimedResult(eventID: String) async -> Bool         // Save's answer named the result. False leaves the refresh to find it
func releaseClaim(workoutID: String)                           // the finish has closed
```

The claim is by **workout ID**. Slice 1's `shownElsewhere` holds the result's own ID, which the phone does not know until Save
is answered, and a push can beat that answer. The claim replaces `shownElsewhere`, which nothing used; its two tests are the claim's.
`openResult(id:)` stays for the Log and the Watch. `isHeldByWorkout` still holds back every other result while the finish is in
front. The rules:

- While a workout is claimed, its result never becomes a banner, a small XP toast, a launch opening or the cover, and is not
  counted in `items` or `unseenCount`. The claim itself touches no other result.
- `accept` passes `automaticallyPresent: false` for it and sets `claimedResult`. A later copy with changed facts replaces it
  only until it has been rendered.
- `open(_:)` for a claimed result does nothing: a tapped system notice finds the finish already on screen.
- `presentFailure` stays silent for the event that `fetchClaimedResult` named.
- `settleSeenElsewhere` leaves the claimed result alone as it does an open page (line 1006 spares only `presentedDetail`), so a
  pour under way is not called off because the iPad opened the same result.
- `didRenderCanonical` accepts `claimedResult?.outcome` beside the banner and the open detail; `acknowledgeShown` looks there
  first. Without this the pour would never be marked seen, and would play again on the other device.
- `releaseClaim`: if the result came and was never rendered, publish the page and queue its banner as for a new result. If it
  has not come, it arrives by the ordinary route.
- The claim lives in memory and ends with `invalidate(connection:)`. A relaunch is Task 2's business.

- [x] Claim the node, open the draft pull request, and correct this plan against slice 1 as merged (see Names).
- [x] Write the failing suite `PhoneClaimedResultTests`, with `PhoneOutcomeAPIFake`, `phoneOutcomeFixture(workoutID:)` and
  `phonePushPayload(eventID:)` from `PhoneOutcomeInboxTests.swift`. `W` is `"ironroad-11111111-1111-4111-8111-111111111111"`:
  - `everyRouteGivesOneClaimedResult`, arguments refresh, foreground push, `fetchClaimedResult`, and each pair in both orders:
    after `claimResult(workoutID: W)`, `claimedResult?.outcome.id == phoneEventID(1)`, `claimedResult?.pours == true`,
    `banner == nil`, `presentedDetail == nil`, `isShowingInbox == false`, `items.isEmpty`, `unseenCount == 0`.
  - `anotherWorkoutStillHasItsBanner`: with `W` claimed and `isHeldByWorkout` false, a result for `"workout-2"` sets
    `banner?.id == phoneEventID(2)`.
  - `launchDoesNotOpenAClaimedResult`: `refresh(evaluateLaunchRule: true)` with only the claimed one unseen gives
    `launchRule == .none`.
  - `aTappedNoticeLeavesTheFinishAlone`: `handle(userInfo:origin: .response)` leaves `presentedDetail == nil`.
  - `renderingTheClaimedResultMarksItSeenOnce`: two `didRenderCanonical` calls give `markedEventIDs() == [phoneEventID(1)]`.
    With `isOnScreen = { false }` the first marks nothing, and `acknowledgeShown()` after it turns true marks one.
  - `aResultSeenOnAnotherDeviceArrivesWithoutAPour`: a fixture with `seenAt` set gives `pours == false` and no mark sent.
  - `anotherDeviceDoesNotStopAPourUnderWay`: a result with Kinetics, claimed with `pours == true`, then a refresh whose exact
    read answers with `seenAt`: `pours` is still true and `pendingForgeIDs` still holds the event.
  - `closingBeforeItCameGivesTheOrdinaryBanner`: release, then a refresh, gives `banner?.id == phoneEventID(1)`.
  - `closingAfterItWasShownGivesNone`: render, release, refresh: `banner == nil`.
  - `anotherAccountEndsTheClaim`: a changed identity gives `claimedResult == nil`, and a late answer for the old one is ignored.
  - `aFailedFetchIsQuiet`: `setOutcomeError` makes `fetchClaimedResult` return false with `presentedDetail == nil`; the next
    refresh delivers the result.
- [x] `APP PhoneClaimedResultTests`. Expect a compile failure: "value of type 'PhoneOutcomeInbox' has no member 'claimResult'".
- [x] Implement. Run it, then `PhoneOutcomeInboxTests`, `PhoneResultsOnTwoDevicesTests` and
  `PhoneOutcomeReceiptPersistenceTests`, which must pass unchanged. Commit.

### Task 2: A pour still owed

**Files:** `PhoneOutcomeInbox.swift`, `PhoneClaimedResultTests.swift`. **Produces:**

```swift
// PhoneOutcomeInbox
func owesPour(_ outcome: WorkoutOutcomePayload) -> Bool        // recorded here, and still in pendingForgeIDs
func isRecordedHere(_ outcome: WorkoutOutcomePayload) -> Bool  // LoggedWorkouts.isLoggedHere(workoutID:), or in recordedRuns()
// init gains recordedRuns: @escaping () -> Set<String> = { [] }, the workout IDs of runs made here. Slice 6 passes `RecordedRuns`
```
It is asked of the inbox, not of the ID alone, because every Apple Health activity has the same shape of ID.

`pendingForgeIDs` already survives a relaunch (`waitingForgeIDs` in the notification archive), is dropped when another device
opened the result, and is kept for each account. So `forges(_:)` also answers true for a result recorded here, with or without
Kinetics, and `finishForge(_:identity:)` ends a pour as it ends a forge. Nothing new is stored. `source` cannot be the test: a
lift logged here is stored as `hevy`.

- [x] Failing tests, on `PhoneNotificationArchive(directory:)` as `aForgeStillOwedSurvivesARelaunchAndAPlayedOneDoesNotReturn`
  does:
  - `aPourStillOwedSurvivesARelaunch`: a result for `W` with `kinetics: nil`, accepted and not rendered; a new inbox over the
    same folder says `owesPour == true`; after `finishForge` a third inbox says false.
  - `openedOnTheIPadFirst`: the exact read then answers with `seenAt`; `owesPour == false`.
  - `aRecordedRunOwesAPour`: an inbox with `recordedRuns: { ["health-1"] }` owes one for that workout and none for `"health-2"`.
  - `aPourPlayedBeforeTheServerKnewDoesNotPlayAgain`: played, the server never told, the app opened again: nothing owed.
  - `aHevyWorkoutWithoutKineticsOwesNothing`: `workoutID: "workout-1"` is false, and with Kinetics it is still in
    `pendingForgeIDs`.
- [x] Run, see "has no member 'owesPour'", implement, run the three suites of Task 1 again, commit. Release its node
  as `branch`, and claim `sh-train-finish` on the same branch.

### Task 3: The plan of the pour

**Files:** `WorkoutPourPlan.swift`, `WorkoutFinishSummary.swift`, `WorkoutPourPlanTests.swift`. **Consumes:**
`WorkoutOutcomePayload`, `LevelUpNotificationContent.notices(for:)`, `LevelCurve`, `XPFormat`. **Produces:**

```swift
public struct WorkoutFinishSummary: Codable, Equatable, Sendable {      // taken before the draft is removed
    public let workoutID: String; public let title: String; public let minutes: Int; public let sets: Int
    public let lastXP: Double?; public let setsBeaten: Int; public let skills: [Skill]     // the rows, top to bottom
    public let hasDistance: Bool                                        // a run, row or ride inside it, paid as an award of its own
}
public struct WorkoutPourPlan: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public let skill: Skill; public let xp: Double; public let level: Int; public let progress: Double; public let hasRisen: Bool
    }
    public struct Frame: Equatable, Sendable {
        public let total: Double; public let rows: [Row]; public let pouring: Skill?
        public let banner: LevelUpNotificationPreview?; public let bannerElapsed: TimeInterval; public let isFinished: Bool
    }
    public let duration: TimeInterval; public let levelUps: [LevelUpNotificationPreview]
    public init(_ outcome: WorkoutOutcomePayload, order: [Skill], extraXP: Double = 0)      // the extra lines' XP, added up
    public func frame(at elapsed: TimeInterval) -> Frame
    public static func gainOnLastTime(total: Double, last: Double?) -> Int?      // below zero when it was less
}
public enum FinishTile: Equatable, Sendable {
    case best(name: String, kilograms: Double), bests(count: Int), kinetics(Int64), setsBeaten(Int)
    public static func tiles(_ outcome: WorkoutOutcomePayload, detail: WorkoutDetailPayload?,
                             summary: WorkoutFinishSummary?) -> [FinishTile]
}
public struct FinishExtraLine: Equatable, Sendable {                    // a run, ride or row inside the workout, paid by itself
    public let title: String; public let xp: Double
    public static func lines(_ detail: WorkoutDetailPayload?) -> [FinishExtraLine]
}
```

- **Order.** The rows pour from top to bottom, in the order the finish screen already shows them. The board does this: Chest,
  4,078, goes before Triceps, 5,155. An awarded skill missing from `order` follows in `Skill` order. With no summary `order` is
  empty.
- **A row's figures.** `xp` runs from 0 to `xpAwarded`, and the bar from `totalXPBefore` to `totalXPAfter`, both evenly over the
  row's time. Level and progress come from `LevelCurve` at `Int(total)`; the finished row uses `levelAfter`. If the total did
  not rise, or the skill is at 99, the bar stays where it is and the number still counts up.
- **The big figure** starts at `totalXP` and falls by what has been poured. This is the one place a figure counts down, as the
  board shows. In the finished frame it is `totalXP + extraXP`, the whole workout, as it stood before Save. Meanwhile the extra lines
  show their own XP, so what is left and what has been gained always add up to the whole.
- **Banners** are exactly `notices(for:)`. A raised skill's banner is due the moment its bar passes its last new level, or at the end
  of its row if the bar never does. The rows stop while it is up: every figure and bar holds, `pouring` is nil, and the
  row carries on from the same place when it goes. Skills with no row, then Power, follow the last row, one at a time. `levelUps` is in that same order, not in `Skill` order. If
  `notices(for:)` throws there are none.
- **Times.** 0.3 s to open. A row fills for 1.2 s and a banner stays 2 s, as on the board. If
  `1.2 * rows + 2 * banners` is over 7.7 s, both shrink in proportion to fit, a row to no less than 0.3 s and a banner to no less
  than 0.5. `PhoneLevelUpBannerFrame` draws the first 1.1 s of a banner and it then stands. `duration` is 0.3 plus every row and
  every banner. With neither rows nor banners the plan is finished at 0.
- **Tiles**, at most three, in this order: the best (`presentableNewBests`, one gives its name and figure, more give a count),
  Kinetics when `forged` is over 0, sets that beat last time when over 0. Slice 4 fills the first from its records.
- The tiles and the extra lines are in `WorkoutFinishSummary.swift`. A best's name is its exercise's title, as in the workout.
- `lines` reads `detail.activities`: each row's `title` and the sum of `credited.xp`, left out at under 1 XP.

- [x] Failing `WorkoutPourPlanTests`. The base result is Chest 0 to 374.10689745911264 (level 1 to 4) and Triceps 0 to
  123.45527616150717 (1 to 2), total 497.5621736206198:
  - `poursTopToBottom`: order `[.triceps, .chest]`: at 0.9 s `pouring == .triceps`. Order `[]`: `.chest`.
  - `halfWayDownTheFirstRow`: order `[.chest, .triceps]`, at 0.9 s: chest `xp` is 187.05 to 0.01, level 3, progress 13/102;
    triceps `xp` 0, level 1; `total` is 310.51 to 0.01.
  - `oneBannerForThreeLevels`: `levelUps.map(\.finalLevel) == [4, 2]`; no banner at 1.18 s; at 2.0 s it says "Your Chest level is now
    4." with `bannerElapsed` 0.815 to 0.001, `pouring` nil, chest `xp` 276.00 to 0.01 and triceps `xp` 0. At 3.1 s chest `xp` is
    still 276.00 and at 3.3 s it is more, with no banner. At 4.0 s triceps `xp` is 51.44 to 0.01. Its banner is up at 4.4 s and at
    6.3 s, and gone at 6.4 s. `duration` is 6.7 to 0.001.
  - `theLastFrameIsTheServers`: at `duration` and at 1,000 s: `isFinished`, `total == 497.5621736206198`, levels 4 and 2,
    progress 98/112 and 40/91, both `hasRisen`, `banner == nil`.
  - `nothingToFill`: a skill at 13,100,000 XP given 500 keeps level 99 and progress 1; a skill whose before and after are both
    1,000 keeps its progress in every frame. Both rows count up to what was awarded.
  - `aLevelWithNoAwardStillGetsItsBanner`: a progression that also raises Endurance 10 to 11 and Power gives `levelUps` subjects
    chest, triceps, endurance, fitness, in that order. Endurance has no row.
  - `theFiguresAlwaysAddUp`: at every tenth of a second, what is left and what was gained are the whole.
  - `aRowPaidByItselfHasItsOwnLine`: three lifts and one `activities` entry crediting 600.4 and 219.8 gives one line with that
    entry's title and 820.2. With `extraXP: 820.2`, `total` at 0 s is the three lifts' and in the finished frame 820.2 more.
  - `elevenSkillsStayShort`: eleven skills, each passing its level half way down its row, and Power: `duration` is 9.6 to 0.001.
    Eleven with no level: 8.0 to 0.001.
  - `onlyWhatWasMore`: (12,450, 11,571) is 879; (12,450.4, 12,450.0) is nil; (11,000, 11,571) is nil; (12,450, nil) is nil.
  - `tiles`: none for a bare result; one best gives its name and kilograms; two give `.bests(count: 2)`; `forged` 0 gives no
    coin tile; a missing detail gives the other two.
- [x] `PKG WorkoutPourPlanTests`. Expect "cannot find 'WorkoutPourPlan' in scope". Implement, run, check eleven tests ran, commit.

### Task 4: The pictures

- [x] Draw the six states above from the app's own pieces, run `python3 tools/art/validate_art.py`, add rows to
  `design/concepts/train/README.md` and `docs/art/decision-log.md` as `proposed`, add each to `contract.json` under slice 2,
  and send them to Ollie. Task 5's views need the drawings, not an answer.

### Task 5: One view, any width

> **As built, 28 December.** `WorkoutPourModel.play(_:)` reads the workout and starts the clock. `WorkoutPourScreen` takes `services`
> (`WorkoutPourServices`: the read, the chest's opener, the Log's drops), `isPad`, `ended` and `close`; whoever shows it tells the inbox.
> On an iPad the exercises stay at the left and the prizes and chest go under the skills, as drawn. The chest opens in place on the
> finish. `everyStateFits` is the contract's photographs, and has no test.

**Files:** `WorkoutPourScreen.swift`, `WorkoutPourPieces.swift`, `WorkoutPourProof.swift`, `WorkoutPourScreenTests.swift`,
`WorkoutLogCopy`. **Consumes:** Task 3; `PhoneLevelUpBannerArt(notice:frame:)`; `SealedRewardOpening` and
`PhoneSealedRewardView(reveal:canOpen:open:newItemIDs:takeAll:opening:fitsHeight:)`; `PadDrop` in two columns;
`TrainPageLayout.make(size:)`; `CelebrationFeedback`. **Produces:**

```swift
@MainActor @Observable final class WorkoutPourModel {
    init(outcome: WorkoutOutcomePayload, summary: WorkoutFinishSummary?, pours: Bool,
         now: @escaping () -> Date = { Date() })
    var plan: WorkoutPourPlan { get }
    private(set) var detail: WorkoutDetailPayload?
    func start()                                               // stores the time; a second call does nothing
    func finishNow()
    func elapsed(at date: Date) -> TimeInterval                // plan.duration once finished, or when it does not pour
    func load(_ detail: @escaping () async throws -> WorkoutDetailPayload) async   // an error leaves nil
}
struct WorkoutPourScreen: View {
    init(model: WorkoutPourModel, inbox: PhoneOutcomeInbox, identity: PhoneOutcomePresentationIdentity,
         openSealedReward: PhoneWorkoutOutcomeScreen.SealedRewardOpener?, itemLog: PhoneItemLogStore?, settings: ConnectionSettings?,
         close: @escaping () -> Void)
}
```

- The clock is the stored start time, so an app that was away comes back to the finished page.
- Order down the page: "Push A, 52 min, 16 sets" (the title alone, on two lines if long, when there is no summary), the total,
  its caption, the rows, the extra lines, the tiles, the chest, one button. The page scrolls when it must; the button does not.
  The banner hangs over the total and never over the row being filled.
- With `summary.hasDistance` the pour starts when the detail has been read, or 2 seconds after the result without it; then the extra
  lines and the whole total appear when it comes, and the caption is "XP" alone. `gainOnLastTime` compares whole with whole.
- Captions: "XP waiting" before Save, "XP" while pouring, then "XP" or "XP, 879 more than last time". One that paid less says so in
  the same place and size, in amber: "XP, 571 less than last time"
  (`docs/product/2026-12-28-no-soft-landings.md`). The finished level is green.
- Tiles: "104 kg" with "best one-rep max" beneath and the name under that on up to two lines; "2 new bests"; "3 Kinetics" with
  "struck"; "4 sets" with "beat last time". The tile row's height is kept from the start, so a detail that answers late moves
  nothing.
- A workout of runs, rows or rides alone has nothing to pour: it opens finished, with its whole total and its lines.
- The button is the chest's own, then "Done". With no chest it is "Done" at once. The chest is the existing one, opened by the
  existing route, and an opened or missing chest behaves as on today's result.
- Each banner plays `celebrate(.medium)` once, as it drops. A pour ended by a tap plays nothing more.
- On first draw it calls `inbox.didRenderCanonical`; when the pour ends or the view goes, `inbox.finishForge`.
- Gold squares: at most 12, 10 points across, falling from the total to the row being filled, positions from the elapsed time
  and a fixed seed. Where `TrainPageLayout` gives two columns: total and rows on the left, tiles and chest on the right. On iPad
  the finish stays in the framed page, as slice 1 leaves it.
- New fixed words join `WorkoutLogCopy` under slice 1's tier.

- [x] Failing `WorkoutPourScreenTests`:
  - `theClockIsAStoredTime`: start at 18:00:00; at 18:00:02 `elapsed` is 2; a second `start()` at 18:00:03 changes nothing; at
    18:05:00 the frame is finished. `finishNow()` at 18:00:01 gives the finished frame.
  - `seenElsewhereOpensFinished`: `pours: false` gives a finished frame at 0.
  - `onceEach`: drawing, a tap and closing give one seen mark and leave `pendingForgeIDs` empty.
  - `aFailedDetailCostsOnlyItsTile`: a loader that throws leaves `detail == nil` and the coin tile in place.
  - `everyStateFits`: each proof state at 375 by 667, 402 by 874, 507 by 834, 834 by 1194 and 1194 by 834: the button is inside
    the frame, and the longest captured title, "Single Leg Standing Calf Raise (Dumbbell)", is read back whole with
    `recognizedLines(test:name:)`. That helper takes an `XCTestCase`, so this test has a class of its own in the same file,
    `WorkoutPourFitTests`.
- [x] `APP WorkoutPourScreenTests`; expect "cannot find 'WorkoutPourModel' in scope". Implement, run
  `tools/scripts/regenerate-project.sh`, run it with `APP WorkoutPourFitTests`, then `PKG 'ScanTests|DisplayCopy'`. Compare every
  proof state with its picture at full size and mend what differs. Commit.

### Task 6: Save, and the way back in

> **As built, 28 December.** The store already kept its finish, so there is no `finished` and no `closeFinish()`: `FinishResult` in
> `SavedResult.swift` claims, saves, answers and closes, and `SavedResult.find` looks for the result, eight times at five seconds. The
> host and its ways out are slice 1's, so its tests cover them and none is written again.

**Files:** `FinishWorkoutScreen.swift`, `LiveWorkoutHost.swift`, `LiveWorkoutStore.swift`, `PhoneWorkoutOutcomeScreen.swift`,
`PhoneRootScreen.swift`, `FinishWorkoutTests.swift`, `WorkoutPourScreenTests.swift`. **Produces:**

```swift
extension WorkoutFinishSummary { init(_ workout: LiveWorkout, finishedAt: Date) }
// LiveWorkoutStore
private(set) var finished: WorkoutFinishSummary?      // set as Save begins, nil when the finish closes. Not written to disk
func closeFinish()
```

`skills` is the order they were first trained in: through the logged blocks, each exercise's shares from the largest down. The
finish draws its rows in this order before Save as well. A row counts in `setsBeaten` when `SetComparison.line` answers and it
is no warm-up.

- **The finish outlives the workout.** Slice 1's Save removes the draft and clears the workout before it sends, and its host is
  in front only while there is a workout. In `isInFront`, "there is a workout" becomes "there is a workout or `finished`", and
  its other two conditions stay; the finish draws from `finished` once Save is pressed, and the step "the host closes first,
  then `openResult`" goes. The order on disk does not change.
- Save, in this order: set `finished`, `claimResult`, slice 1's save, `fetchClaimedResult` if the answer names a result, else
  the ordinary refresh. Buttons go, the rows stay, and the pour starts in place when `claimedResult` is set.
- Slice 1's 20 seconds stay: then "XP on its way" and "Saved" with "Done". The claim is kept while the page is up, so a
  result at 25 seconds still pours there. With no signal slice 1's words stand and the claim is kept in the same way.
- "Already in your Log", a refused save and Keep going release the claim.
- Closing the finish runs one function on the root, `finishClosed(_ outcome: WorkoutOutcomePayload?)`: `closeFinish`,
  `releaseClaim`, `lastWorkoutName` from the result, and `diaries.refresh()`, as the cover's `onDismiss` does at
  `PhoneRootScreen.swift` line 588. Without it a diary won by a workout logged here is never celebrated. `WorkoutCoverPolicy`
  keeps visitors, diaries and banners back until then.
- **Leaving.** Slice 1's ways out shrink a workout, and after Save there is none to shrink. So once `finished` is set each of them
  runs `finishClosed` first, with the result if it has come, and no bar is drawn for `finished` alone. Two are not ways out. A
  tapped result notice leaves the finish up, and closes it only if the result it opens is another workout's. And
  `openSealedReward`, which slice 1 lists, is only the call that opens a chest (`PhoneRootScreen.swift` line 1242): the pour's own
  chest uses it, so it comes off that list.
- In `PhoneWorkoutOutcomeScreen`, decided once when the page is made: a result for which `owesPour` is true shows
  `WorkoutPourScreen` with no summary in place of the forge, and stays on its collected page. `shouldForge` is false for it.
  Once played, the same result opened from the bell or the Log is today's result page.

- [x] Failing tests: `theClaimComesBeforeTheRequest` (a recording client and inbox: claim, then the body, then the fetch);
  `aResultAfterTwentyFiveSecondsPoursInPlace`; `keepBothClaimsAgain`; `closingRefreshesTheDiaryBook` (one refresh, and the
  workout's title is kept); `theCoverPoursOnlyWhatIsOwed` (recorded here and owed gives the pour; recorded here and played gives
  the result; Hevy with Kinetics gives the forge); `summary` (a workout of 52 minutes and 16 logged sets with two warm-ups and
  four beaten rows gives 52, 16 and 4); `theHostStaysWithNoWorkout` (after Save clears the workout, `isInFront` is true until
  `closeFinish()`); `aWayOutClosesTheFinish` (each way out with `finished` set and no result yet: `finished == nil`, no bar, and
  the result then comes as a banner); `openingTheChestKeepsTheFinish`; `aTappedNoticeKeepsTheFinish` (this result's notice keeps
  it, another's closes it); `rowsKeepTheirOrder` (a first exercise with shares chest 1 and triceps 0.33, then one with shoulders
  1, gives chest, triceps, shoulders).
- [x] Run, see them fail, implement, run them with `PhoneOutcomePresentationTests` and `PhoneLevelUpSequenceTests` unchanged.
  Commit.

### Task 7: The whole thing, on both devices

**Files:** `IronroadTrainFinishTests.swift`, the runner.

- [x] `testSavePoursOnce`, now the ending of `IronroadJourneyTests/testALiftFromStartToPaid` (passed on an iPhone, 28 December): on the practice server with `WORKOUT_XP_FINALIZATION_POLICY=immediateNeutral`, do the routine, press
  Save, see the pour, tap to its end, open the chest, close. No banner follows. Close and open the app: nothing pops up. The Log
  holds one workout with the total that was shown.
- [ ] `IronroadJourneyTests/testTheAppClosedBeforeTheResult` (written, not yet run): stop the server, Save, close the app, start the server, open the app. The app looks for
  new results before the workout has been sent and scored, so wait for its banner or for the cover, whichever comes, and tap the
  banner. It pours once in the cover; opened again from the Log it does not.
- [ ] Run both on an iPhone 17 Pro and an iPad, and open the iPad wide, tall and at 507 points while it pours. Then do the
  steps in "The contract for this slice", on both devices. The best is slice 4's to complete. Commit.

### Task 8: Ship

- [ ] Add the release line, review the branch once, make the short check in the programme's "Done" and run
  `python3 tools/art/validate_art.py`. Merge 2b, release the app by the runbook, then one real workout is saved on the released
  app and watched, with Ollie's yes or in Ollie's own hands, because it writes real XP.
- [ ] Release both nodes (the first with `shipped.py --also`), run `tools/roadmap/shipped.py`, tear the workspace down.

## Server, storage and release notes

- No migration, no route, no change to a pinned count, no new stored file. `waitingForgeIDs` now also names workouts recorded
  here; an older app reads the same list and at worst forges.
- Switch: slice 1's `lift` part (`IRONROAD_TRAIN_PARTS`). App-only release.
- `releases.json`: "Save a workout and watch your XP pour in, skill by skill, with each level as it lands."

## Hands-on list (copy to slice 17's plan)

The pour, the banner and the taps read at arm's length; a phone put in a pocket straight after Save and taken out a minute
later.

## Left for later

- Every kind of record on the collected page, and a page that lists them (slice 4).
- Runs, rows and rides pouring here: slice 6 passes their IDs as `recordedRuns` and its own summary.
- The Watch's own pour (slice 8), in the order of `WorkoutPourPlan`.
- Keeping the summary for a result opened later, so that it too can say how it compares with last time.
