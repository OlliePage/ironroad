import Foundation
import GRDB
import IronroadCore
import IronroadServer

@testable import IronroadPersistence

enum NotificationPersistenceTestSupport {
    static func score(
        database: IronroadDatabase,
        workoutID: String,
        eventID: String,
        xpBySkill: [Skill: Double] = [.chest: 120],
        occurredAt: Date = Date(timeIntervalSince1970: 10_600),
        committedAt: Date = Date(timeIntervalSince1970: 20_000),
        user: UserID = .owner
    ) async throws {
        let startedAt = occurredAt.addingTimeInterval(-600)
        let attributions = Skill.allCases.compactMap { skill in
            xpBySkill[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) }
        }
        let debit = RecoveryEnergyWorkoutDebit(
            workoutID: workoutID,
            startedAt: startedAt,
            occurredAt: occurredAt,
            title: "Workout \(workoutID)",
            cost: 10,
            formulaVersion: 1
        )
        let workout = WorkoutDetailPayload(
            id: workoutID,
            title: debit.title,
            startedAt: startedAt,
            endedAt: occurredAt,
            attributions: attributions,
            exercises: [.init(
                index: 0,
                title: "Exercise",
                templateID: "fixture",
                sets: [.init(
                    index: 0,
                    type: "normal",
                    weightKilograms: 100,
                    repetitions: 5,
                    distanceMetres: nil,
                    durationSeconds: nil,
                    rpe: nil,
                    attributions: attributions,
                    isScored: true,
                    message: nil
                )]
            )],
            detailsAvailable: true,
            detailMessage: nil,
            recoveryEnergyDebit: debit
        )
        try await SQLiteWorkoutScoreStore(
            database: database,
            now: { committedAt },
            user: user,
            eventIDGenerator: { eventID },
            pilotDropRoll: { 0.999 }
        ).commit(
            workoutID: workoutID,
            xpBySkill: xpBySkill,
            kind: .earned,
            occurredAt: occurredAt,
            rollingBests: [:],
            workout: workout,
            recoveryEnergyDebit: debit
        )
    }

    @discardableResult
    static func finalize(
        database: IronroadDatabase,
        workoutID: String,
        finalizedAt: Date,
        balance: Int = 50,
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        deliveryIDGenerator: @escaping @Sendable () -> String = {
            "delivery_" + UUID().uuidString
                .replacingOccurrences(of: "-", with: "")
                .lowercased()
        },
        apnsIDGenerator: @escaping @Sendable () -> UUID = UUID.init,
        terminalOutcomeFailpoint: SQLiteTerminalOutcomeFailpoint = .none,
        user: UserID = .owner
    ) async throws -> WorkoutOutcomePayload {
        // The migration seeds a notification_preference row only for
        // `.owner`. A synthetic second user in a leak test needs one too,
        // or the finalizer's scoped read finds nothing.
        if user != .owner {
            try await database.writer.write { db in
                try db.execute(
                    sql: """
                        INSERT OR IGNORE INTO notification_preference (
                            user_id, singleton_id, schema_version,
                            workout_summaries, level_ups, loot_ready,
                            zero_xp_diagnostics, decay_warnings, bonus_events,
                            revision, updated_at
                        ) VALUES (?, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0)
                        """,
                    arguments: [user.rawValue]
                )
            }
        }
        let store = SQLiteRecoveryEnergyXPStore(
            database: database,
            now: { finalizedAt },
            content: content,
            deliveryCreationEnabled: deliveryCreationEnabled,
            deliveryIDGenerator: deliveryIDGenerator,
            apnsIDGenerator: apnsIDGenerator,
            terminalOutcomeFailpoint: terminalOutcomeFailpoint
        )
        guard let challenge = try await store.pendingChallenges(limit: 50, for: user)
            .challenges.first(where: { $0.workoutID == workoutID }) else {
            throw WorkoutOutcomeStoreError.notFound
        }
        let result = try await store.apply(RecoveryEnergyXPAttestationPayload(
            formulaVersion: challenge.formulaVersion,
            evidenceVersion: challenge.evidenceVersion,
            workoutID: workoutID,
            challenge: challenge.challenge,
            preWorkoutBalance: balance,
            energyRulesVersion: challenge.energyRulesVersion,
            storeInstanceID: "notification-persistence-tests",
            ledgerRevision: 1,
            workoutCursor: challenge.requiredDebitCursor,
            computedAt: finalizedAt,
            evidenceStatus: .complete
        ), for: user)
        guard case .applied = result else {
            throw PushContractError.unavailable
        }
        let storedEventID = try await eventID(
            database: database,
            workoutID: workoutID
        )
        guard let outcome = try await SQLiteGameEventStore(database: database)
            .outcome(eventID: storedEventID, for: user) else {
            throw WorkoutOutcomeStoreError.notFound
        }
        return outcome
    }

    static func eventID(
        database: IronroadDatabase,
        workoutID: String
    ) async throws -> String {
        try await database.writer.read { db in
            guard let eventID = try String.fetchOne(
                db,
                sql: "SELECT event_id FROM game_event WHERE workout_id = ?",
                arguments: [workoutID]
            ) else { throw WorkoutOutcomeStoreError.notFound }
            return eventID
        }
    }
}
