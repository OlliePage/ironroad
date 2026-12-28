import IronroadCore
import IronroadServer
import Foundation
import GRDB
import HevyKit
import Logging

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
/// When a refresh fails, or is still going after `longestWait`, and every
/// requested template is already saved, the saved ones are returned, however
/// old: scoring a workout must not wait on Hevy being reachable. `fill` saves
/// Ironroad's own list first, so with no Hevy at all every standard one is there.
public struct SQLiteExerciseTemplateCache: ExerciseTemplateProviding {
    public static let defaultTimeToLive: TimeInterval = 24 * 60 * 60
    /// A silent Hevy holds a refresh for 31.6 seconds (three tries of ten) and
    /// the iPhone gives up at 15. Some requests ask twice, and at worst each
    /// ask meets a refresh of its own, so two of these must fit well inside 15.
    public static let longestWait: Duration = .seconds(5)
    /// How long Hevy is left alone once it has refused the key, which asking
    /// again does not mend. An exercise never saved is still asked for.
    public static let restAfterRefusal: TimeInterval = 60 * 60

    private let storage: TemplateCacheStorage

    public init(
        database: IronroadDatabase,
        timeToLive: TimeInterval = Self.defaultTimeToLive,
        now: @escaping @Sendable () -> Date = { Date() },
        logger: Logger = Logger(label: "ironroad.exercise-templates"),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        refresh: (@Sendable () async throws -> [HevyExerciseTemplate])?
    ) {
        precondition(
            timeToLive.isFinite && timeToLive >= 0,
            "Exercise-template cache TTL must be finite and non-negative."
        )
        storage = TemplateCacheStorage(
            database: database,
            timeToLive: timeToLive,
            now: now,
            logger: logger,
            sleep: sleep,
            refresh: refresh
        )
    }

    /// Puts Ironroad's own list (`ExerciseLibrary`) in the database, at every
    /// start. What Hevy has said is never overwritten: a row of ours has the date
    /// nought until Hevy sends that exercise, and is refreshed like any old one.
    public static func fill(_ database: IronroadDatabase, with library: [HevyExerciseTemplate] = ExerciseLibrary.templates) async throws {
        try await writeTemplates(library, fetchedAt: neverFromHevy, to: database)
    }

    public func templates(
        forIDs ids: [String]
    ) async throws -> [String: HevyExerciseTemplate] {
        try await storage.templates(forIDs: ids, needsEvery: true)
    }

    public func knownTemplates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate] {
        try await storage.templates(forIDs: ids, needsEvery: false)
    }
}

/// The date on a row that only Ironroad's own list has filled.
private let neverFromHevy = Date(timeIntervalSince1970: 0)

private actor TemplateCacheStorage {
    private struct Refresh {
        let work: Task<Void, any Error>
        /// Succeeds once Hevy has had `longestWait`. It starts with the
        /// refresh, not with each caller, so a caller that arrives late waits
        /// only for what is left of it.
        let patience: Task<Void, any Error>
    }

    private let database: IronroadDatabase
    private let timeToLive: TimeInterval
    private let now: @Sendable () -> Date
    private let logger: Logger
    private let sleep: @Sendable (Duration) async throws -> Void
    /// Nil where there is no Hevy.
    private let refresh: (@Sendable () async throws -> [HevyExerciseTemplate])?
    private var refusedAt: Date?
    private var refreshing: Refresh?
    private var refreshGeneration: UInt64 = 0

    init(
        database: IronroadDatabase,
        timeToLive: TimeInterval,
        now: @escaping @Sendable () -> Date,
        logger: Logger,
        sleep: @escaping @Sendable (Duration) async throws -> Void,
        refresh: (@Sendable () async throws -> [HevyExerciseTemplate])?
    ) {
        self.database = database
        self.timeToLive = timeToLive
        self.now = now
        self.logger = logger
        self.sleep = sleep
        self.refresh = refresh
    }

    func templates(forIDs requestedIDs: [String], needsEvery: Bool) async throws -> [String: HevyExerciseTemplate] {
        let ids = Array(Set(requestedIDs))
        guard !ids.isEmpty else { return [:] }

        let observedGeneration = refreshGeneration
        let cached = try await readTemplates(ids: ids, from: database)
        let timestamp = now().timeIntervalSince1970
        let needsRefresh = ids.contains { id in
            guard let entry = cached[id] else { return true }
            return timestamp - entry.fetchedAt >= timeToLive
        }
        // With no Hevy, what is not saved is simply not known.
        guard needsRefresh, refresh != nil else {
            return cached.mapValues(\.template)
        }

        let savedWillDo = !needsEvery || ids.allSatisfy { cached[$0] != nil }
        if savedWillDo, let refusedAt, abs(now().timeIntervalSince(refusedAt)) < SQLiteExerciseTemplateCache.restAfterRefusal {
            return cached.mapValues(\.template)
        }
        let problem: Logger.Message?
        do {
            let arrived = try await refreshOnce(observedGeneration: observedGeneration, canLeaveEarly: savedWillDo)
            problem = arrived ? nil : "Hevy is slow to send its exercise list; using the saved one"
        } catch let cancellation as CancellationError {
            throw cancellation
        } catch {
            // An ID never saved cannot be guessed: scoring without that
            // exercise would pay too little for good, so fail and retry.
            guard savedWillDo else { throw error }
            problem = "Hevy's exercise list could not be read; using the saved one"
        }
        guard let problem else {
            return try await readTemplates(ids: ids, from: database).mapValues(\.template)
        }
        // Counts and age only: the IDs say what a player trains. The rows
        // keep their old date, so the next call tries Hevy again.
        let oldest = cached.values.map(\.fetchedAt).filter { $0 > neverFromHevy.timeIntervalSince1970 }.min() ?? timestamp
        logger.warning(problem, metadata: [
            "count": "\(cached.count)",
            "oldestAgeHours": "\(Int((timestamp - oldest) / 3_600))",
        ])
        return cached.mapValues(\.template)
    }

    /// Joins the refresh under way, or starts one. True once a fresh list is
    /// saved; false if `canLeaveEarly` and Hevy has had long enough, in which
    /// case the refresh carries on without this caller.
    private func refreshOnce(observedGeneration: UInt64, canLeaveEarly: Bool) async throws -> Bool {
        let current: Refresh
        if let refreshing {
            current = refreshing
        } else {
            // The cache read above suspends at SQLite. If another caller
            // completed a refresh while this call was suspended, its snapshot
            // is obsolete and the post-refresh read is all that is needed.
            guard refreshGeneration == observedGeneration else { return true }
            current = startRefresh()
        }

        // Awaiting `work` directly cannot be cut short, by a cancelled caller
        // or by the end of the patience. A stream can, and leaves `work` alone.
        let (endings, ending) = AsyncStream<Result<Bool, any Error>>.makeStream()
        Task { ending.yield(await current.work.result.map { true }) }
        if canLeaveEarly {
            Task {
                // A patience that fails was called off: the refresh ended first.
                if case .success = await current.patience.result { ending.yield(.success(false)) }
            }
        }
        for await first in endings {
            try Task.checkCancellation()
            return try first.get()
        }
        throw CancellationError()
    }

    private func startRefresh() -> Refresh {
        let work = Task {
            // Cleared by its own ending, because by then nobody may be waiting.
            defer {
                refreshing?.patience.cancel()
                refreshing = nil
            }
            let templates: [HevyExerciseTemplate]
            do {
                templates = try await refresh?() ?? []
            } catch {
                if case HevyError.unauthorised = error { refusedAt = now() }
                throw error
            }
            try await writeTemplates(templates, fetchedAt: now(), to: database)
            refreshGeneration &+= 1
            refusedAt = nil
        }
        let patience = Task { [sleep] in try await sleep(SQLiteExerciseTemplateCache.longestWait) }
        let started = Refresh(work: work, patience: patience)
        refreshing = started
        return started
    }
}

private struct CachedExerciseTemplate: Sendable {
    let template: HevyExerciseTemplate
    let fetchedAt: TimeInterval
}

private func readTemplates(
    ids: [String],
    from database: IronroadDatabase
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
            result[row["id"]] = CachedExerciseTemplate(
                template: try decodeCachedExerciseTemplate(row),
                fetchedAt: row["fetched_at"]
            )
        }
    }
}

/// Synchronous form for a caller already inside a transaction (the lifting
/// reattribution reads the cache in the same write that rewrites shares).
func readCachedExerciseTemplates(ids: Set<String>, in db: Database) throws -> [String: HevyExerciseTemplate] {
    guard !ids.isEmpty else { return [:] }
    let sorted = ids.sorted()
    let placeholders = Array(repeating: "?", count: sorted.count).joined(separator: ", ")
    let rows = try Row.fetchAll(db, sql: """
        SELECT id, title, type, primary_muscle_group, secondary_muscle_groups, is_custom
        FROM exercise_template WHERE id IN (\(placeholders))
        """, arguments: StatementArguments(sorted))
    return try rows.reduce(into: [:]) { result, row in result[row["id"]] = try decodeCachedExerciseTemplate(row) }
}

func decodeCachedExerciseTemplate(_ row: Row) throws -> HevyExerciseTemplate {
    let id: String = row["id"]
    let secondaryRaw: String? = row["secondary_muscle_groups"]
    let secondary: [String]
    if let secondaryRaw {
        do {
            secondary = try JSONDecoder().decode([String].self, from: Data(secondaryRaw.utf8))
        } catch {
            throw ExerciseTemplateCacheError.malformedSecondaryMuscleGroups(templateID: id)
        }
    } else {
        secondary = []
    }
    let primaryRaw: String? = row["primary_muscle_group"]
    let isCustom: Bool? = row["is_custom"]
    return HevyExerciseTemplate(
        id: id,
        title: row["title"],
        type: row["type"],
        primaryMuscleGroup: primaryRaw.map(HevyMuscleGroup.init(rawValue:)),
        secondaryMuscleGroups: secondary.map(HevyMuscleGroup.init(rawValue:)),
        isCustom: isCustom
    )
}

/// Ironroad's own list, which has the date nought, only fills what Hevy has never sent.
private func writeTemplates(
    _ templates: [HevyExerciseTemplate],
    fetchedAt: Date,
    to database: IronroadDatabase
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
                    WHERE excluded.fetched_at > 0 OR exercise_template.fetched_at = 0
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
