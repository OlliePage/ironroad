import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

/// `in-train-routines`: routines made or changed in Ironroad, each one whole
/// document. A ready-made routine has a row only once it is deleted, so that it
/// stays away. Hevy's are in `SQLiteRoutineLibrary.swift`.
public struct SQLiteOwnRoutineStore: OwnRoutineStore {
    let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func live(for user: UserID) async throws -> [RoutineDocument] {
        try await database.writer.read { db in
            try Self.live(in: db, for: user)
        }
    }

    static func live(in db: Database, for user: UserID) throws -> [RoutineDocument] {
        try String.fetchAll(db, sql: """
            SELECT body_json FROM train_routine WHERE user_id = ? AND deleted_at IS NULL ORDER BY created_at DESC, routine_id
            """, arguments: [user.rawValue]).map(document)
    }

    public func save(_ routine: RoutineDocument, baseRevision: Int, at date: Date, for user: UserID) async throws -> OwnRoutineSaving {
        try await database.writer.write { db in
            func written(revision: Int) throws -> (document: RoutineDocument, json: String) {
                var document = routine
                document.revision = revision
                return (document, try Self.json(document))
            }
            /// Another routine of the player's that already stands in place of the same one of Hevy's.
            func rival() throws -> RoutineDocument? { try Self.rival(of: routine.id, source: routine.sourceRoutineID, in: db, for: user) }

            // Deleted on another device meanwhile: a change of it sent late does
            // not bring it back.
            if let source = routine.sourceRoutineID, try Self.keptRow(source, in: db, for: user)?.deletedAt != nil { return .gone }
            guard let row = try Self.row(routine.id, in: db, for: user) else {
                guard baseRevision == 0 else { return .gone }
                if let rival = try rival() { return .changed(rival) }
                // Only those made here count: Hevy's are as many as they are.
                let count = try Int.fetchOne(db, sql: """
                    SELECT COUNT(*) FROM train_routine WHERE user_id = ? AND deleted_at IS NULL AND source_routine_id IS NULL
                    """, arguments: [user.rawValue]) ?? 0
                guard routine.sourceRoutineID != nil || count < RoutineDocument.maximumLive else { return .tooMany }
                let new = try written(revision: 1)
                try db.execute(sql: """
                    INSERT INTO train_routine (user_id, routine_id, source_routine_id, revision, body_json, created_at, updated_at)
                    VALUES (?, ?, ?, 1, ?, ?, ?)
                    """, arguments: [user.rawValue, routine.id, routine.sourceRoutineID, new.json, date.timeIntervalSince1970,
                                     date.timeIntervalSince1970])
                return .saved(new.document)
            }
            guard row["deleted_at"] as Double? == nil else { return .gone }
            let kept: Int = row["revision"], json: String = row["body_json"]
            // The answer to the same save was lost, and it was sent again.
            let repeated = try written(revision: kept)
            if repeated.json == json { return .saved(repeated.document) }
            guard kept == baseRevision else { return .changed(try Self.document(json)) }
            if let rival = try rival() { return .changed(rival) }
            let new = try written(revision: kept + 1)
            try db.execute(sql: """
                UPDATE train_routine SET source_routine_id = ?, revision = ?, body_json = ?, updated_at = ?
                WHERE user_id = ? AND routine_id = ?
                """, arguments: [routine.sourceRoutineID, kept + 1, new.json, date.timeIntervalSince1970, user.rawValue, routine.id])
            return .saved(new.document)
        }
    }

    public func delete(id: String, andHevys: Bool, at date: Date, for user: UserID) async throws -> Bool {
        try await database.writer.write { db in
            if let row = try Self.row(id, in: db, for: user) {
                guard row["deleted_at"] as Double? == nil else { return true }
                try db.execute(sql: "UPDATE train_routine SET deleted_at = ? WHERE user_id = ? AND routine_id = ?",
                               arguments: [date.timeIntervalSince1970, user.rawValue, id])
                if andHevys, let source = try Self.document(row["body_json"]).sourceRoutineID { try Self.deleteKept(source, at: date, in: db, for: user) }
                return true
            }
            if let kept = try Self.keptRow(id, in: db, for: user) {
                guard kept.deletedAt == nil else { return true }
                try Self.deleteKept(id, at: date, in: db, for: user)
                try db.execute(sql: "UPDATE train_routine SET deleted_at = ? WHERE user_id = ? AND source_routine_id = ? AND deleted_at IS NULL",
                               arguments: [date.timeIntervalSince1970, user.rawValue, id])
                return true
            }
            guard let starter = StarterRoutines.routine(id: id) else { return false }
            let at = date.timeIntervalSince1970
            // Made the player's own on another device meanwhile, it is that one which goes.
            try db.execute(sql: "UPDATE train_routine SET deleted_at = ? WHERE user_id = ? AND source_routine_id = ? AND deleted_at IS NULL",
                           arguments: [at, user.rawValue, id])
            if db.changesCount > 0 { return true }
            try db.execute(sql: """
                INSERT INTO train_routine (user_id, routine_id, revision, body_json, created_at, updated_at, deleted_at)
                VALUES (?, ?, 0, ?, ?, ?, ?)
                """, arguments: [user.rawValue, id, try Self.json(starter.document(at: date)), at, at, at])
            return true
        }
    }

    public func restore(id: String, for user: UserID) async throws -> OwnRoutineSaving? {
        try await database.writer.write { db in
            guard let row = try Self.row(id, in: db, for: user) else { return try Self.restoreKept(id, in: db, for: user) }
            let document = try Self.document(row["body_json"])
            if StarterRoutines.isStarter(id) {
                try db.execute(sql: "DELETE FROM train_routine WHERE user_id = ? AND routine_id = ?", arguments: [user.rawValue, id])
                return .saved(document)
            }
            if row["deleted_at"] as Double? == nil { return .saved(document) }
            if let rival = try Self.rival(of: id, source: document.sourceRoutineID, in: db, for: user) { return .changed(rival) }
            try db.execute(sql: "UPDATE train_routine SET deleted_at = NULL WHERE user_id = ? AND routine_id = ?",
                           arguments: [user.rawValue, id])
            if let source = document.sourceRoutineID { try Self.undeleteKept(source, in: db, for: user) }
            return .saved(document)
        }
    }

    public func starters(for user: UserID) async throws -> StartersLeft {
        try await database.writer.read { db in
            let rows = try Row.fetchAll(db, sql: "SELECT routine_id, source_routine_id FROM train_routine WHERE user_id = ?", arguments: [user.rawValue])
            // One made the player's own does not come back when that is deleted.
            let own = Set(rows.compactMap { $0["source_routine_id"] as String? }.filter(StarterRoutines.isStarter))
            let gone = own.union(rows.map { $0["routine_id"] as String })
            return StartersLeft(routines: StarterRoutines.all.filter { !gone.contains($0.id) }, stay: !own.isEmpty)
        }
    }

    static func row(_ id: String, in db: Database, for user: UserID) throws -> Row? {
        try Row.fetchOne(db, sql: "SELECT revision, body_json, deleted_at FROM train_routine WHERE user_id = ? AND routine_id = ?",
                         arguments: [user.rawValue, id])
    }

    private static func rival(of id: String, source: String?, in db: Database, for user: UserID) throws -> RoutineDocument? {
        guard let source else { return nil }
        return try String.fetchOne(db, sql: """
            SELECT body_json FROM train_routine
            WHERE user_id = ? AND source_routine_id = ? AND routine_id <> ? AND deleted_at IS NULL
            """, arguments: [user.rawValue, source, id]).map(document)
    }

    private static func json(_ document: RoutineDocument) throws -> String {
        String(decoding: try APIJSONCoding.encode(document), as: UTF8.self)
    }

    static func document(_ json: String) throws -> RoutineDocument {
        try APIJSONCoding.decode(RoutineDocument.self, from: Data(json.utf8))
    }
}

func migrateOwnRoutines(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE train_routine (
            user_id TEXT NOT NULL REFERENCES account(user_id),
            routine_id TEXT NOT NULL,
            source_routine_id TEXT,
            revision INTEGER NOT NULL,
            body_json TEXT NOT NULL,
            created_at DOUBLE NOT NULL,
            updated_at DOUBLE NOT NULL,
            deleted_at DOUBLE,
            PRIMARY KEY (user_id, routine_id)
        );
        CREATE UNIQUE INDEX idx_train_routine_source ON train_routine (user_id, source_routine_id)
            WHERE deleted_at IS NULL AND source_routine_id IS NOT NULL;
        """)
}
