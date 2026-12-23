import IronroadCore
import IronroadServer
import Foundation
import GRDB
import Testing

@testable import IronroadPersistence

@Suite("SQLite session drops")
struct SQLiteSessionDropTests {
    private static let occurredAt = Date(timeIntervalSince1970: 1_788_270_000)

    private static let oneDrop = [
        SessionDropRoll(itemID: "lamp_lesser", quantity: 1, roll: 0, chance: 0.2)
    ]

    @Test("Session drops are written atomically with the award; a later failure rolls them back")
    func winningRollIsAtomicWithAward() async throws {
        let path = NSTemporaryDirectory() + "session-drop-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let workout = Self.workout(id: "drop-workout", skill: .chest, xp: 500, at: Self.occurredAt)

        let firstDatabase = try IronroadDatabase(path: path)
        let failingStore = SQLiteWorkoutScoreStore(
            database: firstDatabase,
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner,
            eventIDGenerator: { "evt_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" },
            initialScoreFailpoint: .afterEventShell,
            pilotDropRoll: { 0.999 }
        )

        await #expect(throws: SQLiteInitialScoreInjectedFailure.afterEventShell) {
            _ = try await failingStore.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 500],
                kind: .earned,
                occurredAt: Self.occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrops: [],
                petRolls: [:],
                sessionDrops: Self.oneDrop
            )
        }

        let reopened = try IronroadDatabase(path: path)
        let countAfterFailure = try await reopened.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop")
        }
        #expect(countAfterFailure == 0)

        let retryStore = SQLiteWorkoutScoreStore(
            database: reopened,
            now: { Date(timeIntervalSince1970: 1_788_270_100) },
            user: .owner,
            eventIDGenerator: { "evt_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" },
            pilotDropRoll: { 0.999 }
        )
        _ = try await retryStore.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [:],
            sessionDrops: Self.oneDrop
        )

        let countAfterRetry = try await reopened.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop")
        }
        #expect(countAfterRetry == 1)
    }

    @Test("A retry of the same workout writes no second row")
    func retrySameWorkoutWritesNoSecondRow() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 500, at: Self.occurredAt)
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [:],
            sessionDrops: Self.oneDrop
        )

        await #expect(throws: DuplicateXPAppend.self) {
            _ = try await store.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 500],
                kind: .earned,
                occurredAt: Self.occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrops: [],
                petRolls: [:],
                sessionDrops: Self.oneDrop
            )
        }

        let count = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop")
        }
        #expect(count == 1)
    }

    @Test("A pending bundle omits its items entirely")
    func pendingOmitsItems() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = Self.workout(id: "w1", skill: .chest, xp: 500, at: Self.occurredAt)
        _ = try await insertLegacyPendingEnergyFixture(database: database, workout: workout,
            xpBySkill: [.chest: 500], committedAt: Self.occurredAt, sessionDrops: Self.oneDrop)

        let dropStore = SQLiteSessionDropStore(database: database)
        let pending = try await dropStore.list(for: .owner)
        #expect(pending.bundles.count == 1)
        let bundle = try #require(pending.bundles.first)
        #expect(bundle.state == .pending)
        #expect(bundle.items.isEmpty)

        try await Self.finalizeOutcome(database: database, at: Self.occurredAt)

        let terminal = try await dropStore.list(for: .owner)
        let terminalBundle = try #require(terminal.bundles.first)
        #expect(terminalBundle.state == .unopened)
        #expect(terminalBundle.items == [SessionDropItemPayload(itemID: "lamp_lesser", quantity: 1)])
    }

    @Test("Opening while pending is refused; opening once terminal credits the bag and is idempotent")
    func openCreditsTheBagAndIsIdempotent() async throws {
        let database = try IronroadDatabase.inMemory()
        let workout = Self.workout(id: "w1", skill: .chest, xp: 500, at: Self.occurredAt)
        _ = try await insertLegacyPendingEnergyFixture(database: database, workout: workout,
            xpBySkill: [.chest: 500], committedAt: Self.occurredAt, sessionDrops: Self.oneDrop)

        let dropStore = SQLiteSessionDropStore(database: database)
        let whilePending = try await dropStore.open(workoutID: "w1", at: Self.occurredAt, for: .owner)
        #expect(whilePending == .pending)

        try await Self.finalizeOutcome(database: database, at: Self.occurredAt)

        let firstOpen = try await dropStore.open(workoutID: "w1", at: Self.occurredAt, for: .owner)
        guard case .opened(let response) = firstOpen else {
            Issue.record("expected .opened, got \(firstOpen)")
            return
        }
        #expect(response.duplicate == false)
        #expect(response.items == [SessionDropItemPayload(itemID: "lamp_lesser", quantity: 1)])

        // `list(for:)` must reflect the open: the bundle's state moves from
        // `.unopened` to `.opened`, not stay stuck reporting `.unopened`
        // forever once a real open has happened.
        let afterOpen = try await dropStore.list(for: .owner)
        let openedBundle = try #require(afterOpen.bundles.first)
        #expect(openedBundle.state == .opened)
        #expect(openedBundle.items == response.items)

        let bag = try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                arguments: [UserID.owner.rawValue, "lamp_lesser"]
            )
        }
        #expect(bag == 1)

        let secondOpen = try await dropStore.open(workoutID: "w1", at: Self.occurredAt, for: .owner)
        guard case .opened(let secondResponse) = secondOpen else {
            Issue.record("expected .opened, got \(secondOpen)")
            return
        }
        #expect(secondResponse.duplicate == true)
        #expect(secondResponse.items == response.items)

        let bagAfterSecondOpen = try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                arguments: [UserID.owner.rawValue, "lamp_lesser"]
            )
        }
        #expect(bagAfterSecondOpen == 1, "a duplicate open must not credit the bag twice")
    }

    @Test("Opening a workout that rolled nothing answers opened with an empty list, not 404")
    func openOnAWorkoutThatRolledNothing() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 500, at: Self.occurredAt)
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [:],
            sessionDrops: []
        )
        try await Self.finalizeOutcome(database: database, at: Self.occurredAt)

        let dropStore = SQLiteSessionDropStore(database: database)
        let result = try await dropStore.open(workoutID: "w1", at: Self.occurredAt, for: .owner)
        guard case .opened(let response) = result else {
            Issue.record("expected .opened, got \(result)")
            return
        }
        #expect(response.items.isEmpty)
        #expect(response.duplicate == false)
        #expect(response.opened == true)
    }

    @Test("Opening an unknown or another user's workout answers unknownWorkout")
    func unknownOrAnotherUsersWorkoutIsInvisible() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 500, at: Self.occurredAt)
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [:],
            sessionDrops: Self.oneDrop
        )
        try await Self.finalizeOutcome(database: database, at: Self.occurredAt)

        let dropStore = SQLiteSessionDropStore(database: database)
        let neverExisted = try await dropStore.open(workoutID: "no-such-workout", at: Self.occurredAt, for: .owner)
        #expect(neverExisted == .unknownWorkout)

        let anotherUser = try UserID("someone-else")
        let asAnotherUser = try await dropStore.open(workoutID: "w1", at: Self.occurredAt, for: anotherUser)
        #expect(asAnotherUser == .unknownWorkout)

        let bundlesForAnotherUser = try await dropStore.list(for: anotherUser)
        #expect(bundlesForAnotherUser.bundles.isEmpty)
    }

    @Test("Crediting a session drop follows the fight store's own bag credit, with no slot cap")
    func creditingFollowsTheFightStoresOwnRule() async throws {
        // `SQLiteFightStore.submit` credits a fight's winnings through
        // `bagAdjust` with no bound on the resulting quantity; a session drop
        // shares that exact helper, so a large existing stack must accept
        // more units the same way a fight payout would.
        let database = try IronroadDatabase.inMemory()
        try await database.writer.write { db in
            try db.execute(
                sql: """
                    INSERT INTO bag_item (user_id, item_id, quantity, worn_slot, updated_at)
                    VALUES (?, ?, ?, NULL, ?)
                    """,
                arguments: [UserID.owner.rawValue, "lamp_lesser", 500, Self.occurredAt.timeIntervalSince1970]
            )
        }

        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 500, at: Self.occurredAt)
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [:],
            sessionDrops: Self.oneDrop
        )
        try await Self.finalizeOutcome(database: database, at: Self.occurredAt)

        let dropStore = SQLiteSessionDropStore(database: database)
        _ = try await dropStore.open(workoutID: "w1", at: Self.occurredAt, for: .owner)

        let bag = try await database.writer.read { db in
            try Int.fetchOne(
                db,
                sql: "SELECT quantity FROM bag_item WHERE user_id = ? AND item_id = ?",
                arguments: [UserID.owner.rawValue, "lamp_lesser"]
            )
        }
        #expect(bag == 501)
    }

    @Test("fragmentSets counts opened fragments only, and unlocks at fragmentsToUnlock")
    func fragmentSetsProjection() async throws {
        let fragmentDrop = [
            SessionDropRoll(itemID: "fragment_iron_frame", quantity: 1, roll: 0, chance: 0.5)
        ]
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let dropStore = SQLiteSessionDropStore(database: database)

        let workout = Self.workout(id: "w1", skill: .chest, xp: 500, at: Self.occurredAt)
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [:],
            sessionDrops: fragmentDrop
        )
        try await Self.finalizeOutcome(database: database, at: Self.occurredAt)

        // Unopened: the fragment sits rolled but uncredited, so the bag
        // projection — the only thing `fragmentSets` ever counts — stays 0.
        let beforeOpen = try await dropStore.list(for: .owner)
        let ironFrameBefore = try #require(
            beforeOpen.fragmentSets.first { $0.setID == FragmentSets.ironFrame.id }
        )
        #expect(ironFrameBefore.collected == 0)
        #expect(ironFrameBefore.needed == FragmentSets.fragmentsToUnlock)
        #expect(ironFrameBefore.unlocked == false)

        _ = try await dropStore.open(workoutID: "w1", at: Self.occurredAt, for: .owner)

        let afterOneOpen = try await dropStore.list(for: .owner)
        let ironFrameAfterOne = try #require(
            afterOneOpen.fragmentSets.first { $0.setID == FragmentSets.ironFrame.id }
        )
        #expect(ironFrameAfterOne.collected == 1)
        #expect(ironFrameAfterOne.needed == FragmentSets.fragmentsToUnlock)
        #expect(ironFrameAfterOne.unlocked == false)

        // Collect and open enough further fragments to reach the threshold.
        for index in 1..<FragmentSets.fragmentsToUnlock {
            let workoutID = "w-fragment-\(index)"
            let extraWorkout = Self.workout(id: workoutID, skill: .chest, xp: 500, at: Self.occurredAt)
            _ = try await store.commit(
                workoutID: extraWorkout.id,
                xpBySkill: [.chest: 500],
                kind: .earned,
                occurredAt: Self.occurredAt,
                rollingBests: [:],
                workout: extraWorkout,
                recoveryEnergyDebit: try #require(extraWorkout.recoveryEnergyDebit),
                equipmentDrops: [],
                petRolls: [:],
                sessionDrops: fragmentDrop
            )
            try await Self.finalizeOutcome(database: database, at: Self.occurredAt)
            _ = try await dropStore.open(workoutID: workoutID, at: Self.occurredAt, for: .owner)
        }

        let atThreshold = try await dropStore.list(for: .owner)
        let ironFrameAtThreshold = try #require(
            atThreshold.fragmentSets.first { $0.setID == FragmentSets.ironFrame.id }
        )
        #expect(ironFrameAtThreshold.collected == FragmentSets.fragmentsToUnlock)
        #expect(ironFrameAtThreshold.needed == FragmentSets.fragmentsToUnlock)
        #expect(ironFrameAtThreshold.unlocked == true)
    }

    /// `w0`, the oldest, onwards, a second apart, each with one drop.
    private func commitWorkoutsWithADrop(_ count: Int, _ database: IronroadDatabase) async throws {
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        for index in 0..<count {
            let workoutID = "w\(index)"
            let occurredAt = Self.occurredAt.addingTimeInterval(Double(index))
            let workout = Self.workout(id: workoutID, skill: .chest, xp: 500, at: occurredAt)
            _ = try await store.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 500],
                kind: .earned,
                occurredAt: occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrops: [],
                petRolls: [:],
                sessionDrops: Self.oneDrop
            )
        }
    }

    @Test("An unopened bundle is listed however many newer ones have been opened")
    func openedBundlesNeverCrowdOutAnUnopenedOne() async throws {
        let database = try IronroadDatabase.inMemory()
        let total = SessionDropConstants.maximumBundlesListed + 2
        try await commitWorkoutsWithADrop(total, database)
        let dropStore = SQLiteSessionDropStore(database: database)
        for index in 1..<total { _ = try await dropStore.open(workoutID: "w\(index)", at: Self.occurredAt.addingTimeInterval(900), for: .owner) }

        let bundles = try await dropStore.list(for: .owner).bundles
        let newestOpened = (3..<total).reversed().map { "w\($0)" }
        #expect(bundles.map(\.workoutID) == newestOpened + ["w0"])
        #expect(bundles.last?.state == .unopened)
    }

    @Test("`list(for:)` never returns more bundles than maximumBundlesListed, keeping the newest")
    func listIsBoundedByMaximumBundlesListed() async throws {
        let database = try IronroadDatabase.inMemory()
        let totalWorkouts = SessionDropConstants.maximumBundlesListed + 1
        try await commitWorkoutsWithADrop(totalWorkouts, database)

        let dropStore = SQLiteSessionDropStore(database: database)
        let payload = try await dropStore.list(for: .owner)
        #expect(payload.bundles.count == SessionDropConstants.maximumBundlesListed)

        // The oldest workout (index 0) must have been dropped; every newer
        // one survives, newest first.
        let expectedNewestIDs = Set((1..<totalWorkouts).map { "w\($0)" })
        #expect(Set(payload.bundles.map(\.workoutID)) == expectedNewestIDs)
        #expect(payload.bundles.first?.workoutID == "w\(totalWorkouts - 1)")
    }

    @Test("A malformed session drop roll is refused before the transaction; no row is written")
    func invalidSessionDropRollIsRefusedBeforeTransaction() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 500, at: Self.occurredAt)
        let malformedDrop = [
            SessionDropRoll(itemID: "lamp_lesser", quantity: 1, roll: 1.5, chance: 0.2)
        ]

        await #expect(throws: SQLiteStoreValidationError.invalidSessionDropRoll(itemID: "lamp_lesser")) {
            _ = try await store.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 500],
                kind: .earned,
                occurredAt: Self.occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrops: [],
                petRolls: [:],
                sessionDrops: malformedDrop
            )
        }

        let count = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop")
        }
        #expect(count == 0)

        // The award marker was never claimed either: an exact retry with a
        // valid roll succeeds rather than being rejected as a duplicate.
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [:],
            sessionDrops: Self.oneDrop
        )
    }

    @Test("A duplicate itemID within one commit is refused before the transaction; no row is written")
    func duplicateItemIDIsRefusedBeforeTransaction() async throws {
        let database = try IronroadDatabase.inMemory()
        let store = SQLiteWorkoutScoreStore(database: database, user: .owner, pilotDropRoll: { 0.999 })
        let workout = Self.workout(id: "w1", skill: .chest, xp: 500, at: Self.occurredAt)
        // Two winning rolls for the same item in one commit: were this to
        // reach SQL, `UNIQUE (user_id, workout_id, item_id)` would throw
        // inside the transaction and roll back the whole XP award with it.
        let duplicateDrops = [
            SessionDropRoll(itemID: "lamp_lesser", quantity: 1, roll: 0, chance: 0.2),
            SessionDropRoll(itemID: "lamp_lesser", quantity: 1, roll: 0.1, chance: 0.2)
        ]

        await #expect(throws: SQLiteStoreValidationError.duplicateSessionDropItemID(itemID: "lamp_lesser")) {
            _ = try await store.commit(
                workoutID: workout.id,
                xpBySkill: [.chest: 500],
                kind: .earned,
                occurredAt: Self.occurredAt,
                rollingBests: [:],
                workout: workout,
                recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
                equipmentDrops: [],
                petRolls: [:],
                sessionDrops: duplicateDrops
            )
        }

        let count = try await database.writer.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM session_drop")
        }
        #expect(count == 0)

        // The award marker was never claimed either: an exact retry with a
        // non-duplicated set of rolls succeeds rather than being rejected as
        // a duplicate award.
        _ = try await store.commit(
            workoutID: workout.id,
            xpBySkill: [.chest: 500],
            kind: .earned,
            occurredAt: Self.occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: try #require(workout.recoveryEnergyDebit),
            equipmentDrops: [],
            petRolls: [:],
            sessionDrops: Self.oneDrop
        )
    }

    // MARK: Fixtures

    private static func workout(
        id: String,
        skill: Skill,
        xp: Double,
        at occurredAt: Date
    ) -> WorkoutDetailPayload {
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: id,
            startedAt: occurredAt.addingTimeInterval(-3_600),
            occurredAt: occurredAt,
            title: "Session",
            cost: 20,
            formulaVersion: 1
        )
        return WorkoutDetailPayload(
            id: id,
            title: "Session",
            startedAt: occurredAt.addingTimeInterval(-3_600),
            endedAt: occurredAt,
            attributions: [WorkoutXPAttributionPayload(skill: skill, xp: xp)],
            exercises: [
                WorkoutExercisePayload(
                    index: 0,
                    title: "Exercise",
                    templateID: "template",
                    sets: [WorkoutSetPayload(
                        index: 0,
                        type: "normal",
                        weightKilograms: 100,
                        repetitions: 5,
                        distanceMetres: nil,
                        durationSeconds: nil,
                        rpe: nil,
                        attributions: [WorkoutXPAttributionPayload(skill: skill, xp: xp)],
                        isScored: true,
                        message: nil
                    )]
                )
            ],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: debit
        )
    }

    private static func finalizeOutcome(database: IronroadDatabase, at occurredAt: Date) async throws {
        let energyStore = SQLiteRecoveryEnergyXPStore(database: database)
        // New ingestion is terminal on return; only historical fixtures need attestation.
        if try await energyStore.pendingChallenges(limit: 50, for: .owner).challenges.isEmpty { return }
        let challenge = try #require(
            try await energyStore.pendingChallenges(limit: 50, for: .owner).challenges.first
        )
        _ = try await energyStore.apply(RecoveryEnergyXPAttestationPayload(
            formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion,
            workoutID: challenge.workoutID,
            challenge: challenge.challenge,
            preWorkoutBalance: 50,
            energyRulesVersion: challenge.energyRulesVersion,
            storeInstanceID: "session-drop-tests",
            ledgerRevision: 1,
            workoutCursor: challenge.requiredDebitCursor,
            computedAt: occurredAt.addingTimeInterval(100),
            evidenceStatus: .complete
        ), for: .owner)
    }
}
