import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

/// `in-train-own-exercise`: exercises a player made. They are never in
/// `exercise_template`, which everybody shares and which is filled again from
/// Hevy. A removed one keeps its row, so that what names it still works.
public struct SQLiteOwnExerciseStore: OwnExerciseStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) { self.database = database }

    public func listed(for user: UserID) async throws -> [KeptOwnExercise] {
        try await database.writer.read { db in try Self.kept(in: db, for: user) }
    }

    public func templates(ids: [String], for user: UserID) async throws -> [String: HevyExerciseTemplate] {
        guard !ids.isEmpty else { return [:] }
        return try await database.writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT * FROM own_exercise WHERE user_id = ? AND own_id IN (\(ids.map { _ in "?" }.joined(separator: ", ")))
                """, arguments: StatementArguments([user.rawValue] + ids))
            return Dictionary(rows.compactMap(Self.exercise).map { ($0.id, $0.template) }, uniquingKeysWith: { first, _ in first })
        }
    }

    public func save(_ exercise: OwnExercise, at date: Date, for user: UserID) async throws -> OwnExerciseSaving {
        try await database.writer.write { db in
            let row = try Row.fetchOne(db, sql: "SELECT counted, removed_at FROM own_exercise WHERE user_id = ? AND own_id = ?",
                                       arguments: [user.rawValue, exercise.id])
            if let row, row["counted"] as String != exercise.counted.rawValue { return .countedIsFixed }
            // One that is there already takes no more room.
            if row.map({ ($0["removed_at"] as Double?) != nil }) ?? true {
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM own_exercise WHERE user_id = ? AND removed_at IS NULL",
                                             arguments: [user.rawValue]) ?? 0
                guard count < OwnExercise.maximumKept else { return .tooMany }
            }
            let others = String(decoding: try JSONEncoder().encode(exercise.others.map(\.rawValue)), as: UTF8.self)
            // The last save wins between two devices: a corrected name is not
            // worth asking about.
            try db.execute(sql: """
                INSERT INTO own_exercise (user_id, own_id, name, main_skill, other_skills_json, counted, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (user_id, own_id) DO UPDATE SET name = excluded.name, main_skill = excluded.main_skill,
                    other_skills_json = excluded.other_skills_json, updated_at = excluded.updated_at, removed_at = NULL
                """, arguments: [user.rawValue, exercise.id, exercise.name, exercise.main.rawValue, others, exercise.counted.rawValue,
                                 date.timeIntervalSince1970, date.timeIntervalSince1970])
            return .saved(exercise)
        }
    }

    public func remove(id: String, at date: Date, for user: UserID) async throws -> Bool {
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE own_exercise SET removed_at = COALESCE(removed_at, ?) WHERE user_id = ? AND own_id = ?",
                           arguments: [date.timeIntervalSince1970, user.rawValue, id])
            return db.changesCount > 0
        }
    }

    /// Those not removed, newest made first, or every one there has been.
    static func kept(withRemoved: Bool = false, in db: Database, for user: UserID) throws -> [KeptOwnExercise] {
        try Row.fetchAll(db, sql: """
            SELECT * FROM own_exercise WHERE user_id = ? \(withRemoved ? "" : "AND removed_at IS NULL") ORDER BY created_at DESC, own_id
            """, arguments: [user.rawValue]).compactMap { row in
            exercise(row).map { KeptOwnExercise(exercise: $0, madeAt: Date(timeIntervalSince1970: row["created_at"])) }
        }
    }

    /// Nil for a muscle or a way of counting only a newer server knows, which
    /// is then as good as not there.
    private static func exercise(_ row: Row) -> OwnExercise? {
        let others = try? JSONDecoder().decode([Skill].self, from: Data((row["other_skills_json"] as String).utf8))
        guard let main = Skill(rawValue: row["main_skill"]), let others, let counted = OwnExercise.Counted(rawValue: row["counted"]) else { return nil }
        return OwnExercise(id: row["own_id"], name: row["name"], main: main, others: others, counted: counted)
    }
}

func migrateOwnExercises(in db: Database) throws {
    // Not `exercise_id`: a column of that name points into Hevy's list
    // (`AccountTableManifest.exerciseReferences`).
    try db.execute(sql: """
        CREATE TABLE own_exercise (
            user_id TEXT NOT NULL REFERENCES account(user_id),
            own_id TEXT NOT NULL,
            name TEXT NOT NULL,
            main_skill TEXT NOT NULL,
            other_skills_json TEXT NOT NULL,
            counted TEXT NOT NULL,
            created_at DOUBLE NOT NULL,
            updated_at DOUBLE NOT NULL,
            removed_at DOUBLE,
            PRIMARY KEY (user_id, own_id)
        );
        """)
}
