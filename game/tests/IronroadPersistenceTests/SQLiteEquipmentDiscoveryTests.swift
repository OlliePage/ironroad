import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("Equipment pilot persistence")
struct SQLiteEquipmentDiscoveryTests {
    private let date = Date(timeIntervalSince1970: 1_780_000_000)
    private let source = DerivedAwardSources.source(id: "healthkit.workout.endurance")!
    private let firstID = "derived-123e4567-e89b-42d3-a456-426614174001"

    private func request(_ id: String, xp: Double = 20_000) -> DerivedAwardRequest {
        DerivedAwardRequest(awardID: id, source: source.id, skill: .endurance,
                            xp: xp, occurredAt: date, formulaVersion: 1)
    }

    @Test("Health saves all six priced decisions and a terminal find; a retry does not redraw")
    func immediateAndDuplicate() async throws {
        let db = try IronroadDatabase.inMemory()
        let store = SQLiteDerivedAwardStore(database: db, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0 })
        _ = try await store.record(request(firstID), source: source, receivedAt: date, for: .owner)
        let rows = try await db.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT item_id, base_workout_xp, roll, chance, won, finalized_at FROM equipment_pilot_roll WHERE user_id = ? AND workout_id = ? ORDER BY rowid",
                             arguments: [UserID.owner.rawValue, firstID])
        }
        #expect(rows.count == 6)
        #expect(rows.map { $0["item_id"] as String } == EquipmentPilotCatalog.all.map { $0.itemID.rawValue })
        #expect(rows.allSatisfy { ($0["base_workout_xp"] as Double) == 20_000 && ($0["won"] as Int) == 1 && ($0.optional("finalized_at") as Double?) != nil })
        let discoveries = try await SQLiteEquipmentDiscoveryStore(database: db).list(workoutID: firstID, unseenOnly: false, limit: 100, for: .owner)
        #expect(discoveries.items.count == 6)
        // All found at one moment, so the rarest is first, and then as the catalogue has them.
        #expect(discoveries.items.map(\.item.id.rawValue)
            == ["plate_cuirass", "road_amulet", "wayfarer_shield", "wood_axe", "leather_hood", "wayfarer_boots"])
        let axe = try #require(discoveries.items.first { $0.item.id.rawValue == "wood_axe" })
        #expect(axe.quantityOwned == 1)
        #expect(axe.rarity == .common)
        let other = try UserID("other")
        #expect(try await SQLiteEquipmentDiscoveryStore(database: db).list(workoutID: nil, unseenOnly: false, limit: 100, for: other).items.isEmpty)

        // This closure traps if the duplicate path tries to draw again.
        let retry = SQLiteDerivedAwardStore(database: db, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { preconditionFailure("duplicate pilot draw") })
        let result = try await retry.record(request(firstID), source: source, receivedAt: date, for: .owner)
        guard case .duplicate = result else { Issue.record("Expected duplicate"); return }
        #expect(try await SQLiteEquipmentDiscoveryStore(database: db).list(workoutID: firstID, unseenOnly: false, limit: 100, for: .owner).items.count == 6)
    }

    @Test("Losses and zero XP remain audited without a bag grant")
    func losses() async throws {
        let db = try IronroadDatabase.inMemory()
        _ = try await SQLiteDerivedAwardStore(database: db, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0.999 })
            .record(request(firstID, xp: 0), source: source, receivedAt: date, for: .owner)
        let audit = try await db.writer.read { db in
            try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT chance, won, finalized_at FROM equipment_pilot_roll WHERE user_id = ? AND workout_id = ?",
                             arguments: [UserID.owner.rawValue, firstID])
        }
        #expect(audit.count == 6)
        #expect(audit.allSatisfy { ($0["chance"] as Double) == 0 && ($0["won"] as Int) == 0 && ($0.optional("finalized_at") as Double?) != nil })
        #expect(try await SQLiteEquipmentDiscoveryStore(database: db).list(workoutID: nil, unseenOnly: false, limit: 100, for: .owner).items.isEmpty)
    }

    @Test("Malformed pilot randomness aborts the award transaction")
    func invalidRoll() async throws {
        let db = try IronroadDatabase.inMemory()
        await #expect(throws: SQLiteEquipmentDiscoveryError.invalidRoll) {
            _ = try await SQLiteDerivedAwardStore(database: db, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 1 })
                .record(request(firstID), source: source, receivedAt: date, for: .owner)
        }
        let counts = try await db.writer.read { database in
            [try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM derived_award") ?? 0,
             try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM equipment_pilot_roll") ?? 0]
        }
        #expect(counts == [0, 0])
    }

    @Test("A terminal failure after grants rolls back finds, bag credits and notices")
    func terminalGrantRollback() async throws {
        let db = try IronroadDatabase.inMemory()
        _ = try await SQLiteDevicePushRegistrationStore(database: db).register(
            installationID: "11111111-1111-4111-8111-111111111111", platform: .ios,
            environment: .sandbox, token: PushToken(hexadecimal: "01020304"),
            expectedRevision: nil, appVersion: "0.1.0", at: date, for: .owner)
        let failing = SQLiteDerivedAwardStore(database: db, deliveryCreationEnabled: true,
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0 },
            eventIDGenerator: makeWorkoutOutcomeEventID,
            terminalOutcomeFailpoint: .afterEventHeader)
        await #expect(throws: SQLiteTerminalOutcomeInjectedFailure.afterEventHeader) {
            _ = try await failing.record(request(firstID), source: source,
                                         receivedAt: date, for: .owner)
        }
        let empty = try await pilotRows(db)
        #expect(empty.values.allSatisfy { $0.isEmpty })
        let awardCount = try await db.writer.read { database in
            try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM xp_award")
        }
        #expect(awardCount == 0)

        let retry = SQLiteDerivedAwardStore(database: db, deliveryCreationEnabled: true,
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0 })
        _ = try await retry.record(request(firstID), source: source,
                                   receivedAt: date, for: .owner)
        let committed = try await pilotRows(db)
        #expect(committed["equipment_pilot_roll"]?.count == 6)
        #expect(committed["equipment_discovery"]?.count == 6)
        #expect(committed["bag_item"]?.count == 6)
        #expect(committed["equipment_discovery_notice"]?.count == 6)
        #expect(committed["equipment_discovery_push_delivery"]?.count == 6)
        let duplicate = SQLiteDerivedAwardStore(database: db, deliveryCreationEnabled: true,
            dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { preconditionFailure("duplicate pilot draw") })
        guard case .duplicate = try await duplicate.record(request(firstID), source: source,
            receivedAt: date.addingTimeInterval(10), for: .owner) else {
            Issue.record("Expected duplicate after retry"); return
        }
        #expect(try await pilotRows(db) == committed)
    }

    @Test("Replay, correction and rescore preserve priced pilot history and ownership")
    func replayCorrectionAndRescore() async throws {
        let db = try IronroadDatabase.inMemory()
        let workoutID = "pilot-replay"
        try await pilotProcessor(database: db, workout: pilotWorkout(id: workoutID, reps: 8))
            .process(workoutID: workoutID)
        let original = try await pilotRows(db)
        #expect(original["equipment_pilot_roll"]?.count == 6)
        #expect(original["equipment_discovery"]?.count == 6)
        #expect(original["bag_item"]?.count == 6)
        #expect(original["equipment_discovery_notice"]?.count == 6)

        let projection = SQLiteProjectionStore(database: db, bodyMassResolver: { _, _, _ in 80 })
        _ = try await projection.replay(fromDate: nil, reason: .devReplay, now: date, for: .owner)
        #expect(try await pilotRows(db) == original)

        let edited = pilotProcessor(database: db, workout: pilotWorkout(id: workoutID, reps: 1),
                                    pilotRoll: { preconditionFailure("correction pilot draw") })
        let correction = try await edited.reingest(workoutID: workoutID,
                                                   causeKey: "pilot-correction", at: date)
        #expect(correction != nil)
        #expect(try await pilotRows(db) == original)

        _ = try await projection.rescore(toScoringVersion: 3,
            operationID: "pilot-rescore", now: date, for: .owner)
        #expect(try await pilotRows(db) == original)
    }

    @Test("Equip and keep are durable, exact retries return current state, changed bodies conflict")
    func actions() async throws {
        let db = try IronroadDatabase.inMemory()
        _ = try await SQLiteDerivedAwardStore(database: db, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0 })
            .record(request(firstID), source: source, receivedAt: date, for: .owner)
        let store = SQLiteEquipmentDiscoveryStore(database: db)
        let list = try await store.list(workoutID: firstID, unseenOnly: true, limit: 100, for: .owner)
        let boots = try #require(list.items.first { $0.item.id.rawValue == "wayfarer_boots" })
        let keepID = UUID().uuidString
        let keep = EquipmentDiscoveryActionRequest(operationID: keepID, choice: .keep,
            expectedSlotItemID: nil, expectedEquipmentStateToken: boots.equipmentStateToken)
        guard case .applied(let kept) = try await store.act(id: boots.id, request: keep, levelsBySkill: [:], at: date, for: .owner) else {
            Issue.record("Expected keep"); return
        }
        #expect(kept.seenAt == date)
        #expect(kept.quantityOwned == 1)
        guard case .applied(let retry) = try await store.act(id: boots.id, request: keep, levelsBySkill: [:], at: date.addingTimeInterval(10), for: .owner) else {
            Issue.record("Expected retry"); return
        }
        #expect(retry.seenAt == date)
        let mixedCaseRetry = EquipmentDiscoveryActionRequest(operationID: keepID.uppercased(),
            choice: .keep, expectedSlotItemID: nil,
            expectedEquipmentStateToken: boots.equipmentStateToken)
        guard case .applied = try await store.act(id: boots.id, request: mixedCaseRetry,
            levelsBySkill: [:], at: date.addingTimeInterval(20), for: .owner) else {
            Issue.record("Expected case-normalized UUID retry"); return
        }
        let changed = EquipmentDiscoveryActionRequest(operationID: keepID, choice: .equip,
            expectedSlotItemID: nil, expectedEquipmentStateToken: boots.equipmentStateToken)
        #expect(try await store.act(id: boots.id, request: changed, levelsBySkill: [:], at: date, for: .owner) == .operationConflict)
        let changedToken = EquipmentDiscoveryActionRequest(operationID: keepID, choice: .keep,
            expectedSlotItemID: nil, expectedEquipmentStateToken: "v1:changed")
        #expect(try await store.act(id: boots.id, request: changedToken,
            levelsBySkill: [:], at: date, for: .owner) == .operationConflict)

        let stale = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString, choice: .equip,
            expectedSlotItemID: "wood_axe", expectedEquipmentStateToken: boots.equipmentStateToken)
        guard case .staleSlot = try await store.act(id: boots.id, request: stale, levelsBySkill: [:], at: date, for: .owner) else {
            Issue.record("Expected stale slot"); return
        }
        let equip = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString, choice: .equip,
            expectedSlotItemID: nil, expectedEquipmentStateToken: boots.equipmentStateToken)
        guard case .applied(let worn) = try await store.act(id: boots.id, request: equip, levelsBySkill: [:], at: date, for: .owner) else {
            Issue.record("Expected equip"); return
        }
        #expect(worn.isEquipped)
        #expect(try await store.list(workoutID: nil, unseenOnly: true, limit: 100, for: .owner).items.count == 5)
    }

    @Test("A find saved before outfits asks for what the bag asks today, not what it asked then")
    func olderFindsFollowTodaysRules() async throws {
        let db = try IronroadDatabase.inMemory()
        _ = try await SQLiteDerivedAwardStore(database: db, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0 })
            .record(request(firstID), source: source, receivedAt: date, for: .owner)
        // The Cuirass asked for Endurance until 22 December, and older finds still hold that.
        try await db.writer.write { db in
            try db.execute(sql: """
                UPDATE equipment_discovery
                SET item_json = json_set(item_json, '$.requirement', json('{"level":55,"skill":"endurance"}'))
                WHERE item_id = 'plate_cuirass'
                """)
        }
        let store = SQLiteEquipmentDiscoveryStore(database: db)
        let cuirass = try #require(try await store.list(workoutID: nil, unseenOnly: false, limit: 100, for: .owner)
            .items.first { $0.item.id == "plate_cuirass" })
        #expect(cuirass.item.requirement == .anyLifting(level: 55))
        func equip(_ levels: [Skill: Int]) async throws -> EquipmentDiscoveryActionResult {
            try await store.act(id: cuirass.id, request: EquipmentDiscoveryActionRequest(
                operationID: UUID().uuidString, choice: .equip, expectedSlotItemID: nil,
                expectedEquipmentStateToken: cuirass.equipmentStateToken), levelsBySkill: levels, at: date, for: .owner)
        }
        #expect(try await equip([.endurance: 99, .chest: 54]) == .requirementNotMet(.anyLifting(level: 55)))
        guard case .applied(let worn) = try await equip([.endurance: 1, .chest: 55]) else {
            Issue.record("A lifter at 55 should be able to wear it"); return
        }
        #expect(worn.isEquipped)
    }

    @Test("A find the game no longer has keeps its saved copy")
    func retiredItemsKeepTheirSavedCopy() async throws {
        let db = try IronroadDatabase.inMemory()
        _ = try await SQLiteDerivedAwardStore(database: db, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0 })
            .record(request(firstID), source: source, receivedAt: date, for: .owner)
        try await db.writer.write { db in
            try db.execute(sql: """
                UPDATE equipment_discovery SET item_id = 'retired_hood',
                    item_json = json_set(item_json, '$.id', 'retired_hood', '$.name', 'Retired Hood')
                WHERE item_id = 'leather_hood'
                """)
        }
        let finds = try await SQLiteEquipmentDiscoveryStore(database: db).list(workoutID: nil, unseenOnly: false, limit: 100, for: .owner)
        #expect(finds.items.count == 6)
        #expect(finds.items.first { $0.item.id == "retired_hood" }?.item.name == "Retired Hood")
    }

    @Test("Repeated finds add quantity; history survives losing every owned copy")
    func repeatAndNoLongerOwned() async throws {
        let db = try IronroadDatabase.inMemory()
        let awards = SQLiteDerivedAwardStore(database: db, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0 })
        _ = try await awards.record(request(firstID), source: source, receivedAt: date, for: .owner)
        let secondID = "derived-123e4567-e89b-42d3-a456-426614174002"
        let later = date.addingTimeInterval(60)
        let second = DerivedAwardRequest(awardID: secondID, source: source.id, skill: .endurance,
                                         xp: 20_000, occurredAt: later, formulaVersion: 1)
        _ = try await awards.record(second, source: source, receivedAt: later, for: .owner)
        let finds = try await SQLiteEquipmentDiscoveryStore(database: db)
            .list(workoutID: nil, unseenOnly: false, limit: 100, for: .owner)
        #expect(finds.items.count == 12)
        let boots = finds.items.filter { $0.item.id.rawValue == "wayfarer_boots" }
        #expect(boots.count == 2)
        #expect(boots.allSatisfy { $0.quantityOwned == 2 })
        try await db.writer.write { database in
            try bagAdjust(database, item: "wayfarer_boots", by: -2, at: later, for: .owner)
        }
        let saved = try #require(try await SQLiteEquipmentDiscoveryStore(database: db).discovery(id: boots[0].id, for: .owner))
        #expect(saved.quantityOwned == 0)
        let action = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString, choice: .equip,
            expectedSlotItemID: nil, expectedEquipmentStateToken: saved.equipmentStateToken)
        #expect(try await SQLiteEquipmentDiscoveryStore(database: db).act(id: saved.id, request: action,
            levelsBySkill: [:], at: later, for: .owner) == .notOwned)
    }

    @Test("A pending Hevy result keeps the pilot invisible until Energy settles")
    func pendingHevy() async throws {
        let db = try IronroadDatabase.inMemory()
        let workout = hevyWorkout()
        try await insertLegacyPendingEnergyFixture(database: db, workout: workout,
            xpBySkill: [.chest: 100], committedAt: date.addingTimeInterval(100), pilotRoll: 0)
        let discoveryStore = SQLiteEquipmentDiscoveryStore(database: db)
        #expect(try await discoveryStore.list(workoutID: workout.id, unseenOnly: false, limit: 100, for: .owner).items.isEmpty)
        let pending = try await db.writer.read { database in
            try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM equipment_pilot_roll WHERE workout_id = ? AND won = 1 AND finalized_at IS NULL",
                             arguments: [workout.id])
        }
        #expect(pending == 6)
        let energy = SQLiteRecoveryEnergyXPStore(database: db)
        let challenge = try #require(try await energy.pendingChallenges(limit: 50, for: .owner).challenges.first)
        _ = try await energy.apply(RecoveryEnergyXPAttestationPayload(
            formulaVersion: challenge.formulaVersion, evidenceVersion: challenge.evidenceVersion,
            workoutID: challenge.workoutID, challenge: challenge.challenge,
            preWorkoutBalance: 50, energyRulesVersion: challenge.energyRulesVersion,
            storeInstanceID: "equipment-pilot-tests", ledgerRevision: 1,
            workoutCursor: challenge.requiredDebitCursor,
            computedAt: date.addingTimeInterval(200), evidenceStatus: .complete
        ), for: .owner)
        #expect(try await discoveryStore.list(workoutID: workout.id, unseenOnly: false, limit: 100, for: .owner).items.count == 6)
    }

    @Test("An award failure rolls back all six decisions")
    func rollback() async throws {
        let db = try IronroadDatabase.inMemory()
        let workout = hevyWorkout()
        let store = SQLiteWorkoutScoreStore(database: db, now: { date.addingTimeInterval(100) },
            user: .owner, eventIDGenerator: { "evt_eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" },
            initialScoreFailpoint: .afterEventShell, pilotDropRoll: { 0 })
        await #expect(throws: SQLiteInitialScoreInjectedFailure.afterEventShell) {
            try await store.commit(workoutID: workout.id, xpBySkill: [.chest: 100], kind: .earned,
                occurredAt: date, rollingBests: [:], workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit), equipmentDrops: [])
        }
        let count = try await db.writer.read { database in
            try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM equipment_pilot_roll")
        }
        #expect(count == 0)
    }

    @Test("Generic and legacy weapons clear each other in one transaction")
    func weaponAuthorities() async throws {
        let db = try IronroadDatabase.inMemory()
        _ = try await SQLiteDerivedAwardStore(database: db, dropRoll: { 0 }, gearRoll: { _ in 0.999 }, pilotDropRoll: { 0 })
            .record(request(firstID), source: source, receivedAt: date, for: .owner)
        let legacy = SQLiteEquipmentStore(database: db)
        let bag = SQLiteFightStore(database: db, equipment: legacy)
        let discoveries = SQLiteEquipmentDiscoveryStore(database: db)
        let initial = try await discoveries.list(workoutID: firstID, unseenOnly: false, limit: 100, for: .owner)
        let shield = try #require(initial.items.first { $0.item.id.rawValue == "wayfarer_shield" })
        let axe = try #require(initial.items.first { $0.item.id.rawValue == "wood_axe" })

        _ = try await legacy.update(slot: .weapon, itemID: .ironboundBarbell,
                                    copyID: nil, at: date, for: .owner)
        #expect(try await legacy.state(for: .owner).equippedItem(in: .weapon) != nil)
        let staleAction = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString,
            choice: .equip, expectedSlotItemID: nil,
            expectedEquipmentStateToken: shield.equipmentStateToken)
        guard case .staleSlot(let refreshed) = try await discoveries.act(id: shield.id,
            request: staleAction, levelsBySkill: [:], at: date, for: .owner) else {
            Issue.record("Expected cross-slot stale action"); return
        }
        #expect(try await legacy.state(for: .owner).equippedItem(in: .weapon) != nil)
        let shieldAction = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString,
            choice: .equip, expectedSlotItemID: nil,
            expectedEquipmentStateToken: refreshed.equipmentStateToken)
        guard case .applied(let equippedShield) = try await discoveries.act(id: shield.id,
            request: shieldAction, levelsBySkill: [:], at: date, for: .owner) else {
            Issue.record("Expected shield action"); return
        }
        #expect(equippedShield.isEquipped)
        #expect(try await legacy.state(for: .owner).equippedItem(in: .weapon) == nil)

        _ = try await bag.wear(itemID: "wood_axe", slot: .weapon,
                               levelsBySkill: [.shoulders: 5], at: date, for: .owner)
        #expect(try await legacy.state(for: .owner).equippedItem(in: .weapon) == nil)
        _ = try await legacy.update(slot: .weapon, itemID: .ironboundBarbell,
                                    copyID: nil, at: date, for: .owner)
        let worn = try await bag.bag(for: .owner).worn
        #expect(!worn.contains { $0.slot == "weapon" || $0.slot == "shield" })

        try await db.writer.write { database in
            try bagAdjust(database, item: "ironbound_barbell", by: 1, at: date, for: .owner)
        }
        _ = try await bag.wear(itemID: "ironbound_barbell", slot: .weapon,
                               levelsBySkill: [.chest: 1], at: date, for: .owner)
        #expect(try await legacy.state(for: .owner).equippedItem(in: .weapon) == nil)
        _ = try await bag.wear(itemID: "wayfarer_shield", slot: .shield,
                               levelsBySkill: [:], at: date, for: .owner)
        let shieldWorn = try await bag.bag(for: .owner).worn
        #expect(shieldWorn.contains { $0.slot == "shield" && $0.itemID == "wayfarer_shield" })
        #expect(!shieldWorn.contains { $0.slot == "weapon" })

        _ = try await bag.wear(itemID: "ironbound_barbell", slot: .weapon,
                               levelsBySkill: [.chest: 1], at: date, for: .owner)
        let staleAxe = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString,
            choice: .equip, expectedSlotItemID: nil,
            expectedEquipmentStateToken: axe.equipmentStateToken)
        guard case .staleSlot(let refreshedAxe) = try await discoveries.act(id: axe.id,
            request: staleAxe, levelsBySkill: [.shoulders: 5], at: date, for: .owner) else {
            Issue.record("Expected stale axe after two-handed change"); return
        }
        #expect(try await bag.bag(for: .owner).worn.contains { $0.itemID == "ironbound_barbell" })
        let freshAxe = EquipmentDiscoveryActionRequest(operationID: UUID().uuidString,
            choice: .equip, expectedSlotItemID: refreshedAxe.currentSlotItemID,
            expectedEquipmentStateToken: refreshedAxe.equipmentStateToken)
        guard case .applied(let equippedAxe) = try await discoveries.act(id: axe.id,
            request: freshAxe, levelsBySkill: [.shoulders: 5], at: date, for: .owner) else {
            Issue.record("Expected refreshed axe action"); return
        }
        #expect(equippedAxe.isEquipped)
    }

    private func hevyWorkout() -> WorkoutDetailPayload {
        let id = "pilot-hevy-workout"
        let attribution = WorkoutXPAttributionPayload(skill: .chest, xp: 100)
        return WorkoutDetailPayload(id: id, title: "Chest Day",
            startedAt: date.addingTimeInterval(-3_600), endedAt: date,
            attributions: [attribution],
            exercises: [WorkoutExercisePayload(index: 0, title: "Bench Press (Barbell)",
                templateID: "bench-barbell", sets: [WorkoutSetPayload(index: 0, type: "normal",
                    weightKilograms: 100, repetitions: 5, distanceMetres: nil,
                    durationSeconds: nil, rpe: nil, attributions: [attribution],
                    isScored: true, message: nil)])],
            detailsAvailable: true, detailMessage: nil,
            recoveryEnergyDebit: RecoveryEnergyWorkoutDebit(workoutID: id,
                startedAt: date.addingTimeInterval(-3_600), occurredAt: date,
                title: "Chest Day", cost: 20, formulaVersion: 1))
    }

    private func pilotWorkout(id: String, reps: Double) -> HevyWorkout {
        let formatter = ISO8601DateFormatter()
        return HevyWorkout(id: id, title: "Pilot replay",
            startTime: formatter.string(from: date.addingTimeInterval(-1_800)),
            endTime: formatter.string(from: date),
            exercises: [HevyExercise(title: "Recorded exercise", exerciseTemplateID: "pilot-exercise",
                sets: [HevySet(type: .normal, weightKg: 80, reps: reps)])])
    }

    private func pilotProcessor(database: IronroadDatabase, workout: HevyWorkout,
                                pilotRoll: @escaping @Sendable () -> Double = { 0 }) -> ScoringWorkoutProcessor {
        ScoringWorkoutProcessor(fetchWorkout: { _ in workout },
            templates: EquipmentPilotTemplates(),
            scoreStore: SQLiteWorkoutScoreStore(database: database,
                bodyMassResolver: { _, _, _ in 80 },
                workoutXPFinalizationPolicy: .immediateNeutral,
                now: { date }, user: .owner, pilotDropRoll: pilotRoll),
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            scoringVersion: .v1, dropRoll: { 0.999 }, gearRoll: { _ in 0.999 })
    }

    private func pilotRows(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { db in
            let tables = ["equipment_pilot_roll", "equipment_discovery", "bag_item",
                          "equipment_discovery_notice", "equipment_discovery_push_delivery"]
            return try Dictionary(uniqueKeysWithValues: tables.map { table in
                (table, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \(table) ORDER BY rowid"))
            })
        }
    }
}

private struct EquipmentPilotTemplates: ExerciseTemplateProviding {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        guard ids.contains("pilot-exercise") else { return [:] }
        return ["pilot-exercise": HevyExerciseTemplate(id: "pilot-exercise",
            title: "Recorded exercise", type: "weight_reps", primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [], isCustom: false)]
    }
}
