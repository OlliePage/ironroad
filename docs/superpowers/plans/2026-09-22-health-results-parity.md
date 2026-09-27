# Health Results Parity (Stage 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to carry out this plan task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An Apple Health award from `POST /awards/derived` opens and finishes the same result a Hevy workout gets, in the same transaction:
- the same per-skill congratulations, result push and inbox card on phone and Watch, under the same preference switches;
- the same reward rolls on the same odds.

No Energy row is written, no retrospective notices are created, and a Hevy workout's outputs stay byte-for-byte unchanged.

**Architecture:** `SQLiteDerivedAwardStore.record` keeps its single writer transaction. Inside it, the store:
1. Draws rewards through a new pure `SessionRewardDraws`, which the Hevy processor also uses after a no-behaviour-change extraction.
2. Stores the nine unit rolls, so replay can materialise the session drops.
3. Writes the equipment drop, pets and clue scroll.
4. Opens a pending `game_event` shell with `source = 'healthKit'`.
5. Finishes that shell with the existing `SQLiteWorkoutOutcomeFinalizer`, which now takes a source. The Energy input is a neutral outcome built in memory, not read from the database.

A `v42` rebuild widens `game_event.source`. Equipment visibility and replay learn to treat "no Energy row" as terminal, as pets and session drops already do.

**Tech Stack:** Swift 6, GRDB/SQLite, Hummingbird, Swift Testing, SwiftUI (Watch copy only).

**Spec:** `docs/superpowers/specs/2026-09-22-source-neutral-outcomes-design.md` (Stage 1 only; decisions A and B are binding).

---

## Findings that settle the design (with evidence)

**1. Rolls, and how they reach replay**
- `ScoringWorkoutProcessor.swift:775-835` draws in this fixed order, all from the injectable `dropRoll: @Sendable () -> Double` (`:498`, default `Double.random` at `:508-517`):
  - the equipment roll (`:778-784`, via `WorkoutDropTable.roll`, `Equipment.swift:237-257`);
  - one pet roll per skill with base XP, in `Skill.allCases` order (`:801-804`);
  - nine unit rolls (`:820-826`): seven for the `SessionDropTable.default` entries (`SessionDrops.swift:90-117`), one fragment-set pick, and the clue-scroll roll (`:833-835`, via `ClueScrollRules.chance`, `ClueScrolls.swift:177-180`).
- The pet odds (`SkillPets.chance`) are applied inside `writeSkillPetDrops` (`SQLiteSkillPetStore.swift:125-178`).
- In the production commit, `writeSessionDropRolls` runs before `performReplay` (`SQLiteStores.swift:694-697`). Replay then materialises session drops from those stored rolls (`SQLiteProjectedSessionDrops.swift:36-53`) — except for derived IDs, which it skips (`SQLiteProjectionStore.swift:230`).
- Simply removing that skip would be wrong. A derived award with no stored rolls would get seeded rolls written and drops minted (`SQLiteProjectedSessionDrops.swift:41-44, 110-112`), i.e. retroactive luck for every past Health award.
- **Fix:** reconcile a derived ID only when it already has `session_drop_roll` rows. The replay base already exists: `Projection.swift:624-625` records `unmodifiedBaseXP = award xp`.
- Evidence-bound rules:
  - Clue-scroll judging reads sets only through `ClueScrollSession.from(workout:)` (`ClueScrolls.swift:206-220`).
  - The barbell tag (`ScoringWorkoutProcessor.swift:954`) only changes XP modifiers, never odds.
  - A Health session therefore judges with an empty session and matches no set or volume scroll.

**2. Energy (decision: a source-aware finaliser precondition, no Energy rows)**

The finaliser needs a `recovery_energy_xp_outcome.event_schema_version` marker (`SQLiteWorkoutOutcomeFinalizer.swift:69-98`), set only by Hevy's shell writer (`SQLiteStores.swift:818-829`). The obvious alternative — a zero-cost debit plus a neutral outcome row — would not change anyone's Energy balance, but it would change Energy data:
- **Phone Energy ledger:** the debit feed `GET /energy/workout-debits` (`SQLiteRecoveryEnergyWorkoutDebitStore.swift:55-122`) goes into the phone's Energy ledger as a `.workout` event (`Apps/iOS/RecoveryEnergyStore.swift:362-395`, `RecoveryEnergy.swift:176-186`). That adds a visible Energy log entry and advances the debit sequence and cursor.
- **Adventure Log:** history left-joins the debit (`SQLiteWorkoutHistoryStore.swift:103-121, 190-193`), so Health rows would gain Energy context there.
- **Documented invariant:** it breaks `Projection.swift:323-327` ("no `recovery_energy_xp_outcome` row is ever written for a derived award").
- **What is *not* affected:** there is no rest-day detection anywhere (checked with grep), sleep restoration does not read workouts (`RecoveryEnergy.swift:498-535`), and the XP multiplier reads only the outcome row.

So the finaliser instead branches its eligibility check on source, and the terminal Energy is the existing neutral payload built in memory (`RecoveryEnergyXPRules.normalMultiplier` is 1/1 by precondition, `RecoveryEnergyXP.swift:89`).

Two consequences follow:
- Equipment visibility uses an INNER JOIN on the outcome row (`SQLiteEquipmentStore.swift:57-65, 105-111`). It must become a LEFT JOIN with `COALESCE(status,'terminal')`, which is exactly what pets (`SQLiteSkillPetStore.swift:41-56`) and session drops (`SQLiteSessionDropStore.swift:51-57, 150-155`) already do. Hevy drops always have an outcome row, so Hevy results are identical.
- Otherwise a Health-won barbell would be invisible, and not treated as owned, so a second drop would violate `PRIMARY KEY (user_id, item_id)` and roll back the whole commit.
- Kinetics (`SQLiteKineticsStore.swift:59-61`) and projection (`SQLiteProjectionStore.swift:417-418`) already read a missing row as neutral.

**3. Migration**
- Master's highest migration is `v40-decay-pause` (`Database.swift:1781`). Open PR #114 registers `v41-decay-digest`, so this plan takes **`v42-health-outcome-source`** (see [OPEN 1]).
- The pattern to follow is `migrateWorkoutOutcomeSnapshots` (`WorkoutOutcomeSnapshotMigration.swift:6-182`, registered with `foreignKeyChecks: .deferred`, `Database.swift:1608`). Its steps:
  - drop the child triggers that name `game_event`;
  - create the new table and copy rows with `rowid`;
  - drop the old table, rename the new one to `game_event` (never rename the old parent);
  - recreate the indexes and triggers;
  - run `checkForeignKeys`.
- Current dependents of `game_event`:
  - FKs from `game_event_skill_award`, `game_event_presentation`, `event_receipt`, `push_delivery`, `game_event_progression` and `workout_level_up_notice`;
  - indexes `idx_game_event_terminal_order` and `idx_game_event_user_identity` (a UNIQUE index, and the FK parent for notices, `PerSkillLevelUpNotificationMigration.swift:10`);
  - six `prevent_pending_*` triggers.
- The migration captures every trigger and index verbatim from `sqlite_master` and replays it, so nothing is hand-copied.
- Test patterns to follow: `WorkoutOutcomeSnapshotMigrationTests.swift` and `MigrationLedgerTests.swift:29-64`.
- Lessons that apply: rebuild rather than `ADD COLUMN … CHECK`; take the number from master; read the test count; treat the migration as unverified until it has run on Linux.

**4. Presentation copy**
- `WorkoutOutcomePresenter` uses the sanitised `game_event.workout_title` (`WorkoutOutcomeContent.swift:130`). V2 bodies read "Prayer is now level 5. 408 XP earned from Mindful minutes." (`:219-238`). The finaliser upgrades V1 content to V2 for schema 2 (`SQLiteWorkoutOutcomeFinalizer.swift:218-228`).
- Congratulations are source-blind: "Congratulations!" / "Your Prayer level is now N." (`LevelUpNotificationContent.swift:9-16`).
- The shell title is `DerivedAwards.sessionTitle(for:)`, the same title the Adventure Log row already stores (`SQLiteDerivedAwardStore.swift:118`). The result then has the same form as a Hevy one.
- PR #118's `healthAwardKind` is phone-side and unmerged. Do not depend on it (see [OPEN 3]).

**5. Idempotency and transactions**
- `record` answers a duplicate or conflicting post from `derived_award` before any write (`SQLiteDerivedAwardStore.swift:74-92`), inside one `database.writer.write`. GRDB serialises writers, so a concurrent identical post waits and then sees `.duplicate`.
- Every new write (rolls, rewards, shell, finish, notices, deliveries) goes after `claimAward` inside that same closure, so any throw rolls the whole award back.
- The response shape does not change: a retry still returns `DerivedAwardReceiptPayload(duplicate: true)` (`WebhookRouter.swift:1776-1791`).
- **Pre-existing trap:** only the owner has a `notification_preference` row (seeded at `Database.swift:843-848`), and the finaliser throws without one (`SQLiteWorkoutOutcomeFinalizer.swift:437-448`). `SQLiteDerivedAwardStoreTests.secondAccountInvisible` (`:296-334`) records for a second account, so this plan provisions the default switches with an insert that is a no-op when the row exists (see [OPEN 2]).

**6. Phone and Watch**
- Decoding is source-blind:
  - `WorkoutOutcomeSource` already has `.healthKit` (`WorkoutOutcome.swift:3-6`);
  - the app's strict decoder checks keys only (`Apps/Shared/WorkoutOutcomeClient.swift:720-748`);
  - no app code branches on source (checked with grep).
- **Phone:** "View the log" (`.viewWorkout`) opens the Adventure Log (`PhoneRootScreen.swift:583-590`), which already labels derived rows "Recorded in Apple Health" (`PhoneAdventureLogScreen.swift:327, 449-456`).
- **Watch:** it opens `.workout(id)` (`IronroadWatchApp.swift:142-145`). For an entry with no exercises, it shows "This workout predates detailed set history" (`WatchSkillGridScreen.swift:865-871`), which is false for a Health session. Changing that copy is the only app change.
- `GET /outcomes` and the outbox are source-blind (`SQLiteGameEventStore.swift:17-29`).

---

## Global Constraints

- **Hevy byte-for-byte:** `HevyOutcomeCharacterizationTests` (Task 1) must pass unchanged after every later task. Never edit `writePendingWorkoutEventShell`, `commitScore`'s write order, or any applied migration.
- **No Energy rows for Health:** nothing writes `recovery_energy_workout_debit` or `recovery_energy_xp_outcome` for a `derived-` ID.
- **No retrospective effects:**
  - the migration creates no result;
  - replay never writes `session_drop_roll` or `session_drop` for a derived award that has no stored rolls;
  - only a new, non-duplicate post opens a result.
- **One transaction:** every Health write happens inside the existing `database.writer.write` in `SQLiteDerivedAwardStore.record`.
- **Migrations:** full table rebuild with `foreignKeyChecks: .deferred`; no `ADD COLUMN … CHECK`; the identifier is checked against **master** at implementation time.
- **Tests:**
  - `--filter` matches type names, not `@Suite` names. Read the "Test run with N tests" line; a run without it did not run.
  - Never `#expect(try …)` inside a `database.writer.read { }` closure. Fetch inside, assert outside.
- **Repository rules:**
  - Never `git stash`.
  - Commits carry **no** `Co-Authored-By` trailers.
  - The roadmap node `nt-source-neutral-outcomes` is already claimed on this branch.
  - Deploying to Fly and installing on the phone need Ollie's go-ahead and are out of scope.
- **Storage:** the worktree stays on the SSD. Build and cache paths are as given in the commands below.

**Test command** (`<Filter>` is a type-name regex):

```bash
cd "/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/source-neutral-outcomes"
./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swift/pr105-qualification" --filter '<Filter>'
```

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `Tests/IronroadPersistenceTests/HevyOutcomeCharacterizationTests.swift` | Create (T1) | Golden lock on every row a scripted Hevy workout writes |
| `qa/fixtures/outcomes/hevy-immediate-neutral-{win,lose}.golden.txt` | Create (T1, recorded) | The golden renderings |
| `Sources/IronroadCore/SessionRewardDraws.swift` | Create (T2) | Pure, ordered reward draws shared by every source |
| `Tests/IronroadCoreTests/SessionRewardDrawsTests.swift` | Create (T2) | Draw order and odds |
| `Sources/IronroadServer/ScoringWorkoutProcessor.swift` | Modify `:775-835` (T2) | Use `SessionRewardDraws` |
| `Sources/IronroadPersistence/OutcomeSourceMigration.swift` | Create (T3) | `migrateOutcomeSources(in:)` rebuild |
| `Sources/IronroadPersistence/Database.swift` | Modify after `:1794` (T3) | Register `v42-health-outcome-source` |
| `Tests/IronroadPersistenceTests/OutcomeSourceMigrationTests.swift` | Create (T3) | Preservation, rollback, accepted sources |
| `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift` | Modify `:63` (T3) | Pin the new identifier |
| `Sources/IronroadPersistence/SQLiteWorkoutOutcomeFinalizer.swift` | Modify `:57-122` (T4) | `finalizeOutcome(source:…)` |
| `Sources/IronroadPersistence/SQLiteHealthOutcome.swift` | Create (T4) | Health shell, neutral Energy, preference provisioning, open-and-finish |
| `Tests/IronroadPersistenceTests/HealthSessionTestSupport.swift` | Create (T4) | Shared fixtures for T4-T8 |
| `Tests/IronroadPersistenceTests/SQLiteHealthOutcomeFinalizerTests.swift` | Create (T4) | Finaliser-level tests |
| `Sources/IronroadPersistence/SQLiteEquipmentStore.swift` | Modify `:54-67, :96-115` (T5) | LEFT JOIN visibility |
| `Sources/IronroadPersistence/SQLiteProjectionStore.swift` | Modify `:229-234` (T5) | Reconcile rolled derived IDs only |
| `Tests/IronroadPersistenceTests/HealthRewardVisibilityTests.swift` | Create (T5) | Visibility and replay tests |
| `Sources/IronroadPersistence/SQLiteDerivedAwardStore.swift` | Modify (T6, T7) | Open and finish the result; roll rewards |
| `Sources/IronroadPersistence/SQLiteStoreSet.swift` | Modify `:173-174` (T6, T7) | Wiring |
| `Tests/IronroadPersistenceTests/SQLiteDerivedAwardOutcomeTests.swift` | Create (T6) | Store-level result tests |
| `Tests/IronroadPersistenceTests/SQLiteDerivedAwardRewardTests.swift` | Create (T7) | Decision A tests |
| `Tests/IronroadPersistenceTests/SQLiteRandomEventStoreTests.swift` | Modify (T7) | Deterministic rolls |
| `Tests/IronroadPersistenceTests/HealthOutcomeCompositionTests.swift` | Create (T8) | Real route to `/outcomes` and `/workouts/:id` |
| `Apps/watchOS/WatchWorkoutReadModels.swift`, `Apps/watchOS/WatchSkillGridScreen.swift` | Modify (T9) | Health detail copy |
| `AppsTests/Shared/WorkoutOutcomeClientTests.swift`, `AppsTests/iOS/PhoneOutcomeInboxTests.swift`, `AppsTests/watchOS/WatchWorkoutStyleTests.swift` | Modify (T9) | App tests, in existing files so the Xcode project needs no regeneration |
| `docs/operations/2026-09-22-health-results-parity-qualification.md` | Create (T10) | Evidence and release notes |

---

### Task 1: Lock Hevy's outputs (characterization golden)

**Files:**
- Create `Tests/IronroadPersistenceTests/HevyOutcomeCharacterizationTests.swift`.
- Create (recorded) `qa/fixtures/outcomes/hevy-immediate-neutral-win.golden.txt` and `…-lose.golden.txt`.

**Interfaces:**
- Consumes: `SQLiteWorkoutScoreStore.init(database:bodyMassResolver:workoutXPFinalizationPolicy:now:user:eventIDGenerator:deliveryCreationEnabled:deliveryIDGenerator:apnsIDGenerator:)`, the internal init at `SQLiteStores.swift:189-223`; `ScoringWorkoutProcessor.init(fetchWorkout:templates:scoreStore:configuration:dropRoll:)`.
- Produces: `struct HevyOutcomeCharacterizationTests`.

- [ ] **Step 1: Write the lock test.** It is a characterization test: it must pass on the unchanged tree and after every later task.

```swift
#if os(macOS)
import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

/// Stage 1 of `nt-source-neutral-outcomes` must leave a Hevy workout's outputs
/// byte-for-byte unchanged. Records every row one scripted, immediate-neutral
/// Hevy workout writes (`IRONROAD_RECORD_OUTCOME_GOLDEN=1` on the unchanged
/// tree). macOS only: JSON text is canonicalised with Foundation, whose number
/// formatting differs on Linux.
@Suite("Hevy outcome characterization")
struct HevyOutcomeCharacterizationTests {
    private static let tables = [
        "xp_award", "xp_event", "muscle_memory_event", "workout_log", "workout_exercise", "workout_set",
        "workout_set_xp", "workout_exercise_attribution", "workout_scoring_input", "workout_base_award",
        "recovery_energy_workout_debit", "recovery_energy_xp_outcome", "session_drop_roll", "session_drop",
        "equipment_drop", "skill_pet", "clue_scroll", "rolling_best", "skill_decay_event", "projection_run",
        "kinetics_forge", "game_event", "game_event_skill_award", "game_event_progression",
        "game_event_presentation", "event_receipt", "push_delivery", "workout_level_up_notice",
        "level_up_push_delivery"
    ]

    @Test("A scripted immediate-neutral Hevy workout writes exactly the recorded rows",
          arguments: [("win", 0.0), ("lose", 0.999)])
    func hevyRowsAreUnchanged(name: String, roll: Double) async throws {
        let database = try IronroadDatabase.inMemory()
        let committedAt = Date(timeIntervalSince1970: 1_788_270_100)
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE kinetics_policy SET enabled_at = 0")
            try db.execute(sql: """
                INSERT INTO device_push_registration
                    (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'ios', 'sandbox', 'uk.co.ollie.ironroad', ?, 1, '1.0', 1, ?)
                """, arguments: [Data([1, 2]), committedAt.timeIntervalSince1970])
        }
        let ids = GoldenSequence()
        let store = SQLiteWorkoutScoreStore(
            database: database, bodyMassResolver: { _, _, _ in 80 },
            workoutXPFinalizationPolicy: .immediateNeutral, now: { committedAt }, user: .owner,
            eventIDGenerator: { "evt_0123456789abcdef0123456789abcdef" },
            deliveryCreationEnabled: true,
            deliveryIDGenerator: { "delivery_\(ids.take())" },
            apnsIDGenerator: { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", ids.take()))! }
        )
        let template = HevyExerciseTemplate(id: "bench-template", title: "Barbell Bench Press", type: "weight_reps",
            primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps], isCustom: false)
        let workout = HevyWorkout(id: "golden-bench", startTime: "2026-09-01T10:00:00Z", endTime: "2026-09-01T10:45:00Z",
            exercises: [HevyExercise(title: "Barbell Bench Press", exerciseTemplateID: "bench-template",
                sets: [HevySet(type: .normal, weightKg: 100, reps: 5), HevySet(type: .normal, weightKg: 100, reps: 5)])])
        let processor = ScoringWorkoutProcessor(
            fetchWorkout: { _ in workout }, templates: GoldenTemplates(values: ["bench-template": template]),
            scoreStore: store, configuration: BodyweightConfiguration(bodyMassKilograms: 80), dropRoll: { roll })
        try await processor.process(workoutID: "golden-bench")

        let rendered = try await Self.render(database)
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("qa/fixtures/outcomes/hevy-immediate-neutral-\(name).golden.txt")
        if ProcessInfo.processInfo.environment["IRONROAD_RECORD_OUTCOME_GOLDEN"] == "1" {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try rendered.write(to: url, atomically: true, encoding: .utf8)
        }
        #expect(rendered == (try String(contentsOf: url, encoding: .utf8)))
    }

    private static func render(_ database: IronroadDatabase) async throws -> String {
        try await database.writer.read { db in
            var lines: [String] = []
            for table in tables {
                let rows = try Row.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid")
                lines.append("\(table) #\(rows.count)")
                for row in rows {
                    var fields: [String] = []
                    for (column, value) in row {
                        // The one per-run value: a random Energy challenge token.
                        if table == "recovery_energy_xp_outcome", column == "challenge" { continue }
                        fields.append("\(column)=\(canonical(value))")
                    }
                    lines.append("  " + fields.joined(separator: " | "))
                }
            }
            return lines.joined(separator: "\n") + "\n"
        }
    }

    /// `projection_run.levels_changed_json` and `workout_scoring_input.input_json`
    /// encode dictionaries whose key order is per process.
    private static func canonical(_ value: DatabaseValue) -> String {
        if let text = String.fromDatabaseValue(value), text.first == "{" || text.first == "[",
           let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
           let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) {
            return String(decoding: data, as: UTF8.self)
        }
        return value.description
    }
}

private struct GoldenTemplates: ExerciseTemplateProviding {
    let values: [String: HevyExerciseTemplate]
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        values.filter { ids.contains($0.key) }
    }
}

private final class GoldenSequence: @unchecked Sendable {
    private let lock = NSLock()
    private var last = 0
    func take() -> Int { lock.lock(); defer { lock.unlock() }; last += 1; return last }
}
#endif
```

- [ ] **Step 2: Check it fails without the golden files.**
  - Run: `./scripts/test.sh --cache-path "…/pr105-qualification" --filter HevyOutcomeCharacterizationTests`
  - Expected: 2 failures (file not found).
- [ ] **Step 3: Record the golden files on the unchanged tree.**
  - Run: `IRONROAD_RECORD_OUTCOME_GOLDEN=1 ./scripts/test.sh --cache-path "…/pr105-qualification" --filter HevyOutcomeCharacterizationTests`
  - Inspect both files:
    - `-win` must show one `equipment_drop`, `skill_pet` rows for chest and triceps, eight `session_drop` rows, one `clue_scroll`, `workout_level_up_notice` rows and `level_up_push_delivery` rows;
    - `-lose` shows none of the rewards.
  - Neither file may contain `challenge=`.
- [ ] **Step 4: Run it three times without the variable.**
  - Run: the Step 2 command, three times.
  - Expected: `Test run with 2 tests … passed` each time, which proves the rendering is deterministic.
- [ ] **Step 5: Commit.**
  - `git add Tests/IronroadPersistenceTests/HevyOutcomeCharacterizationTests.swift qa/fixtures/outcomes`
  - `git commit -m "Lock a Hevy workout's stored outputs before the Health outcome work"`

### Task 2: Extract `SessionRewardDraws` (no behaviour change)

**Files:**
- Create `Sources/IronroadCore/SessionRewardDraws.swift`.
- Create `Tests/IronroadCoreTests/SessionRewardDrawsTests.swift`.
- Modify `Sources/IronroadServer/ScoringWorkoutProcessor.swift:775-835`.

**Interfaces:**
- Consumes: `WorkoutDropTable.roll(baseWorkoutXP:unitRoll:ownedItemIDs:acquiredAt:)`, `SessionDropTable.default.roll(baseWorkoutXP:unitRolls:)`, `ClueScrollRules.chance(baseWorkoutXP:)`.
- Produces:

```swift
public struct SessionRewardDraws: Sendable, Equatable {
    public let baseWorkoutXP: Double
    public let equipmentDrop: WorkoutEquipmentDrop?
    public let petRolls: [Skill: Double]
    public let unitRolls: [Double]            // always SessionDropTable.default.entries.count + 2 (9)
    public let sessionDrops: [SessionDropRoll]
    public let clueScrollChance: Double
    public let clueScrollRoll: Double?        // the roll only when it won
    public static func draw(baseXPBySkill: [Skill: Double], ownedItemIDs: Set<EquipmentItemID>,
                            occurredAt: Date, clueScrollRules: ClueScrollRules,
                            dropRoll: () -> Double) -> SessionRewardDraws
}
```

- [ ] **Step 1: Write the failing test.**

```swift
import Foundation
import IronroadCore
import Testing

private final class ScriptedRolls: @unchecked Sendable {
    private var values: [Double]
    private(set) var drawn = 0
    init(_ values: [Double]) { self.values = values }
    func next() -> Double { drawn += 1; return values.isEmpty ? 0.999 : values.removeFirst() }
}

@Suite("Session reward draws")
struct SessionRewardDrawsTests {
    private let at = Date(timeIntervalSince1970: 1_000)

    @Test("Equipment first, then one pet per skill with base XP in Stats order, then nine table rolls")
    func drawOrder() {
        let script: [Double] = [0.01, 0.2, 0.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.5, 0.001]
        let rolls = ScriptedRolls(script)
        let draws = SessionRewardDraws.draw(baseXPBySkill: [.triceps: 300, .chest: 900], ownedItemIDs: [],
            occurredAt: at, clueScrollRules: .default, dropRoll: rolls.next)
        #expect(rolls.drawn == 12)
        #expect(draws.baseWorkoutXP == 1_200)
        #expect(draws.equipmentDrop == WorkoutDropTable.roll(baseWorkoutXP: 1_200, unitRoll: 0.01,
                                                             ownedItemIDs: [], acquiredAt: at))
        #expect(draws.petRolls == [.chest: 0.2, .triceps: 0.3])
        #expect(draws.unitRolls == Array(script[3...]))
        #expect(draws.sessionDrops == SessionDropTable.default.roll(baseWorkoutXP: 1_200, unitRolls: Array(script[3..<11])))
        #expect(draws.clueScrollChance == ClueScrollRules.default.chance(baseWorkoutXP: 1_200))
        #expect(draws.clueScrollRoll == (0.001 < draws.clueScrollChance ? 0.001 : nil))
    }

    @Test("A skill without base XP draws no pet, and an owned item never drops")
    func ownedAndUntrained() {
        let rolls = ScriptedRolls([0.0])
        let draws = SessionRewardDraws.draw(baseXPBySkill: [.prayer: 0], ownedItemIDs: [.ironboundBarbell],
            occurredAt: at, clueScrollRules: .default, dropRoll: rolls.next)
        #expect(rolls.drawn == 10)
        #expect(draws.equipmentDrop == nil && draws.petRolls.isEmpty && draws.sessionDrops.isEmpty)
        #expect(draws.clueScrollRoll == nil)
    }
}
```

- [ ] **Step 2: Check it fails.**
  - Run: `--filter SessionRewardDrawsTests`
  - Expected: compile error, `cannot find 'SessionRewardDraws'`.
- [ ] **Step 3: Implement `Sources/IronroadCore/SessionRewardDraws.swift`.**

```swift
import Foundation

/// The reward luck one recorded session draws, in the one order every source
/// shares (decision A, 22 September 2026: the same rolls on the same odds,
/// whatever app recorded the activity): the equipment roll; one pet roll per
/// skill with base XP, in `Skill.allCases` order; then one unit roll per
/// `SessionDropTable.default` entry, the fragment-set pick and the clue-scroll
/// roll. Every chance reads the unmodified base, so equipment never improves
/// odds. Pure: the caller supplies the randomness.
public struct SessionRewardDraws: Sendable, Equatable {
    public let baseWorkoutXP: Double
    public let equipmentDrop: WorkoutEquipmentDrop?
    public let petRolls: [Skill: Double]
    /// Persisted as `session_drop_roll`; replay rebuilds unopened drops from these.
    public let unitRolls: [Double]
    public let sessionDrops: [SessionDropRoll]
    public let clueScrollChance: Double
    /// The clue-scroll roll only when it won; nil on a loss.
    public let clueScrollRoll: Double?

    public static func draw(
        baseXPBySkill: [Skill: Double],
        ownedItemIDs: Set<EquipmentItemID>,
        occurredAt: Date,
        clueScrollRules: ClueScrollRules,
        dropRoll: () -> Double
    ) -> SessionRewardDraws {
        let baseWorkoutXP = baseXPBySkill.values.reduce(0, +)
        let equipmentDrop = WorkoutDropTable.roll(
            baseWorkoutXP: baseWorkoutXP, unitRoll: dropRoll(),
            ownedItemIDs: ownedItemIDs, acquiredAt: occurredAt
        )
        var petRolls: [Skill: Double] = [:]
        for skill in Skill.allCases where (baseXPBySkill[skill] ?? 0) > 0 {
            petRolls[skill] = dropRoll()
        }
        let entryCount = SessionDropTable.default.entries.count
        var unitRolls: [Double] = []
        for _ in 0..<(entryCount + 2) { unitRolls.append(dropRoll()) }
        let sessionDrops = SessionDropTable.default.roll(
            baseWorkoutXP: baseWorkoutXP, unitRolls: Array(unitRolls[0..<(entryCount + 1)])
        )
        let clueScrollChance = clueScrollRules.chance(baseWorkoutXP: baseWorkoutXP)
        let clueScrollUnitRoll = unitRolls[entryCount + 1]
        return SessionRewardDraws(
            baseWorkoutXP: baseWorkoutXP, equipmentDrop: equipmentDrop, petRolls: petRolls,
            unitRolls: unitRolls, sessionDrops: sessionDrops, clueScrollChance: clueScrollChance,
            clueScrollRoll: clueScrollUnitRoll < clueScrollChance ? clueScrollUnitRoll : nil
        )
    }
}
```

- [ ] **Step 4: Replace `ScoringWorkoutProcessor.swift:775-835`.** Replace from `// Loot quality is based on unmodified workout XP.` through `let clueScrollRoll: Double? = …`. The locals keep their names, so the commit and logging code below is untouched.

```swift
        // Loot quality is based on unmodified workout XP; equipment never
        // improves drop odds. The draws and their order are shared with every
        // source (`SessionRewardDraws`, decision A of 22 September 2026).
        let draws = SessionRewardDraws.draw(
            baseXPBySkill: baseResult.xpBySkill,
            ownedItemIDs: equipmentState.ownedItemIDs,
            occurredAt: occurredAt,
            clueScrollRules: clueScrollRules,
            dropRoll: dropRoll
        )
        let equipmentDrop = draws.equipmentDrop
        let petRolls = draws.petRolls
        let unitRolls = draws.unitRolls
        let sessionDrops = draws.sessionDrops
        let clueScrollChance = draws.clueScrollChance
        let clueScrollRoll = draws.clueScrollRoll
```

- [ ] **Step 5: Run the draw tests, the processor's scripted-roll tests and the lock.**
  - Run: `--filter 'SessionRewardDrawsTests|ScoringWorkoutProcessorTests|ScoringPersistenceIntegrationTests|HevyOutcomeCharacterizationTests'`
  - Expected: all pass. Check the count line; the golden files are unchanged.
- [ ] **Step 6: Commit.**
  - `git add Sources/IronroadCore/SessionRewardDraws.swift Tests/IronroadCoreTests/SessionRewardDrawsTests.swift Sources/IronroadServer/ScoringWorkoutProcessor.swift`
  - `git commit -m "Share one ordered reward draw between scoring sources"`

### Task 3: Migration `v42-health-outcome-source`

**Files:**
- Create `Sources/IronroadPersistence/OutcomeSourceMigration.swift`.
- Create `Tests/IronroadPersistenceTests/OutcomeSourceMigrationTests.swift`.
- Modify `Database.swift` (register the migration after the `v40-decay-pause` block, before `return migrator`).
- Modify `MigrationLedgerTests.swift:63`.

**Interfaces:**
- Consumes: `IronroadDatabase.migrator`; `writeRecoveryEnergyWorkoutDebit`; `finalizeNeutralUnavailable`; `readStoredWorkoutOutcome`; `SQLiteTestRowSnapshot`.
- Produces: `func migrateOutcomeSources(in db: Database) throws`.

- [ ] **Step 1: Write the failing tests.**

```swift
import Foundation
import GRDB
import IronroadCore
import Testing

@testable import IronroadPersistence

@Suite("Outcome source migration")
struct OutcomeSourceMigrationTests {
    private let terminalID = "evt_11111111111111111111111111111111"
    private let pendingID = "evt_22222222222222222222222222222222"
    private let healthID = "evt_33333333333333333333333333333333"
    private let legacyAwardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
    private let oldCheck = "source TEXT NOT NULL CHECK (source = 'hevy')"
    private let newCheck = "source TEXT NOT NULL CHECK (source IN ('hevy', 'healthKit'))"

    @Test("Widening the source keeps every row, index, trigger and foreign key, and creates no result")
    func preservesEverything() throws {
        let queue = try v40Database()
        let before = try state(queue)
        try IronroadDatabase.migrator.migrate(queue)
        let after = try state(queue)
        #expect(after.rows == before.rows)
        #expect(after.schema == before.schema)
        #expect(after.table == before.table.replacingOccurrences(of: oldCheck, with: newCheck))
        #expect(after.table != before.table)
        let checks = try queue.read { db -> (Int?, String?, [String], [[String]]) in
            try db.checkForeignKeys()
            let receipt = try readStoredWorkoutOutcome(eventID: terminalID, for: .owner, from: db)
            return (try Int.fetchOne(db, sql: "PRAGMA foreign_keys"),
                    try String.fetchOne(db, sql: "PRAGMA integrity_check"),
                    [receipt?.presentation.body ?? "missing"],
                    try ["game_event_skill_award", "game_event_presentation", "event_receipt", "push_delivery",
                         "game_event_progression", "workout_level_up_notice"].map { child in
                        try Row.fetchAll(db, sql: "PRAGMA foreign_key_list(\(child))").map { $0["table"] as String }
                    })
        }
        #expect(checks.0 == 1)
        #expect(checks.1 == "ok")
        #expect(checks.2 == ["Chest is now level 3."])
        for targets in checks.3 {
            #expect(targets.contains("game_event"))
            #expect(!targets.contains { $0.contains("_v42") })
        }
    }

    @Test("After the upgrade a result may come from Apple Health, and from no unknown source")
    func acceptsOnlyKnownSources() throws {
        let queue = try v40Database()
        try IronroadDatabase.migrator.migrate(queue)
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO game_event (user_id, event_id, schema_version, source, source_workout_id, workout_id,
                    workout_title, occurred_at, created_at, state)
                VALUES ('owner', ?, 1, 'healthKit', ?, ?, 'Mindful minutes', 100, 150, 'pending')
                """, arguments: [healthID, legacyAwardID, legacyAwardID])
        }
        #expect(throws: DatabaseError.self) {
            try queue.write { db in
                try db.execute(sql: """
                    INSERT INTO game_event (user_id, event_id, schema_version, source, source_workout_id, workout_id,
                        workout_title, occurred_at, created_at, state)
                    VALUES ('owner', 'evt_44444444444444444444444444444444', 1, 'strava', 'terminal', 'terminal',
                        'Run', 100, 150, 'pending')
                    """)
            }
        }
    }

    @Test("A failed rebuild restores every table, index, trigger and foreign key")
    func failedRebuildRollsBack() throws {
        let queue = try v40Database()
        let before = try state(queue)
        enum Injected: Error { case afterRebuild }
        var failing = DatabaseMigrator()
        failing.registerMigration("test-failed-outcome-source", foreignKeyChecks: .deferred) { db in
            try migrateOutcomeSources(in: db)
            throw Injected.afterRebuild
        }
        #expect(throws: Injected.self) { try failing.migrate(queue) }
        let after = try state(queue)
        #expect(after.rows == before.rows)
        #expect(after.schema == before.schema)
        #expect(after.table == before.table)
        #expect(try queue.read { db in try Int.fetchOne(db, sql: "PRAGMA foreign_keys") } == 1)
    }

    private func state(_ queue: DatabaseQueue) throws
        -> (rows: [String: [SQLiteTestRowSnapshot]], schema: [SQLiteTestRowSnapshot], table: String) {
        try queue.read { db in
            let names = try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
                  AND name <> 'grdb_migrations' ORDER BY name
                """)
            let rows = try Dictionary(uniqueKeysWithValues: names.map {
                ($0, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT rowid, * FROM \($0) ORDER BY rowid"))
            })
            let schema = try SQLiteTestRowSnapshot.fetchAll(db, sql: """
                SELECT type, name, tbl_name, sql FROM sqlite_master WHERE name <> 'game_event' ORDER BY type, name
                """)
            let table = try String.fetchOne(db, sql: "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'game_event'") ?? ""
            return (rows, schema, table)
        }
    }

    /// A v40 database holding a terminal and a pending Hevy result, their
    /// receipt, presentation, award, deliveries, a per-skill notice with its
    /// delivery, and one Health award recorded before stage 1 (which must stay
    /// silent).
    private func v40Database() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try IronroadDatabase.migrator.migrate(queue, upTo: "v40-decay-pause")
        try queue.write { db in
            for (workoutID, eventID) in [("terminal", terminalID), ("pending", pendingID)] {
                try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', 100, 'owner')", arguments: [workoutID])
                try db.execute(sql: "INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id) VALUES (?, 'Old workout', 0, 100, 'owner')", arguments: [workoutID])
                try writeRecoveryEnergyWorkoutDebit(.init(workoutID: workoutID, startedAt: Date(timeIntervalSince1970: 0),
                    occurredAt: Date(timeIntervalSince1970: 100), title: "Old workout", cost: 20, formulaVersion: 1),
                    pendingXPDeadlineAt: Date(timeIntervalSince1970: 1_000), finalizationPolicy: .energyEvidence, to: db, for: .owner)
                try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET event_schema_version = 1 WHERE workout_id = ?", arguments: [workoutID])
                try db.execute(sql: """
                    INSERT INTO game_event (user_id, event_id, schema_version, source, source_workout_id, workout_id,
                        workout_title, occurred_at, created_at, state)
                    VALUES ('owner', ?, 1, 'hevy', ?, ?, 'Old workout', 100, 150, 'pending')
                    """, arguments: [eventID, workoutID, workoutID])
            }
            _ = try finalizeNeutralUnavailable(workoutID: "terminal", finalizedAt: Date(timeIntervalSince1970: 200), for: .owner, in: db)
            try db.execute(sql: """
                UPDATE game_event SET state = 'terminal', finalized_at = 200, energy_status = 'neutralUnavailable',
                    multiplier_numerator = 1, multiplier_denominator = 1, total_xp = 100,
                    total_level_before = 16, total_level_after = 17 WHERE event_id = ?
                """, arguments: [terminalID])
            try db.execute(sql: """
                INSERT INTO game_event_skill_award
                    (event_id, ordinal, skill, xp_awarded, total_xp_before, total_xp_after, level_before, level_after)
                VALUES (?, 0, 'chest', 100, 100, 200, 2, 3)
                """, arguments: [terminalID])
            try db.execute(sql: """
                INSERT INTO game_event_presentation
                    (event_id, content_version, category, category_identifier, title, body, icon_token, action_identifier, action_title, route)
                VALUES (?, 1, 'levelUp', 'IRONROAD_LEVEL_UP_V1', 'Level up!', 'Chest is now level 3.',
                    'skill.chest', 'VIEW_LEVELS', 'View levels', 'workout_outcome')
                """, arguments: [terminalID])
            try db.execute(sql: "INSERT INTO event_receipt (event_id, created_at, seen_at) VALUES (?, 200, 250)", arguments: [terminalID])
            try db.execute(sql: """
                INSERT INTO device_push_registration
                    (installation_id, platform, environment, topic, token, revision, app_version, enabled, updated_at)
                VALUES ('11111111-1111-1111-1111-111111111111', 'ios', 'sandbox', 'uk.co.ollie.ironroad', ?, 1, 'test', 1, 150)
                """, arguments: [Data([1])])
            try db.execute(sql: """
                INSERT INTO push_delivery (delivery_id, event_id, installation_id, platform, registration_revision,
                    apns_id, collapse_id, state, attempts, created_at, due_at, expires_at)
                VALUES ('delivery-0', ?, '11111111-1111-1111-1111-111111111111', 'ios', 1,
                    '11111111-1111-1111-1111-111111111111', ?, 'pending', 0, 200, 200, 1000)
                """, arguments: [terminalID, terminalID])
            let noticeID = terminalID + ".level.chest"
            try db.execute(sql: """
                INSERT INTO workout_level_up_notice (user_id, notification_id, event_id, skill, final_level, content_version, presentation_json)
                VALUES ('owner', ?, ?, 'chest', 3, 1, '{"title":"Congratulations!"}')
                """, arguments: [noticeID, terminalID])
            try db.execute(sql: """
                INSERT INTO level_up_push_delivery (user_id, delivery_id, event_id, notification_id, installation_id, platform,
                    registration_revision, apns_id, collapse_id, state, attempts, created_at, due_at, expires_at)
                VALUES ('owner', 'level-delivery-0', ?, ?, '11111111-1111-1111-1111-111111111111', 'ios', 1,
                    '44444444-4444-4444-4444-444444444444', ?, 'pending', 0, 200, 200, 1000)
                """, arguments: [terminalID, noticeID, noticeID])
            // A Health award from before stage 1: marker, history, earned row, idempotency row.
            try db.execute(sql: "INSERT INTO xp_award (workout_id, kind, occurred_at, user_id) VALUES (?, 'earned', 300, 'owner')", arguments: [legacyAwardID])
            try db.execute(sql: "INSERT INTO workout_log (workout_id, title, started_at, ended_at, user_id) VALUES (?, 'Mindful minutes', 300, 300, 'owner')", arguments: [legacyAwardID])
            try db.execute(sql: "INSERT INTO xp_event (workout_id, skill, xp, kind, occurred_at, user_id) VALUES (?, 'prayer', 408, 'earned', 300, 'owner')", arguments: [legacyAwardID])
            try db.execute(sql: """
                INSERT INTO derived_award (user_id, award_id, source, skill, xp, occurred_at, formula_version, received_at, scoring_version)
                VALUES ('owner', ?, 'healthkit.mindful-minutes', 'prayer', 408, 300, 1, 300, 1)
                """, arguments: [legacyAwardID])
        }
        return queue
    }
}
```

- [ ] **Step 2: Check the tests fail.**
  - Run: `--filter OutcomeSourceMigrationTests`
  - Expected: compile error, `cannot find 'migrateOutcomeSources'`.
- [ ] **Step 3: Implement `OutcomeSourceMigration.swift`.**
  - Copy lines 18-101 of `WorkoutOutcomeSnapshotMigration.swift` byte for byte, with the same indentation relative to the closing `"""`.
  - Change only the table name (`game_event_new` becomes `game_event_v42`) and line 28's CHECK. The migration test asserts the table SQL equals the old SQL with only that CHECK changed.

```swift
import GRDB
import IronroadCore

/// Stage 1 of `nt-source-neutral-outcomes`: a result may now come from Apple
/// Health as well as Hevy, so `game_event.source` widens to the two
/// `WorkoutOutcomeSource` values (a literal: this migration is frozen). SQLite
/// cannot widen a CHECK, so the table is rebuilt the v34 way: new table, copy
/// with rowids, drop, rename the new table (never rename the old parent).
/// Every trigger that names `game_event` is dropped first and recreated
/// verbatim, because the rename re-parses the schema and would refuse a
/// trigger naming a momentarily absent table; the table's explicit indexes
/// (including `idx_game_event_user_identity`, the notice FK's parent key) are
/// recreated verbatim. Registered with deferred foreign-key checks.
func migrateOutcomeSources(in db: Database) throws {
    let dateLowerBound = -62_135_596_800.0
    let dateUpperBound = 253_402_300_799.999
    func noControls(_ column: String) -> String {
        (0...31).map { "instr(\(column), char(\($0))) = 0" }.joined(separator: " AND ")
    }
    let triggers = try Row.fetchAll(db, sql: """
        SELECT name, sql FROM sqlite_master
        WHERE type = 'trigger' AND sql LIKE '%game_event%' ORDER BY name
        """).map { (name: $0["name"] as String, sql: $0["sql"] as String) }
    let indexes = try String.fetchAll(db, sql: """
        SELECT sql FROM sqlite_master
        WHERE type = 'index' AND tbl_name = 'game_event' AND sql IS NOT NULL ORDER BY name
        """)
    for trigger in triggers {
        try db.execute(sql: "DROP TRIGGER \(trigger.name)")
    }
    try db.execute(sql: """
        CREATE TABLE game_event_v42 (
            … lines 19-27 of WorkoutOutcomeSnapshotMigration.swift, verbatim …
            source TEXT NOT NULL CHECK (source IN ('hevy', 'healthKit')),
            … lines 29-100 of WorkoutOutcomeSnapshotMigration.swift, verbatim …
        )
        """)
    try db.execute(sql: """
        INSERT INTO game_event_v42 (
            rowid, user_id, event_id, schema_version, source, source_workout_id, workout_id,
            workout_title, occurred_at, created_at, state, finalized_at, energy_status,
            energy_tier, multiplier_numerator, multiplier_denominator, total_xp,
            total_level_before, total_level_after
        ) SELECT rowid, user_id, event_id, schema_version, source, source_workout_id, workout_id,
            workout_title, occurred_at, created_at, state, finalized_at, energy_status,
            energy_tier, multiplier_numerator, multiplier_denominator, total_xp,
            total_level_before, total_level_after FROM game_event
        """)
    try db.execute(sql: "DROP TABLE game_event")
    try db.execute(sql: "ALTER TABLE game_event_v42 RENAME TO game_event")
    for sql in indexes { try db.execute(sql: sql) }
    for trigger in triggers { try db.execute(sql: trigger.sql) }
    try db.checkForeignKeys()
}
```

- [ ] **Step 4: Register the migration and pin the ledger.**
  - In `Database.swift`, immediately after the `v40-decay-pause` registration:

```swift
        // Stage 1 of source-neutral outcomes: a result may come from Apple
        // Health as well as Hevy. A rebuild, as SQLite cannot widen a CHECK.
        // v41 is claimed by the decay digest (PR #114); take the next free
        // identifier on master at merge time.
        migrator.registerMigration("v42-health-outcome-source", foreignKeyChecks: .deferred) { db in
            try migrateOutcomeSources(in: db)
        }
```

  - Append `"v42-health-outcome-source"` after `"v40-decay-pause"` in `MigrationLedgerTests.expectedIdentifiers`. If PR #114 has merged first, keep master's order, with `v41-decay-digest` before it.
- [ ] **Step 5: Run the migration tests and the lock.**
  - Run: `--filter 'OutcomeSourceMigrationTests|MigrationLedgerTests|WorkoutOutcomeSnapshotMigrationTests|MigrationPortabilityTests|DatabaseTests|HevyOutcomeCharacterizationTests'`
  - Expected: all pass, with a count line. Prove the guard: temporarily delete the `for trigger in triggers { try db.execute(sql: trigger.sql) }` line, watch `preservesEverything` fail, then restore it.
- [ ] **Step 6: Commit.**
  - `git add Sources/IronroadPersistence/OutcomeSourceMigration.swift Sources/IronroadPersistence/Database.swift Tests/IronroadPersistenceTests/OutcomeSourceMigrationTests.swift Tests/IronroadPersistenceTests/MigrationLedgerTests.swift`
  - `git commit -m "Let a stored result come from Apple Health (v42 game_event source rebuild)"`

### Task 4: Source-aware finaliser and the Health outcome helper

**Files:**
- Modify `SQLiteWorkoutOutcomeFinalizer.swift:57-122`.
- Create `Sources/IronroadPersistence/SQLiteHealthOutcome.swift`.
- Create `Tests/IronroadPersistenceTests/HealthSessionTestSupport.swift` and `Tests/IronroadPersistenceTests/SQLiteHealthOutcomeFinalizerTests.swift`.

**Interfaces:**
- Consumes: `readTotals(in:for:)` (`SQLiteStores.swift:912`); `claimAward`, `writeWorkoutHistory`, `writeRecoveryEnergyWorkoutDebit`; `RecoveryEnergyXPRules.default.{normalMultiplier, formulaVersion}`; `WorkoutOutcomeIdentifiers.isValidEventID`; `WorkoutOutcomeText.sanitizedWorkoutTitle`.
- Produces:

```swift
// SQLiteWorkoutOutcomeFinalizer
func finalizeOutcome(source: WorkoutOutcomeSource, workoutID: String, terminalEnergy: RecoveryEnergyXPOutcomePayload,
                     finalizedAt: Date, for user: UserID, in db: Database,
                     beforeTotals transactionBeforeTotals: [SkillTotals]? = nil) throws -> WorkoutOutcomePayload?
// SQLiteHealthOutcome.swift
func makeWorkoutOutcomeEventID() -> String
func insertPendingHealthOutcomeShell(eventID: String, workoutID: String, workoutTitle: String,
                                     occurredAt: Date, createdAt: Date, to db: Database, for user: UserID) throws
func neutralHealthOutcomeEnergy(workoutID: String, for user: UserID, in db: Database) throws -> RecoveryEnergyXPOutcomePayload
func provisionDefaultNotificationPreferences(for user: UserID, at date: Date, in db: Database) throws
@discardableResult
func openAndFinishHealthOutcome(awardID: String, title: String, occurredAt: Date, receivedAt: Date,
                                beforeTotals: [SkillTotals], eventID: String, finalizer: SQLiteWorkoutOutcomeFinalizer,
                                in db: Database, for user: UserID) throws -> WorkoutOutcomePayload
// HealthSessionTestSupport (test target)
enum HealthSessionTestSupport {
    static let mindful: DerivedAwardSource; static let endurance: DerivedAwardSource
    static let outcomeTables: [String]
    static func eventID(_ n: Int) -> String; static func uuid(_ n: Int) -> UUID
    final class Counter: @unchecked Sendable { func take() -> Int }
    final class Rolls: @unchecked Sendable { init(_ values: [Double]); func next() -> Double; var drawn: Int { get } }
    static func insertLegacyAward(_ db: Database, awardID: String, source: DerivedAwardSource, skill: Skill,
                                  xp: Double, occurredAt: Date, user: UserID = .owner) throws
    static func registerDevices(_ db: Database, at date: Date) throws   // one iOS and one watchOS registration
    static func outcome(_ database: IronroadDatabase, workoutID: String) async throws -> WorkoutOutcomePayload?
    static func counts(_ database: IronroadDatabase, tables: [String]) async throws -> [Int]
    static func snapshot(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]]
    static func insertScroll(_ database: IronroadDatabase, id: Int64, template: ClueScrollTemplateID,
                             target: Int, skill: Skill?, issuedAt: Date) async throws
}
```

- [ ] **Step 1: Write `HealthSessionTestSupport.swift`.**
  - `insertLegacyAward` writes `claimAward` → `writeWorkoutHistory(WorkoutDetailPayload(id:title: DerivedAwards.sessionTitle(for:)…, exercises: [], detailsAvailable: true, detailMessage: nil), scoringVersion: ScoringVersion.current.id…)` → one earned `xp_event` → the `derived_award` row (`formula_version` 1, `scoring_version` current). This is exactly the shape of a pre-release award, with no rolls and no result.
  - `registerDevices` inserts `('aaaaaaaa-…','ios','uk.co.ollie.ironroad')` and `('bbbbbbbb-…','watchos','uk.co.ollie.ironroad.watch')`.
  - `outcome` selects `event_id FROM game_event WHERE source_workout_id = ? AND state = 'terminal'`, then calls `readStoredWorkoutOutcome`.
  - `snapshot` returns `SELECT * FROM t ORDER BY rowid` for each of the `outcomeTables`: `xp_award, xp_event, muscle_memory_event, workout_log, derived_award, workout_base_award, projection_run, kinetics_forge, recovery_energy_workout_debit, recovery_energy_xp_outcome, session_drop_roll, session_drop, equipment_drop, skill_pet, clue_scroll, game_event, game_event_skill_award, game_event_progression, game_event_presentation, event_receipt, push_delivery, workout_level_up_notice, level_up_push_delivery, notification_preference`.
  - `insertScroll` copies `SQLiteClueScrollTests.insertRawScroll` (`:742-772`): source `'event'`, reward `[FragmentSets.ironFrame × 2]`.
  - `Counter` and `Rolls` guard their state with `NSLock`.
- [ ] **Step 2: Write the failing finaliser tests.**

```swift
import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Health outcome finaliser")
struct SQLiteHealthOutcomeFinalizerTests {
    private let occurredAt = Date(timeIntervalSince1970: 86_400 * 19_700)
    private let awardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    private func finish(_ database: IronroadDatabase, receivedAt: Date, user: UserID = .owner) async throws -> WorkoutOutcomePayload {
        let (id, at, award) = (HealthSessionTestSupport.eventID(1), occurredAt, awardID)
        return try await database.writer.write { db in
            let before = try readTotals(in: db, for: user)
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                skill: .prayer, xp: 600, occurredAt: at, user: user)
            return try openAndFinishHealthOutcome(awardID: award, title: "Mindful minutes", occurredAt: at,
                receivedAt: receivedAt, beforeTotals: before, eventID: id,
                finalizer: SQLiteWorkoutOutcomeFinalizer(), in: db, for: user)
        }
    }

    @Test("A Health session's result is finished from Apple Health with neutral Energy and no Energy rows")
    func opensAndFinishesHealthResult() async throws {
        let database = try IronroadDatabase.inMemory()
        let outcome = try await finish(database, receivedAt: occurredAt.addingTimeInterval(30))
        #expect(outcome.source == .healthKit)
        #expect(outcome.sourceWorkoutID == awardID && outcome.workoutID == awardID)
        #expect(outcome.workoutTitle == "Mindful minutes")
        #expect(outcome.schemaVersion == 2)
        #expect(outcome.energyXP == WorkoutOutcomeEnergyXP(status: .neutralUnavailable, tier: nil,
                                                           multiplierNumerator: 1, multiplierDenominator: 1))
        #expect(outcome.totalXP == 600)
        #expect(outcome.finalizedAt == occurredAt.addingTimeInterval(30))
        #expect(outcome.presentation.body == "Prayer is now level \(LevelCurve.level(forXP: 600)). 600 XP earned from Mindful minutes.")
        #expect(try await HealthSessionTestSupport.counts(database, tables: [
            "game_event", "event_receipt", "recovery_energy_workout_debit", "recovery_energy_xp_outcome"]) == [1, 1, 0, 0])
    }

    @Test("The Hevy entry point never finishes a Health shell")
    func hevyPathIgnoresHealthShell() async throws {
        let database = try IronroadDatabase.inMemory()
        let (id, at, award) = (HealthSessionTestSupport.eventID(1), occurredAt, awardID)
        let finished = try await database.writer.write { db -> Bool in
            let before = try readTotals(in: db, for: .owner)
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                skill: .prayer, xp: 600, occurredAt: at)
            try insertPendingHealthOutcomeShell(eventID: id, workoutID: award, workoutTitle: "Mindful minutes",
                occurredAt: at, createdAt: at, to: db, for: .owner)
            let energy = try neutralHealthOutcomeEnergy(workoutID: award, for: .owner, in: db)
            return try SQLiteWorkoutOutcomeFinalizer().finalizeWorkoutOutcome(workoutID: award, terminalEnergy: energy,
                finalizedAt: at, for: .owner, in: db, beforeTotals: before) != nil
        }
        #expect(finished == false)
    }

    @Test("A Health shell beside an Energy row is refused as corrupt")
    func healthShellWithEnergyRowIsCorrupt() async throws {
        let database = try IronroadDatabase.inMemory()
        let (id, at, award) = (HealthSessionTestSupport.eventID(1), occurredAt, awardID)
        await #expect(throws: SQLiteWorkoutOutcomeFinalizerError.corruptEligibility(workoutID: award)) {
            try await database.writer.write { db in
                let before = try readTotals(in: db, for: .owner)
                try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.mindful,
                    skill: .prayer, xp: 600, occurredAt: at)
                try writeRecoveryEnergyWorkoutDebit(.init(workoutID: award, startedAt: at, occurredAt: at,
                    title: "Mindful minutes", cost: 0, formulaVersion: 1), pendingXPDeadlineAt: at, to: db, for: .owner)
                _ = try openAndFinishHealthOutcome(awardID: award, title: "Mindful minutes", occurredAt: at,
                    receivedAt: at, beforeTotals: before, eventID: id, finalizer: SQLiteWorkoutOutcomeFinalizer(),
                    in: db, for: .owner)
            }
        }
    }

    @Test("A session reported ahead of the server clock is finished at its own time")
    func futureSkewFinishesAtSessionTime() async throws {
        let database = try IronroadDatabase.inMemory()
        #expect(try await finish(database, receivedAt: occurredAt.addingTimeInterval(-120)).finalizedAt == occurredAt)
    }

    @Test("An account with no saved switches is finished under the default switches")
    func secondAccountGetsDefaults() async throws {
        let database = try IronroadDatabase.inMemory()
        let other = try UserID("second-account")
        #expect(try await finish(database, receivedAt: occurredAt, user: other).source == .healthKit)
    }
}
```

- [ ] **Step 3: Check the tests fail.**
  - Run: `--filter SQLiteHealthOutcomeFinalizerTests`
  - Expected: compile errors for the new functions.
- [ ] **Step 4: Change the finaliser.**
  - Rename the body of `finalizeWorkoutOutcome` to `finalizeOutcome(source:…)`.
  - Make `finalizeWorkoutOutcome` forward with `source: .hevy`, so every existing caller is unchanged.
  - Inside `finalizeOutcome`, make these three edits:

```swift
        let shellRow = try Row.fetchOne(
            db,
            sql: """
                SELECT event_id, schema_version, source, source_workout_id,
                       workout_id, workout_title, occurred_at, created_at, state
                FROM game_event
                WHERE source = ? AND source_workout_id = ?
                  AND user_id = ?
                """,
            arguments: [source.rawValue, workoutID, user.rawValue]
        )

        // Hevy is eligible through its Energy row's event marker. A Health
        // session has no Energy row by design and is eligible through its own
        // pending schema-1 shell alone; an Energy row beside it is corruption.
        switch (source, marker, shellRow) {
        case (_, nil, nil):
            return nil
        case (.hevy, let version?, let row?)
            where (1...2).contains(version) && version == (row["schema_version"] as Int):
            break
        case (.healthKit, nil, let row?) where (row["schema_version"] as Int) == 1:
            break
        default:
            throw SQLiteWorkoutOutcomeFinalizerError.corruptEligibility(workoutID: workoutID)
        }
```

    and, in the schema-2 promotion:

```swift
        if schemaVersion == 2 {
            try db.execute(sql: "UPDATE game_event SET schema_version = 2 WHERE event_id = ? AND user_id = ? AND state = 'pending'",
                           arguments: [shellRow["event_id"] as String, user.rawValue])
            if source == .hevy {
                try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET event_schema_version = 2 WHERE workout_id = ? AND user_id = ?",
                               arguments: [workoutID, user.rawValue])
            }
        }
```

- [ ] **Step 5: Create `SQLiteHealthOutcome.swift`.**

```swift
import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// Stage 1 of `nt-source-neutral-outcomes`: the result of one Apple Health
/// session, opened and finished inside the caller's write transaction by the
/// same finaliser a Hevy workout uses. A Health session has no Energy evidence
/// and writes no Energy rows, so its terminal Energy is the existing neutral
/// outcome, built here rather than stored (`Projection.swift`'s "no outcome
/// row for a derived award" stays true).

func makeWorkoutOutcomeEventID() -> String {
    "evt_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
}

func insertPendingHealthOutcomeShell(eventID: String, workoutID: String, workoutTitle: String,
                                     occurredAt: Date, createdAt: Date, to db: Database, for user: UserID) throws {
    guard WorkoutOutcomeIdentifiers.isValidEventID(eventID) else {
        throw SQLiteStoreValidationError.invalidWorkoutEventID
    }
    try db.execute(sql: """
        INSERT INTO game_event (
            user_id, event_id, schema_version, source, source_workout_id,
            workout_id, workout_title, occurred_at, created_at, state
        ) VALUES (?, ?, 1, ?, ?, ?, ?, ?, ?, 'pending')
        """, arguments: [user.rawValue, eventID, WorkoutOutcomeSource.healthKit.rawValue, workoutID, workoutID,
                         WorkoutOutcomeText.sanitizedWorkoutTitle(workoutTitle),
                         occurredAt.timeIntervalSince1970, createdAt.timeIntervalSince1970])
}

func neutralHealthOutcomeEnergy(workoutID: String, for user: UserID, in db: Database) throws -> RecoveryEnergyXPOutcomePayload {
    let baseXP = try Double.fetchOne(db, sql: """
        SELECT COALESCE(SUM(xp), 0) FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned'
        """, arguments: [user.rawValue, workoutID]) ?? 0
    let rules = RecoveryEnergyXPRules.default
    return try RecoveryEnergyXPOutcomePayload(
        status: .neutralUnavailable, preWorkoutBalance: nil, tier: nil,
        multiplier: rules.normalMultiplier, formulaVersion: rules.formulaVersion,
        baseXP: baseXP, awardedXP: rules.normalMultiplier.applying(to: baseXP),
        finalizationPolicy: .immediateNeutral
    ).validated()
}

/// Only the owner's switches are seeded (v10). Another account gets the same
/// defaults the first time a Health session is finished; a no-op for the owner.
func provisionDefaultNotificationPreferences(for user: UserID, at date: Date, in db: Database) throws {
    try db.execute(sql: """
        INSERT INTO notification_preference (
            user_id, singleton_id, schema_version, workout_summaries, level_ups, loot_ready,
            zero_xp_diagnostics, decay_warnings, bonus_events, revision, updated_at
        ) VALUES (?, 1, 1, 1, 1, 1, 1, 1, 1, 1, ?)
        ON CONFLICT (user_id, singleton_id) DO NOTHING
        """, arguments: [user.rawValue, date.timeIntervalSince1970])
}

@discardableResult
func openAndFinishHealthOutcome(awardID: String, title: String, occurredAt: Date, receivedAt: Date,
                                beforeTotals: [SkillTotals], eventID: String, finalizer: SQLiteWorkoutOutcomeFinalizer,
                                in db: Database, for user: UserID) throws -> WorkoutOutcomePayload {
    // A phone clock may run up to five minutes ahead of the server's; a result
    // is never final before the session it describes.
    let finalizedAt = max(receivedAt, occurredAt)
    try provisionDefaultNotificationPreferences(for: user, at: receivedAt, in: db)
    try insertPendingHealthOutcomeShell(eventID: eventID, workoutID: awardID, workoutTitle: title,
                                        occurredAt: occurredAt, createdAt: receivedAt, to: db, for: user)
    let energy = try neutralHealthOutcomeEnergy(workoutID: awardID, for: user, in: db)
    guard let outcome = try finalizer.finalizeOutcome(source: .healthKit, workoutID: awardID, terminalEnergy: energy,
            finalizedAt: finalizedAt, for: user, in: db, beforeTotals: beforeTotals) else {
        throw SQLiteWorkoutOutcomeFinalizerError.invalidEvent(workoutID: awardID)
    }
    return outcome
}
```

- [ ] **Step 6: Run the finaliser tests and the lock.**
  - Run: `--filter 'SQLiteHealthOutcomeFinalizerTests|SQLiteWorkoutOutcomeFinalizerTests|SQLiteImmediateWorkoutOutcomeTests|SQLiteRecoveryEnergyXPStoreTests|HevyOutcomeCharacterizationTests'`
  - Expected: all pass.
- [ ] **Step 7: Commit.**
  - `git add` the four files.
  - `git commit -m "Finish a result by source, and add the Apple Health result helper"`

### Task 5: Health rewards stay visible and replay from stored rolls

**Files:**
- Modify `SQLiteEquipmentStore.swift:54-67` and `:96-115`.
- Modify `SQLiteProjectionStore.swift:229-234`.
- Create `Tests/IronroadPersistenceTests/HealthRewardVisibilityTests.swift`.

**Interfaces:**
- Consumes: `readEquipmentState(from:includePending:for:)`; `writeEquipmentDrop(_:workoutID:to:for:)`; `writeSessionDropRolls(_:workoutID:to:for:)`; `SQLiteProjectionStore.replay(fromDate:reason:now:for:)`; `SQLiteEquipmentStore.update(slot:itemID:at:for:)`.
- Produces: no new API (behaviour only).

- [ ] **Step 1: Write the failing tests.**

```swift
import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Health session reward visibility")
struct HealthRewardVisibilityTests {
    private let occurredAt = Date(timeIntervalSince1970: 86_400 * 19_700)
    private let awardID = "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"

    @Test("An item won by a Health session is owned, listed and can be equipped")
    func healthEquipmentIsVisible() async throws {
        let database = try IronroadDatabase.inMemory()
        let (award, at) = (awardID, occurredAt)
        try await database.writer.write { db in
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.endurance,
                skill: .endurance, xp: 1_250, occurredAt: at)
            try writeEquipmentDrop(WorkoutEquipmentDrop(itemID: .ironboundBarbell, slot: .weapon, baseWorkoutXP: 1_250,
                roll: 0, chance: WorkoutDropTable.ironboundBarbellChance(baseWorkoutXP: 1_250), acquiredAt: at),
                workoutID: award, to: db, for: .owner)
        }
        let owned = try await database.writer.read { db in
            (try readEquipmentState(from: db, includePending: false, for: .owner).ownedItemIDs,
             try readEquipmentState(from: db, includePending: true, for: .owner).ownedItemIDs)
        }
        #expect(owned.0 == [.ironboundBarbell] && owned.1 == [.ironboundBarbell])
        let result = try await SQLiteEquipmentStore(database: database)
            .update(slot: .weapon, itemID: .ironboundBarbell, at: occurredAt.addingTimeInterval(60), for: .owner)
        guard case .updated(let state) = result else { Issue.record("Expected .updated, got \(result)"); return }
        #expect(state.equippedItemIDs == [.ironboundBarbell])
    }

    @Test("Replay materialises a rolled Health session's drops from its stored rolls")
    func rolledSessionReplays() async throws {
        let database = try IronroadDatabase.inMemory()
        let (award, at) = (awardID, occurredAt)
        try await database.writer.write { db in
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.endurance,
                skill: .endurance, xp: 1_250, occurredAt: at)
            try writeSessionDropRolls(Array(repeating: 0, count: 9), workoutID: award, to: db, for: .owner)
        }
        _ = try await SQLiteProjectionStore(database: database)
            .replay(fromDate: nil, reason: .devReplay, now: occurredAt.addingTimeInterval(60), for: .owner)
        let rows = try await database.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT item_id, quantity FROM session_drop WHERE workout_id = ? ORDER BY item_id",
                                               arguments: [award])
        }
        let expected = SessionDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: Array(repeating: 0, count: 8))
            .sorted { $0.itemID.rawValue < $1.itemID.rawValue }
        #expect(rows.map { $0["item_id"] as String } == expected.map(\.itemID.rawValue))
        #expect(rows.map { $0["quantity"] as Int } == expected.map(\.quantity))
    }

    @Test("Replay never mints rolls or drops for a Health award recorded before stage 1")
    func legacyAwardStaysEmpty() async throws {
        let database = try IronroadDatabase.inMemory()
        let (award, at) = (awardID, occurredAt)
        try await database.writer.write { db in
            try HealthSessionTestSupport.insertLegacyAward(db, awardID: award, source: HealthSessionTestSupport.endurance,
                skill: .endurance, xp: 1_250, occurredAt: at)
        }
        _ = try await SQLiteProjectionStore(database: database)
            .replay(fromDate: nil, reason: .devReplay, now: occurredAt.addingTimeInterval(60), for: .owner)
        #expect(try await HealthSessionTestSupport.counts(database, tables: ["session_drop_roll", "session_drop"]) == [0, 0])
    }
}
```

- [ ] **Step 2: Check which tests fail.**
  - Run: `--filter HealthRewardVisibilityTests`
  - Expected: `healthEquipmentIsVisible` and `rolledSessionReplays` fail; `legacyAwardStaysEmpty` passes (it is a guard).
- [ ] **Step 3: Change the equipment visibility queries.**
  - In both queries, replace `JOIN recovery_energy_xp_outcome outcome` with `LEFT JOIN recovery_energy_xp_outcome outcome`.
  - In `update`'s ownership check, replace `AND outcome.status <> 'pending'` with `AND COALESCE(outcome.status, 'terminal') <> 'pending'`.
  - In `readEquipmentState`, change the terminal clause to `let terminalClause = includePending ? "" : "AND COALESCE(outcome.status, 'terminal') <> 'pending'"`.
  - Update the comment above each query to say a Health drop has no Energy row by design and is terminal, as in `readSkillPets`.
- [ ] **Step 4: Change `SQLiteProjectionStore.swift:230`.**

```swift
    // A Health session recorded since stage 1 stores its nine unit rolls like
    // a Hevy session and reconciles from them. One recorded earlier has none
    // and stays skipped, so replay never mints retroactive luck for it.
    let rolledDerivedIDs = Set(try String.fetchAll(db, sql: """
        SELECT DISTINCT roll.workout_id FROM session_drop_roll roll
        JOIN derived_award award ON award.user_id = roll.user_id AND award.award_id = roll.workout_id
        WHERE roll.user_id = ?
        """, arguments: [user.rawValue]))
    for id in ids where !context.derivedAwardIDs.contains(id) || rolledDerivedIDs.contains(id) {
```

- [ ] **Step 5: Run the visibility and replay tests and the lock.**
  - Run: `--filter 'HealthRewardVisibilityTests|SQLiteEquipmentStoreTests|SQLiteProjectedSessionDropTests|SQLiteProjectionStoreTests|ScoringReplayAgreementTests|HevyOutcomeCharacterizationTests'`
  - Expected: all pass.
- [ ] **Step 6: Commit.**
  - `git commit -m "Treat a Health session's rewards as terminal, and replay only its stored rolls"`

### Task 6: The store opens and finishes the Health result

**Files:**
- Modify `SQLiteDerivedAwardStore.swift`.
- Modify `SQLiteStoreSet.swift:173-174`.
- Create `Tests/IronroadPersistenceTests/SQLiteDerivedAwardOutcomeTests.swift`.

**Interfaces:**
- Consumes: `openAndFinishHealthOutcome`, `makeWorkoutOutcomeEventID` (Task 4); `SQLiteWorkoutOutcomeFinalizer.init(content:deliveryCreationEnabled:deliveryIDGenerator:apnsIDGenerator:failpoint:)`.
- Produces:

```swift
public init(database: IronroadDatabase, bodyMassResolver: @escaping ProjectionBodyMassResolver = { _, _, _ in nil },
            muscleMemoryRules: MuscleMemory.Rules = .default, randomEventsEnabled: Bool = false,
            randomEventRules: RandomEventRules = .default,
            content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
            deliveryCreationEnabled: Bool = false)
init(database:bodyMassResolver:muscleMemoryRules:randomEventsEnabled:randomEventRules:content:deliveryCreationEnabled:
     eventIDGenerator: @escaping @Sendable () -> String,
     deliveryIDGenerator: @escaping @Sendable () -> String = { "delivery_" + … },
     apnsIDGenerator: @escaping @Sendable () -> UUID = UUID.init,
     terminalOutcomeFailpoint: SQLiteTerminalOutcomeFailpoint = .none)
```

- [ ] **Step 1: Write the failing tests** (`struct SQLiteDerivedAwardOutcomeTests`).
  - Helper: `store(_:delivery:failpoint:)` uses the internal init with `eventIDGenerator: { HealthSessionTestSupport.eventID(1) }`, `deliveryIDGenerator: { "delivery_\(counter.take())" }` and `apnsIDGenerator: { HealthSessionTestSupport.uuid(counter.take()) }`.
  - Requests: `DerivedAwardRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: HealthSessionTestSupport.mindful.id, skill: .prayer, xp: 600, occurredAt: Date(timeIntervalSince1970: 86_400 * 19_700), formulaVersion: 1)`.
  - Tests, each as in Task 4's style (fetch outside closures, assert after):
    1. `mindfulSessionHasOneResult` — `.recorded`; the outcome has `source == .healthKit`, `id == eventID(1)`, title "Mindful minutes", `schemaVersion == 2`, neutral `energyXP`, `finalizedAt == receivedAt`; `presentation.category == .levelUp` and the body ends with "XP earned from Mindful minutes."; counts `[game_event, event_receipt, recovery_energy_workout_debit, recovery_energy_xp_outcome] == [1, 1, 0, 0]`.
    2. `levelGainNoticesAndDeliveries` — `registerDevices`; `let expected = try LevelUpNotificationContent.notices(for: outcome)`.
       - Stored `workout_level_up_notice.notification_id` (in rowid order) equals `expected.map(\.notificationID)`.
       - One notice body is `"Your Prayer level is now \(prayerLevelAfter)."`.
       - Counts `[level_up_push_delivery, push_delivery] == [expected.count * 2, 0]`. Fitness is counted through `expected`, never by hand.
    3. `preferencesGovernPushes(levelUps:summaries:)`, with `arguments: [(true, true), (true, false), (false, true), (false, false)]`. Before recording, run `UPDATE notification_preference SET level_ups = ?, workout_summaries = ? WHERE user_id = 'owner'`, then expect:
       - `notices == expected.count`;
       - `level_up_push_delivery == (levelUps ? expected.count * 2 : 0)`;
       - `push_delivery == (!levelUps && summaries ? 2 : 0)`.
    4. `retryCreatesNothing` — record; `before = snapshot`; record again with `receivedAt + 600`; expect `.duplicate` and `snapshot == before`.
    5. `finishFailureRollsBack` — `registerDevices`; `empty = snapshot`; `await #expect(throws: SQLiteTerminalOutcomeInjectedFailure.afterDeliveries)` with `failpoint: .afterDeliveries`; `snapshot == empty`; a healthy retry is `.recorded` and has an outcome.
    6. `legacyAwardsStaySilent` — `insertLegacyAward` for `"derived-11111111-1111-4111-8111-111111111111"` a day earlier, then record the new award. `SELECT source_workout_id FROM game_event` equals `[newAwardID]`.
    7. `futureSkewFinishesAtSessionTime` — `receivedAt = occurredAt - 120` gives `finalizedAt == occurredAt`.
- [ ] **Step 2: Check the tests fail.**
  - Run: `--filter SQLiteDerivedAwardOutcomeTests`
  - Expected: compile errors (the new init parameters are missing).
- [ ] **Step 3: Implement.**
  - Add `private let outcomeFinalizer: SQLiteWorkoutOutcomeFinalizer` and `private let eventIDGenerator: @Sendable () -> String`.
  - Make the public init forward to the internal init with `eventIDGenerator: makeWorkoutOutcomeEventID`.
  - The internal init builds `SQLiteWorkoutOutcomeFinalizer(content: content, deliveryCreationEnabled: deliveryCreationEnabled, deliveryIDGenerator: deliveryIDGenerator, apnsIDGenerator: apnsIDGenerator, failpoint: terminalOutcomeFailpoint)`.
  - In `record`'s write closure, right after the duplicate/conflict block, add `let beforeTotals = try readTotals(in: db, for: user)`. After the Roadwarden block and before `return .recorded(...)`, add:

```swift
            // Decision B: the same result, congratulations and pushes as a
            // workout, in this same transaction; a retry above never reaches here.
            try openAndFinishHealthOutcome(
                awardID: request.awardID, title: DerivedAwards.sessionTitle(for: source),
                occurredAt: request.occurredAt, receivedAt: receivedAt, beforeTotals: beforeTotals,
                eventID: eventIDGenerator(), finalizer: outcomeFinalizer, in: db, for: user
            )
```

  - Update the type's header comment to name the result.
  - In `SQLiteStoreSet.swift:173-174`, pass `content: workoutOutcomeContent, deliveryCreationEnabled: deliveryCreationEnabled`.
- [ ] **Step 4: Run the store tests and the lock.**
  - Run: `--filter 'SQLiteDerivedAwardOutcomeTests|SQLiteDerivedAwardStoreTests|SQLiteKineticsTests|SQLiteCanonicalDecayTests|ProjectionMutationTests|ScoringReplayAgreementTests|SQLiteRandomEventStoreTests|SQLiteStoreSetTests|HevyOutcomeCharacterizationTests'`
  - Expected: all pass. `SQLiteDerivedAwardStoreTests.secondAccountInvisible` passes because of the provisioning.
- [ ] **Step 5: Commit.**
  - `git commit -m "An Apple Health award opens and finishes the same result as a workout"`

### Task 7: The store rolls Hevy's rewards (decision A)

**Files:**
- Modify `SQLiteDerivedAwardStore.swift` and `SQLiteStoreSet.swift:173-174`.
- Modify `Tests/IronroadPersistenceTests/SQLiteRandomEventStoreTests.swift` (all 7 constructions at `:25, 44, 91, 113, 152, 155, 170`).
- Create `Tests/IronroadPersistenceTests/SQLiteDerivedAwardRewardTests.swift`.

**Interfaces:**
- Consumes: `SessionRewardDraws.draw` (Task 2); `readEquipmentState`; `validate(unitRolls:)`, `validate(petRolls:)`, `validate(sessionDrops:)`, `validate(clueScrollRoll:clueScrollChance:)` (`SQLiteStores.swift:1193-1275`); `writeSessionDropRolls`; `writeEquipmentDrop`; `writeSkillPetDrops(_:xpBySkill:workoutID:acquiredAt:to:for:)`; `judgeClueScrolls(db:workoutID:occurredAt:session:for:)`; `issueClueScroll(db:user:at:source:sourceRef:rules:roll:chance:)`.
- Produces: new trailing parameters on both inits, after `deliveryCreationEnabled`: `clueScrollRules: ClueScrollRules = .default` and `dropRoll: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) }`.

- [ ] **Step 1: Write the failing tests** (`struct SQLiteDerivedAwardRewardTests`).
  - Request: an endurance award of 1,250 XP. Record through `SQLiteDerivedAwardStore(database:, dropRoll:)`.
  - Tests:
    1. `winningRollsWinEverything` (`{ 0 }`):
       - one `equipment_drop` with `source_workout_id == awardID` and `chance == WorkoutDropTable.ironboundBarbellChance(baseWorkoutXP: 1_250)`; `SQLiteEquipmentStore.state` owns `.ironboundBarbell`;
       - `skill_pet` skills == `["endurance"]`;
       - `session_drop` item IDs and quantities == `SessionDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: 8×0)`, sorted;
       - `session_drop_roll` == 9×0;
       - one `clue_scroll` with source `'session'`, `source_ref == awardID`, `chance == ClueScrollRules.default.chance(baseWorkoutXP: 1_250)`.
    2. `losingRollsWinNothing` (`{ 0.999 }`) — the four reward tables are empty; `session_drop_roll` == 9×0.999.
    3. `drawOrderMatchesWorkouts` — `HealthSessionTestSupport.Rolls([0.9, 0.0, 0.11, 0.12, 0.13, 0.14, 0.15, 0.16, 0.17, 0.18, 0.9])`:
       - no `equipment_drop` (0.9 is at least the 25% cap);
       - `skill_pet.roll == 0.0`;
       - `session_drop_roll == script[2...]`;
       - `rolls.drawn == 11`.
    4. `scrollsAskForEvidence` (see [OPEN 4]) — `insertScroll(id: 1, .sessionsSinceIssue, target: 1)` and `insertScroll(id: 2, .setsOnSkill, target: 1, skill: .chest)`, issued a day before; record with `{ 0.999 }`:
       - `completed_workout_id` by ID == `[awardID, nil]`;
       - `session_drop` quantity for `FragmentSets.ironFrame.itemID` on the award == 2.
    5. `ownedItemIsNotDroppedTwice` — two awards an hour apart, both `{ 0 }`; both `.recorded`; `equipment_drop` count == 1.
- [ ] **Step 2: Check the tests fail.**
  - Run: `--filter SQLiteDerivedAwardRewardTests`
  - Expected: a compile error (`dropRoll:`).
- [ ] **Step 3: Implement.** Store `clueScrollRules` and `dropRoll`.
  - Directly after the `INSERT INTO derived_award`, before `performReplay`:

```swift
            // Decision A: the workout's draws, order and odds. Base is the
            // award as scored on the phone, before P: the unmodified figure
            // every Hevy roll reads.
            let draws = SessionRewardDraws.draw(
                baseXPBySkill: [request.skill: request.xp],
                ownedItemIDs: try readEquipmentState(from: db, includePending: true, for: user).ownedItemIDs,
                occurredAt: request.occurredAt, clueScrollRules: clueScrollRules, dropRoll: dropRoll
            )
            try validate(unitRolls: draws.unitRolls)
            try validate(petRolls: draws.petRolls)
            try validate(sessionDrops: draws.sessionDrops)
            try validate(clueScrollRoll: draws.clueScrollRoll, clueScrollChance: draws.clueScrollChance)
            // Replay (below) materialises unopened drops from these exact rolls.
            try writeSessionDropRolls(draws.unitRolls, workoutID: request.awardID, to: db, for: user)
```

  - After `forgeKinetics`, before Roadwarden:

```swift
            let committedXP: [Skill: Double] = try Row.fetchAll(db, sql: """
                SELECT skill, xp FROM xp_event WHERE user_id = ? AND workout_id = ? AND kind = 'earned'
                """, arguments: [user.rawValue, request.awardID]).reduce(into: [:]) { result, row in
                guard let skill = Skill(rawValue: row["skill"] as String) else { throw WorkoutScoring.Error.invalidProgression }
                result[skill] = row["xp"] as Double
            }
            if let drop = draws.equipmentDrop {
                try writeEquipmentDrop(drop, workoutID: request.awardID, to: db, for: user)
            }
            _ = try writeSkillPetDrops(draws.petRolls, xpBySkill: committedXP, workoutID: request.awardID,
                                       acquiredAt: request.occurredAt, to: db, for: user)
            // Scrolls ask for evidence, never for the source: no scored sets, so
            // set and volume scrolls find nothing; it is still a sitting.
            try judgeClueScrolls(db: db, workoutID: request.awardID, occurredAt: request.occurredAt,
                                 session: ClueScrollSession(scoredSetCountBySkill: [:], volumeBySkill: [:]), for: user)
            if let roll = draws.clueScrollRoll {
                _ = try issueClueScroll(db: db, user: user, at: request.occurredAt, source: .session,
                                        sourceRef: request.awardID, rules: clueScrollRules,
                                        roll: roll, chance: draws.clueScrollChance)
            }
```

  - In `SQLiteStoreSet.swift`, pass `clueScrollRules: clueScrollRules`.
  - In `SQLiteRandomEventStoreTests`, add `dropRoll: { 0.999 }` to every `SQLiteDerivedAwardStore(...)`. `attestedCompletion` inserts a `session_drop` row, and `:106` asserts a zero count; random luck would make both flaky.
- [ ] **Step 4: Run the reward tests, the full persistence suite and the lock.**
  - Run: `--filter 'SQLiteDerivedAwardRewardTests|SQLiteDerivedAwardOutcomeTests|SQLiteDerivedAwardStoreTests|SQLiteRandomEventStoreTests|SQLiteClueScrollTests|SQLiteSkillPetTests|SQLiteSessionDropTests|HevyOutcomeCharacterizationTests'`, then run the full persistence suite twice (`--filter IronroadPersistenceTests`) to catch flakes from the random default.
  - Expected: all pass. If a test flakes, it records a derived award and asserts on reward tables: give it `dropRoll: { 0.999 }`.
- [ ] **Step 5: Commit.**
  - `git commit -m "A Health session rolls every reward a workout rolls, on the same odds"`

### Task 8: Real route (composition) proof

**Files:** Create `Tests/IronroadPersistenceTests/HealthOutcomeCompositionTests.swift`.

**Interfaces:**
- Consumes: `SQLiteStoreSet(database:user:energyXPDeadlinePolicy:now:deliveryCreationEnabled:refreshExerciseTemplates:)`; `ServerComposition.build(stores:settings:fetchWorkout:currentUser:now:logger:)`; the `ServerSettings` initializer exactly as in `BodyMassCompositionTests.swift:27-32`.
- Produces: `struct HealthOutcomeCompositionTests`.

- [ ] **Step 1: Write the test.** Pattern: `BodyMassCompositionTests.swift:15-80`.
  - Setup:
    - a file-backed `IronroadDatabase` in a temporary directory;
    - `now = Date(timeIntervalSince1970: 1_800_000_000)`;
    - one iOS registration inserted by SQL;
    - `deliveryCreationEnabled: true`.
  - POST `/awards/derived` twice with `appWriteAPIKey` and body `APIJSONCoding.encode(DerivedAwardRequest(awardID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", source: "healthkit.mindful-minutes", skill: .prayer, xp: 600, occurredAt: now.addingTimeInterval(-60), formulaVersion: 1))`. Expect 200 both times, with `receipt.duplicate` `false` then `true`.
  - `GET /outcomes?state=unseen` (read key): exactly one outcome, with `source == .healthKit`, `workoutID == awardID` and `workoutTitle == "Mindful minutes"`.
  - `GET /workouts/<awardID>`: 200, and a `WorkoutDetailPayload` with `exercises.isEmpty && detailsAvailable`. This is the "View result" target.
  - Inside the same closure, read `level_up_push_delivery` and assert its count equals `try LevelUpNotificationContent.notices(for: outcome).count`.
- [ ] **Step 2: Run.**
  - Run: `--filter HealthOutcomeCompositionTests`
  - Expected: pass. It proves `SQLiteStoreSet` wiring end to end; it would have failed before Task 6.
- [ ] **Step 3: Commit.**
  - `git commit -m "Prove a Health post reaches /outcomes and its pushes through the real server"`

### Task 9: Phone and Watch

**Files:**
- Modify `Apps/watchOS/WatchWorkoutReadModels.swift` (append) and `Apps/watchOS/WatchSkillGridScreen.swift:865-871`.
- Modify `AppsTests/Shared/WorkoutOutcomeClientTests.swift`, `AppsTests/iOS/PhoneOutcomeInboxTests.swift` and `AppsTests/watchOS/WatchWorkoutStyleTests.swift`.

**Interfaces:**
- Produces: `enum WatchWorkoutDetailCopy { static func emptyExercisePanel(workoutID: String, detailMessage: String?) -> (title: String, message: String) }`.

- [ ] **Step 1: Write the failing tests** (all in existing files, so no project regeneration).
  - `WorkoutOutcomeClientTests.healthResultDecodesLikeAWorkout`: build `fixtureOutcome()` again with `source: .healthKit`, `sourceWorkoutID`/`workoutID` `"derived-8f2b41c0-…"` and `workoutTitle: "Mindful minutes"`. Stub it as in `readsFrozenOutcomesWithReadKey`, and expect `client.outcome(eventID:)` to equal it.
  - `PhoneOutcomeInboxTests.healthResultEntersInbox`:
    - `let identity = PhoneOutcomeConnectionIdentity(readScope: "health", configurationVersion: 0)`;
    - build the Health payload from `phoneOutcomeFixture()`'s fields with `source: .healthKit`, the derived ID and `"Mindful minutes"`, then `.validated()`;
    - `PhoneOutcomeInbox(clientProvider: { api }, identityProvider: { identity })`, then `await inbox.refresh()`;
    - expect `inbox.canonicalWorkout(for: derivedID, connection: identity) == outcome` and `inbox.items.compactMap(\.workoutOutcome) == [outcome]`.
  - `WatchWorkoutStyleTests.healthDetailCopy`:
    - `WatchWorkoutDetailCopy.emptyExercisePanel(workoutID: "derived-8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2", detailMessage: nil).title == "RECORDED IN APPLE HEALTH"`;
    - a Hevy ID gives `"SUMMARY SAVED"` and the existing message.
- [ ] **Step 2: Implement.**

```swift
/// A workout detail with no exercise list. A Health session never has one by
/// design, so it must not read as old history.
enum WatchWorkoutDetailCopy {
    static func emptyExercisePanel(workoutID: String, detailMessage: String?) -> (title: String, message: String) {
        if DerivedAwards.isDerivedAwardID(workoutID) {
            return ("RECORDED IN APPLE HEALTH",
                    detailMessage ?? "Recorded in Apple Health and scored on your iPhone. The readings stayed on the phone.")
        }
        return ("SUMMARY SAVED",
                detailMessage ?? "This workout predates detailed set history. Its awarded XP is still included.")
    }
}
```

  At `WatchSkillGridScreen.swift:865-871`, use `let copy = WatchWorkoutDetailCopy.emptyExercisePanel(workoutID: detail.id, detailMessage: detail.detailMessage)` and pass `copy.title` and `copy.message`.
- [ ] **Step 3: Compile both apps.**
  - iOS: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project Ironroad.xcodeproj -scheme Ironroad -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/source-neutral-outcomes-xcode/DerivedData" -clonedSourcePackagesDirPath "/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/source-neutral-outcomes-xcode/SourcePackages" CODE_SIGNING_ALLOWED=NO build`
  - Watch: the same command with `-scheme IronroadWatch -destination 'generic/platform=watchOS Simulator'`.
  - Expected: `** BUILD SUCCEEDED **` for both.
- [ ] **Step 4: Run the app tests.**
  - iOS: `xcodebuild test … -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:IronroadTests/WorkoutOutcomeClientTests -only-testing:IronroadTests/PhoneOutcomeInboxTests`
  - Watch: `-scheme IronroadWatch -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' -only-testing:IronroadWatchTests/WatchWorkoutStyleTests`
  - Use the same derived-data and package paths. Expected: `** TEST SUCCEEDED **`.
- [ ] **Step 5: Commit.**
  - `git commit -m "Show a Health result's log entry as recorded in Apple Health on the Watch"`

### Task 10: Verification evidence and release notes

**Files:**
- Create `docs/operations/2026-09-22-health-results-parity-qualification.md`.
- Update the status line of the spec.
- Update `docs/roadmap/*` through the tools only.

- [ ] **Step 1: Full Swift gate.**
  - Run: `./scripts/test.sh --cache-path "/Volumes/2TB SSD_Storage/MacOffload/Development/Cache/swift/pr105-qualification"`
  - Record the "Test run with N tests" line. If it is missing, search the log for `Fatal error`.
- [ ] **Step 2: Linux.** The migration is unverified until it has run on Linux.
  - If Docker is available, run the full suite in the production build stage, with `scripts`, `qa/fixtures`, `qa/calibration` and `Apps/Fixtures` mounted read-only (lessons, 9 and 15 September).
  - The characterization test is macOS-only by design.
  - If Docker is unavailable, write in the document that the Linux gate is owed before any deploy.
- [ ] **Step 3: Migration rehearsal on a copy.** Only if a checksum-verified copy already exists locally (`/private/tmp/ironroad-production-readiness-*/database-*/verified.sqlite`):
  - copy it to `…/<date>.rehearsal.sqlite`;
  - run `./scripts/rehearse-sqlite-migrations.sh <copy>.rehearsal.sqlite --confirm-disposable-copy`;
  - then read back `SELECT COUNT(*) FROM game_event`, `PRAGMA foreign_key_check` and `PRAGMA integrity_check`.
  - Never download production data without Ollie's approval.
- [ ] **Step 4: App gates.** Re-run Task 9, Steps 3-4.
- [ ] **Step 5: Write the qualification and release-notes document.** It covers:
  - what changed, and the three fixes Ollie will see;
  - the evidence (test counts, golden files unchanged since Task 1's commit, and `git diff <task1-commit> -- qa/fixtures/outcomes` empty);
  - migration identifier and rehearsal result;
  - the risks listed under "Risks" below;
  - the release order: the server first; phone and Watch only for the Watch copy fix;
  - "Deployment to Fly and phone install pending Ollie's go-ahead";
  - "No retrospective notices: the 22 September Prayer levels stay silent".
- [ ] **Step 6: Roadmap.**
  - `python3 tools/roadmap/claim.py nt-source-neutral-outcomes --release branch --evidence docs/operations/2026-09-22-health-results-parity-qualification.md`
  - Commit the graph and both built pages.
  - `tools/roadmap/push_roadmap_to_master.sh "nt-source-neutral-outcomes: stage 1 on branch"`
  - Republish `docs/roadmap/tech-tree.html` to `meta.artifactUrl` with the Artifact tool.
- [ ] **Step 7: Commit.**
  - `git commit -m "Record stage 1 qualification: Apple Health results match workouts"`

---

## Open questions

**Resolved on review, 22 September 2026:** all five recommendations are accepted. They follow
from Ollie's decisions rather than adding new product choices. For [OPEN 4] in particular, a
Health session counts as a sitting because decision A ties rules to evidence rather than to
the source, and a sitting needs no sets. [OPEN 3] keeps the stored Health session titles for
now and revisits them once PR #118 merges.

- **[OPEN 1] Migration identifier.** PR #114 (`Codex/weekly-decay-digest`, open) already registers `v41-decay-digest`. **Recommend `v42-health-outcome-source`**, rechecked against master when merging, with the ledger order following master. The content does not depend on the number.
- **[OPEN 2] Accounts with no saved switches.** Only the owner has a `notification_preference` row, and the finaliser throws without one. That would break Health awards for a second account; `SQLiteDerivedAwardStoreTests.secondAccountInvisible` would fail. **Recommend** provisioning the v10 defaults, idempotently, inside the Health transaction only. It is a no-op for the owner, and Hevy is untouched. The alternative is changing that test to seed a row.
- **[OPEN 3] Result title.** **Recommend `DerivedAwards.sessionTitle(for:)`** ("Mindful minutes", "Mobility work", "Steady-state effort", "Interval effort"). It is what the Adventure Log already stores. The spec's "Mindful session" and "Mobility session" come from PR #118, which is unmerged, phone-side only, and uses "session", which the `DerivedAwardSource` docs deliberately avoid. The title could be switched in a follow-up once #118 merges.
- **[OPEN 4] Scroll judging.** Decision A says rules needing sets "have nothing to match". "Log n sittings" (`sessions_since_issue`) needs only a session, and the live progress read already counts Health awards (`SQLiteClueScrollStore.swift:359-371`). **Recommend** that a Health session can complete a sittings scroll (`scrollsAskForEvidence` asserts this). If Ollie disagrees, skip `judgeClueScrolls` for Health and flip that test.
- **[OPEN 5] Zero-XP Health awards.** These get a zero-XP result, and with diagnostics on a "Checked" push, exactly as a zero-XP Hevy workout does. The phone's Prayer path never posts 0 XP (`PrayerAwardStore.swift:246`). **Recommend** parity.

## Risks

- **Rare cross-path race.** Hevy reads owned equipment before its transaction (`SQLiteStores.swift:240-245`). If a Health session wins the barbell in between, the Hevy commit fails on `equipment_drop`'s primary key and the ingest retry recovers. Accepted for stage 1; stage 2's single commit path removes it.
- **Random default.** A random default `dropRoll` could make an unreviewed test flaky; Task 7, Step 4 runs the suite twice to catch that.
- **Merge conflicts.** PR #114 touches `SQLiteGameEventStore` and the outbox, not the functions changed here. PR #117 touches only `Activity/`.

### Critical Files for Implementation
- /Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/source-neutral-outcomes/Sources/IronroadPersistence/SQLiteDerivedAwardStore.swift
- /Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/source-neutral-outcomes/Sources/IronroadPersistence/SQLiteWorkoutOutcomeFinalizer.swift
- /Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/source-neutral-outcomes/Sources/IronroadPersistence/WorkoutOutcomeSnapshotMigration.swift (template for the new `OutcomeSourceMigration.swift`)
- /Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/source-neutral-outcomes/Sources/IronroadServer/ScoringWorkoutProcessor.swift
- /Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/source-neutral-outcomes/Sources/IronroadPersistence/SQLiteProjectionStore.swift (with `SQLiteEquipmentStore.swift`)
