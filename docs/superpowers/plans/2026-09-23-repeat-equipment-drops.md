# Repeat equipment drops and dropping items: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Any equipment item can drop any number of times, each find is its own copy in the bag, a copy can be equipped or dropped (discarded with a warning), and equipment odds come from table rows.

**Architecture:** A new `EquipmentDropTable` in `IronroadCore` replaces the single Barbell roll, with the same row shape as `SessionDropTable`. The `equipment_drop` table is rebuilt so its key is `(user_id, source_workout_id, item_id)`, and it gains `discarded_at`. Each copy is named `"<item_id>@<source_workout_id>"`, derived from facts already in every payload. The equip route accepts a copy id, keeping the old item-type body working, and a new route discards a copy. On the phone, the bag is keyed by copy id and the item menu gains Drop behind a confirmation.

**Tech Stack:** Swift 6, SwiftPM (`IronroadCore`, `IronroadPersistence` on GRDB/SQLite, `IronroadServer` on Hummingbird), SwiftUI iOS app, swift-testing.

**Spec:** `docs/superpowers/specs/2026-09-22-repeat-equipment-drops-design.md` (approved by Ollie 2026-09-23). Read it before any task.

## Global Constraints

- Worktree: `/Volumes/2TB SSD_Storage/MacOffload/Development/Worktrees/ironroad/<topic>`. Build scratch: `/Volumes/2TB SSD_Storage/MacOffload/Development/Scratch/ironroad/<topic>`. Always quote paths (they contain a space). Never build on the internal disk.
- Roadmap node `it-repeat-drops` is claimed. Implementation branch: `claude/repeat-equipment-drops` off master. Do not edit `docs/roadmap/`; the coordinator moves the node.
- Shared suite: `./scripts/test.sh --scratch-path "$SCR/swiftpm"`. iPhone: `xcodebuild test -project Ironroad.xcodeproj -scheme Ironroad -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath "$SCR/DerivedData" -clonedSourcePackagesDirPath "$SCR/SourcePackages" -only-testing:IronroadTests/<Suite>`. Never pass `CODE_SIGNING_ALLOWED=NO`. Without signing the keychain tests hang.
- New test files in `AppsTests/` need `bash scripts/regenerate-project.sh` (pinned XcodeGen) and a clean `--check`.
- Copy id format, exactly: `"\(itemID.rawValue)@\(sourceWorkoutID)"`.
- Drop warning copy, exactly: title `Drop the Ironbound Barbell?` (item name interpolated), body `You can find another, but this one is gone.`, buttons `Drop` (destructive) and `Keep`.
- Menu order: Equip, Drop, Examine, Cancel.
- Odds for the Barbell row stay at the released values (maximum chance 0.25, 5,000 base XP per unit chance) until Ollie approves the pacing simulation (Task 7). Mark them `[ASSUMPTION]` in a comment.
- Pets are untouched (one per skill).
- No pity, smoothing or catch-up of any kind (accepted design EP2).
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Git identity is the repo's local config; never override it.

## Review Focus

1. **An iPhone still on build 1838 talking to the new server.** Its bag must still load and its Equip must still work. The old body `{"itemID":"ironbound_barbell"}` equips the oldest held copy (Task 3 and Task 4 tests).
2. **A new iPhone build talking to the old server before deploy.** Drop gets a 404. The item must stay in the bag and the existing error line must explain it, with no crash (Task 5 test).
3. **The bag position of the Barbell Ollie already owns after upgrade.** The saved arrangement key `ironbound_barbell` must become that copy's id in the same slot (Task 5 test).
4. **Dropping the copy being worn.** It must be unequipped in the same transaction, and the next workout's XP must lose the Chest boost (Task 3 test).
5. **A double tap or network retry on Drop.** The second request returns the current state with 200 and changes nothing (Task 3 and Task 4 tests).

---

### Task 1: Equipment drop table and repeat-capable draws

**Files:**
- Modify: `Sources/IronroadCore/Equipment.swift` (replace `WorkoutDropTable` with `EquipmentDropTable`, add `copyID`, extend `EquipmentSlotUpdateRequest`)
- Modify: `Sources/IronroadCore/SessionRewardDraws.swift` (`equipmentDrop` becomes `equipmentDrops`)
- Modify every caller that the compiler flags. Known today: `Sources/IronroadPersistence/SQLiteStores.swift` (validation ~line 613, write ~line 720, and every `equipmentDrop:` parameter), `Sources/IronroadPersistence/SQLiteDerivedAwardStore.swift:215-236`, `Sources/IronroadServer/ScoringWorkoutProcessor.swift` (22 references), `Sources/IronroadCalibration/CalibrationRunner.swift:202-210`, `Sources/IronroadCalibration/CalibrationSensitivities.swift:20`, and the tests that use `WorkoutDropTable`/`equipmentDrop:` (list with `grep -rn "WorkoutDropTable\|equipmentDrop" Sources Tests AppsTests`).
- Test: `Tests/IronroadCoreTests/EquipmentTests.swift`, `Tests/IronroadCoreTests/SessionRewardDrawsTests.swift`

**Interfaces:**
- Produces:
  - `public struct EquipmentDropEntry: Sendable, Equatable { itemID: EquipmentItemID; maximumChance: Double; baseXPPerUnitChance: Double }`
  - `public struct EquipmentDropTable { entries: [EquipmentDropEntry]; static let default; func chance(for: EquipmentItemID, baseWorkoutXP: Double) -> Double; func roll(baseWorkoutXP: Double, unitRolls: [Double], acquiredAt: Date) -> [WorkoutEquipmentDrop] }`
  - `OwnedEquipmentItemPayload.copyID: String` (computed) and `id: String` (was `EquipmentItemID`)
  - `EquipmentSlotUpdateRequest(itemID: EquipmentItemID?, copyID: String? = nil)`
  - `SessionRewardDraws.equipmentDrops: [WorkoutEquipmentDrop]`, and `draw(baseXPBySkill:occurredAt:clueScrollRules:dropRoll:)` with no `ownedItemIDs`
  - Every store `commit(... equipmentDrops: [WorkoutEquipmentDrop] ...)` in place of `equipmentDrop: WorkoutEquipmentDrop?`

- [ ] **Step 1: Write the failing core tests** in `Tests/IronroadCoreTests/EquipmentTests.swift`, replacing the old `WorkoutDropTable` tests:

```swift
@Test("The Barbell row keeps the released odds shape")
func barbellChance() {
    let table = EquipmentDropTable.default
    #expect(table.chance(for: .ironboundBarbell, baseWorkoutXP: 0) == 0)
    #expect(table.chance(for: .ironboundBarbell, baseWorkoutXP: 500) == 0.1)
    #expect(table.chance(for: .ironboundBarbell, baseWorkoutXP: 1_250) == 0.25)
    #expect(table.chance(for: .ironboundBarbell, baseWorkoutXP: 20_000) == 0.25)
    #expect(table.chance(for: .ironboundBarbell, baseWorkoutXP: .nan) == 0)
}

@Test("Owning an item never stops it dropping again")
func repeatsAllowed() {
    // The table has no notion of ownership at all: same inputs, same win.
    let at = Date(timeIntervalSince1970: 1_788_000_000)
    let first = EquipmentDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [0.01], acquiredAt: at)
    let second = EquipmentDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [0.01], acquiredAt: at)
    #expect(first.map(\.itemID) == [.ironboundBarbell])
    #expect(second == first)
}

@Test("Every row rolls independently and several can win on one workout")
func independentRows() {
    let table = EquipmentDropTable(entries: [
        EquipmentDropEntry(itemID: .ironboundBarbell, maximumChance: 0.5, baseXPPerUnitChance: 1_000),
        EquipmentDropEntry(itemID: .ironboundBarbell, maximumChance: 0.5, baseXPPerUnitChance: 1_000)
    ])
    let at = Date(timeIntervalSince1970: 1_788_000_000)
    #expect(table.roll(baseWorkoutXP: 1_000, unitRolls: [0.1, 0.2], acquiredAt: at).count == 2)
    #expect(table.roll(baseWorkoutXP: 1_000, unitRolls: [0.1, 0.9], acquiredAt: at).count == 1)
    #expect(table.roll(baseWorkoutXP: 1_000, unitRolls: [0.9, 0.9], acquiredAt: at).isEmpty)
}

@Test("A malformed roll array wins nothing rather than trapping")
func malformedRolls() {
    let at = Date(timeIntervalSince1970: 1_788_000_000)
    #expect(EquipmentDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [], acquiredAt: at).isEmpty)
    #expect(EquipmentDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [1.0], acquiredAt: at).isEmpty)
    #expect(EquipmentDropTable.default.roll(baseWorkoutXP: 1_250, unitRolls: [.nan], acquiredAt: at).isEmpty)
}

@Test("A copy is named by its item and the workout that found it")
func copyIdentity() {
    let owned = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-1",
        acquiredAt: Date(timeIntervalSince1970: 0), isEquipped: false)
    #expect(owned.copyID == "ironbound_barbell@w-1")
    #expect(owned.id == owned.copyID)
}

@Test("An update body may name a copy, and an old item-only body still decodes")
func updateRequestCompatibility() throws {
    let legacy = try JSONDecoder().decode(EquipmentSlotUpdateRequest.self, from: Data(#"{"itemID":"ironbound_barbell"}"#.utf8))
    #expect(legacy.itemID == .ironboundBarbell && legacy.copyID == nil)
    let named = try JSONDecoder().decode(EquipmentSlotUpdateRequest.self,
        from: Data(#"{"itemID":"ironbound_barbell","copyID":"ironbound_barbell@w-1"}"#.utf8))
    #expect(named.copyID == "ironbound_barbell@w-1")
}
```

In `SessionRewardDrawsTests.swift`, change the equipment expectations to `draws.equipmentDrops == EquipmentDropTable.default.roll(baseWorkoutXP: 1_200, unitRolls: [0.01], acquiredAt: at)`. Drop the `ownedItemIDs:` argument everywhere. The test that passed `ownedItemIDs: [.ironboundBarbell]` now asserts that the Barbell can still win.

Spec R6 (a win is keyed by item id, never row position) holds by construction: `WorkoutEquipmentDrop` carries its `itemID`, and store validation reads `chance(for: drop.itemID, ...)`. It gets its own test when a second `EquipmentItemID` exists; with one item today there is nothing to confuse it with.

- [ ] **Step 2: Run and confirm they fail to compile** (`EquipmentDropTable` undefined): `./scripts/test.sh --scratch-path "$SCR/swiftpm" --filter IronroadCoreTests.EquipmentTests`

- [ ] **Step 3: Implement in `Equipment.swift`.** Delete `enum WorkoutDropTable` and add:

```swift
public struct EquipmentDropEntry: Sendable, Equatable {
    public let itemID: EquipmentItemID
    public let maximumChance: Double
    public let baseXPPerUnitChance: Double
    public init(itemID: EquipmentItemID, maximumChance: Double, baseXPPerUnitChance: Double) {
        self.itemID = itemID
        self.maximumChance = maximumChance
        self.baseXPPerUnitChance = baseXPPerUnitChance
    }
}

/// Equipment rows roll exactly like `SessionDropTable`: one unit roll per
/// entry, in entry order, each independent, no pity (accepted design EP2).
/// Owning an item never changes its odds (Ollie, 2026-09-22). A win is
/// keyed by item id, never by row position, so inserting a row cannot turn
/// an old recorded win into a different item.
public struct EquipmentDropTable: Sendable, Equatable {
    public let entries: [EquipmentDropEntry]
    public init(entries: [EquipmentDropEntry]) { self.entries = entries }

    /// [ASSUMPTION] The released Barbell odds (cap 25 %, reached at 1,250
    /// base XP). Retuned toward Ollie's pacing aim, about one equipment
    /// drop per fortnight of training, only after he approves the
    /// simulation in the plan's Task 7.
    public static let `default` = EquipmentDropTable(entries: [
        EquipmentDropEntry(itemID: .ironboundBarbell, maximumChance: 0.25, baseXPPerUnitChance: 5_000)
    ])

    public func chance(for itemID: EquipmentItemID, baseWorkoutXP: Double) -> Double {
        guard let entry = entries.first(where: { $0.itemID == itemID }) else { return 0 }
        return Self.chance(entry: entry, baseWorkoutXP: baseWorkoutXP)
    }

    static func chance(entry: EquipmentDropEntry, baseWorkoutXP: Double) -> Double {
        guard baseWorkoutXP.isFinite, baseWorkoutXP > 0 else { return 0 }
        return min(entry.maximumChance, baseWorkoutXP / entry.baseXPPerUnitChance)
    }

    public func roll(baseWorkoutXP: Double, unitRolls: [Double], acquiredAt: Date) -> [WorkoutEquipmentDrop] {
        guard unitRolls.count == entries.count,
              unitRolls.allSatisfy({ $0.isFinite && (0..<1).contains($0) })
        else { return [] }
        return zip(entries, unitRolls).compactMap { entry, roll in
            let chance = Self.chance(entry: entry, baseWorkoutXP: baseWorkoutXP)
            guard chance > 0, roll < chance else { return nil }
            return WorkoutEquipmentDrop(itemID: entry.itemID, slot: EquipmentCatalog.item(entry.itemID).slot,
                baseWorkoutXP: baseWorkoutXP, roll: roll, chance: chance, acquiredAt: acquiredAt)
        }
    }
}
```

On `OwnedEquipmentItemPayload`, replace `public var id: EquipmentItemID { item.id }` with:

```swift
    /// One owned copy. Derived from facts every payload already carries, so
    /// older servers' responses name copies identically (spec: "Copy identifier").
    public var copyID: String { "\(item.id.rawValue)@\(sourceWorkoutID)" }
    public var id: String { copyID }
```

On `EquipmentSlotUpdateRequest`, add `public let copyID: String?`, with the init `init(itemID: EquipmentItemID?, copyID: String? = nil)`. Add `copyID` to `CodingKeys`. Decode it with `decodeIfPresent`, keeping the existing rule that `itemID` must be present (value or null). Encode it only when non-nil.

`EquipmentStatePayload.ownedItemIDs` stays; it is still used for the effect set.

- [ ] **Step 4: Update `SessionRewardDraws`.** Remove the `ownedItemIDs` parameter. Draw `EquipmentDropTable.default.entries.count` unit rolls first (one today, so the shared draw order is unchanged), then call `EquipmentDropTable.default.roll(...)`. Store the result as `equipmentDrops: [WorkoutEquipmentDrop]`. Update the doc comment: "the equipment rolls, one per `EquipmentDropTable.default` entry".

- [ ] **Step 5: Thread `equipmentDrops` through every caller** the compiler flags:
  - `SQLiteStores.swift` validation: for each drop, `guard WorkoutHistoryConstants.default.reconciles(drop.chance, EquipmentDropTable.default.chance(for: drop.itemID, baseWorkoutXP: drop.baseWorkoutXP)), drop.acquiredAt == occurredAt else { throw SQLiteEquipmentStoreError.invalidDrop }`. Write each drop with `writeEquipmentDrop` in a `for` loop.
  - `SQLiteDerivedAwardStore.swift:215`: drop the `ownedItemIDs:` argument and write every drop.
  - `ScoringWorkoutProcessor.swift`: the parameter `equipmentDrop: WorkoutEquipmentDrop?` becomes `equipmentDrops: [WorkoutEquipmentDrop]` on every protocol method and implementation. The call at ~line 778 uses the draws' array, and `equipmentState.ownedItemIDs` is no longer passed.
  - `CalibrationRunner.swift:202-210`: the `registered-v2-barbell` control models the released v2 behaviour, which was once-only, so keep that locally. Use `let chance = EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: baseWorkout)`, then `if acquired[barbellID] == nil { expectedWins += chance; if roll < chance { acquired[barbellID] = workouts; won = true } }`, with a comment that the released v2 skipped owned items.
  - `CalibrationSensitivities.swift:20`: use `EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: q)`.
  - Tests: replace `WorkoutDropTable.ironboundBarbellChance(baseWorkoutXP: x)` with `EquipmentDropTable.default.chance(for: .ironboundBarbell, baseWorkoutXP: x)`, and `equipmentDrop: drop` with `equipmentDrops: [drop]` (`equipmentDrop: nil` becomes `equipmentDrops: []`).
  - The phone and Watch compile against the `id` type change in Task 6. Leave `Apps/` alone here.

- [ ] **Step 6: Run the shared suite.** `./scripts/test.sh --scratch-path "$SCR/swiftpm"`, expecting every test to pass. `ScoringWorkoutProcessorTests` scripts its rolls in order; with one row the order is unchanged, so they pass unmodified apart from the rename.

- [ ] **Step 7: Commit.** `git commit -m "Items: equipment drops roll from table rows and can repeat"`

### Task 2: Migration: copies, discard column, repeat-safe key

**Files:**
- Modify: `Sources/IronroadPersistence/Database.swift` (new migration after `v42-health-outcome-source`)
- Modify: `Sources/IronroadPersistence/SQLiteEquipmentStore.swift:96-150` (`readEquipmentState` filters discarded)
- Modify: `Tests/IronroadPersistenceTests/MigrationLedgerTests.swift` (append the identifier)
- Create: `Tests/IronroadPersistenceTests/RepeatEquipmentMigrationTests.swift`

**Interfaces:**
- Consumes: Task 1's `equipmentDrops`.
- Produces: the table `equipment_drop` with the primary key `(user_id, source_workout_id, item_id)`, nullable `discarded_at DOUBLE`, and `CHECK (discarded_at IS NULL OR equipped_at IS NULL)`. The migration is named `v43-repeat-equipment-drops`.

- [ ] **Step 1: Write the failing migration test.** Follow `OutcomeSourceMigrationTests.v41Database()` for setup. Migrate a `DatabaseQueue` up to `v42-health-outcome-source`, then insert a `workout_log` row, an `xp_award` row and a terminal `recovery_energy_xp_outcome`. Use the same helpers that file uses: `writeRecoveryEnergyWorkoutDebit` plus `finalizeNeutralUnavailable`. Add an equipped Barbell `equipment_drop` row for workout `w-old` and run `IronroadDatabase.migrator.migrate(queue)`. Assert:

```swift
@Test("An existing equipped Barbell survives the migration unchanged")
func keepsExistingRow() throws {
    let queue = try v42DatabaseWithEquippedBarbell()
    try IronroadDatabase.migrator.migrate(queue)
    let state = try queue.read { try readEquipmentState(from: $0, includePending: false, for: .owner) }
    #expect(state.items.map(\.copyID) == ["ironbound_barbell@w-old"])
    #expect(state.items.first?.isEquipped == true)
}

@Test("A second Barbell from another workout can now be stored")
func secondCopyAllowed() throws {
    let queue = try v42DatabaseWithEquippedBarbell()
    try IronroadDatabase.migrator.migrate(queue)
    try queue.write { db in
        try insertTerminalWorkout("w-new", in: db)
        try writeEquipmentDrop(WorkoutEquipmentDrop(itemID: .ironboundBarbell, slot: .weapon, baseWorkoutXP: 1_250,
            roll: 0.01, chance: 0.25, acquiredAt: Date(timeIntervalSince1970: 200)), workoutID: "w-new", to: db, for: .owner)
    }
    let state = try queue.read { try readEquipmentState(from: $0, includePending: false, for: .owner) }
    #expect(Set(state.items.map(\.copyID)) == ["ironbound_barbell@w-old", "ironbound_barbell@w-new"])
}

@Test("A discarded copy is hidden from the bag but its record stays")
func discardedHidden() throws {
    let queue = try v42DatabaseWithEquippedBarbell()
    try IronroadDatabase.migrator.migrate(queue)
    try queue.write { db in
        try db.execute(sql: "UPDATE equipment_drop SET equipped_at = NULL, discarded_at = 300 WHERE source_workout_id = 'w-old'")
    }
    let (state, rows) = try queue.read { db in
        (try readEquipmentState(from: db, includePending: false, for: .owner),
         try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM equipment_drop") ?? 0)
    }
    #expect(state.items.isEmpty)
    #expect(rows == 1)
}

@Test("A worn copy cannot also be marked discarded")
func wornCannotBeDiscarded() throws {
    let queue = try v42DatabaseWithEquippedBarbell()
    try IronroadDatabase.migrator.migrate(queue)
    #expect(throws: (any Error).self) {
        try queue.write { try $0.execute(sql: "UPDATE equipment_drop SET discarded_at = 300 WHERE source_workout_id = 'w-old'") }
    }
}
```

Write `v42DatabaseWithEquippedBarbell()` and `insertTerminalWorkout(_:in:)` as private helpers in the new file. Add `"v43-repeat-equipment-drops"` to the end of `MigrationLedgerTests.expectedIdentifiers`.

- [ ] **Step 2: Run and confirm failure.** Run `./scripts/test.sh --scratch-path "$SCR/swiftpm" --filter IronroadPersistenceTests.RepeatEquipmentMigrationTests`. Expected: the ledger test fails, and `secondCopyAllowed` fails on the primary-key conflict.

- [ ] **Step 3: Add the migration** after `v42-health-outcome-source`. SQLite cannot change a primary key in place, so rebuild the table the same way `v9-user-scoping` did (Database.swift:585-620):

```swift
        // Ollie, 2026-09-22: the same item can drop any number of times, and a
        // dropped copy keeps its find record. The old key (user_id, item_id)
        // was the database form of "one ever"; each copy is now keyed by the
        // workout that found it. See the 2026-09-22 repeat-drops spec.
        migrator.registerMigration("v43-repeat-equipment-drops") { db in
            try db.execute(sql: """
                CREATE TABLE equipment_drop_v43 (
                    user_id TEXT NOT NULL,
                    item_id TEXT NOT NULL,
                    slot TEXT NOT NULL,
                    source_workout_id TEXT NOT NULL,
                    base_workout_xp DOUBLE NOT NULL CHECK (base_workout_xp > 0),
                    roll DOUBLE NOT NULL CHECK (roll >= 0 AND roll < 1),
                    chance DOUBLE NOT NULL CHECK (chance > 0 AND chance <= 1),
                    acquired_at DOUBLE NOT NULL,
                    equipped_at DOUBLE,
                    discarded_at DOUBLE,
                    PRIMARY KEY (user_id, source_workout_id, item_id),
                    CHECK (discarded_at IS NULL OR equipped_at IS NULL),
                    FOREIGN KEY (source_workout_id)
                        REFERENCES workout_log (workout_id)
                        ON UPDATE RESTRICT ON DELETE RESTRICT
                )
                """)
            try db.execute(sql: """
                INSERT INTO equipment_drop_v43
                    (user_id, item_id, slot, source_workout_id, base_workout_xp,
                     roll, chance, acquired_at, equipped_at, discarded_at)
                SELECT user_id, item_id, slot, source_workout_id, base_workout_xp,
                       roll, chance, acquired_at, equipped_at, NULL
                FROM equipment_drop
                """)
            try db.execute(sql: "DROP TABLE equipment_drop")
            try db.execute(sql: "ALTER TABLE equipment_drop_v43 RENAME TO equipment_drop")
            try db.execute(sql: """
                CREATE UNIQUE INDEX idx_equipment_one_item_per_equipped_slot
                ON equipment_drop (user_id, slot)
                WHERE equipped_at IS NOT NULL
                """)
        }
```

Before writing it, run `grep -n "equipment_drop" Sources/IronroadPersistence/Database.swift`. That confirms no later migration or trigger references the table beyond the v8 and v9 blocks. If one does, recreate it here too.

- [ ] **Step 4: Filter discarded copies in `readEquipmentState`** by adding `AND drop_row.discarded_at IS NULL` to its `WHERE` clause. Order by `drop_row.acquired_at, drop_row.source_workout_id, drop_row.item_id` so copies have a stable order.

- [ ] **Step 5: Run.** The whole shared suite should pass, and `scripts/rehearse-sqlite-migrations.sh` reads the ledger. Run it if it works offline, and report its output.

- [ ] **Step 6: Commit.** `git commit -m "Persistence: equipment copies keyed by source workout, with a discard record"`

### Task 3: Store: equip a named copy, discard a copy

**Files:**
- Modify: `Sources/IronroadServer/Stores.swift:12-20` (`EquipmentStore` protocol and the `EquipmentSlotUpdateResult` enum; find its declaration with `grep -rn "enum EquipmentSlotUpdateResult" Sources`)
- Modify: `Sources/IronroadPersistence/SQLiteEquipmentStore.swift:26-93`
- Modify: every test double conforming to `EquipmentStore` (`grep -rln "EquipmentStore {\|: EquipmentStore" Tests`: `EquipmentRouteTests`, `UnconfiguredWriteRouteTests`, `WebhookRouterClockTests`, `ServerCompositionTests`)
- Test: `Tests/IronroadPersistenceTests/SQLiteEquipmentStoreTests.swift`

**Interfaces:**
- Consumes: Task 2's schema.
- Produces:
  - `func update(slot: EquipmentSlot, itemID: EquipmentItemID?, copyID: String?, at: Date, for: UserID) async throws -> EquipmentSlotUpdateResult`
  - `func discard(copyID: String, at: Date, for: UserID) async throws -> EquipmentDiscardResult`
  - `public enum EquipmentDiscardResult: Sendable, Equatable { case discarded(EquipmentStatePayload); case notFound }`

- [ ] **Step 1: Write failing store tests** in `SQLiteEquipmentStoreTests.swift`. Reuse the existing `terminalVisibilityAndEquip` setup: commit a workout with `equipmentDrops:` and make the outcome terminal through `energyStore.apply`. Factor that into a helper `ownTerminalBarbell(workoutID:in:)` returning the copy id.

```swift
@Test("Equipping a named copy wears that copy, not another")
func equipNamedCopy() async throws {
    let (store, first, second) = try await twoTerminalBarbells()
    guard case .updated(let state) = try await store.update(slot: .weapon, itemID: .ironboundBarbell,
        copyID: second, at: Self.later, for: .owner) else { Issue.record("expected update"); return }
    #expect(state.items.first { $0.isEquipped }?.copyID == second)
    #expect(state.items.first { $0.copyID == first }?.isEquipped == false)
}

@Test("An item-only request equips the oldest held copy")
func legacyEquipsOldest() async throws {
    let (store, first, _) = try await twoTerminalBarbells()
    guard case .updated(let state) = try await store.update(slot: .weapon, itemID: .ironboundBarbell,
        copyID: nil, at: Self.later, for: .owner) else { Issue.record("expected update"); return }
    #expect(state.items.first { $0.isEquipped }?.copyID == first)
}

@Test("Discarding the worn copy unequips it in the same transaction and keeps its record")
func discardWorn() async throws {
    let (store, first, second) = try await twoTerminalBarbells()
    _ = try await store.update(slot: .weapon, itemID: .ironboundBarbell, copyID: first, at: Self.later, for: .owner)
    guard case .discarded(let state) = try await store.discard(copyID: first, at: Self.later, for: .owner)
    else { Issue.record("expected discard"); return }
    #expect(state.items.map(\.copyID) == [second])
    #expect(state.equippedItemIDs.isEmpty)
}

@Test("Discarding twice is harmless, and unknown or pending copies are not found")
func discardIdempotentAndBounded() async throws {
    let (store, first, _) = try await twoTerminalBarbells()
    guard case .discarded(let once) = try await store.discard(copyID: first, at: Self.later, for: .owner),
          case .discarded(let twice) = try await store.discard(copyID: first, at: Self.later, for: .owner)
    else { Issue.record("expected discards"); return }
    #expect(once == twice)
    #expect(try await store.discard(copyID: "ironbound_barbell@nope", at: Self.later, for: .owner) == .notFound)
    #expect(try await store.discard(copyID: pendingBarbellCopyID(), at: Self.later, for: .owner) == .notFound)
}

@Test("A discarded copy cannot be equipped")
func discardedNotEquippable() async throws {
    let (store, first, _) = try await twoTerminalBarbells()
    _ = try await store.discard(copyID: first, at: Self.later, for: .owner)
    #expect(try await store.update(slot: .weapon, itemID: .ironboundBarbell, copyID: first,
        at: Self.later, for: .owner) == .itemNotOwned)
}
```

Also add a test for Review Focus 4, dropping the worn copy removes the XP boost on the next workout. Equip, discard, then assert `scoreStore.equipmentState().equippedItemIDs.isEmpty`, which is the set the scorer reads for boosts (`ScoringWorkoutProcessor` builds modifiers from it).

- [ ] **Step 2: Run and confirm compile failure** (new signatures).

- [ ] **Step 3: Implement.** In `update`, when `itemID` is non-nil:
  - Choose the target copy with one query over terminal (`outcome.status <> 'pending'`), non-discarded rows for this user and item. Match `(item_id || '@' || source_workout_id) = copyID` when `copyID` is given; otherwise take `ORDER BY acquired_at, source_workout_id LIMIT 1`.
  - Return `.itemNotOwned` if nothing matches.
  - Clear `equipped_at` for the slot, then set it on that single row (`WHERE user_id = ? AND source_workout_id = ? AND item_id = ?`).

  Add `discard`. In one `database.writer.write`:
  - Find the row by copy id among the user's terminal rows, including already-discarded ones. If none, return `.notFound`.
  - If `discarded_at` is already set, return `.discarded(readEquipmentState(...))` unchanged.
  - Otherwise `UPDATE equipment_drop SET equipped_at = NULL, discarded_at = ? WHERE user_id = ? AND source_workout_id = ? AND item_id = ?` and return `.discarded(state)`.

  Put `EquipmentDiscardResult` next to `EquipmentSlotUpdateResult`. Give every test double a `discard` that records calls and returns `.notFound` unless the test says otherwise.

- [ ] **Step 4: Run** the shared suite. Everything should pass.

- [ ] **Step 5: Commit.** `git commit -m "Persistence: equip a named copy and discard a copy, keeping its record"`

### Task 4: Routes: copy-aware equip, discard route

**Files:**
- Modify: `Sources/IronroadServer/WebhookRouter.swift` (`router.put("/equipment/slots/:slot")` block, plus a new route beside it)
- Test: `Tests/IronroadServerTests/EquipmentRouteTests.swift`

**Interfaces:**
- Consumes: Task 3's store methods.
- Produces: `POST /equipment/copies/:copyID/discard`, needing the app write key and an empty body. Responses: 200 with an `EquipmentStatePayload` body, 401 for a missing or read-only key, 404 when not found, 503 when the store is unavailable or has no write key configured.

- [ ] **Step 1: Write failing route tests**, following `credentialSeparatedLoadout` for application setup:

```swift
@Test("Discard needs the write key; the read key is refused")
func discardNeedsWriteKey() async throws {
    let store = RecordingEquipmentStore()
    try await makeApplication(equipment: store).test(.router) { client in
        try await client.execute(uri: "/equipment/copies/ironbound_barbell@drop-workout/discard", method: .post,
            headers: [.authorization: Self.readKey]) { response in
            #expect(response.status == .unauthorized)
        }
        try await client.execute(uri: "/equipment/copies/ironbound_barbell@drop-workout/discard", method: .post,
            headers: [.authorization: Self.writeKey]) { response in
            #expect(response.status == .ok)
            #expect(try Self.decode(response.body, as: EquipmentStatePayload.self).items.isEmpty)
        }
    }
    #expect(await store.recordedDiscards() == ["ironbound_barbell@drop-workout"])
}

@Test("Discarding an unknown copy is a 404, and a repeat discard is a 200")
func discardNotFoundAndRepeat() async throws {
    let store = RecordingEquipmentStore()
    try await makeApplication(equipment: store).test(.router) { client in
        try await client.execute(uri: "/equipment/copies/ironbound_barbell@nope/discard", method: .post,
            headers: [.authorization: Self.writeKey]) { response in
            #expect(response.status == .notFound)
        }
        for _ in 0..<2 {
            try await client.execute(uri: "/equipment/copies/ironbound_barbell@drop-workout/discard", method: .post,
                headers: [.authorization: Self.writeKey]) { response in
                #expect(response.status == .ok)
            }
        }
    }
}

@Test("The equip body may name a copy, and the old item-only body still equips")
func equipBodyCompatibility() async throws {
    let store = RecordingEquipmentStore()
    try await makeApplication(equipment: store).test(.router) { client in
        for body in [
            #"{"itemID":"ironbound_barbell","copyID":"ironbound_barbell@drop-workout"}"#,
            #"{"itemID":"ironbound_barbell"}"#
        ] {
            try await client.execute(uri: "/equipment/slots/weapon", method: .put,
                headers: [.authorization: Self.writeKey, .contentType: "application/json"],
                body: ByteBuffer(string: body)) { response in
                #expect(response.status == .ok)
            }
        }
    }
    #expect(await store.recordedUpdates().map(\.copyID) == ["ironbound_barbell@drop-workout", nil])
}
```

Extend `RecordingEquipmentStore` to match. `updates` becomes `[(slot: EquipmentSlot, itemID: EquipmentItemID?, copyID: String?)]`, so fix the existing `credentialSeparatedLoadout` assertions to use `.slot`/`.itemID`. Add `private var discards: [String] = []`, `func recordedDiscards() -> [String] { discards }`, and:

```swift
    func discard(copyID: String, at date: Date, for user: UserID) -> EquipmentDiscardResult {
        users.append(user)
        discards.append(copyID)
        guard copyID == "ironbound_barbell@drop-workout" else { return .notFound }
        value = EquipmentStatePayload(items: [])
        return .discarded(value)
    }
```

Add the discard route to `UnconfiguredWriteRouteTests` so it returns 503 when no write key is configured.

- [ ] **Step 2: Run** `./scripts/test.sh --scratch-path "$SCR/swiftpm" --filter IronroadServerTests.EquipmentRouteTests`. It should fail.

- [ ] **Step 3: Implement.** Pass `update.copyID` into `equipment.update(...)`. Add the discard route, mirroring the PUT route's guards (write key configured, `appAuthenticator.verify(scope: .appWrite, ...)`). Take `copyID` from `context.parameters.get("copyID")`, map `.discarded(state)` to a 200 JSON body and `.notFound` to 404, and log and return 503 on a thrown error, as the PUT route does.

- [ ] **Step 4: Run** the shared suite. Everything should pass.

- [ ] **Step 5: Commit.** `git commit -m "Server: equip a named copy and discard a copy over the API"`

### Task 5: Phone: copies in the bag, Drop with a warning

**Files:**
- Modify: `Apps/Shared/SkillsAPIClient.swift:130-151` (`updateEquipment` gains `copyID`, plus a new `discardEquipment(copyID:)`)
- Modify: `Apps/iOS/PhoneEquipmentViewModel.swift` (`setWeaponEquipped(_:)` is replaced by `equip(copyID:)`, `unequip(slot:)` and `discard(copyID:)`)
- Modify: `Apps/iOS/PhoneInventoryScreen.swift` (menu rows, confirmation, copy-keyed lookups)
- Modify: `Apps/iOS/PhoneEquipmentScreen.swift` (unequip call, `PhoneInventoryItemDetail` shows the examined copy)
- Modify: `Apps/Shared/Orchestration/InventoryArrangement.swift` (legacy key mapping)
- Modify: `Apps/watchOS/*` wherever the compiler flags `id.rawValue` on an owned item (the type is now `String`)
- Test: `AppsTests/iOS/PhoneBagItemMenuTests.swift`, and a new `AppsTests/iOS/InventoryArrangementLegacyKeyTests.swift` (regenerate the project)

**Interfaces:**
- Consumes: Task 1's `copyID` and `id: String`, and Task 4's routes.
- Produces:
  - `SkillsAPIClient.updateEquipment(slot: EquipmentSlot, itemID: EquipmentItemID?, copyID: String?) async throws -> EquipmentStatePayload`
  - `SkillsAPIClient.discardEquipment(copyID: String) async throws -> EquipmentStatePayload`
  - `PhoneBagItemMenu.Action.drop`
  - `InventoryArrangement.mappingLegacyEquipmentKeys(to copies: [OwnedEquipmentItemPayload]) -> InventoryArrangement`

- [ ] **Step 1: Write failing tests.**

```swift
// PhoneBagItemMenuTests
@Test("The menu offers Equip, Drop, Examine and Cancel, and Drop disables while updating")
func dropRow() {
    let rows = PhoneBagItemMenu.rows(itemName: "Ironbound Barbell", isUpdating: true)
    #expect(rows.map(\.action) == [.equip, .drop, .examine, .cancel])
    let enabled = Dictionary(uniqueKeysWithValues: rows.map { ($0.action, $0.isEnabled) })
    #expect(enabled == [.equip: false, .drop: false, .examine: true, .cancel: true])
}

// InventoryArrangementLegacyKeyTests
@Test("The Barbell keeps its bag slot when its key becomes a copy id")
func legacyKeyKeepsSlot() {
    var arrangement = InventoryArrangement()
    _ = arrangement.move("ironbound_barbell", to: 5)   // as saved by build 1838
    let older = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-old",
        acquiredAt: Date(timeIntervalSince1970: 0), isEquipped: false)
    let newer = OwnedEquipmentItemPayload(item: EquipmentCatalog.ironboundBarbell, sourceWorkoutID: "w-new",
        acquiredAt: Date(timeIntervalSince1970: 100), isEquipped: false)
    let mapped = arrangement.mappingLegacyEquipmentKeys(to: [newer, older])
    #expect(mapped.slots[5] == "ironbound_barbell@w-old")
    #expect(!mapped.slots.contains("ironbound_barbell"))
}

@Test("A legacy key with no held copy is left for reconcile to clear")
func legacyKeyWithoutCopy() {
    var arrangement = InventoryArrangement()
    _ = arrangement.move("ironbound_barbell", to: 2)
    #expect(arrangement.mappingLegacyEquipmentKeys(to: []).slots[2] == "ironbound_barbell")
}
```

Check `move(_:to:)` accepts an id that is not in an available list. If it refuses, build the fixture through the type's `Codable` form instead: decode `{"slots":[...]}` with `"ironbound_barbell"` at index 5.

Add a view-model test for Review Focus 2, a Drop against an old server. Use the URLProtocol stub pattern already in `AppsTests/iOS` (find it with `grep -rln "URLProtocol" AppsTests/iOS`). A 404 from `discardEquipment` leaves `state` unchanged and sets `errorMessage`.

- [ ] **Step 2: Run** the iPhone test command for those suites. They should fail to compile.

- [ ] **Step 3: Implement.**
  - **Client.** `updateEquipment` encodes `EquipmentSlotUpdateRequest(itemID: itemID, copyID: copyID)`. `discardEquipment` sends `POST equipment/copies/<copyID>/discard`. Build the URL with `appendingPathComponent(copyID)`, which percent-encodes. Use the same headers and `send(_:as:)` as `updateEquipment`.
  - **View model.** Replace `setWeaponEquipped(_:)` with `equip(copyID: String)`, `unequip(slot: EquipmentSlot)` and `discard(copyID: String)`, all sharing the existing generation, configuration-version and `isUpdating` guards (factor one private `mutate(_ call: (SkillsAPIClient) async throws -> EquipmentStatePayload)`). The "hasn't dropped yet" message goes, since a copy id only comes from state. Keep `equippedWeapon` and replace `weapon` with `func item(copyID: String) -> OwnedEquipmentItemPayload?`.
  - **Inventory screen.** `equipmentItem(at:)` matches on `$0.id` (now the copy id). The menu's Equip calls `viewModel.equip(copyID: item.copyID)`, which also fixes the review finding that Equip ignored the tapped item. Drop sets `@State private var pendingDrop: OwnedEquipmentItemPayload?`, which drives `.confirmationDialog("Drop the \(item.item.name)?", isPresented: ..., titleVisibility: .visible)` with the message `You can find another, but this one is gone.`, a `Button("Drop", role: .destructive) { Task { await viewModel.discard(copyID: item.copyID) } }` and a `Button("Keep", role: .cancel) {}`. Examine sets `@State private var examinedCopyID: String?` and pushes `PhoneInventoryItemDetail(viewModel:copyID:)`. The VoiceOver actions gain `"Drop"`. The overflow list's `NavigationLink` passes the copy id.
  - **Arrangement.** Implement `mappingLegacyEquipmentKeys(to:)`. For each `EquipmentItemID` raw value still present as a slot key, replace it with the copy id of the oldest held copy of that item, ordered by `acquiredAt` then `sourceWorkoutID`, when one exists. Call it in `PhoneInventoryScreen.reconcile()` before `canonical.reconcile(availableIDs:)`, and wherever the Watch reconciles its arrangement (`grep -rn "reconcile(availableIDs" Apps/watchOS`).
  - **Equipment screen.** The worn-slot tap calls `viewModel.unequip(slot: .weapon)`.
  - **Watch.** Fix `id.rawValue` uses to `id`. It stays read-only, with no Drop.

- [ ] **Step 4: Run.**
  - The iPhone suites `PhoneBagItemMenuTests`, `PhoneShieldSlotBlockTests`, `InventoryArrangementLegacyKeyTests` and the view-model test should pass.
  - Run `xcodebuild build-for-testing -scheme IronroadWatch -destination 'generic/platform=watchOS Simulator' ...` and expect success.
  - `bash scripts/regenerate-project.sh --check` should come back clean.
  - The shared suite should pass.

- [ ] **Step 5: Screenshot.** Take one from the iPhone simulator (`xcrun simctl io <device> screenshot`) of the equipment screen in the review launch mode (`--ironroad-ui-smoke --ironroad-inventory-review --ironroad-review-equipped --ironroad-demo-equipment`) to confirm nothing regressed. Save it under `design/reviews/2026-09-23-repeat-drops/`.

- [ ] **Step 6: Commit.** `git commit -m "Phone: bag keyed by copy, Drop with a warning, Equip names the tapped copy"`

### Task 5b: Barbell drop curve (Ollie's decision, 2026-09-23)

The released rule reaches its 25 % cap at 1,250 base XP, and every real session scores 12,000 to 26,000, so every session got the same odds. Ollie chose a curve: the chance rises linearly from nothing to **15 % at 20,000 base XP**, then gently to **17.5 % at 30,000** and **20 % at 40,000**, and stays at 20 % beyond that. This task applies to the equipment table only. The session loot table (lamps, potions and fragments) keeps its current odds until the loot rebalance.

**Files:**
- Modify: `Sources/IronroadCore/Equipment.swift` (`EquipmentDropEntry`, `EquipmentDropTable.default`, `chance`)
- Modify: `Sources/IronroadCalibration/CalibrationRunner.swift` and `Sources/IronroadCalibration/CalibrationSensitivities.swift`. The `registered-v2-barbell` control must keep the released formula `min(0.25, baseWorkoutXP / 5_000)` locally, so historical comparisons stay faithful.
- Modify: any test whose fixtures assume the old formula (hard-coded chances such as `0.02` at 100 XP, or winning rolls such as `0.01` at 1,250 XP). Find them by running the suite.
- Test: `Tests/IronroadCoreTests/EquipmentTests.swift`

**Interfaces:**
- Produces: `public struct EquipmentDropPoint: Sendable, Equatable { baseWorkoutXP: Double; chance: Double }`, and `EquipmentDropEntry(itemID:curve:)` where `curve: [EquipmentDropPoint]`. `EquipmentDropTable.chance(for:baseWorkoutXP:)` and `roll(...)` keep their signatures.

- [ ] **Step 1: Write the failing test** (replacing `barbellChance`):

```swift
@Test("The Barbell's chance follows Ollie's curve: 15% at 20k, 17.5% at 30k, 20% from 40k")
func barbellCurve() {
    let table = EquipmentDropTable.default
    func chance(_ xp: Double) -> Double { table.chance(for: .ironboundBarbell, baseWorkoutXP: xp) }
    #expect(chance(0) == 0)
    #expect(chance(-5) == 0)
    #expect(chance(.nan) == 0)
    #expect(abs(chance(5_000) - 0.0375) < 1e-12)
    #expect(abs(chance(20_000) - 0.15) < 1e-12)
    #expect(abs(chance(26_032) - 0.16508) < 1e-12)
    #expect(abs(chance(30_000) - 0.175) < 1e-12)
    #expect(abs(chance(40_000) - 0.20) < 1e-12)
    #expect(abs(chance(80_000) - 0.20) < 1e-12)
}

@Test("Every table curve rises through increasing XP to a chance at most 1")
func curvesAreWellFormed() {
    for entry in EquipmentDropTable.default.entries {
        let xs = entry.curve.map(\.baseWorkoutXP), ps = entry.curve.map(\.chance)
        #expect(!entry.curve.isEmpty)
        #expect(zip(xs, xs.dropFirst()).allSatisfy { $0 < $1 } && xs.first! > 0)
        #expect(zip(ps, ps.dropFirst()).allSatisfy { $0 <= $1 } && ps.allSatisfy { $0 > 0 && $0 <= 1 })
    }
}
```

- [ ] **Step 2: Run it and confirm it fails.**
- [ ] **Step 3: Implement.** Linear interpolation from `(0, 0)` through each point in order, flat after the last. Non-finite or non-positive XP gives 0. Default: `EquipmentDropEntry(itemID: .ironboundBarbell, curve: [.init(baseWorkoutXP: 20_000, chance: 0.15), .init(baseWorkoutXP: 30_000, chance: 0.175), .init(baseWorkoutXP: 40_000, chance: 0.20)])`. Replace the `[ASSUMPTION]` comment with the decision: "Ollie, 2026-09-23: a normal session (about 20,000 base XP) earns 15 %, bigger sessions a little more, capped at 20 % from 40,000; about one drop a fortnight at four sessions a week."
- [ ] **Step 4: Keep the calibration control faithful.** Keep a private `releasedV2BarbellChance(baseWorkoutXP:)` = `min(0.25, xp / 5_000)` in the calibration target, and use it for `registered-v2-barbell` and its sensitivity.
- [ ] **Step 5: Fix fixture-dependent tests.** Change base XP or rolls so each test still exercises what it was written to test (a win, a loss, a forged chance). Never delete a test to make the suite pass.
- [ ] **Step 6: Run the shared suite, the iPhone `IronroadTests` suites touching equipment, and the Watch build.** All must be green.
- [ ] **Step 7: Commit.** `git commit -m "Items: Barbell drop chance follows Ollie's curve, 15% at 20k base XP"`

### Task 6: Whole-branch review, pull request, merge

Coordinator task.

- [ ] Rebase on master. Run the shared suite and the full `IronroadTests` target, where the known intermittent `testFullScreenOutcomeKeepsForegroundReadsActive` is tracked separately by `qa-fullscreen-outcome-flake`. Run the Watch build.
- [ ] Run `/code-review` on the branch and fix the findings.
- [ ] Open the implementation PR, referencing this plan and #119. Merge #119 (spec and plan) first, then the implementation PR. Move `it-repeat-drops` to `branch`, then to `merged`.

### Task 7: Pacing simulation for Ollie (coordinator; no code merge required)

- [ ] Build a list of Ollie's real workouts (date, unmodified base workout XP) from the production read API, using the read key already configured for this repo's tools, or from `qa/calibration/fixtures` if that covers his history. Record which source was used.
- [ ] For candidate Barbell rows (for example caps of 0.25, 0.15 and 0.10, with the unit-chance XP scaled to match), run 10,000 seeded simulations over that history. Report the average workouts per drop, the average days per drop at his logged cadence (stating the cadence), and the 90th-percentile longest dry spell in workouts and in days.
- [ ] Write the report to `~/SynologyDrive/2024_home/5. agents/ironroad/2026-09-23 equipment drop pacing.md` with the vault frontmatter, and ask Ollie to choose. Only after his choice, change `EquipmentDropTable.default`, remove the `[ASSUMPTION]` comment and cite his decision.

### Task 8: Release (coordinator; each outward step needs Ollie's go-ahead)

- [ ] Rehearse `v43-repeat-equipment-drops` on a snapshot of the production database, following `docs/operations/production-runbook.md` and the 2026-09-19 release receipt. Record the row counts before and after.
- [ ] Deploy the server to Fly after Ollie approves. Verify that `GET /equipment` still lists his Barbell with the same `copyID`.
- [ ] Install on the iPhone with `python3 scripts/update_apps.py --only phone`. Ollie tries Drop on a test copy, if one exists, or only confirms the menu shows Drop and Keep backs out. Then move the node to `live`.
