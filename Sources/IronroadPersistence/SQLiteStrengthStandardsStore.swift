import IronroadCore
import IronroadServer
import Foundation
import GRDB

/// The strength standards report as a projection over the same two tables
/// the collection log reads: the wholesale-refreshed exercise template cache
/// says which library templates exist, and the immutable workout trace says
/// what was logged against them. Nothing here is written, and body mass is
/// looked up by each set's own date through the injected `BodyMassProviding`
/// seam, never today's — the spec's "never re-evaluate historic lifts
/// against a newer, lower weight" rule.
public struct SQLiteStrengthStandardsStore: StrengthStandardsStore {
    private let database: IronroadDatabase
    private let bodyMassProvider: any BodyMassProviding
    private let transactionBodyMass: (@Sendable (Database, Date, UserID) throws -> BodyMassReading?)?
    private let constants: StrengthStandardsConstants
    private let liftingConstants: LiftingXP.Constants

    public init(
        database: IronroadDatabase,
        bodyMass: any BodyMassProviding,
        constants: StrengthStandardsConstants = .default,
        liftingConstants: LiftingXP.Constants = .default
    ) {
        self.database = database
        self.bodyMassProvider = bodyMass
        self.transactionBodyMass = (bodyMass as? SQLiteBodyMassProvider)?.readingResolver
        self.constants = constants
        self.liftingConstants = liftingConstants
    }

    public func strengthStandards(for user: UserID) async throws -> StrengthStandardsPayload {
        // One transaction: the library and the trace it is matched against
        // must agree with each other, even though nothing here is written.
        let (matchedIDsByStandard, nearMissIDsByStandard, observationsByTemplate, resolvedMass) =
            try await database.writer.read { db -> (
                [String: Set<String>], [String: Set<String>],
                [String: [StrengthStandardObservation]], [Date: BodyMassReading]
            ) in
            let templates = try readLibrary(from: db)
            let matchedIDsByStandard = Dictionary(
                uniqueKeysWithValues: StrengthStandardsRegistry.standards.map { standard in
                    (standard.id, StrengthStandards.templateIDs(for: standard, templates: templates))
                }
            )
            // Same movement, excluded equipment (audit F48): read so their
            // working sets can be counted, never assessed.
            let nearMissIDsByStandard = Dictionary(
                uniqueKeysWithValues: StrengthStandardsRegistry.standards.map { standard in
                    (standard.id, StrengthStandards.nearMissTemplateIDs(
                        for: standard, templates: templates,
                        excluding: matchedIDsByStandard[standard.id] ?? []
                    ))
                }
            )
            let allMatchedIDs = matchedIDsByStandard.values.reduce(into: Set<String>()) {
                $0.formUnion($1)
            }
            let allNearMissIDs = nearMissIDsByStandard.values.reduce(into: Set<String>()) {
                $0.formUnion($1)
            }
            let allIDs = allMatchedIDs.union(allNearMissIDs)
            guard !allIDs.isEmpty else {
                return (matchedIDsByStandard, nearMissIDsByStandard, [:], [:])
            }
            let rows = try readObservations(templateIDs: allIDs, from: db, for: user)
            var masses: [Date: BodyMassReading] = [:]
            if let transactionBodyMass {
                // Body mass is only ever looked up for a set that can be
                // assessed; near-miss sets are counted, not judged.
                for date in Set(rows.filter { allMatchedIDs.contains($0.templateID) }.map(\.endedAt)) {
                    masses[date] = try transactionBodyMass(db, date, user)
                }
            }
            return (matchedIDsByStandard, nearMissIDsByStandard,
                    Dictionary(grouping: rows, by: \.templateID), masses)
        }

        // Production's SQLite provider resolves in the same read snapshot
        // as the history. Keep the async seam for non-SQLite providers.
        let allMatchedIDs = matchedIDsByStandard.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        let distinctDates = Set(observationsByTemplate
            .filter { allMatchedIDs.contains($0.key) }
            .values.flatMap { $0 }.map(\.endedAt))
        var bodyMassByDate = resolvedMass
        if transactionBodyMass == nil {
            for date in distinctDates {
                bodyMassByDate[date] = try await bodyMassProvider.bodyMass(on: date, for: user)
            }
        }

        let standards = StrengthStandardsRegistry.standards.map { standard -> StrengthStandardPayload in
            let matchedIDs = matchedIDsByStandard[standard.id] ?? []
            let observations = matchedIDs.flatMap { observationsByTemplate[$0] ?? [] }
            let nearMissIDs = nearMissIDsByStandard[standard.id] ?? []
            let nearMissObservations = nearMissIDs.flatMap { observationsByTemplate[$0] ?? [] }
            return StrengthStandards.evaluate(
                standard,
                observations: observations,
                matchedTemplateIDs: matchedIDs,
                nearMissObservations: nearMissObservations,
                bodyMass: { bodyMassByDate[$0] ?? nil },
                constants: constants,
                liftingConstants: liftingConstants
            )
        }

        return StrengthStandardsPayload(standards: standards)
    }
}

private func readLibrary(
    from db: Database
) throws -> [(id: String, title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool)] {
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT id, title, type, primary_muscle_group, is_custom
            FROM exercise_template
            ORDER BY id
            """
    )
    return rows.map { row in
        let id: String = row["id"]
        let title: String? = row["title"]
        return (
            id: id,
            title: (title?.isEmpty == false ? title : nil) ?? id,
            type: row["type"],
            primaryMuscleGroup: row["primary_muscle_group"],
            isCustom: (row["is_custom"] as Bool?) ?? false
        )
    }
}

private func readObservations(
    templateIDs: Set<String>,
    from db: Database,
    for user: UserID
) throws -> [StrengthStandardObservation] {
    let sortedIDs = templateIDs.sorted()
    let placeholders = sortedIDs.map { _ in "?" }.joined(separator: ", ")
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT exercise.workout_id AS workout_id, history.ended_at AS ended_at,
                   exercise.exercise_index AS exercise_index, set_row.set_index AS set_index,
                   exercise.template_id AS template_id, exercise.title AS title,
                   set_row.weight_kg AS weight_kg, set_row.repetitions AS repetitions,
                   set_row.set_type AS set_type
            FROM workout_exercise exercise
            JOIN workout_log history
              ON history.workout_id = exercise.workout_id
             AND history.user_id = exercise.user_id
            JOIN workout_set set_row
              ON set_row.workout_id = exercise.workout_id
             AND set_row.exercise_index = exercise.exercise_index
             AND set_row.user_id = exercise.user_id
            WHERE exercise.user_id = ? AND exercise.template_id IN (\(placeholders))
            ORDER BY history.ended_at, exercise.workout_id, exercise.exercise_index, set_row.set_index
            """,
        arguments: StatementArguments([user.rawValue] + sortedIDs)
    )
    return rows.map { row in
        let endedAt: Double = row["ended_at"]
        return StrengthStandardObservation(
            workoutID: row["workout_id"],
            endedAt: Date(timeIntervalSince1970: endedAt),
            exerciseIndex: row["exercise_index"],
            setIndex: row["set_index"],
            templateID: row["template_id"],
            templateTitle: row["title"],
            weightKilograms: row["weight_kg"],
            repetitions: row["repetitions"],
            setType: row["set_type"]
        )
    }
}
