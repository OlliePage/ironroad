import Foundation
import GRDB
import HevyKit
import IronroadCore
import IronroadServer

/// The XP Forecast's storage: saved plans and the routine library cache,
/// both keyed by user, plus one consistent read of the inputs a forecast
/// folds. It reads the projection stream, Atrophy pauses, the Kinetics
/// wallet, body mass and equipment through the same helpers the scorer and
/// replay use, and it writes only `xp_forecast_plan` and
/// `xp_forecast_library`.
public struct SQLiteXPForecastStore: XPForecastStore {
    private let database: IronroadDatabase
    private let bodyMassResolver: ProjectionBodyMassResolver

    /// `bodyMassResolver` is the projection's own dated resolver, so a
    /// replayed workout reads the same body mass it was scored with.
    public init(database: IronroadDatabase, bodyMassResolver: @escaping ProjectionBodyMassResolver) {
        self.database = database
        self.bodyMassResolver = bodyMassResolver
    }

    public func inputs(at date: Date, for user: UserID) async throws -> XPForecastInputs {
        let resolver = bodyMassResolver
        return try await database.writer.read { db in
            let (stream, _) = try readProjectionStream(from: db, for: user, bodyMassResolver: resolver)
            let units = try bankedKineticsUnits(in: db, for: user)
            var titles: [String: String] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT workout_id, title FROM workout_log WHERE user_id = ?",
                                        arguments: [user.rawValue]) {
                titles[row["workout_id"]] = row["title"]
            }
            var forged: [String: Int64] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT workout_id, forged FROM kinetics_forge WHERE user_id = ?",
                                        arguments: [user.rawValue]) {
                forged[row["workout_id"]] = row["forged"]
            }
            return XPForecastInputs(
                stream: stream,
                rawDecayPauses: try rawPauseIntervals(in: db, for: user),
                kineticsWallet: KineticsWallet(balance: units / Kinetics.unitsPerCoin,
                                               remainderUnits: units % Kinetics.unitsPerCoin),
                bodyMassKilograms: try resolver(db, date, user),
                equippedItemIDs: Array(try readEquipmentState(from: db, includePending: true, for: user).equippedItemIDs),
                titlesByEntryID: titles,
                kineticsForgedByEntryID: forged)
        }
    }

    public func plans(for user: UserID) async throws -> [XPForecastPlanRecord] {
        try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT body_json FROM xp_forecast_plan WHERE user_id = ? ORDER BY planned_at, plan_id
                """, arguments: [user.rawValue]).map { row in
                try APIJSONCoding.decode(XPForecastPlanRecord.self, from: Data((row["body_json"] as String).utf8))
            }
        }
    }

    public func insertPlan(_ plan: XPForecastPlanRecord, for user: UserID) async throws {
        let body = String(decoding: try APIJSONCoding.encode(plan), as: UTF8.self)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_forecast_plan (user_id, plan_id, routine_id, planned_at, body_json)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, plan.id, plan.routineID, plan.plannedAt.timeIntervalSince1970, body])
        }
    }

    public func replacePlan(_ plan: XPForecastPlanRecord, for user: UserID) async throws -> Bool {
        let body = String(decoding: try APIJSONCoding.encode(plan), as: UTF8.self)
        return try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE xp_forecast_plan SET routine_id = ?, planned_at = ?, body_json = ?
                WHERE user_id = ? AND plan_id = ?
                """, arguments: [plan.routineID, plan.plannedAt.timeIntervalSince1970, body, user.rawValue, plan.id])
            return db.changesCount > 0
        }
    }

    public func deletePlan(id: String, for user: UserID) async throws -> Bool {
        try await database.writer.write { db in
            try db.execute(sql: "DELETE FROM xp_forecast_plan WHERE user_id = ? AND plan_id = ?",
                           arguments: [user.rawValue, id])
            return db.changesCount > 0
        }
    }

    public func cachedLibrary(for user: UserID) async throws -> XPForecastCachedLibrary? {
        try await database.writer.read { db in
            guard let body = try String.fetchOne(db, sql: "SELECT body_json FROM xp_forecast_library WHERE user_id = ?",
                                                 arguments: [user.rawValue]) else { return nil }
            return try APIJSONCoding.decode(XPForecastCachedLibrary.self, from: Data(body.utf8))
        }
    }

    public func storeLibrary(_ library: XPForecastCachedLibrary, for user: UserID) async throws {
        let body = String(decoding: try APIJSONCoding.encode(library), as: UTF8.self)
        try await database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO xp_forecast_library (user_id, connection, fetched_at, body_json) VALUES (?, ?, ?, ?)
                ON CONFLICT (user_id) DO UPDATE SET connection = excluded.connection,
                    fetched_at = excluded.fetched_at, body_json = excluded.body_json
                """, arguments: [user.rawValue, library.connection, library.fetchedAt.timeIntervalSince1970, body])
        }
    }
}
