# Train 00: Clear the road

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to
> implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** mend the small faults that slice 1 would trip over, let a whole workout be played against the practice server with
nobody watching, and settle now the three things that could force a redesign later: releases from this Mac, the map and the
permissions.

**After it, a player can** save a plan after changing more than one of its sets, and still have workouts scored and forecast on a
day when Hevy's exercise list cannot be read.

**Architecture:** the server faults are two small changes, one in the saved exercise list and one in the strict JSON reader; slice
1 uses the second. The practice server gains routines from the made-up library already in the tests, moved into data files so that
tests and server read the same one. Two Python programs drive that server: one holds the server and its data, one plays a workout.
The map and permission proofs live outside the app, and nothing in the app depends on them.

**Spec and programme links:** [programme](2026-12-27-train-0-programme.md), row 0.
[Design](../specs/2026-12-27-train-in-ironroad-design.md), Running ("Map") and the parts on Hevy.

**Roadmap nodes** (each connected with `claim.py --connect <id> --into sh-train-in-ironroad`, and given that node's
`releaseExemption` wording by hand in `tech-tree.json`, because `--new` does not write it; then run `build_tech_tree.py`):
`sh-train-small-faults` (new; shell, S), `qa-train-routines` (new; quality, S, depends `qa-rig`), `sh-train-watch-reasons` (new;
shell, S), `sh-train-map-proof` (new; shell, S), `pl-train-capabilities` (new; platform, S), `pl-train-release-route` (new;
platform, S). One node for each branch, because a claim names one branch and an unreleased claim stops a merge.

**Pull requests, in order**

| PR | Holds | Tasks |
|---|---|---|
| 0a | Exercise list and plan faults, server only | 1, 2 |
| 0b | Practice routines and the runner | 3, 4, 5 |
| 0c | The Watch reads the server's reason | 6 |
| 0d | Map proof: script, sheet, no app code | 7 |
| none | Throwaway archive, on a branch that is never merged | 8 |
| records | Docker, release route, the Watch key reading, and what Task 8 found | 9, 10, 11 |

0a, 0b, 0c and 0d share no file but the release log and the roadmap, so they may be built side by side. **0a merges first:** steps 8
and 9 of 0b's program need its two repairs, so 0b joins master after 0a and before those runs. 0b and 0c both build an app, so
those two builds take turns, and with slice 1's builder.

## Constraints

- No migration. No new player route: the pinned counts of 87 in `game/tests/IronroadServerTests/PlayerRouteAccessTests.swift` and
  `WatchKeyRouteTests.swift` do not move. Last migration stays `v94-random-event-seen`.
- The practice server never contacts Hevy. No Hevy key is asked for.
- `tools/qa/fixtures/` holds only real captures (`docs/operations/qa-rig.md`, "Deliberately absent"). The made-up library goes in
  `tools/qa/practice/`.
- No exercise is named in Swift or Python. The scripts choose by routine ID or by the shape of a set.
- Nothing already on this Mac is deleted: not Colima's default profile, its disk or its images. No key is made, copied, typed
  or printed by an agent.
- Set once per task shell: `N=<node-id>`, `S=/Volumes/2TB_SSD_Storage/MacOffload/Development/Scratch/ironroad/$N`. Package tests
  run as `./tools/scripts/test.sh --scratch-path "$S/spm" --cache-path "$S/cache" --filter '<suite>'`. **A filter that matches nothing
  also exits 0: read the count of tests run every time.**

## Pictures to draw first

None. No screen changes. The map sheet in Task 7 is itself the picture, and only slice 16 waits for it.

## Review focus

1. **Hevy is down and one exercise of the workout was never saved.** It must fail and be tried again, never score without that
   exercise. Task 1, `aMissingIDStillFails`.
2. **Hevy is down for days.** Every call tries again, and none waits on a failure from before. Task 1, `hevyComesBack`.
3. **The same key twice inside one changed set,** or spelled a second way with `\u`. Still refused. Task 2, `stillRefused`.
4. **A webhook that arrives again after the server restarted.** One workout, one payment. Task 4, step 7 of `play`.
5. **A 403 or 409 whose body is not the server's JSON** (a hotel's sign-in page, an empty body). Falls back to today's answer.
   Task 6, `anUnreadableRefusal`.

## Files

New
- `tools/qa/practice/routines.json`, `tools/qa/practice/exercise-templates.json`: the made-up library
- `game/tests/IronroadQATests/PracticeLibraryTests.swift`
- `tools/qa/practice_world.py`: the practice server and its data. `tools/qa/check_train.py`: plays a workout, runs one screen test
- `tools/qa/test_check_train.py`
- `app/tests/iOSUITests/PracticeServer.swift`, `app/tests/iOSUITests/IronroadPracticeRoutinesTests.swift`
- `tools/art/run_map_layout.py` (standard library only), `tools/art/run_map_proof.py` (Pillow),
  `tools/art/tests/test_run_map_layout.py`
- `design/concepts/train/map-proof/`: `pieces.json`, `sheet.png`, `growing.png`, one `.prompt.txt` for each picture

Changed
- `game/sources/IronroadPersistence/SQLiteExerciseTemplateCache.swift`;
  `game/tests/IronroadPersistenceTests/ExerciseTemplateCacheTests.swift`
- `game/sources/IronroadServer/WebhookRouter.swift` (`decodeExactJSON` :3297, `decodeFightJSON` :3282, `validateJSONShape` :3319),
  `XPForecastRoutes.swift` :185; `game/tests/IronroadPersistenceTests/XPForecastServiceTests.swift`
- `game/sources/IronroadQA/`: `FixtureCodec.swift`, `FixtureStash.swift`, `QADevRoutes.swift`, `QADevPayloads.swift`
- `game/tests/IronroadPersistenceTests/XPForecastDemoFixtureTests.swift`: reads the data files
- `game/tests/IronroadQATests/`: `QADevFixtureRouteTests.swift`, `QADevRouteAuthParityTests.swift`, `FixtureStashTests.swift`;
  `game/tests/IronroadServerTests/ProductionRouterDevRoutesTests.swift`; `Dockerfile`, one line in its `test` stage
- `app/sources/watchOS/WatchActions.swift`, `WatchOutingActions.swift`; `app/tests/watchOS/WatchActionsTests.swift`
- `app/tests/iOSUITests/IronroadWorkoutOutcomeAcceptanceTests.swift`: its connection steps move to `PracticeServer.swift`
- `docs/operations/`: `dev-server.md`, `qa-rig.md`, `testflight.md`, `production-runbook.md`; the usage text of
  `tools/scripts/linux-migration-gate.sh`; `app/sources/Shared/releases.json`; the Xcode project by `tools/scripts/regenerate-project.sh`

## Tasks

### Task 1: A saved exercise list is used when Hevy is down (PR 0a)

**The fault, read in the code.** `TemplateCacheStorage.templates(forIDs:)` (`SQLiteExerciseTemplateCache.swift` :68-85) calls
`try await refreshOnce(...)` whenever any row is 24 hours old. If Hevy refuses, it throws, though every row is there. Scoring
(`ScoringWorkoutProcessor.swift` :747) and the forecast (`XPForecastService.swift` :865) then both stop.

**Files:** `SQLiteExerciseTemplateCache.swift`, `ExerciseTemplateCacheTests.swift`, `QADevFixtureRouteTests.swift`.
**Interfaces.** Consumes: nothing. Produces the same `templates(forIDs:)`, and one more argument with a default:

```swift
public init(database: IronroadDatabase, timeToLive: TimeInterval = Self.defaultTimeToLive,
            now: @escaping @Sendable () -> Date = { Date() },
            logger: Logger = Logger(label: "ironroad.exercise-templates"),
            refresh: @escaping @Sendable () async throws -> [HevyExerciseTemplate])
```

- [ ] **Failing tests** in `ExerciseTemplateCacheTests`, with its own `TemplateCacheClock` and `CacheCallCounter`,
      `timeToLive: 300`, and a refresh that throws `HevyError.badRequest(status: 503, body: "down")` when told to:
  - `staleListIsUsedWhenHevyIsDown`: load `t1` ("Version 1") at 1,000; Hevy goes down; at 1,301
    `templates(forIDs: ["t1"])["t1"]?.title` is "Version 1", and the call count is 2.
  - `aMissingIDStillFails`: the same, asking for `["t1", "t2"]`: throws `HevyError`.
  - `hevyComesBack`: after the first test's last step Hevy answers "Version 2"; the next call, still at 1,301, gives "Version 2";
    count 3.
  - `everyWaiterFallsBack`: 20 calls at once at 1,301 with Hevy down all get "Version 1"; no more than 20 tries, no throw.
  - `cancellingIsNotHevyBeingDown`: a refresh that throws `CancellationError` rethrows it.
- [ ] **Failing test through scoring** in `QADevFixtureRouteTests`, `aWorkoutScoresFromTheSavedList`: stash the template and first
      workout, fire the webhook, wait for the runner as `stashedWorkoutScoresOnceThroughRealWebhook` does. Remove
      `FixtureCodec.exerciseTemplatesURL(in: stashDirectory)`. Advance the clock by `172_800` seconds. Stash a second workout (the
      same JSON, ID `second-workout`, dates two days later), fire, wait. Expect
      `storeSet.ingestLedger.status(workoutID: "second-workout")` to be `.completed`, and `xpAwardCount` to be higher than before
      it.
- [ ] Run `--filter 'ExerciseTemplateCacheTests|QADevFixtureRouteTests'`. Expect `staleListIsUsedWhenHevyIsDown`, `hevyComesBack`,
      `everyWaiterFallsBack` and `aWorkoutScoresFromTheSavedList` to fail with the thrown error; the other two pass already and
      hold the line.
- [ ] Implement in `templates(forIDs:)`: catch the refresh's error; rethrow `CancellationError`; if
      `ids.allSatisfy { cached[$0] != nil }`, log one `warning` "Hevy's exercise list could not be read; using the saved one" with
      the count and the age in hours of the oldest row, never the IDs, and return `cached`; otherwise rethrow. `refreshOnce` stays
      as it is, so nothing marks the old rows as fresh. A malformed row still throws, because it is read before the refresh.
- [ ] Run the same filter with `|QATemplateCacheTTLTests` added: all pass. That last suite proves a new list still counts at once
      on the practice server. Commit.

### Task 2: A plan with two changed sets is saved (PR 0a)

**The fault, read in the code, to be proved by the first step.** `PUT /forecast/plans/:planID` decodes with `decodeExactJSON`,
whose check refuses any key used twice anywhere in the document. Two entries in `overrides` both have `exerciseIndex`, so the
server answers 400. One changed set passes, which is why it was missed. If the first test passes unchanged, the fault is not real:
keep the test, drop the change to the route, and still build the reader, because slice 1 needs it.

**Files:** `WebhookRouter.swift`, `XPForecastRoutes.swift`, `XPForecastServiceTests.swift`. **Interfaces.** Produces, for slice
1's `POST /train/workouts` (the programme's list, item 12):

```swift
enum RepeatedKeys: Sendable {
    case refused          // no key twice anywhere in the document: every route today
    case betweenObjects   // never twice inside one object; the items of a list may share their keys
    case allowed          // no check: fights, the diary and content, as today
}
func validateJSONShape(_ data: Data, maximumDepth: Int = 8, repeatedKeys: RepeatedKeys = .refused) throws
func decodeExactJSON<Value: Decodable>(_ type: Value.Type, from data: Data, keys: Set<String>, optionalKeys: Set<String> = [],
                                       repeatedKeys: RepeatedKeys = .refused) throws -> Value
```

- [ ] **Failing test** in the suite "XP forecast routes" (`XPForecastServiceTests.swift` :1562), `twoChangedSets`: refresh and
      make a plan as `roundTrip` does, then `PUT /forecast/plans/<id>` with the write key and
      `{"plannedAt":"2026-10-08T17:00:00Z","timeZone":"Europe/London","refreshSource":false,"overrides":[{"exerciseIndex":0,"setIndex":0,"weightKilograms":82.5,"repetitions":8,"kind":"normal"},{"exerciseIndex":0,"setIndex":1,"weightKilograms":85,"repetitions":6,"kind":"normal"}]}`.
      Expect 200, `overrides.map(\.weightKilograms) == [82.5, 85]`, and the same two from `GET /forecast/plans`.
- [ ] **Holding test** beside it, `stillRefused`, each 400: `"setIndex":0,"setIndex":1` inside one override; a second top-level
      `"overrides"`; `"setIndex":0,"\u0073etIndex":1` inside one override; an unknown top-level key; nine levels of brackets.
- [ ] Run `--filter XPForecastRouteTests`. Expect `twoChangedSets` to fail with `badRequest` where `ok` was expected, and
      `stillRefused` to pass.
- [ ] Implement: a stack of key sets, one pushed at each `{` or `[` and dropped at its close. `.refused` keeps the one set for
      the whole document. The plan route passes `.betweenObjects`; `decodeFightJSON` passes `.allowed`. Correct the three
      comments that call the check document-wide (about :851, :2111 and :3271).
- [ ] Run `--filter 'XPForecastRouteTests|DiaryRouteTests|FightRouteTests|PlayerRouteAccessTests'` and read the count. Commit. Add
      the release lines, open PR 0a, review once, merge.

### Task 3: The practice server holds routines (PR 0b)

**Files:** the two `tools/qa/practice/` files, `FixtureCodec.swift`, `FixtureStash.swift`, `QADevRoutes.swift`, `QADevPayloads.swift`,
`XPForecastDemoFixtureTests.swift`, the QA tests, `ProductionRouterDevRoutesTests.swift`, two documents. **Interfaces.** Produces:

```swift
// FixtureCodec
public struct RoutineFixture: Codable, Sendable, Equatable {       // keys "routines" and "routine_folders", as Hevy's own pages have them
    public let routines: [HevyRoutine]; public let folders: [HevyRoutineFolder]
}
public static let routinesFileName = "hevy-routines.json"
public static func encode(_ routines: RoutineFixture) throws -> Data
public static func decodeRoutines(_ data: Data) throws -> RoutineFixture   // no routines: throws FixtureCodecError.emptyRoutineLibrary (new)
public static func routinesURL(in directory: URL) -> URL
// FixtureStash
@discardableResult public func storeRoutines(_ routines: RoutineFixture) throws -> URL
@Sendable public func routineLibrary(fetchedAt date: Date) async throws -> HevyRoutineLibrary   // the file if there, else empty as today
// QADevPayloads
public struct QAStashedRoutinesPayload: Codable, Sendable, Equatable { public let count: Int }
```

`PUT /dev/hevy/routines`: the webhook secret, a `RoutineFixture`, at most `maximumRoutinesBodyBytes` (4 MiB). 200 `{"count":8}`;
401, 400, 413 and 503 exactly as `PUT /dev/hevy/exercise-templates` (`QADevRoutes.swift` :403). It always replaces the whole
library.

- [ ] Write the two data files once, by a throwaway test that encodes `library`, `folders` and `templates` from
      `XPForecastDemoFixtureTests` (:41-160) with `FixtureCodec`'s encoder settings (pretty, sorted keys). Then delete those Swift
      values and load the files through `#filePath`, with a small private `Decodable` for the two keys, because
      `IronroadPersistenceTests` does not link `IronroadQA`.
- [ ] Prove the move changed nothing: `--filter XPForecastDemoFixtureTests` passes **without**
      `IRONROAD_REGENERATE_XP_FORECAST_FIXTURES`, and `git diff --stat app/sources/iOS/XPForecast/DemoFixtures` is empty.
- [ ] **Failing tests**
  - `PracticeLibraryTests` (skips when `tools/qa/practice` is absent, as `CommittedFixturesTests` does for its folder): 8 routines, 2
    folders, 18 exercises; every `exercise_template_id` in a routine is in the list; IDs are unique; the library holds at least
    one weighted, one repetitions-only, one timed and one distance set, a warm-up, a repetition range, a superset and a routine
    with no weights.
  - `FixtureStashTests.routinesStoreAndReadBack`: stored, then `routineLibrary(fetchedAt:)` gives the same routines and folders
    and that date. `QAServerConfigurationTests` :172-174 stays green: with nothing stored it is still empty.
  - `QADevFixtureRouteTests.stashedRoutines`: 200 and `count == 8`; a second PUT of one routine leaves exactly one;
    `{"routines":[],"routine_folders":[]}` is 400; no key is 401 and writes no file.
  - The pins: `routes.count == 12` (`QADevRouteAuthParityTests` :90); `(.put, "/dev/hevy/routines")` added to
    `ProductionRouterDevRoutesTests`.
- [ ] Run `--filter 'IronroadQATests|ProductionRouterDevRoutesTests'`. Expect a build failure:
      `type 'FixtureCodec' has no member 'routinesFileName'`.
- [ ] In the Dockerfile's `test` stage add `COPY tools/qa/practice ./tools/qa/practice` beside the other `tools/qa/` lines. Its own comment asks for
      this, and without it `XPForecastDemoFixtureTests`, which now reads the files, fails in the Linux image.
- [ ] Implement, run, all pass. Documents: `dev-server.md` "eleven" becomes "twelve"; `qa-rig.md` "Eight authenticated" becomes
      "Twelve", its table gains the row, and "Fixture data invented by an implementer" gains: "The routines in `tools/qa/practice/` are
      made up, and say so; nothing scores against them as an expected answer." Correct the two "eleven" comments in
      `QADevRoutes.swift` (:15, :28). Commit.

### Task 4: A program that plays a whole workout (PR 0b)

`tools/qa/check_workout_phone.py` runs everything when it is imported, so nothing can be shared from it. It stays as it is.

**Files:** `tools/qa/practice_world.py`, `check_train.py`, `test_check_train.py`. Standard library only. **Interfaces.** Produces,
for every later slice:

```python
# practice_world.py
def perform(routine: dict, templates: dict[str, dict], workout_id: str, ended_at: datetime, strength: float = 1.0) -> dict
    # A Hevy workout one hour long. Weights are weight * strength, to the nearest 2.5 with halves rounded up, as Swift's
    # .rounded() does (Python's round() sends half of them down). A repetition range uses its lower end. Exercises marked
    # is_custom are left out, as in the demo's own history. IDs are lower case.
def history(library: dict, templates: dict, now: datetime, weeks: int = 8) -> list[dict]
    # Oldest first. Each week, 0, 1, 3 and 5 days in: the first four routines of the file. Strength 0.82 + week * 0.022. All end before now.
def setup_code(url: str, credentials: dict[str, str]) -> str       # calls encode() in tools/connection/setup_code.py
class PracticeWorld:                                                # used with `with`; start and stop keep the port, keys and data folder
    def __init__(self, server: Path, certificate: Path, key: Path, settings: dict[str, str] | None = None)
    url: str; credentials: dict[str, str]                           # read, write, notify, webhook: fresh for each world
    def start(self) -> None; def stop(self) -> None
    def request(self, path: str, method: str = "GET", value: object = None, credential: str | None = None) -> tuple[int, object]
    def seed(self, weeks: int = 8) -> None                          # exercise list, routines, then the history through the real webhook
    def send(self, workout: dict) -> dict                           # stash, webhook, wait for `completed`, return GET /workouts/<id>
```

The server's settings are those of `check_workout_phone.py` (:148-155), with `WORKOUT_XP_FINALIZATION_POLICY=immediateNeutral`;
`settings` adds to them, so slice 1 can pass its own switch. The data folder and logs are temporary, private (0600) and removed on
every way out.

`check_train.py play --server B --certificate C --key K [--routine ID]`. The default is the first routine in the file with a
weight on every set. It prints one line a step:

1. Start and seed. Every one of the 32 past workouts reaches `completed`, and `GET /skills` has XP. `POST /forecast/routines/refresh?timeZone=Europe/London` lists 8 routines.
2. `GET /forecast/routines/<id>?plannedAt=<now + 60 s>&timeZone=Europe/London&energy=normal`: every exercise has its sets, and
   `session.xp > 0`.
3. Do it: a workout built from **that answer's** exercises and sets, not from the file, ending now.
4. `send` it. `totalXP > 0`, every exercise and set comes back, and the skills paid are those the forecast named.
5. `totalXP` is within 1 per cent of `session.xp`; both are printed. If the first run differs by more, find out why and write it
   here before changing the figure. Slice 1's live XP rests on this agreement.
6. Stop the server and start it. `/skills` and the workout are the same as before.
7. Send the same webhook again and wait. `/workouts` holds that ID once, and `/skills` has not moved.
8. Hevy is down: remove `exercise-templates.json` from the stash folder, move the practice clock on two hours
   (`POST /dev/clock/advance`, `{"seconds":7200}`) and send another workout ending at the clock's new time. It scores. (Before Task
   1 it does not.) The two hours keep it clear of step 4's workout, which slice 1 will treat as the same lift if they overlap.
9. A plan with two changed sets is saved and read back.

`check_train.py phone --test <Class/testName> --simulator <id> --derived-data D --output-prefix P` and the three options above:
seeds, then runs one named screen test with `test-without-building` and `TEST_RUNNER_IRONROAD_PRACTICE_SETUP_CODE`, `…_CONTROL`
and `…_CONTROL_KEY`. The control is a second HTTPS listener on 127.0.0.1 with the same certificate; `POST /server/stop`,
`/server/start` and `/hevy/down` with that key, 204 each. The simulator's name must start with `qa-train-`, `sh-train-` or
`nt-train-` (slice 11's nodes), and the refusal names all three, so that every slice's own simulator passes and nobody else's does; `Secrets/worlds.json` must be absent, the app is
uninstalled first, and exactly one test must have run and passed.

- [ ] **Failing tests** in `test_check_train.py` (no server, simulator or network). No gate runs the tests in
      `tools/qa`, so run them by hand, and write the line in `qa-rig.md`:
      `python3 -m unittest discover -s tools/qa -p 'test_check_train.py'`
  - `test_performs_a_routine_as_planned`: two exercises, one custom: one is left; 80 kg at 0.82 gives 65.0, and 122.5 kg at 0.5
    gives 62.5, not 60; a range of 8 to 10 gives 8; the end is one hour after the start; a distance set keeps its metres and
    seconds.
  - `test_history_is_in_order_and_past`: 32 workouts, ends rising, the last before `now`, IDs unique, lower case and without `/`.
  - `test_setup_code_carries_what_the_app_reads`: decoded, `v` is 1, `u` the address, `r`, `a` and `n` the read, write and notify
    keys each in its own place, and the webhook secret is nowhere in it.
  - `test_the_world_is_removed_after_a_failure`: a fake process that ends early raises `SystemExit`, and its folder is gone.
  - `test_one_passing_case_is_required`: 0 run, 2 run, 1 skipped, 1 expected failure and another test's name are each refused.
  - `test_the_control_needs_its_key`: no key gives 401 and does not call stop.
  - `test_only_a_train_simulator_is_used`: "qa-train-routines iPhone", "sh-train-run iPad" and "nt-train-lock-screen iPhone" pass;
    "iPhone 17 Pro" is refused.
- [ ] Run. Expect `ModuleNotFoundError: No module named 'practice_world'`. Implement and run again.
- [ ] Join master, with PR 0a in it. Make the practice certificate if there is none (`./tools/scripts/make-qa-certificate.sh`), build
      `swift build --product ironroad-qa-server --scratch-path "$S/spm"`, and run `play` three times. Paste one run's lines into
      the pull request. Then, in a second worktree of this branch, put back the old `SQLiteExerciseTemplateCache.swift` and the
      plan route's old call, uncommitted, build there and run it: steps 8 and 9 must fail. That is the proof that both faults
      were real. Remove that worktree.
- [ ] `qa-rig.md` gains "Play a whole workout": both commands, what each step proves, and that history older than the database
      earns XP but no Kinetics, because a new database pays those only from the day it was made. Commit.

### Task 5: The practice routines reach the phone (PR 0b)

**Files:** `PracticeServer.swift`, `IronroadPracticeRoutinesTests.swift`, `IronroadWorkoutOutcomeAcceptanceTests.swift`, the
project. **Interfaces.** Produces:

```swift
struct PracticeServer {
    let setupCode: String
    init(environment: [String: String] = ProcessInfo.processInfo.environment) throws   // throws XCTSkip when nothing is set
    @MainActor func connect(_ app: XCUIApplication, in test: XCTestCase) throws         // Settings, Connection, one paste, then a fresh start on Home
    func stop() async throws; func start() async throws; func takeHevyDown() async throws
}
```

- [ ] Move the body of `pointAppAtLocalServer()` (`IronroadWorkoutOutcomeAcceptanceTests.swift` :644-687) and
      `revealConnectionControl` into `connect`; the old function calls it. The small helpers they use (`element`, `button`,
      `isInView`) and `AcceptanceFailure` are private to that class: give `PracticeServer` its own, with an error of its own. The
      old test keeps setting its `isConfiguringConnection` round the call. Three rules stay: no screenshot while the code is
      on screen, a fresh start afterwards, and the check that no Connect pill is left.
- [ ] **Test** `testPracticeRoutinesReachThePlanner`: connect; tap `phone.home.forecast.toggle`, `phone.home.forecast.set-up`,
      `phone.forecast.plan.add`; wait 15 s for `phone.forecast.picker`; type the first routine's title into
      `phone.forecast.picker.search`; `phone.forecast.picker.routine.<id>` appears. The ID and title come from
      `IRONROAD_PRACTICE_ROUTINE_ID` and `…_TITLE`, which the runner reads from the file and passes on with Xcode's
      `TEST_RUNNER_` prefix.
- [ ] Prove that it can fail: run it once with `--no-routines` (the runner skips that PUT). It must fail at the last wait. Then
      run it properly.
- [ ] Regenerate the project. Build for testing into `~/Library/Caches/ironroad-qa-train-routines` on a simulator named
      `qa-train-routines iPhone` (iPhone 17 Pro, iOS 27), trust the certificate on it, run `phone`. Run `check_workout_phone.py`
      once too, because its connection steps moved.
- [ ] `./tools/scripts/test.sh` whole, then open PR 0b, review once, merge.

### Task 6: The Watch can read why it was refused (PR 0c)

**What is true today.** `WatchActions.send` turns every 403 into "not allowed" before the action is asked, and keeps only the
status of any other answer. The server's one 403 today is `key_not_allowed` (`PlayerRoutes.swift` :85), and today's actions name
the 409s they need, so no player sees a wrong message. Slice 8 adds refusals with names of their own, which would be lost. This is
groundwork: nothing on screen changes, and it has no release line.

**Files:** `WatchActions.swift`, `WatchOutingActions.swift`, `WatchActionsTests.swift`. **Interfaces.** Produces:

```swift
/// What the server said when it refused, as it said it.
struct ServerRefusal: Sendable, Equatable {
    let status: Int
    let code: String?; let message: String?; let reason: String?    // nil when the body is not the server's own error
    let body: Data                                                  // for a refusal that carries more, such as slice 1's
    init(status: Int, body: Data)
}
// WatchActions
func send<Value: Sendable, Refusal: Sendable>(_ request: @MainActor (Way) async throws -> Value,
    refused: (_ error: any Error, _ answer: ServerRefusal?) -> Refusal?) async -> WatchActionResult<Value, Refusal>
```

- [ ] **Failing tests** in `WatchActionsTests`, each through `send` with a `Refusal` of `String`:
  - `aNamedRefusalReachesTheAction`: 403 `train_off`, and 409 `other_copy` with reason `same_lift`, reach the action with status,
    code, message and reason.
  - `aShutRouteIsNeverTheActions`: 403 `key_not_allowed` gives `.notSent(.notAllowed)` and the action is not asked. The existing
    `notAllowed` stays green for all.
  - `anUnreadableRefusal`: 403 with `<html>` and 403 with nothing give `.notSent(.notAllowed)` when the action answers nil; 409
    with the same gives `.unanswered`.
  - `aRefusalIsTheLastAnswer`: a request whose client sends twice hands over the second answer's words, not the first's.
- [ ] Run the Watch unit tests on a simulator named `sh-train-watch-reasons Watch`:
      `xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch -destination "id=<it>" -derivedDataPath ~/Library/Caches/ironroad-sh-train-watch-reasons -clonedSourcePackagesDirPath "$S/packages" -resultBundlePath "$S/watch.xcresult" -parallel-testing-enabled NO -only-testing:IronroadWatchTests test`.
      Expect `cannot find 'ServerRefusal' in scope`.
- [ ] Implement. `Wire.Ending.answered` carries a `ServerRefusal`. In `send`: 401 as today; 403 with `key_not_allowed` as today;
      any other 403 asks `refused`, then falls back to `.notSent(.notAllowed)`; everything else as today. Callers that read
      `status` read `answer?.status`. In `WatchOutingActions.swift` delete `LastReply`, `TooSoon` and `client(noting:)`; a 400
      waits when `answer?.reason == "occurred_in_the_future"`.
- [ ] Run again: all pass, with `WatchOutingActionsTests` and `WatchEquipmentDiscoveryTests` unchanged. Build the iPhone app too,
      since it embeds the Watch. Open PR 0c, review once, merge.

### Task 7: The map proof (PR 0d)

Two looks were rejected: a route laid over a finished picture, and blank parchment. The question for Ollie is only this: **can the
country be arranged round any road and still look drawn?** The concept (`design/concepts/train/art/runmap.png`) is one road placed
by hand.

**Interfaces.** Produces for slice 16 the rules below and the picture that its Swift version is held against:

```python
# run_map_layout.py: numbers only, so the test gate needs no Pillow. A page is 1,000 units wide and 790 high.
def demo_routes() -> dict[str, list[tuple[float, float]]]      # metres east and south; built from sums, never a real place
def road(points, height=790) -> Road                           # thinned, smoothed, fitted, second passes joined
def arrange(road: Road, seed: int, levels: list[float]) -> Layout   # .water .bridges .mountains .trees .rocks .ground .level_mountains
def faults(road: Road, layout: Layout) -> list[str]            # empty when every rule below is kept
```

**The rules.** Road 16 units wide; margin 120. Thinned to 600 points at most, then two rounds of corner cutting. Road within 24
units of earlier road for 80 units or more is the same road, drawn once and inked deeper. Order: road, level mountains, water,
large mountains, trees, rocks, low ground. A mountain clears the road by 16 units. A tree's foot clears it by 20, and a tree may
hide at most 48 units of road. Water meets the road only under a bridge of 90 units or less, or it is not placed. No square of 200
units is empty. Pieces further down the page are drawn later. The same seed gives the same land. A level is a mountain with a
flag on its summit and its name lettered on or beside the rock: brown while it waits, red once reached.

**Twenty routes:** ring; long thin loop; out and back; figure of eight; 12 laps of a 400 m track; 1 km stub; straight 5 km canal;
canal with one bend; city blocks; hairpins up a hill; spiral; lollipop (a stem, then a loop); star of five short spurs; coast path
with small wiggles; two parks joined by a street; a square of 200 m; a route that crosses itself six times; the ring with 8 m of
GPS noise; the stub with 8 m of noise; the city blocks with a 900 m tunnel joined straight.

- [ ] **Failing tests** in `test_run_map_layout.py`: `test_every_route_keeps_every_rule` (`faults` is `[]` for all 20, seeds 1 to
      3); `test_faults_can_be_found` (a mountain moved on to the road, a removed bridge, and all scenery removed each give their
      own fault); `test_out_and_back_is_drawn_once` (2,000 m gives road drawn 1,000 m long, within 5 per cent);
      `test_same_seed_same_land`; `test_levels_stand_beside_their_distance` (within 180 units, on the page, names not
      overlapping).
- [ ] The test finds the module by putting `tools/art` on `sys.path`, as `test_blender_rig.py` does for its own. This Mac's
      `python3` has no pytest, and a checkout has no `.venv` until `./tools/scripts/test-python.sh` has made it: run that once, then
      `cd tools/art && ../../.venv/bin/pytest tests/test_run_map_layout.py -q`. Expect `No module named 'run_map_layout'`.
      Implement, run, then the whole of `./tools/scripts/test-python.sh`.
- [ ] Cut the pieces from `app/sources/iOS/WorldMapAssets.xcassets/WorldMapParchment.imageset/WorldMapParchment.png` (1086 by 1448),
      never the castle, the gate, the camp or the painted road. At least 4 mountains (three from the snowy range along the top,
      one from the crag at the right, about x 930 to 1060, y 250 to 370), 4 trees and clumps (the pines at the right edge, about y
      410 to 500, stand clear), 3 rocks, a reed bed and water. Boxes and hand-drawn outlines go in `pieces.json`. Edges follow the
      drawing's own ink line, with no oval fade and no square of ground round a piece. Ink all of them to the brown of
      `runmap.png`.
- [ ] `run_map_proof.py --out design/concepts/train/map-proof`, run with a Python that has Pillow (this Mac's `python3` has
      12.1.1; it is not added to the gate). It draws `sheet.png`, five across and four down, each 800 by 632, with a plain name
      under it and the first 60 per cent in the red of board 02; and `growing.png`: ring, city blocks and lollipop at 25, 60 and
      100 per cent, with two level mountains, flagged and named, one brown and one red. Red ink stays inside the
      road and goes behind trees and between a bridge's rails.
- [ ] Look at every picture at full size beside `runmap.png` and board 02. Reject your own work and mend it when: a piece has a
      visible cut edge; land looks like stickers in rows; a level's name cannot be read; a mountain stands in water or on
      the road; the road does not sit in the land; the eye finds the pattern repeating; the page is mostly parchment; a small loop is a blot; or red shows outside the
      road. Say in the pull request which routes were hardest and what was changed for them.
- [ ] `python3 tools/art/validate_art.py` prints "all rows pass". Send Ollie the sheet with one question: "Does this look like a
      map somebody drew of that run?" Recommended if yes: slice 16 as planned. If no: the plain route only with their agreement,
      or version 2. Write their words in `design/concepts/train/README.md`. Until they answer, slice 16 is open and nothing else
      waits. If fewer than 17 of 20 pass your own list after two honest attempts, send what there is and say so. Merge PR 0d.

### Task 8: A throwaway archive that proves the permissions

The branch is `claude/throwaway-train-permissions`, in the worktree `Worktrees/ironroad/pl-train-capabilities`. It is never merged,
nothing from it is delivered to TestFlight, and its pull request is never opened. Claim the node on it, or the guard refuses the
edits, and send the claim to master with `push_roadmap_to_master.sh`. Permissions enter the real app only in the slice that uses them.

- [ ] In that worktree add to `project.yml`, and regenerate:

| Where | Key | Value |
|---|---|---|
| iPhone | `NSSupportsLiveActivities` | `true` |
| iPhone | `UIBackgroundModes` | `remote-notification`, `location`, `bluetooth-central` |
| iPhone | `NSLocationWhenInUseUsageDescription` | Ironroad uses your location during a run to measure it and draw its map. It stays on your devices. |
| iPhone | `NSBluetoothAlwaysUsageDescription` | Ironroad joins a rower, treadmill or bike to read its distance. |
| iPhone, Watch | `INFOPLIST_KEY_NSHealthUpdateUsageDescription` | Ironroad saves the workouts you record with it to Apple Health. |
| Watch | `WKBackgroundModes` | `workout-processing` |
| Watch | `UIBackgroundModes` | `remote-notification`, as now |
| Watch | `NSLocationWhenInUseUsageDescription` | the iPhone's words |

- [ ] Put one minimal Live Activity in the existing `IronroadSkillsWidget` extension: `@main struct IronroadWidgets:
      WidgetBundle` holding today's widget, its kind string unchanged, and an `ActivityConfiguration`. The app starts at iOS 18,
      so it needs no `if #available`. Six bundles must stay six. None of these keys needs a new entitlement or a change to the
      App ID.
- [ ] Archive with a driver kept in `$S`, not committed: it imports `archive_command`, `audit` and `export_options` from
      `tools/scripts/prepare_testflight.py`, because `prepare` itself always builds `origin/master`. Build number `9999`, which no
      upload uses. Keep the archive in `$S`, never in the release scripts' own run folder, where they read the last number used.
      Expect `audit` to pass: six bundles, right team, Health purpose strings present.
- [ ] Read the built `Info.plist` files back with `plutil -p` and compare with the table.
      `verify-push-build-metadata.py --baseline-info` refuses new keys on purpose: list what it names, for slices 6, 8, 11 and 14.
- [ ] Apple's own answer, on this Mac, whose Admin key can now sign. The driver exports the archive with `export_options`,
      `-allowProvisioningUpdates` and what `testflight_upload.credentials(repo=…).arguments()` gives, then runs `xcrun altool
      --validate-app <ipa> --api-key <id> --api-issuer <id> --p8-file-path <path>`, filling those three from the same
      `credentials` and never printing them. This checks the app and delivers nothing. **Test the test first:** a second archive
      with `workout-processing` in the *iPhone's* `UIBackgroundModes` must be refused (error 90112, reported by three other
      projects). If Apple's check lets it through, the check proves nothing: record "signed and audited; Apple's acceptance is
      first known at slice 6's upload" and go on.
- [ ] Write what was accepted, word for word, in `docs/operations/testflight.md` under "Permissions for Train", in the records
      pull request. Then, in this order: remove the worktree by its exact path with `git worktree remove`, because the teardown
      keeps one that is not merged; run `claim.py pl-train-capabilities --teardown` from the records branch, for `$S`; delete
      the local and pushed branch by name; release the node `done`, with that section as its evidence.

### Task 9: Docker for the release checks, beside the old one

Tasks 9, 10 and 11 are the records pull request, on the node `pl-train-release-route`.

Colima's own profile on the M5 Mac mini has a full 20 GB disk, so its Docker does not start. Clearing it is Ollie's to say. A
separate profile was tried on 27 December and works.

- [ ] `colima start ironroad --activate=false --cpus 4 --memory 8 --disk 20 --mount /Volumes/2TB_SSD_Storage/MacOffload:w`, then
      `export DOCKER_HOST="unix://$HOME/.colima/ironroad/docker.sock"` in that shell only. `~/.colima/_lima/_disks` already points
      at the SSD: check that the new data disk is there. The machine's own disk stays internal, in
      `~/.colima/_lima/colima-ironroad` (20 GB at most; only what is used is taken): read its size with `du -sh`, and report the
      path and size.
- [ ] `docker version` names a server. `./tools/scripts/linux-migration-gate.sh --work-dir "$S/linux-gate"` ends "Linux migration gate
      passed."; keep the SQLite line it prints (3.37.2). Do not set `DOCKER_CONTEXT`.
- [ ] For a release's boot check the same profile runs with one processor: `colima stop ironroad`, then the start line with
      `--cpus 1`. `docker info --format '{{.NCPU}}'` prints 1. `snapshot_rehearsal.py` will warn that Docker's disk is internal,
      because it looks at the socket; the data disk is not.
- [ ] Write these lines in `production-runbook.md` beside the 1 TB Mac's, and correct the three places that say
      `DOCKER_CONTEXT=colima` for the Mac mini: about :801 and :806 there, and the usage text of `linux-migration-gate.sh`
      (:30). When the slice is released, stop the profile and keep it: slices 1, 5, 6, 9 and 10 need the gate. Nothing in the default
      profile is touched. Check: `colima list` still shows `default`, 20 GiB.

### Task 10: The release route

Ollie made this Mac, the M5 Mac mini, a team key with the Admin role on 27 December 2026. The archive that Apple had refused then
exported at once, signed for the store. Nothing has been uploaded from here with it yet. Nothing is asked of Ollie.

- [ ] `testflight.md` :65-71 already says this, in an edit that was not committed when this plan was written. Read what master
      has; if the edit is not there, make it in the records pull request. Add: a run can only be resumed on the Mac that started
      it.
- [ ] Task 8's export is this Mac's proof: it ends with an `.ipa`. `make check-auth` is no proof, because it passed with the
      refused key too. If the export says "Cloud signing permission error", stop and say so, and slice 1 goes from the Mac with
      the 1 TB drive.
- [ ] `production-runbook.md`, "A release in 20 minutes": name both Macs. This one first, with Task 9's Docker lines and no
      `COLIMA_` exports; the Mac with the 1 TB drive if this one's upload fails, started afresh there and never resumed. The
      first upload from here is slice 1's release, whose receipt says which Mac sent it.

### Task 11: Has the Watch's own key worked in ordinary use?

Server v42 has given Watches their own key since 14:14:47 UTC on 27 December 2026. No line in the log names a Watch. The one
record is `watch_key.last_used_at`, written at most once a day when a request with that key passes.

- [ ] On the private copy that this slice's own release rehearsal downloads (`ironroad-<label>.attempt-N.rehearsal.sqlite`), and
      nowhere on the live machine:
      `sqlite3 -readonly <copy> "SELECT datetime(created_at,'unixepoch'), datetime(last_used_at,'unixepoch') FROM watch_key;"`.
      Never select `key_hash`, `made_by` or `user_id`.
- [ ] In the live log, for as far back as it goes: `fly logs -a ironroad --no-tail`, looking for "Could not look up a Watch's
      key", "Could not note that a key was used" and "An outing already recorded was sent again".

| Reading | Meaning | Do |
|---|---|---|
| No row | No iPhone has asked: build 3611 is not on it yet, or the switch is off | Say so to Ollie in one line; read again at slice 1's release |
| Made, never used | The key was given and no request of the Watch's has passed | Look for 401 and 403 on this account before slice 8 |
| Used after it was made | The key works in ordinary use | Slice 8 may rest on it |

- [ ] A new key replaces the row, so a recent `created_at` with no use proves nothing about the earlier one. Write the reading and
      its date in `docs/superpowers/plans/2026-12-26-watch-phone-off-test-evening.md` and on `sh-watch-first`. It does not stand
      in for that evening: it cannot tell whether the iPhone was near.

## Server, storage and release notes

- Migration: none. Player routes: 87, unchanged. Practice routes: 11 become 12. Switches: none.
- One release, server only, after 0a, 0b and 0c are merged. The app gains nothing a player can see, so it goes with slice 1; the
  two release lines are then read in the app.
- Rehearse from this Mac with Task 9's profile, which also proves that half of the route. Then: `/health` is 200, the player
  routes answer 401 without a key, and the log has no "could not be read; using the saved one" line in the first hour unless Hevy
  is really down. The way back is the image before.
- `releases.json`, in the entry of the day PR 0a merges:
  - "Saving a plan after changing more than one set now works."
  - "Workouts and forecasts carry on when Hevy's exercise list can't be reached."
- `shipped.py` with the server's commit moves `sh-train-small-faults`. `sh-train-watch-reasons` is released `merged` and goes with
  slice 1's app. The other four are released `done`: no player receives them.
- Internal storage: Colima's machine disk (Task 9), and the app builds in `~/Library/Caches/ironroad-<node-id>`, which each node's
  teardown clears.

## Hands-on list

Nothing new. Task 11 is read from the server; the phone-off evening stays as it is.

## Left for later

- The first upload from this Mac: slice 1's release.
- The keys of Task 8 in the real app: slices 6, 8, 11 and 14, each with its feature.
- The refusals that `SkillsAPIClient` turns into plain `unauthorised` or `conflict`: slice 1, with the first route that names one.
- Whether the map grows without jumping, follows a known route, and is sharp on an iPad: slice 16.
- Clearing Colima's old images: Ollie's decision, and nothing waits for it.
