# Multi-User Seams Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every user-scoped row, store and route carry a user identity, so that adding real accounts later is a change to one resolver rather than a rewrite of the persistence layer.

**Architecture:** A `UserID` value type threaded through every store protocol and every user-scoped table, plus exactly one function that answers "whose request is this?" — which today returns a constant. No accounts, no authentication, no registration, no per-user credentials. The system behaves identically after this plan as before it; only its shape changes.

**Tech Stack:** Swift 6.0 strict concurrency, GRDB 7.11 over SQLite, Hummingbird, swift-testing.

**Spec:** No product design document exists for multi-user Ironroad. This plan implements a structural decision recorded here rather than a designed feature, and it deliberately stops short of anything that would need one.

## Why this is a plan and not a diff

This changes the schema of a database holding real, irreplaceable training history, and most of the affected tables need full SQLite table rebuilds rather than an `ALTER TABLE ADD COLUMN`. The repository already has the right discipline for this — `scripts/rehearse-sqlite-migrations.sh` and section 3 of the production runbook exist precisely so schema changes are rehearsed against a copy of production before they run against it. This plan follows that discipline.

## Global Constraints

- **UK English in all user-facing copy.**
- **Behaviour must not change.** Every one of the 479 existing tests must still pass, unmodified except where a signature gains a `UserID` parameter. If a test needs its *expectations* changed, something has gone wrong.
- **Every constant is configurable, never inlined.**
- **`Apps/Shared/Orchestration` is compiled twice** — as the SPM target `IronroadAppOrchestration` and inline into both app targets. Files there may import only `Foundation` and `IronroadCore`. Never `SwiftUI`, `UIKit` or `CoreGraphics`.
- **Migrations are append-only.** Never edit `v1` through `v8`. The runbook's rehearsal step replays the whole chain against a production copy; editing history invalidates it.
- **XP, awards and the set trace remain append-only and immutable.** This plan adds a column to those tables. It must not alter, recompute or reorder a single existing value.
- **Do not deploy as part of this plan.** At this September 2 checkpoint production was the pre-cutover deployment. Ironroad cutover happened on September 3; see `docs/operations/production-runbook.md` for current production instructions. This plan lands in the repository only.

## Explicit non-goals

Do not build any of these. They need a product design document that does not exist, and building them speculatively is how the seam becomes a half-finished feature:

- authentication, sessions, registration, or a login screen;
- per-user Hevy API keys, or storage for them;
- routing an inbound Hevy webhook to a user — today one webhook secret means one account;
- per-user `READ_API_KEY` / `APP_WRITE_API_KEY`;
- a user picker, profile screen, or anything visible in either app;
- multi-tenancy in the SQLite topology. The runbook is explicit that this is a single-Machine, single-volume deployment.

The finished state of this plan is a system that still serves exactly one person, whose every row knows whose it is.

## What is and is not user-scoped

This distinction is the substance of the plan. Get it wrong and the seam is worthless.

| Table | Scoped? | Why |
|---|---|---|
| `ingest` | Yes | One person's webhook deliveries |
| `rolling_best` | **Yes — PK rebuild** | Keyed on `exercise_id`, a *catalogue* id. Two users both have a best bench. |
| `xp_award` | Yes | One person's earned XP |
| `xp_event` | Yes | One person's per-skill ledger |
| `workout_log` | Yes | |
| `workout_exercise` | Yes | |
| `workout_set` | Yes | |
| `workout_set_xp` | Yes | |
| `recovery_energy_workout_debit` | Yes | |
| `recovery_energy_xp_outcome_v6` | Yes | |
| `equipment_drop` | **Yes — PK rebuild** | Keyed on `item_id`, a *catalogue* id. The second person to earn the Ironbound Barbell would collide with the first. |
| `exercise_template` | **No** | A cache of Hevy's global template library. Shared, and correctly so — caching it per user would multiply API calls for no benefit. |

`equipment_drop` and `rolling_best` are the two that genuinely break with a second user rather than merely being untidy. `idx_equipment_one_item_per_equipped_slot` must also become per-user, or one person equipping a weapon would block everyone else.

## Verification commands

```sh
swift test
swift test --filter IronroadPersistenceTests
./scripts/rehearse-sqlite-migrations.sh

xcodegen generate
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Baseline is **479 tests across 68 suites**. That number must not fall.

## File Structure

**Create:**

| File | Responsibility |
|---|---|
| `Sources/IronroadCore/UserID.swift` | The identity value type and the single owner constant. |
| `Sources/IronroadServer/CurrentUser.swift` | The one place that answers "whose request is this?". |
| `Tests/IronroadCoreTests/UserIDTests.swift` | |
| `Tests/IronroadPersistenceTests/MultiUserScopingTests.swift` | Migration and scoping behaviour. |
| `Tests/IronroadServerTests/CurrentUserTests.swift` | |

**Modify:**

| File | Change |
|---|---|
| `Sources/IronroadPersistence/Database.swift` | Add migration `v9-user-scoping`. |
| `Sources/IronroadPersistence/SQLite*.swift` (7 stores) | Every query gains a `user_id` predicate. |
| `Sources/IronroadServer/Stores.swift` | Every user-scoped protocol method gains a `UserID`. |
| `Sources/IronroadServer/WebhookRouter.swift` | Routes resolve the current user once and pass it down. |
| `Sources/IronroadServer/ScoringWorkoutProcessor.swift` | Threads the `UserID` through scoring. |
| `Sources/IronroadServer/ServerConfiguration.swift` | Body mass becomes a per-user lookup with one entry. |
| `docs/operations/production-runbook.md` | A v9 rehearsal note in section 3. |

---

### Task 1: The identity type

**Files:**
- Create: `Sources/IronroadCore/UserID.swift`
- Test: `Tests/IronroadCoreTests/UserIDTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces: `UserID` — `public struct`, `Sendable`, `Hashable`, `Codable`, `CustomStringConvertible`, `init(_ rawValue: String) throws`, `var rawValue: String`, `static let owner: UserID`, `enum UserID.ValidationError`.

**Why validation:** this value goes into a SQL predicate on every query in the system. Constraining it to a safe alphabet at construction means no call site has to think about it again.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadCoreTests/UserIDTests.swift`:

```swift
@testable import IronroadCore
import Foundation
import Testing

@Suite("User identity")
struct UserIDTests {
    @Test("The owner identity is stable and must never change")
    func ownerIsStable() {
        // This value is written into every row of a live database. Changing it
        // orphans every record the owner has ever earned.
        #expect(UserID.owner.rawValue == "owner")
    }

    @Test("A valid identity round-trips")
    func validIdentityRoundTrips() throws {
        let id = try UserID("abc123")
        #expect(id.rawValue == "abc123")
        #expect(id.description == "abc123")
    }

    @Test("An empty identity is rejected")
    func emptyIsRejected() {
        #expect(throws: UserID.ValidationError.empty) {
            try UserID("")
        }
    }

    @Test("Characters outside the safe alphabet are rejected")
    func unsafeCharactersAreRejected() {
        for raw in ["a b", "a'b", "a;b", "a\"b", "a/b", "a%b"] {
            #expect(throws: UserID.ValidationError.unsupportedCharacters) {
                try UserID(raw)
            }
        }
    }

    @Test("An over-long identity is rejected")
    func overLongIsRejected() {
        #expect(throws: UserID.ValidationError.tooLong) {
            try UserID(String(repeating: "a", count: 65))
        }
    }

    @Test("Hyphens and underscores are allowed")
    func separatorsAreAllowed() throws {
        _ = try UserID("a-b_c")
    }

    @Test("Identity round-trips through JSON")
    func isCodable() throws {
        let data = try JSONEncoder().encode(UserID.owner)
        #expect(try JSONDecoder().decode(UserID.self, from: data) == UserID.owner)
    }

    @Test("Two identities with the same raw value are equal and hash alike")
    func equalityIsByValue() throws {
        let first = try UserID("same")
        let second = try UserID("same")
        #expect(first == second)
        #expect(Set([first, second]).count == 1)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter UserIDTests`
Expected: FAIL — `cannot find 'UserID' in scope`.

- [ ] **Step 3: Write the implementation**

Create `Sources/IronroadCore/UserID.swift`:

```swift
import Foundation

/// Who a row, request or calculation belongs to.
///
/// Ironroad serves exactly one person today and `UserID.owner` is the only
/// value in existence. This type exists so that fact lives in one constant
/// rather than being assumed by every query, table and route in the system.
/// Adding real accounts later becomes a change to who supplies the value,
/// not a change to what reads it.
///
/// The raw value reaches SQL predicates, so it is constrained to a safe
/// alphabet at construction and never validated again downstream.
public struct UserID: Sendable, Hashable, Codable, CustomStringConvertible {
    public enum ValidationError: Error, Equatable {
        case empty
        case tooLong
        case unsupportedCharacters
    }

    public static let maximumLength = 64

    private static let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")

    public let rawValue: String

    public init(_ rawValue: String) throws {
        guard !rawValue.isEmpty else { throw ValidationError.empty }
        guard rawValue.count <= Self.maximumLength else { throw ValidationError.tooLong }
        guard rawValue.allSatisfy(Self.allowed.contains) else {
            throw ValidationError.unsupportedCharacters
        }
        self.rawValue = rawValue
    }

    /// The single account this deployment serves.
    ///
    /// This value is persisted in every user-scoped row. It must never change:
    /// altering it orphans every award, workout and item the owner has earned.
    public static let owner = UserID(unchecked: "owner")

    /// Bypasses validation for compile-time constants known to be safe.
    private init(unchecked rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }

    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        try self.init(raw)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter UserIDTests`
Expected: PASS, 8 tests.

- [ ] **Step 5: Commit**

```bash
git add Sources/IronroadCore/UserID.swift Tests/IronroadCoreTests/UserIDTests.swift
git commit -m "Add the user identity type"
```

---

### Task 2: The v9 scoping migration

The largest and riskiest task. Read section 3 of `docs/operations/production-runbook.md` before starting.

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift`
- Test: `Tests/IronroadPersistenceTests/MultiUserScopingTests.swift`

**Interfaces:**
- Consumes: `UserID` from Task 1.
- Produces: migration `"v9-user-scoping"`; every user-scoped table gains `user_id TEXT NOT NULL`.

**The three shapes of change, and which tables need which:**

1. **Column only** — `ALTER TABLE … ADD COLUMN user_id TEXT NOT NULL DEFAULT 'owner'`, then rebuild any affected index. Safe on tables whose primary key is `workout_id`, because Hevy workout identifiers are globally unique: `ingest`, `xp_award`, `workout_log`, `workout_exercise`, `workout_set`, `workout_set_xp`, `recovery_energy_workout_debit`, `recovery_energy_xp_outcome_v6`.
2. **Column plus unique-index rebuild** — `xp_event`, whose `idx_xp_event_unique` must include `user_id`.
3. **Full table rebuild** — `rolling_best` and `equipment_drop`, whose primary keys are catalogue identifiers rather than workout identifiers. SQLite cannot add a column to a primary key, so follow the same rebuild pattern migration `v6` already uses in this file: create the new table, copy rows in, drop the old, rename.

Leave `exercise_template` alone. It is a shared cache of Hevy's global library.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadPersistenceTests/MultiUserScopingTests.swift`. Follow the construction used by the existing `DatabaseTests.swift` for opening a temporary database and for seeding a v8 database:

```swift
import Foundation
import GRDB
@testable import IronroadCore
@testable import IronroadPersistence
import Testing

@Suite("Multi-user scoping migration")
struct MultiUserScopingTests {
    private static let scopedTables = [
        "ingest", "rolling_best", "xp_award", "xp_event",
        "workout_log", "workout_exercise", "workout_set", "workout_set_xp",
        "recovery_energy_workout_debit", "recovery_energy_xp_outcome_v6",
        "equipment_drop"
    ]

    @Test("Every user-scoped table carries a user_id after v9")
    func scopedTablesGainTheColumn() throws {
        let database = try openMigratedTestDatabase()
        try database.read { db in
            for table in Self.scopedTables {
                let columns = try db.columns(in: table).map(\.name)
                #expect(columns.contains("user_id"), "\(table) is missing user_id")
            }
        }
    }

    @Test("The shared exercise template cache is deliberately not scoped")
    func templateCacheStaysShared() throws {
        let database = try openMigratedTestDatabase()
        try database.read { db in
            let columns = try db.columns(in: "exercise_template").map(\.name)
            #expect(!columns.contains("user_id"))
        }
    }

    @Test("Existing rows are backfilled to the owner rather than left null")
    func existingRowsBackfillToOwner() throws {
        let database = try seedV8DatabaseWithOneWorkoutAndOneDrop()
        try migrate(database)
        try database.read { db in
            for table in Self.scopedTables {
                let orphans = try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM \(table) WHERE user_id IS NOT 'owner'"
                ) ?? 0
                #expect(orphans == 0, "\(table) has rows not owned by the owner")
            }
        }
    }

    @Test("No award value is altered by the migration")
    func migrationDoesNotTouchXP() throws {
        let database = try seedV8DatabaseWithOneWorkoutAndOneDrop()
        let before = try database.read { db in
            try Double.fetchAll(db, sql: "SELECT xp FROM xp_event ORDER BY id")
        }
        try migrate(database)
        let after = try database.read { db in
            try Double.fetchAll(db, sql: "SELECT xp FROM xp_event ORDER BY id")
        }
        #expect(before == after)
        #expect(!before.isEmpty, "the fixture must contain XP for this to mean anything")
    }

    @Test("Two users can each hold the same catalogue item")
    func equipmentIsNoLongerGloballyUnique() throws {
        let database = try openMigratedTestDatabase()
        try database.write { db in
            try insertEquipmentDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w1")
            try insertEquipmentDrop(db, user: "second", itemID: "ironbound_barbell", workoutID: "w2")
        }
        let count = try database.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_drop") ?? 0
        }
        #expect(count == 2)
    }

    @Test("One user cannot hold the same catalogue item twice")
    func equipmentStaysUniquePerUser() throws {
        let database = try openMigratedTestDatabase()
        try database.write { db in
            try insertEquipmentDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w1")
        }
        #expect(throws: (any Error).self) {
            try database.write { db in
                try insertEquipmentDrop(db, user: "owner", itemID: "ironbound_barbell", workoutID: "w2")
            }
        }
    }

    @Test("Two users can each hold a rolling best for the same exercise")
    func rollingBestIsNoLongerGloballyUnique() throws {
        let database = try openMigratedTestDatabase()
        try database.write { db in
            try insertRollingBest(db, user: "owner", exerciseID: "bench", e1RM: 100)
            try insertRollingBest(db, user: "second", exerciseID: "bench", e1RM: 60)
        }
        let bests = try database.read { db in
            try Double.fetchAll(db, sql: "SELECT e1rm FROM rolling_best ORDER BY user_id")
        }
        #expect(bests == [100, 60])
    }

    @Test("Two users can each be equipped in the same slot")
    func equippedSlotUniquenessIsPerUser() throws {
        let database = try openMigratedTestDatabase()
        try database.write { db in
            try insertEquipmentDrop(
                db, user: "owner", itemID: "ironbound_barbell",
                workoutID: "w1", isEquipped: true
            )
            try insertEquipmentDrop(
                db, user: "second", itemID: "ironbound_barbell",
                workoutID: "w2", isEquipped: true
            )
        }
        let equipped = try database.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_drop WHERE is_equipped = 1") ?? 0
        }
        #expect(equipped == 2)
    }

    @Test("Two users' identical workout identifiers do not collide")
    func perUserWorkoutIdentifiersCoexist() throws {
        let database = try openMigratedTestDatabase()
        try database.write { db in
            try insertIngest(db, user: "owner", workoutID: "shared-id")
            try insertIngest(db, user: "second", workoutID: "shared-id")
        }
        let count = try database.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM ingest") ?? 0
        }
        #expect(count == 2)
    }
}
```

Write the five helpers — `openMigratedTestDatabase()`, `seedV8DatabaseWithOneWorkoutAndOneDrop()`, `migrate(_:)`, `insertEquipmentDrop`, `insertRollingBest`, `insertIngest` — following the fixtures already in `DatabaseTests.swift`. Do not invent a second style of test setup; match what is there.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter MultiUserScopingTests`
Expected: FAIL — `ingest is missing user_id`.

- [ ] **Step 3: Write the migration**

Append to the migrator in `Sources/IronroadPersistence/Database.swift`, after `v8-equipment-drops`. Never edit v1 through v8.

```swift
migrator.registerMigration("v9-user-scoping") { db in
    // Ironroad serves one person, but every row should know whose it is so
    // that adding accounts later is a change to who supplies the identity
    // rather than a rewrite of every query. Existing rows belong to the owner.
    //
    // `exercise_template` is deliberately excluded: it caches Hevy's global
    // template library, which is shared and should stay that way.
    let columnOnly = [
        "ingest", "xp_award", "workout_log", "workout_exercise",
        "workout_set", "workout_set_xp", "recovery_energy_workout_debit",
        "recovery_energy_xp_outcome_v6"
    ]
    for table in columnOnly {
        try db.execute(sql: """
            ALTER TABLE \(table)
            ADD COLUMN user_id TEXT NOT NULL DEFAULT '\(UserID.owner.rawValue)'
            """)
    }

    // xp_event's uniqueness must become per-user or two people cannot both
    // hold an award for the same workout and skill.
    try db.execute(sql: """
        ALTER TABLE xp_event
        ADD COLUMN user_id TEXT NOT NULL DEFAULT '\(UserID.owner.rawValue)'
        """)
    try db.execute(sql: "DROP INDEX idx_xp_event_unique")
    try db.execute(sql: """
        CREATE UNIQUE INDEX idx_xp_event_unique
        ON xp_event (user_id, workout_id, skill, kind)
        """)

    // rolling_best and equipment_drop are keyed on catalogue identifiers
    // rather than workout identifiers, so their primary keys are wrong for
    // more than one user. SQLite cannot widen a primary key, so rebuild both,
    // following the same pattern migration v6 uses above.
    try rebuildRollingBestWithUserScope(db)
    try rebuildEquipmentDropWithUserScope(db)
}
```

Write the two rebuild helpers as private functions in the same file. Each must: create the replacement table with the widened primary key and every original column and constraint; `INSERT INTO … SELECT …, 'owner' FROM` the original; drop the original; rename the replacement; recreate every index the original had, with `user_id` as the leading column on the uniqueness ones. `idx_equipment_one_item_per_equipped_slot` becomes per-user.

Read migration `v6-recovery-energy-xp-deadline` in this same file before writing them — it is the worked example of this pattern in this codebase, and matching it is better than inventing a second approach.

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter MultiUserScopingTests`
Expected: PASS, 9 tests.

- [ ] **Step 5: Run the full persistence suite**

Run: `swift test --filter IronroadPersistenceTests`
Expected: PASS. Existing tests must pass unmodified — the migration adds a defaulted column and must not change any behaviour they assert.

- [ ] **Step 6: Rehearse the migration chain**

Run: `./scripts/rehearse-sqlite-migrations.sh`
Expected: v1 through v9 apply cleanly in sequence. If the script hard-codes v8 as the final migration, update it to v9 as part of this step.

- [ ] **Step 7: Commit**

```bash
git add Sources/IronroadPersistence/Database.swift \
        Tests/IronroadPersistenceTests/MultiUserScopingTests.swift \
        scripts/rehearse-sqlite-migrations.sh
git commit -m "Scope every user-owned table by user identity"
```

---

### Task 3: Scope the persistence stores

**Files:**
- Modify: `Sources/IronroadPersistence/SQLiteStores.swift`, `SQLiteWorkoutHistoryStore.swift`, `SQLiteSkillLedgerStore.swift`, `SQLiteEquipmentStore.swift`, `SQLiteRecoveryEnergyXPStore.swift`, `SQLiteRecoveryEnergyWorkoutDebitStore.swift`, `SQLiteIngestLedger.swift`
- Modify: the corresponding test files under `Tests/IronroadPersistenceTests/`

**Interfaces:**
- Consumes: `UserID`, migration v9.
- Produces: every user-scoped store method takes a `UserID` as its first parameter, and every `SELECT`, `INSERT`, `UPDATE` and `DELETE` it issues carries a `user_id` predicate or value.

**The rule that makes this task reviewable:** after it, `grep -c "user_id" Sources/IronroadPersistence/*.swift` should be non-zero for every file that touches a scoped table, and no query against a scoped table should exist without a `user_id` term. A reviewer can check that mechanically.

`SQLiteExerciseTemplateCache.swift` is not modified — the template cache is shared.

- [ ] **Step 1: Write the failing test**

Add to `Tests/IronroadPersistenceTests/MultiUserScopingTests.swift`:

```swift
@Test("A store reads only the requested user's rows")
func storesAreScopedOnRead() async throws {
    let database = try openMigratedTestDatabase()
    let store = SQLiteRollingBestStore(database: database)
    let owner = UserID.owner
    let other = try UserID("second")

    try await store.save([
        "bench": LiftingXP.RollingBest(e1RM: 100, observedAt: .distantPast)
    ], for: owner)
    try await store.save([
        "bench": LiftingXP.RollingBest(e1RM: 60, observedAt: .distantPast)
    ], for: other)

    let ownerBests = try await store.bests(forExerciseIDs: ["bench"], for: owner)
    let otherBests = try await store.bests(forExerciseIDs: ["bench"], for: other)

    #expect(ownerBests["bench"]?.e1RM == 100)
    #expect(otherBests["bench"]?.e1RM == 60)
}

@Test("A store writing for one user does not overwrite another's row")
func storesAreScopedOnWrite() async throws {
    let database = try openMigratedTestDatabase()
    let store = SQLiteRollingBestStore(database: database)
    let other = try UserID("second")

    try await store.save([
        "bench": LiftingXP.RollingBest(e1RM: 100, observedAt: .distantPast)
    ], for: .owner)
    try await store.save([
        "bench": LiftingXP.RollingBest(e1RM: 60, observedAt: .distantPast)
    ], for: other)

    let ownerBests = try await store.bests(forExerciseIDs: ["bench"], for: .owner)
    #expect(ownerBests["bench"]?.e1RM == 100, "the second user's write leaked")
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter storesAreScoped`
Expected: FAIL — `extra argument 'for' in call`.

- [ ] **Step 3: Thread the identity through each store**

Work one file at a time. For each store:

1. Add `for user: UserID` as the final parameter of every method touching a scoped table.
2. Add `user_id = :userID` to every `WHERE` clause and `user_id` to every `INSERT` column list, binding `user.rawValue`.
3. Update the store's own test file to pass `.owner`, changing only call sites and never expectations.

Do not add a defaulted `= .owner` parameter. A default here would let a call site silently fall back to the owner and is precisely the bug this plan exists to make impossible.

- [ ] **Step 4: Run the persistence suite**

Run: `swift test --filter IronroadPersistenceTests`
Expected: PASS, with the two new tests.

- [ ] **Step 5: Mechanical check**

```sh
grep -L "user_id" Sources/IronroadPersistence/SQLite*.swift
```

Expected: only `SQLiteExerciseTemplateCache.swift`. Anything else in that output is an unscoped store.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadPersistence Tests/IronroadPersistenceTests
git commit -m "Scope the SQLite stores by user identity"
```

---

### Task 4: Scope the server store protocols

**Files:**
- Modify: `Sources/IronroadServer/Stores.swift`
- Modify: `Sources/IronroadServer/ScoringWorkoutProcessor.swift`, `WorkoutProcessor.swift`, `WebhookIngestService.swift`, `RecoveryEnergyXPTimeoutService.swift`, `FailedWorkoutRetryService.swift`
- Modify: the in-memory fakes at the bottom of `Stores.swift` and every affected test file

**Interfaces:**
- Consumes: Task 3's store implementations.
- Produces: `EquipmentStore`, `RollingBestStore`, `SkillXPStore`, `WorkoutHistoryStore`, `WorkoutEnergyDebitStore`, `WorkoutEnergyXPStore`, `WorkoutEnergyXPTimeoutStore` and `SkillLedgerStore` all take a `UserID`. `ExerciseTemplateProviding` does **not**.

- [ ] **Step 1: Run the server suite to establish the baseline**

Run: `swift test --filter IronroadServerTests`
Expected: PASS. Record the count; it must not fall.

- [ ] **Step 2: Widen the protocols**

Add `for user: UserID` to every method of the seven scoped protocols. Leave `ExerciseTemplateProviding` alone.

- [ ] **Step 3: Update the in-memory fakes**

The fakes at the bottom of `Stores.swift` back most server tests. Give each a `[UserID: …]` dictionary rather than a flat store, so a test that leaks across users fails rather than passing by accident.

- [ ] **Step 4: Thread the identity through the services**

Each service already knows which workout it is processing. It now also carries the `UserID` from its entry point through to every store call. Do not resolve the identity inside a service — it is passed in, so that Task 5 remains the only place a user is determined.

- [ ] **Step 5: Run the server suite**

Run: `swift test --filter IronroadServerTests`
Expected: PASS, same count as Step 1.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadServer Tests/IronroadServerTests
git commit -m "Scope the server store protocols by user identity"
```

---

### Task 5: The single resolution point

**Files:**
- Create: `Sources/IronroadServer/CurrentUser.swift`
- Modify: `Sources/IronroadServer/WebhookRouter.swift`
- Test: `Tests/IronroadServerTests/CurrentUserTests.swift`

**Interfaces:**
- Consumes: `UserID`.
- Produces: `CurrentUserResolving` protocol with `func user(for request: Request) throws -> UserID`; `SingleOwnerUserResolver` conforming to it.

**This task is the entire point of the plan.** After it, exactly one type in the system decides who a request belongs to. Adding accounts means writing a second conformance, not touching anything else.

- [ ] **Step 1: Write the failing test**

Create `Tests/IronroadServerTests/CurrentUserTests.swift`:

```swift
import Hummingbird
@testable import IronroadCore
@testable import IronroadServer
import Testing

@Suite("Current user resolution")
struct CurrentUserTests {
    @Test("The single-owner resolver always returns the owner")
    func singleOwnerResolverReturnsOwner() throws {
        let resolver = SingleOwnerUserResolver()
        #expect(try resolver.user(for: makeRequest()) == .owner)
    }

    @Test("Resolution ignores anything the client sends")
    func clientCannotChooseItsOwnIdentity() throws {
        let resolver = SingleOwnerUserResolver()
        let spoofed = makeRequest(headers: ["x-ironroad-user": "someone-else"])
        #expect(try resolver.user(for: spoofed) == .owner)
    }
}
```

Write `makeRequest(headers:)` following the request construction already used in `SkillsRouteTests.swift`.

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter CurrentUserTests`
Expected: FAIL — `cannot find 'SingleOwnerUserResolver' in scope`.

- [ ] **Step 3: Write the implementation**

Create `Sources/IronroadServer/CurrentUser.swift`:

```swift
import Hummingbird
import IronroadCore

/// Decides which account a request belongs to.
///
/// This is the only place in Ironroad that answers that question. Every store
/// and every route receives a `UserID` rather than determining one, so adding
/// real accounts means writing a second conformance to this protocol and
/// changing nothing else.
public protocol CurrentUserResolving: Sendable {
    func user(for request: Request) throws -> UserID
}

/// The resolver for the current single-account deployment.
///
/// It deliberately ignores the request entirely. A future resolver will read a
/// verified credential; until one exists, nothing a client sends may influence
/// which rows it reads, because the shared read key authenticates the
/// deployment rather than a person.
public struct SingleOwnerUserResolver: CurrentUserResolving {
    public init() {}

    public func user(for request: Request) throws -> UserID {
        .owner
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter CurrentUserTests`
Expected: PASS, 2 tests.

- [ ] **Step 5: Wire it into the router**

In `WebhookRouter.swift`, take a `CurrentUserResolving` at construction, defaulting to `SingleOwnerUserResolver()`. Every route handler resolves once at its top and passes the result down. No handler may reference `UserID.owner` directly — the resolver is the only source.

Webhook ingest has no request-bound user, because one webhook secret means one account today. Resolve it to `.owner` in one clearly commented place in the ingest path, and note that routing a delivery to a user is an explicit non-goal of this plan.

- [ ] **Step 6: Mechanical check**

```sh
grep -rn "UserID.owner\|\.owner" Sources/IronroadServer --include="*.swift" | grep -v CurrentUser.swift
```

Expected: exactly one hit, the commented webhook-ingest line. Anything else is a route that bypassed the resolver.

- [ ] **Step 7: Full verification**

```sh
swift test
xcodegen generate
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Expected: all pass, with at least 479 tests.

- [ ] **Step 8: Commit**

```bash
git add Sources/IronroadServer Tests/IronroadServerTests
git commit -m "Resolve the current user in exactly one place"
```

---

### Task 6: Body mass becomes a per-user lookup

**Files:**
- Modify: `Sources/IronroadServer/ServerConfiguration.swift`
- Modify: `Tests/IronroadServerTests/ServerConfigurationTests.swift`
- Modify: `README.md`

**Interfaces:**
- Consumes: `UserID`.
- Produces: `ServerConfiguration.bodyMassKilograms(for: UserID) -> Double`.

**Why:** `BODY_MASS_KG` resolves bodyweight-exercise loads during scoring, so it is genuinely per-person rather than per-deployment. Turning the stored property into a lookup with one entry is a two-line seam that removes the last silent single-user assumption from the scoring path.

- [ ] **Step 1: Write the failing test**

Add to `Tests/IronroadServerTests/ServerConfigurationTests.swift`:

```swift
@Test("Body mass is looked up per user")
func bodyMassIsPerUser() throws {
    let configuration = try ServerConfiguration.fromEnvironment(
        environment(extra: ["BODY_MASS_KG": "82.5"])
    )
    #expect(configuration.bodyMassKilograms(for: .owner) == 82.5)
}

@Test("An unknown user falls back to the configured mass rather than zero")
func unknownUserFallsBack() throws {
    // A zero body mass would silently score every bodyweight exercise at zero
    // load, so the fallback must be the configured value, never a default of 0.
    let configuration = try ServerConfiguration.fromEnvironment(
        environment(extra: ["BODY_MASS_KG": "82.5"])
    )
    #expect(configuration.bodyMassKilograms(for: try UserID("second")) == 82.5)
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `swift test --filter bodyMass`
Expected: FAIL — no such method.

- [ ] **Step 3: Implement the lookup**

Keep the parsed `BODY_MASS_KG` as the single configured value and add:

```swift
/// Body mass resolves bodyweight-exercise loads and is genuinely per-person.
/// One environment variable serves the only account today; this lookup is the
/// seam where a per-user store replaces it.
public func bodyMassKilograms(for user: UserID) -> Double {
    bodyMassByUser[user] ?? configuredBodyMassKilograms
}
```

Update the scoring call site to pass the `UserID` it already carries after Task 4.

- [ ] **Step 4: Run test to verify it passes**

Run: `swift test --filter IronroadServerTests`
Expected: PASS.

- [ ] **Step 5: Update the README**

Change the `BODY_MASS_KG` row to note that it configures the owner's body mass and is the seam for per-user mass.

- [ ] **Step 6: Commit**

```bash
git add Sources/IronroadServer/ServerConfiguration.swift \
        Tests/IronroadServerTests/ServerConfigurationTests.swift README.md
git commit -m "Look up body mass per user"
```

---

### Task 7: Document the migration

**Files:**
- Modify: `docs/operations/production-runbook.md`
- Modify: `HANDOVER.md`

- [ ] **Step 1: Extend the rehearsal section**

Section 3 of the runbook is titled "Rehearse v1 through v8 on a copy". Update it to v9 throughout, and add a paragraph recording what v9 does and the two things to check on a production copy:

1. every scoped table reports zero rows whose `user_id` is not `owner`;
2. `rolling_best` and `equipment_drop` have the same row count before and after, because those two are rebuilt rather than altered and a rebuild is where rows go missing.

- [ ] **Step 2: Record the state in HANDOVER.md**

Add a short paragraph: rows, stores and routes are user-scoped; `SingleOwnerUserResolver` is the only place a user is determined; accounts, authentication, per-user Hevy keys and webhook-to-user routing are explicit non-goals and need a product design document before anyone builds them.

- [ ] **Step 3: Full verification**

```sh
swift test
./scripts/rehearse-sqlite-migrations.sh
xcodegen generate
xcodebuild -project Ironroad.xcodeproj -scheme Ironroad \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Ironroad.xcodeproj -scheme IronroadWatch \
    -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

- [ ] **Step 4: Commit**

```bash
git add docs/operations/production-runbook.md HANDOVER.md
git commit -m "Document the user-scoping migration"
```

---

## Notes for the reviewer

- **Task 2 is the only one that can lose data**, because `rolling_best` and `equipment_drop` are rebuilt rather than altered. Check the row counts before and after in the rehearsal, and check that the rebuilt tables kept every original column, index and foreign key.
- **Task 5 is the point of the whole plan.** If more than one place in `Sources/IronroadServer` names `UserID.owner` after it, the seam has already leaked and adding accounts will be a rewrite after all.
- **No test's expectations should change anywhere in this plan.** Call sites gain a parameter; asserted values do not move. A test whose expected output changed is a behaviour change, and this plan is not supposed to have any.
- **The non-goals are load-bearing.** A reviewer should reject any authentication, account or credential work that appears here. The finished state is a single-user system whose rows know whose they are.
