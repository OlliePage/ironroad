import FitnessXPServer
import Foundation
import GRDB
import HevyKit

public enum ExerciseTemplateCacheError: Error, Equatable, CustomStringConvertible {
    case malformedSecondaryMuscleGroups(templateID: String)

    public var description: String {
        switch self {
        case .malformedSecondaryMuscleGroups(let templateID):
            "Cached secondary muscle groups for exercise template \(templateID) are malformed."
        }
    }
}

/// SQLite-backed exercise templates with a single-flight wholesale refresh.
public struct SQLiteExerciseTemplateCache: ExerciseTemplateProviding {
    public static let defaultTimeToLive: TimeInterval = 24 * 60 * 60

    private let storage: TemplateCacheStorage

    public init(
        database: FitnessXPDatabase,
        timeToLive: TimeInterval = Self.defaultTimeToLive,
        now: @escaping @Sendable () -> Date = { Date() },
        refresh: @escaping @Sendable () async throws -> [HevyExerciseTemplate]
    ) {
        precondition(
            timeToLive.isFinite && timeToLive >= 0,
            "Exercise-template cache TTL must be finite and non-negative."
        )
        storage = TemplateCacheStorage(
            database: database,
            timeToLive: timeToLive,
            now: now,
            refresh: refresh
        )
    }

    public func templates(
        forIDs ids: [String]
    ) async throws -> [String: HevyExerciseTemplate] {
        try await storage.templates(forIDs: ids)
    }
}

private actor TemplateCacheStorage {
    private let database: FitnessXPDatabase
    private let timeToLive: TimeInterval
    private let now: @Sendable () -> Date
    private let refresh: @Sendable () async throws -> [HevyExerciseTemplate]
    private var refreshTask: Task<Void, any Error>?
    private var refreshGeneration: UInt64 = 0

    init(
        database: FitnessXPDatabase,
        timeToLive: TimeInterval,
        now: @escaping @Sendable () -> Date,
        refresh: @escaping @Sendable () async throws -> [HevyExerciseTemplate]
    ) {
        self.database = database
        self.timeToLive = timeToLive
        self.now = now
        self.refresh = refresh
    }

    func templates(forIDs requestedIDs: [String]) async throws -> [String: HevyExerciseTemplate] {
        let ids = Array(Set(requestedIDs))
        guard !ids.isEmpty else { return [:] }

        let observedGeneration = refreshGeneration
        let cached = try await readTemplates(ids: ids, from: database)
        let timestamp = now().timeIntervalSince1970
        let needsRefresh = ids.contains { id in
            guard let entry = cached[id] else { return true }
            return timestamp - entry.fetchedAt >= timeToLive
        }
        guard needsRefresh else {
            return cached.mapValues(\.template)
        }

        try await refreshOnce(observedGeneration: observedGeneration)
        return try await readTemplates(ids: ids, from: database).mapValues(\.template)
    }

    private func refreshOnce(observedGeneration: UInt64) async throws {
        if let refreshTask {
            try await refreshTask.value
            return
        }

        // The cache read above suspends at SQLite. If another caller completed
        // a refresh while this call was suspended, its snapshot is obsolete
        // and the post-refresh read below is all that is needed.
        guard refreshGeneration == observedGeneration else { return }

        let database = database
        let now = now
        let refresh = refresh
        let task = Task {
            let templates = try await refresh()
            try await writeTemplates(templates, fetchedAt: now(), to: database)
        }
        refreshTask = task

        do {
            try await task.value
            refreshGeneration &+= 1
            refreshTask = nil
        } catch {
            refreshTask = nil
            throw error
        }
    }
}

private struct CachedExerciseTemplate: Sendable {
    let template: HevyExerciseTemplate
    let fetchedAt: TimeInterval
}

private func readTemplates(
    ids: [String],
    from database: FitnessXPDatabase
) async throws -> [String: CachedExerciseTemplate] {
    try await database.writer.read { db in
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ", ")
        let rows = try Row.fetchAll(
            db,
            sql: """
                SELECT id, title, type, primary_muscle_group,
                       secondary_muscle_groups, is_custom, fetched_at
                FROM exercise_template
                WHERE id IN (\(placeholders))
                """,
            arguments: StatementArguments(ids)
        )

        return try rows.reduce(into: [:]) { result, row in
            let id: String = row["id"]
            let secondaryRaw: String? = row["secondary_muscle_groups"]
            let secondary: [String]
            if let secondaryRaw {
                do {
                    secondary = try JSONDecoder().decode(
                        [String].self,
                        from: Data(secondaryRaw.utf8)
                    )
                } catch {
                    throw ExerciseTemplateCacheError
                        .malformedSecondaryMuscleGroups(templateID: id)
                }
            } else {
                secondary = []
            }

            let primaryRaw: String? = row["primary_muscle_group"]
            let isCustom: Bool? = row["is_custom"]
            result[id] = CachedExerciseTemplate(
                template: HevyExerciseTemplate(
                    id: id,
                    title: row["title"],
                    type: row["type"],
                    primaryMuscleGroup: primaryRaw.map(HevyMuscleGroup.init(rawValue:)),
                    secondaryMuscleGroups: secondary.map(HevyMuscleGroup.init(rawValue:)),
                    isCustom: isCustom
                ),
                fetchedAt: row["fetched_at"]
            )
        }
    }
}

private func writeTemplates(
    _ templates: [HevyExerciseTemplate],
    fetchedAt: Date,
    to database: FitnessXPDatabase
) async throws {
    let fetchedAt = fetchedAt.timeIntervalSince1970
    try await database.writer.write { db in
        for template in templates {
            guard let id = template.id else { continue }
            let secondary = (template.secondaryMuscleGroups ?? []).map(\.rawValue)
            let secondaryData = try JSONEncoder().encode(secondary)
            let secondaryJSON = String(decoding: secondaryData, as: UTF8.self)

            try db.execute(
                sql: """
                    INSERT INTO exercise_template
                        (id, title, type, primary_muscle_group,
                         secondary_muscle_groups, is_custom, fetched_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET
                        title = excluded.title,
                        type = excluded.type,
                        primary_muscle_group = excluded.primary_muscle_group,
                        secondary_muscle_groups = excluded.secondary_muscle_groups,
                        is_custom = excluded.is_custom,
                        fetched_at = excluded.fetched_at
                    """,
                arguments: [
                    id,
                    template.title,
                    template.type,
                    template.primaryMuscleGroup?.rawValue,
                    secondaryJSON,
                    template.isCustom,
                    fetchedAt
                ]
            )
        }
    }
}
