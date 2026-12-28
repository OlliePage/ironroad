import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

/// `in-routine-library`: Hevy's routines as Ironroad keeps them, under Hevy's
/// own IDs. What a reading of Hevy does to them is `KeptRoutineLibrary.taking`;
/// this only keeps the answer. The player's own version of one is a row of
/// `train_routine`, and the two are deleted and brought back together.
extension SQLiteOwnRoutineStore {
    public func library(for user: UserID) async throws -> KeptRoutineLibrary {
        try await database.writer.read { try Self.library(in: $0, for: user) }
    }

    public func take(_ hevy: HevyRoutineLibrary, for user: UserID) async throws -> RoutineUpdate {
        try await database.writer.write { db in
            let (library, update) = try Self.library(in: db, for: user).taking(hevy, own: Self.live(in: db, for: user))
            try db.execute(sql: """
                INSERT INTO train_library (user_id, taken_at) VALUES (?, ?) ON CONFLICT (user_id) DO UPDATE SET taken_at = excluded.taken_at
                """, arguments: [user.rawValue, hevy.fetchedAt.timeIntervalSince1970])
            for row in library.routines { try Self.keep(row, in: db, for: user) }
            for folder in library.folders { try Self.keep(folder, in: db, for: user) }
            return update
        }
    }

    public func move(id: String, to place: RoutineMoveRequest.Place, for user: UserID) async throws -> RoutineMoving {
        try await database.writer.write { db in
            var library = try Self.library(in: db, for: user)
            let own = try Self.live(in: db, for: user)
            guard let name = library.standing(own: own)[id] else { return .noRoutine }
            let folder: KeptRoutineLibrary.Folder?
            switch place {
            case .none: folder = nil
            case .folder(let id):
                guard let found = library.folders.first(where: { $0.id == id }) else { return .noFolder }
                folder = found
            case .new(let typed):
                let title = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                guard RoutineDocument.titleLength.contains(title.count), !title.utf8.contains(0) else { return .badTitle }
                if let found = library.folders.first(where: { $0.title.caseInsensitiveCompare(title) == .orderedSame }) {
                    folder = found
                } else {
                    let new = KeptRoutineLibrary.Folder(id: min(0, library.folders.map(\.id).min() ?? 0) - 1, title: title,
                                                        position: (library.folders.map(\.position).max() ?? -1) + 1)
                    library.folders.append(new)
                    try Self.keep(new, in: db, for: user)
                    folder = new
                }
            }
            let key = own.first { $0.id == name }?.sourceRoutineID ?? name
            library.places[key] = .some(folder?.id)
            try db.execute(sql: """
                INSERT INTO train_library_place (user_id, routine_id, folder_id) VALUES (?, ?, ?)
                ON CONFLICT (user_id, routine_id) DO UPDATE SET folder_id = excluded.folder_id
                """, arguments: [user.rawValue, key, folder?.id])
            guard let folder else { return .moved(nil) }
            let listed = library.library(own: own.map(OwnRoutineAdapter.routine), documents: own)
            return .moved(RoutineFolder(folderID: folder.id, title: folder.title,
                                        count: listed.folders.first { $0.id == folder.id }?.routines.count ?? 0))
        }
    }

    public func answer(id: String, takesHevys: Bool, revision: String, at date: Date, for user: UserID) async throws -> Bool {
        try await database.writer.write { db in
            let library = try Self.library(in: db, for: user), own = try Self.live(in: db, for: user)
            let mine = own.first { $0.id == id || $0.sourceRoutineID == id }
            let source = mine?.sourceRoutineID ?? library.versions.first { $0.value.contains(id) }?.key ?? id
            guard var row = library.routines.first(where: { $0.id == source }), row.deletedAt == nil else { return false }
            guard let sent = row.sent else {
                // The answer to the same one was lost, and it was sent again.
                return (row.taken.revision ?? "") == revision && takesHevys == (mine == nil)
            }
            guard (sent.revision ?? "") == revision else { return false }
            row.take(sent)
            try Self.keep(row, in: db, for: user)
            if takesHevys {
                try db.execute(sql: "UPDATE train_routine SET deleted_at = ? WHERE user_id = ? AND source_routine_id = ? AND deleted_at IS NULL",
                               arguments: [date.timeIntervalSince1970, user.rawValue, source])
            }
            return true
        }
    }

    // MARK: One row

    private static func library(in db: Database, for user: UserID) throws -> KeptRoutineLibrary {
        let own = try Row.fetchAll(db, sql: """
            SELECT source_routine_id, routine_id FROM train_routine WHERE user_id = ? AND source_routine_id IS NOT NULL ORDER BY created_at, routine_id
            """, arguments: [user.rawValue])
        let places = try Row.fetchAll(db, sql: "SELECT routine_id, folder_id FROM train_library_place WHERE user_id = ?", arguments: [user.rawValue])
        return KeptRoutineLibrary(
            takenAt: try Double.fetchOne(db, sql: "SELECT taken_at FROM train_library WHERE user_id = ?", arguments: [user.rawValue])
                .map(Date.init(timeIntervalSince1970:)),
            routines: try Row.fetchAll(db, sql: "SELECT * FROM train_library_routine WHERE user_id = ? ORDER BY position, source_routine_id",
                                       arguments: [user.rawValue]).map(keptRoutine),
            folders: try Row.fetchAll(db, sql: "SELECT folder_id, title, position FROM train_library_folder WHERE user_id = ? ORDER BY position, folder_id",
                                      arguments: [user.rawValue]).map { .init(id: $0["folder_id"], title: $0["title"], position: $0["position"]) },
            places: Dictionary(uniqueKeysWithValues: places.map { ($0["routine_id"], $0["folder_id"] as Int?) }),
            versions: Dictionary(grouping: own, by: { $0["source_routine_id"] as String }).mapValues { $0.map { $0["routine_id"] } })
    }

    private static func keptRoutine(_ row: Row) throws -> KeptRoutineLibrary.Routine {
        func routine(_ json: String) throws -> HevyRoutine { try APIJSONCoding.decode(HevyRoutine.self, from: Data(json.utf8)) }
        return .init(id: row["source_routine_id"], taken: try routine(row["taken_json"]), sent: try (row["sent_json"] as String?).map(routine),
                     folderID: row["folder_id"], position: row["position"], deletedAt: (row["deleted_at"] as Double?).map(Date.init(timeIntervalSince1970:)),
                     pastTitles: try APIJSONCoding.decode([String].self, from: Data((row["past_titles_json"] as String).utf8)))
    }

    static func keptRow(_ id: String, in db: Database, for user: UserID) throws -> KeptRoutineLibrary.Routine? {
        try Row.fetchOne(db, sql: "SELECT * FROM train_library_routine WHERE user_id = ? AND source_routine_id = ?", arguments: [user.rawValue, id])
            .map(keptRoutine)
    }

    private static func keep(_ row: KeptRoutineLibrary.Routine, in db: Database, for user: UserID) throws {
        func json(_ routine: some Encodable) throws -> String { String(decoding: try APIJSONCoding.encode(routine), as: UTF8.self) }
        try db.execute(sql: """
            INSERT INTO train_library_routine (user_id, source_routine_id, taken_json, sent_json, folder_id, position, deleted_at,
                past_titles_json)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (user_id, source_routine_id) DO UPDATE SET taken_json = excluded.taken_json, sent_json = excluded.sent_json,
                folder_id = excluded.folder_id, position = excluded.position, deleted_at = excluded.deleted_at,
                past_titles_json = excluded.past_titles_json
            """, arguments: [user.rawValue, row.id, try json(row.taken), try row.sent.map(json), row.folderID, row.position,
                             row.deletedAt?.timeIntervalSince1970, try json(row.pastTitles)])
    }

    private static func keep(_ folder: KeptRoutineLibrary.Folder, in db: Database, for user: UserID) throws {
        try db.execute(sql: """
            INSERT INTO train_library_folder (user_id, folder_id, title, position) VALUES (?, ?, ?, ?)
            ON CONFLICT (user_id, folder_id) DO UPDATE SET title = excluded.title, position = excluded.position
            """, arguments: [user.rawValue, folder.id, folder.title, folder.position])
    }

    static func deleteKept(_ id: String, at date: Date, in db: Database, for user: UserID) throws {
        try db.execute(sql: "UPDATE train_library_routine SET deleted_at = ? WHERE user_id = ? AND source_routine_id = ? AND deleted_at IS NULL",
                       arguments: [date.timeIntervalSince1970, user.rawValue, id])
    }

    static func undeleteKept(_ id: String, in db: Database, for user: UserID) throws {
        try db.execute(sql: "UPDATE train_library_routine SET deleted_at = NULL WHERE user_id = ? AND source_routine_id = ?",
                       arguments: [user.rawValue, id])
    }

    /// Brings back one of Hevy's, with the version of the player's that was
    /// deleted at the same moment.
    static func restoreKept(_ id: String, in db: Database, for user: UserID) throws -> OwnRoutineSaving? {
        guard let kept = try keptRow(id, in: db, for: user) else { return nil }
        let deletedAt = kept.deletedAt?.timeIntervalSince1970
        try undeleteKept(id, in: db, for: user)
        try db.execute(sql: "UPDATE train_routine SET deleted_at = NULL WHERE user_id = ? AND source_routine_id = ? AND deleted_at = ?",
                       arguments: [user.rawValue, id, deletedAt])
        return .saved(try live(in: db, for: user).first { $0.sourceRoutineID == id }
            ?? OwnRoutineAdapter.document(kept.taken, at: kept.deletedAt ?? .distantPast))
    }
}

func migrateRoutineLibrary(in db: Database) throws {
    try db.execute(sql: """
        CREATE TABLE train_library (
            user_id TEXT PRIMARY KEY NOT NULL REFERENCES account(user_id),
            taken_at DOUBLE NOT NULL
        );
        CREATE TABLE train_library_routine (
            user_id TEXT NOT NULL REFERENCES account(user_id),
            source_routine_id TEXT NOT NULL,
            taken_json TEXT NOT NULL,
            sent_json TEXT,
            folder_id INTEGER,
            position INTEGER NOT NULL,
            deleted_at DOUBLE,
            past_titles_json TEXT NOT NULL,
            PRIMARY KEY (user_id, source_routine_id)
        );
        CREATE TABLE train_library_folder (
            user_id TEXT NOT NULL REFERENCES account(user_id),
            folder_id INTEGER NOT NULL,
            title TEXT NOT NULL,
            position INTEGER NOT NULL,
            PRIMARY KEY (user_id, folder_id)
        );
        CREATE TABLE train_library_place (
            user_id TEXT NOT NULL REFERENCES account(user_id),
            routine_id TEXT NOT NULL,
            folder_id INTEGER,
            PRIMARY KEY (user_id, routine_id)
        );
        """)
}
