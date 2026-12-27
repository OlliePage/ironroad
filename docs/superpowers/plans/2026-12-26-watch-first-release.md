# Watch-first, first release: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** With the iPhone switched off, a player can finish an outing, see its XP on the Watch, open its box,
wear what came out and rub a lamp.

**Architecture:** The server gains a narrow Watch key (its own table, looked up by prefix) and an explicit
list of routes it may use, recognises the same outing from two devices by its times, and stops using Energy
readings over 72 hours old. The iPhone asks for the key and passes it on in a record of its own. The Watch
calls the server directly through one small type, and keeps finished outings on disk until they are taken.

**Tech Stack:** Swift 6.4, Hummingbird, GRDB/SQLite, SwiftUI, HealthKit, WatchConnectivity, swift-testing,
XcodeGen (`project.yml`).

**Spec:** [the Watch's own key](../specs/2026-12-26-watch-key-design.md) (**K**) and
[the first release](../specs/2026-12-26-watch-first-release-design.md) (**R**). Read both; the plan does not
repeat them.

## Global Constraints

- watchOS 11.0 and iOS deployment targets stay as in `project.yml`. No new package.
- The name and value `appWriteKey` never reach the Watch. Boundary tests that prove it stay unchanged.
- No schema number changes: Watch profile, phone profile, `RecoveryEnergyDeviceSnapshot`.
- Migration: `v92-watch-key` only, `CREATE TABLE`, no `ALTER … CHECK`.
- The text `.heartRate` appears in one Swift file under `Apps/`: `HealthKitWorkoutClient.swift`.
- No accessibility work of any kind except `.accessibilityIdentifier`.
- Player words: UK English, in a table registered with `DisplayCopyRegistry` and tested; banned whole words
  include workout, set, session, training, rep, gym, daily. No system fonts or symbols except `chevron.*`;
  use `IronroadStyle`. `typography-allowlist.txt` may only shrink.
- No secret, key text, player data or real Health figure in a log, test name or fixture.
- Swift tests: `./scripts/test.sh --scratch-path <own folder on the 1 TB drive>`; use `--filter` while
  working. App builds go through `xlock.sh` (one at a time) with DerivedData on the internal disk.
- Commit on your own branch only. Never push, merge, deploy, or touch another session's worktree.

## Review Focus

1. The Watch wakes the iPhone with no screen open: `readsOutings` must be "not known", never false. (Task 5)
2. A key replaced between a rub's first send and "Check result": one lamp gone, never two. (Task 8)
3. The Watch restarted and not yet unlocked: kept outings stay, nothing is asked for. (Task 9)
4. The run reaches the server from the Watch, is deleted, then arrives from the iPhone. (Task 3)
5. The connection moves to another player while a write is out: the answer is dropped and nothing is sent
   with the old key. (Task 6)

---

### Task 1: The Watch key on the server

**Files:** Create `Sources/IronroadServer/WatchKey.swift`, `Sources/IronroadPersistence/SQLiteWatchKeyStore.swift`,
`Tests/IronroadPersistenceTests/SQLiteWatchKeyStoreTests.swift`, `Tests/IronroadServerTests/WatchKeyTests.swift`.
Modify `Database.swift` (register v92), `AccountTableManifest.swift`, `SQLiteSignInStore.swift` (`begin`, `end`),
`SQLiteAccountCommands.swift` (`signOutEveryone`, close), `ServerConfiguration.swift` (prefix refusal,
`WATCH_KEYS_ENABLED`), `fly.toml` (the setting with its comment), and the migration tests' expected lists.

**Interfaces, produced:**

```swift
public struct WatchKey: Sendable /* redacted like PersonalKey */ {
    static let prefix = "irw1_"
    public let text: String
    static func isOne(_ header: String) -> Bool
    public static func fingerprint(of header: String) -> Data          // SHA-256
}
public struct OpenWatchKey: Sendable, Equatable {
    public let user: UserID; public let signInID: String?
    public let madeBy: Data; public let lastUsedAt: Date?
}
public protocol WatchKeyStore: Sendable {
    /// Nil if unknown, its sign-in has ended or run out, or the account is closed.
    func watchKey(fingerprint: Data, at date: Date) async throws -> OpenWatchKey?
    /// Nil if the caller's sign-in is no longer open or the account is closed. Replaces any earlier key.
    func makeWatchKey(for caller: Caller, madeBy: Data, at date: Date) async throws -> WatchKey?
    func endWatchKey(for user: UserID) async throws
    func noteWatchKeyUse(for user: UserID, at date: Date) async throws
}
```

- [ ] Tests first, one per line of K "Proof" that names making, ending or validity, plus: the row never holds
  the text; `description`, `debugDescription` and `dump` never do; a configured secret beginning `irw1_` is
  refused; v92 applies to a v91 database and to an empty one; a late sign-out of a replaced sign-in leaves the
  current key; sign-out with no sign-in open ends a shared-key row; `--all` reports how many Watch keys it
  ended.
- [ ] Run them, see them fail for the right reason, implement, run them again.
- [ ] Run the whole package suite. Commit.

### Task 2: What the key may open

**Files:** Modify `CurrentUser.swift`, `AppAuthenticator.swift` (expose the configured app-write key's
fingerprint), `ServerCallers.swift`, `PlayerRequestLimiter.swift`, `PlayerRoutes.swift`, `WebhookRouter.swift`,
`XPForecastRoutes.swift`, `ServerComposition.swift`. Create `Sources/IronroadServer/WatchKeyRoutes.swift`,
`Tests/IronroadServerTests/WatchKeyRouteTests.swift`. Extend `PlayerRouteAccessTests`, `ServerCallersTests`,
`PlayerRequestLimiterTests`.

**Consumes:** Task 1. **Produces:**

```swift
public enum WatchCost: Sendable { case ordinary, replay, hevy }
// CallerIdentifying: identify(scope:cost:watch: WatchCost?, header:) async -> CallerCheck
// CallerCheck gains .notAllowed; Caller gains `public let isWatch: Bool` (default false in its init)
// PlayerRoutes.get/post/put/delete gain `watch: WatchCost? = nil`
POST /watch/key   -> 200 {"schemaVersion":1,"watchKey":"irw1_…"} | 401 | 404 | 503
DELETE /watch/key -> 204 | 404 | 503
```

- [ ] A test that holds the exact fifteen routes of K, written out, and tries a live Watch key on every
  registered route: those fifteen get past the check, every other player route answers 403 `key_not_allowed`
  (status alone on `.bare`), the reports and the operator summary behave as with a wrong key.
- [ ] Tests: 401 for unknown and ended; 503 for a store fault and for `WATCH_KEYS_ENABLED=false`; 404 from
  both `/watch/key` routes when off; shared key changed → 401; sign-in mode `off` with a sign-in's key → 401;
  a shared header still answers 503 where the app-write key is unset; a Watch key cannot make or end one.
- [ ] Limits: 60 a minute, 10 replays a minute, 60 a day, `.hevy` 2 a minute and 30 a day, and the player's
  own as well; a Watch at its limit leaves the iPhone's shared-key requests alone. The iPhone's replay list
  test is unchanged; a second pins the Watch's.
- [ ] The three stricter bounds of K for `isWatch` callers, each with the same body accepted from the
  app-write key.
- [ ] Route count 85. Whole package suite. Commit.

### Task 3: One outing pays once

**Files:** Create `Sources/IronroadPersistence/SameOuting.swift`. Modify `SQLiteHealthActivityStore.swift`,
`SQLiteRandomEventStore.swift` (`complete` only). Tests in `SQLiteHealthActivityStoreTests`,
`SQLiteRandomEventStoreTests`, `HealthActivityRouteTests`.

**Produces**, in `SameOuting.swift`, readable across `IronroadPersistence` (the iPad work compiles against
both names): `let sameOutingSeconds: Double = 2`, and `func sameOuting(activity: ActivityType, start: Date,
end: Date, distanceMetres: Double?, for user: UserID, in db: Database) throws -> String?` returning the stored
record ID: start and end each within `sameOutingSeconds`; distances within `ActivityMatching.Rules.v1
.figureTolerance`, or missing on either side; deleted ones included; one still in the Log preferred, then the
earliest recorded.

- [ ] Tests: every server line of R "Proof" about a second copy, in both orders of arrival; the reply's
  `submissionID` equals the one sent; another player's identical outing is not matched; 2.0 s matches and
  2.1 s does not; the visitor completes from the second device's ID, and with ends 1 s apart.
- [ ] Tests: same times with 50 km and then 5 km are two outings, also when the first was deleted; 4% apart is
  one; a missing distance on either side is one; the same ID with a distance far off is still `duplicate`.
- [ ] Tests: a visit claimed by one device and claimed again by another for the same outing answers
  `duplicate` with the second caller's award ID and gives nothing twice; a claim for another outing is 409.
- [ ] The pinned 409 test changes to a different activity or different times; add one that different figures
  answer `duplicate` with the first figures.
- [ ] One log line per repeat, naming which kind; a test that it holds no ID, name or figure of the player's
  outing beyond the differences.
- [ ] Whole package suite. Commit.

### Task 4: Old Energy readings

**Files:** Modify `SQLiteRecoveryEnergyCostRevision.swift` (`cachedEnergySnapshotRow`), `SQLiteStores.swift`
(log reason), `Monitoring.swift`, `SQLiteMonitoringStore.swift`, `SQLiteRecoveryEnergySnapshotStore.swift`
(comment), `Apps/iOS/PhoneWikiScreen.swift` (guide sentence),
`docs/superpowers/specs/2026-10-05-en-multiplier-on.md`, `docs/operations/production-runbook.md`. Tests beside
the existing ones, and the three monitoring test files.

**Produces:** `let longestUsableEnergyReading: TimeInterval = 72 * 60 * 60`.

- [ ] Tests: every Energy line of R "Proof", the worked table's two rows (today's row proves the setup, the
  new row the change), and monitoring: 73 h warns, 13 days warns, 14 days and none are critical; five
  provisional scores with a 5-day-old reading warn, with none are critical.
- [ ] Whole package suite. Commit.

### Task 5: The grant, and the iPhone's half

**Files:** Create `Apps/Shared/Orchestration/WatchGrant.swift` (types, parsing, acceptance and revision rules,
tested in `Tests/IronroadAppOrchestrationTests/WatchGrantTests.swift`), `Apps/iOS/WatchGrantKeeper.swift`,
`AppsTests/iOS/WatchGrantKeeperTests.swift`. Modify `ConnectionSettings.swift` (carry, receive, answer),
`IronroadApp.swift` (install in `init`), `SettingsScreen.swift` (the switch), `CardioAwardStore.swift` (a
read of the saved switch without starting the store; tell the keeper when it changes).

**Produces:**

```swift
struct WatchGrant: Codable, Sendable, Equatable {
    enum Changes: String, Codable, Sendable { case on, off, unavailable }   // unknown text decodes as unavailable
    static let contextKey = "watchGrant"
    let schemaVersion: Int; let scope: String; let revision: Int64
    let watchKey: String?; let changes: Changes; let readsOutings: Bool?
    static func parse(_ message: [String: Any]) -> WatchGrant?
    func replaces(_ stored: WatchGrant?, currentScope: String) -> Bool
}
struct WatchGrantRequest: Codable, Sendable, Equatable {
    enum Reason: String, Codable, Sendable { case none, refused }
    static let messageKey = "requestWatchGrant"
    let reason: Reason; let revision: Int64
}
// Watch side, on ConnectionSettings:
var watchGrant: WatchGrant? { get }                                // nil unless its scope is the current one
var watchWriteConfiguration: (url: URL, key: String)? { get }
func requestWatchGrant(_ reason: WatchGrantRequest.Reason) async   // at most once a minute
```

- [ ] Package tests: every hand-over line of K "Proof" that needs no device.
- [ ] iPhone tests with a stand-in server, session and Keychain: asks once and keeps it; asks again when the
  app-write key or address changes; 404 → `unavailable`, silent; every switch line of K "Proof"; a request
  with no scene gives `readsOutings` from the saved document, and nil when it cannot be read; unpaired ends it.
- [ ] Settings row: "Watch can make changes", with "This Watch can still show your progress and get notices."
  when off and "Turning off…" until the server answers. Identifier `settings.watch-changes`.
- [ ] Both apps build; iPhone and Watch unit suites pass. Commit.

### Task 6: One way for the Watch to act

**Files:** Create `Apps/watchOS/WatchActions.swift`, `Apps/Shared/Orchestration/WatchActionCopy.swift`,
`AppsTests/watchOS/WatchActionsTests.swift`, `Tests/IronroadAppOrchestrationTests/WatchActionCopyTests.swift`.
Modify `WatchWorkoutHub.swift` (hold it; re-read helper).

**Consumes:** Task 5. **Produces:**

```swift
enum WatchNotSent: Sendable, Equatable { case noKey, changesOff, keyRefused, notAllowed, noSignal, unreachable }
enum WatchActionResult<Value: Sendable, Refusal: Sendable>: Sendable {
    case done(Value)
    case refused(Refusal)
    /// This attempt changed nothing. On a retry it says nothing about the first.
    case notSent(WatchNotSent)
    case unanswered
    /// The account moved while it was out: show nothing.
    case superseded
}
@MainActor final class WatchActions {
    init(settings: ConnectionSettings, transport: …)
    func openBox(_ workoutID: String) async -> WatchActionResult<OpenDropsResponse, BoxRefusal>        // .notReady 409, .gone 404
    func rubLamp(_ request: LampSpendRequest) async -> WatchActionResult<LampSpendResponse, LampSpendRefusal>
    func wear(itemID: String?, slot: WornSlot) async -> WatchActionResult<BagPayload, String>
    func wearBarbell(slot: …, itemID: …, copyID: …) async -> WatchActionResult<EquipmentStatePayload, String>
    func drink(_ request: ItemDrinkRequest) async -> WatchActionResult<ItemDrinkResponse, String>
    func actOnFind(id: String, request: …) async -> WatchActionResult<EquipmentDiscovery…, …>
    func answer(recordID: String, answer: ActivityAnswer) async -> WatchActionResult<ActivityAnswerReceiptPayload, QuestionSettled>
    func sendOuting(_ body: Data) async -> WatchOutingSendResult     // .taken(receipt), .alreadyHeld, .rejected, .busy, .notSent(…), .unanswered
    func completeVisit(…) async -> …
}
extension WatchWorkoutHub { func reread(_ what: Set<Reread>) async }   // .bag .equipment .skills .history .results .quests
```

(Fill the elided types from the existing client signatures; keep these names.)

- [ ] Tests: each status and URL error of R "Shape" to its result; 401 asks for a grant once, 403 never;
  account changed part-way → `superseded`; no request at all with no grant, another account's, or changes
  off; `reread` calls the models directly and never `hub.refresh()`.
- [ ] `WatchActionCopy` holds R's message table word for word; registered; passes the speech rule.
- [ ] Commit.

### Task 7: Boxes and the question

**Files:** Create `Apps/watchOS/WatchBoxScreen.swift`; bring `WatchResultBoxStore.swift`,
`LootCasketWatch.xcassets`, `LOOT_ASSETS.md` and `WatchResultBoxTests.swift` from
`origin/claude/watch-opens-boxes` without the relay. Modify `WatchWorkoutOutcomeScreen.swift`,
`WatchSkillGridScreen.swift` (entry page), `WatchActivityReceiptView.swift`, `SealedRewardReveal.swift`,
`IronroadWatchApp.swift`, `project.yml`, proof screens, and the pinned tests they change.

- [ ] Tests: R "Boxes" and "Same activity?" line by line; a shut box never shows its items; a repeat
  celebrates once; a box inside a Hevy entry opens by its own ID, then the next.
- [ ] Screen test: open a box from a result and find its items there afterwards; answer a question.
- [ ] Proof pictures at 40 mm and 46 mm: shut, opening, opened, failed, waiting question. Look at them.
- [ ] Commit.

### Task 8: Lamps, gear, finds, shakes

**Files:** Modify `WatchLampRitualStore.swift`, `WatchLampRitualScreen.swift`, `LampRitualCopy.swift`,
`WatchEquipmentScreens.swift`, `WatchEquipmentDiscovery.swift`, `EquipmentDiscoveryClient.swift` (the two
platform branches), `IronroadWatchApp.swift`, proof screens, and the pinned tests. The iPhone's relay handlers
stay.

- [ ] Tests: R "Lamps" (first send and retry apart, one test per answer), and "Gear, finds, shakes" line by
  line; a rub saved by the old build finishes under its old ID; a find's saved action survives a 401.
- [ ] Screen test: wear and take off; rub a lamp.
- [ ] Proof pictures at both sizes: wear, worn, refused, sending, drink, lamp with each message.
- [ ] Commit.

### Task 9: Outings on the Watch

**Files:** Create `Apps/Shared/HealthWorkoutMapping.swift` (moved from `HealthKitWorkoutClient.swift`),
`Apps/watchOS/WatchOutingReader.swift` (HealthKit), `WatchOutingStore.swift` (start line, kept outings, sending,
visitor's proofs), `WatchOutingViews.swift` (panel and rows), tests for each. Modify `WatchWorkoutsRootScreen.swift`,
`WatchSettingsScreen.swift`, `WatchWorkoutHub.swift`, `WatchNotificationCoordinator.swift` (open a result once),
`IronroadWatch.entitlements`, `PrivacyInfo.xcprivacy`, `project.yml`, `prepare_testflight.py`,
`verify-push-build-metadata.py` and their tests.

- [ ] First commit alone: the move. Both apps build, the iPhone's Health tests pass unchanged, and a test
  shows both apps give the same bytes for one workout.
- [ ] Tests with a stand-in Health store, clock, folder and `WatchActions`: every outing line of R "Proof".
- [ ] Release scripts refuse a Watch without its Health entitlement or either purpose string.
- [ ] Proof pictures at both sizes: panel (ask, looking, switch off on iPhone), kept rows (three reasons),
  foot line.
- [ ] Commit.

### Task 10: iPhone catches up; words and records

**Files:** `PhoneEquipmentScreen.swift` and the 15-second pass (re-read bag and equipment while either page
shows), tests; every document in K and R "Documents" and "Watch target, privacy"; `Apps/Shared/releases.json`
(two or three lines under the merge date); the roadmap (`sh-watch-opens-boxes`,
`sh-watch-progression-items`, `sh-watch-live-cardio` notes).

- [ ] Commit.

### Task 11: Prove it together

- [ ] Whole package suite; iPhone unit suite and the four release screens; Watch unit suite; Watch screen tests.
- [ ] A local server from this branch and the Watch app in a simulator: open, wear, rub, answer and send for
  real, with the iPhone app not running.
- [ ] A whole-branch review for bugs, security of the key, and the spec line by line. Fix. Run again.
- [ ] Roadmap to `branch` with evidence. Hand over. Deploying, uploading and the test evening are Ollie's go.
