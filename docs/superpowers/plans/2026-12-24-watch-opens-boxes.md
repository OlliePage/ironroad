# Opening a loot box on the Watch: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A tap on the Watch opens a workout's loot box or clue casket, through the iPhone.

**Architecture:** The Watch sends one message (box, account) to the iPhone, which makes the existing `POST /drops/{id}/open` with its write key and passes the server's answer back. The Watch's page drives the shared `SealedRewardOpening` and re-reads the list of boxes with its own read key.

**Tech stack:** Swift 6, SwiftUI, WatchConnectivity, Swift Testing, XCTest. No server change.

**Spec:** [the design](../specs/2026-12-24-watch-opens-boxes-design.md)

## Where this stands (24 December 2026, before the Mac's restart)

Stopped part-way because Ollie is restarting the Mac to check its fan. Nothing here is in a release.

- **Task 1:** done. Its 17 tests were seen failing on empty bodies and pass.
- **Tasks 2 and 3:** the tests and the code are written, and each file compiles by itself. Neither
  app has been built with them, and none of their tests has run, failing or passing. For the
  failing run, commits `2afb2c128` (iPhone) and `3c446db48` (Watch) on the Mac have the tests on
  empty bodies. Three of the Watch's tests pass on empty bodies too, so they prove nothing until
  they are seen failing with the check they are about taken out: `openedOnTheIPhone` (without
  `isShut`), `refusedOutOfSight` (without `isOnScreen`) and `noBox`.
- **Task 4:** the pictures, the samples to look at and the tap tests are in. The page itself,
  `WatchBoxScreen.swift`, does not exist yet, so those tap tests fail, and the button "Open loot" on
  a result still leads where it led before.
- **Task 5:** not begun.

## Global constraints

- The app write key never reaches the Watch.
- Nothing is sent unless `WCSession.isReachable`, and nothing is queued.
- Words are those of the design's table, in one place (`SealedRewardRevealCopy`), and pass the speech rule.
- No accessibility work; `.accessibilityIdentifier` only.
- No new system-font sites (`typography-allowlist.txt` may only shrink).
- Red first: each test is seen failing for its own reason.

## Review focus

1. The wrist goes down, or the page is left, before the answer: on return the box is open, without a haptic. (Task 3)
2. The box was opened on the iPhone while the chest page was open: raising the wrist shows it open. (Task 3)
3. The iPhone changes account while its request is out: nothing is passed on as opened. (Task 2)
4. An empty box says "Nothing inside." and still leads out. (Task 3)
5. A long list of items: the button beneath it can still be reached. (Task 4)

---

### Task 1: The message, the reply and the words

**Files:** create `Apps/Shared/Orchestration/DropRelay.swift`, `Tests/IronroadAppOrchestrationTests/DropRelayTests.swift`; modify `SealedRewardReveal.swift`, `WorkoutLogDrops.swift` (same folder), `Apps/iOS/PhoneItemLogStore.swift`, `SealedRewardRevealTests.swift`.

**Produces:**
- `DropRelayRequest(dropID:readScope:)`, `isValid(expectedScope:)`, `message`, `static decode(message:)`; key `dropOpenAction`.
- `enum DropRelayFailure: String, Error { phoneAway, phoneNotReady, connectionChanged, writeNotConfigured, notFinal, missing, unauthorised, unconfirmed }`.
- `enum DropRelayReply: Codable { opened(OpenDropsResponse), failed(String) }`, `message`, `static decode(reply:)`, `func response() throws -> OpenDropsResponse`; key `dropOpenReply`.
- `WorkoutLogDrops.firstFinds(in: OpenDropsResponse, requestedWorkoutID: String) -> Set<String>`, taken out of `PhoneItemLogStore.newEntries`.
- `SealedRewardRevealCopy.openTitle(_:)`, `.watchFailure(_ error: any Error) -> String`.

- [ ] Tests: `roundTrip`, `onlyTheIPhonesOwnAccount` (other scope, blank id refused), `strictMessage` (a second key is not a request), `anUnreadableReplyIsUnconfirmed` (empty, garbage, unknown reason: never opened), `everyFailureHasItsWords` (the design's table, exact), `firstFinds` (a duplicate, a foreign id and a repeated id give none), `openTitle` ("Open loot", "Open casket").
- [ ] Run `swift test --filter "DropRelayTests|SealedRewardRevealTests"`: does not compile, then fails on the empty bodies.
- [ ] Implement. Run again: passes. Commit.

### Task 2: The iPhone answers

**Files:** create `Apps/iOS/PhoneDropRelay.swift`, `AppsTests/iOS/PhoneDropRelayTests.swift`; modify `Apps/Shared/ConnectionSettings.swift`, `Apps/iOS/IronroadApp.swift`, `Apps/iOS/PhoneRootScreen.swift`.

**Consumes:** Task 1. **Produces:**
- `@MainActor final class PhoneDropRelay: ObservableObject { init(settings:open:); func open(_ request: DropRelayRequest) async -> DropRelayReply; @Published private(set) var lastOpened: Opened? }`, `open: (URL, String, String, String) async throws -> OpenDropsResponse` (address, read key, write key, box).
- `ConnectionSettings.dropRelayHandler: (@MainActor (DropRelayRequest) async -> DropRelayReply)?`.

- [ ] Tests: `opensOnce` (one request, with the write key; the answer passed on; `lastOpened` set), `anotherAccount` and `noWriteKey` (nothing sent), `aRepeat` (same items, `duplicate`), `whyNot` (409, 404, 401, no connection), `anAnswerForAnotherBox` (`unconfirmed`) and `accountChangesMidway` (`connectionChanged`), both with `lastOpened` nil, `notReadyBeforeLaunch` (no handler: `phoneNotReady`), `messageReachesTheRelay`; in `PhoneWorkoutPresentationTests`, `testABoxOpenedFromTheWatchNoLongerWaitsInTheLog`.
- [ ] Run on the iPhone simulator: fails. Implement. Run again: passes. Commit.

### Task 3: The Watch asks

**Files:** create `Apps/watchOS/WatchResultBoxStore.swift`, `AppsTests/watchOS/WatchResultBoxTests.swift`; modify `ConnectionSettings.swift` (`relayOpenDrop(_:)`), `WatchWorkoutHub.swift` (`openDrop(_:)`), `WatchWorkoutOutcomeScreen.swift` (`WatchResultBox`), `WatchNotificationCoordinator.swift` (haptics).

**Produces:**
- `@MainActor @Observable final class WatchResultBoxStore { init(requests: WatchBoxRequests); func refresh() async; func open(_ outcome:isOnScreen:play:) -> Task<Void, Never>?; func leave(); func box(for:) -> WatchResultBox }`.
- `struct WatchBoxRequests { identity, list, open, opened }`.
- `WatchResultBox.button: .openBox | .inventory | .stored`, by `RewardScreenFlow.resultAction`.
- `WatchOutcomeHaptic(_ size: CelebrationSize)`; new cases `smallReward` (click) and `refused` (failure).

- [ ] Tests: `opens` (items, first finds, haptic by size, inventory read again), `phoneAway` (words, still shut, `refused` haptic, a second tap asks again), `lostAnswer` (the list says open: shown open, no celebration), `openedOnTheIPhone`, `leftBeforeTheAnswer`, `emptyBox`, `levelUpWithABox` (the button leads to the box, then to the stored action).
- [ ] Run on the Watch simulator: fails. Implement. Run again: passes. Commit.

### Task 4: The page

**Files:** create `Apps/watchOS/WatchBoxScreen.swift`, `Apps/watchOS/LootCasketWatch.xcassets`, `Apps/watchOS/LOOT_ASSETS.md`; modify `WatchWorkoutOutcomeScreen.swift`, `IronroadWatchApp.swift`, `WatchMasterProof.swift`, `WatchCelebrationOutcomeProof.swift`, `Tests/watchOSUITests/WatchCelebrationHostAcceptanceTests.swift`, the Xcode project (`bash scripts/regenerate-project.sh`).

- [ ] Tap tests in `WatchResultBoxUITests`: `testABoxOpensOnTheWatchAndItsResultShowsWhatWasInIt`, `testABoxStaysShutWhenTheIPhoneIsAway`, `testTheButtonUnderALongListCanBeReached`. Each attaches its picture.
- [ ] Run: fails. Implement. Run again: passes. Look at every picture. `python3 tools/art/validate_art.py`. Commit.

### Task 5: Records

**Files:** `docs/product/2026-12-22-decisions-made-for-ollie.md` (T12; T11's sentence on the Watch), `docs/product/2026-09-10-equipment-led-progression-and-loot.md` (EP8), `docs/superpowers/plans/2026-09-10-equipment-led-progression.md` (E3/E4), `docs/product/2026-12-22-privacy-audit.md` (what the Watch sends through the iPhone), `HANDOVER.md`, `Apps/Shared/releases.json`, a QA page, the roadmap card.

- [ ] Write them, run the scans (`scan3.sh`) and the full suites once at the final commit, then a review of the whole branch.
