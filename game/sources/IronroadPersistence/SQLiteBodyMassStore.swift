import Foundation
import GRDB
import IronroadCore
import IronroadServer

public enum SQLiteBodyMassError: Error, Equatable {
    case invalidStoredReading
}

/// A player's weight on a date is the average of their readings up to then. For
/// a date before their first there is `configured`, the owner's own figure, and
/// for anyone else that first reading. A player who has given none has no weight,
/// and a workout of theirs waits until they do. One who deleted every weigh-in
/// has `BodyMass.neutralKilograms`, which says nothing of them.
///
/// Both interfaces resolve through readBodyMassState in the caller's actual
/// snapshot. The synchronous resolver is safe inside a replay writer.
public struct SQLiteBodyMassProvider: BodyMassProviding {
    private let database: IronroadDatabase
    private let configured: ProjectionBodyMassResolver

    public init(database: IronroadDatabase,
                configured: @escaping ProjectionBodyMassResolver = { _, _, _ in nil }) {
        self.database = database
        self.configured = configured
    }

    public var resolver: ProjectionBodyMassResolver {
        let fallback = configured
        return { db, date, user in
            try readBodyMassState(at: date, in: db, for: user, configured: fallback)?.averageKilograms
        }
    }

    var readingResolver: @Sendable (Database, Date, UserID) throws -> BodyMassReading? {
        let fallback = configured
        return { db, date, user in
            try readBodyMassState(at: date, in: db, for: user, configured: fallback).map {
                BodyMassReading(kilograms: $0.averageKilograms, measuredAt: $0.latest?.measuredAt, source: $0.source)
            }
        }
    }

    public func bodyMass(on date: Date, for user: UserID) async throws -> BodyMassReading? {
        let read = readingResolver
        return try await database.writer.read { db in try read(db, date, user) }
    }

    func state(at date: Date, in db: Database, for user: UserID) throws -> BodyMassStatePayload? {
        try readBodyMassState(at: date, in: db, for: user, configured: configured)
    }

    /// The first instant that a reading just stored can change: when it was
    /// taken, or the start of everything if it is now the first and so also
    /// stands for all that came before it.
    func firstChange(by request: BodyMassReadingRequest, in db: Database, for user: UserID) throws -> Date {
        try firstChange(byReadingAt: request.measuredAt, in: db, for: user)
    }

    /// The same for one about to be deleted, asked while it is still here.
    func firstChange(byReadingAt measuredAt: Date, in db: Database, for user: UserID) throws -> Date {
        guard try configured(db, measuredAt, user) == nil,
              try Double.fetchOne(db, sql: "SELECT MIN(measured_at) FROM body_mass_reading WHERE user_id = ?",
                                  arguments: [user.rawValue]) == measuredAt.timeIntervalSince1970,
              let earliest = try Double.fetchOne(db, sql: """
                SELECT MIN(at) FROM (SELECT MIN(ended_at) AS at FROM workout_log WHERE user_id = ?
                    UNION ALL SELECT MIN(occurred_at) FROM derived_award WHERE user_id = ?)
                """, arguments: [user.rawValue, user.rawValue]) else { return measuredAt }
        return min(measuredAt, Date(timeIntervalSince1970: earliest))
    }
}

enum BodyMassMutationCheckpoint: Sendable {
    case inserted
    case replayed
}

public struct SQLiteBodyMassStore: BodyMassStore {
    private let database: IronroadDatabase
    private let provider: SQLiteBodyMassProvider
    private let deliveryCreationEnabled: Bool
    private let checkpoint: @Sendable (BodyMassMutationCheckpoint, Database) throws -> Void

    public init(database: IronroadDatabase, provider: SQLiteBodyMassProvider,
                deliveryCreationEnabled: Bool = false) {
        self.init(database: database, provider: provider,
            deliveryCreationEnabled: deliveryCreationEnabled, checkpoint: { _, _ in })
    }

    init(database: IronroadDatabase, provider: SQLiteBodyMassProvider,
         deliveryCreationEnabled: Bool = false,
         checkpoint: @escaping @Sendable (BodyMassMutationCheckpoint, Database) throws -> Void) {
        self.database = database
        self.provider = provider
        self.deliveryCreationEnabled = deliveryCreationEnabled
        self.checkpoint = checkpoint
    }

    public func state(at date: Date, for user: UserID) async throws -> BodyMassStatePayload {
        try await database.writer.read { db in
            guard let state = try provider.state(at: date, in: db, for: user) else { throw BodyMassNeverGiven() }
            return state
        }
    }

    public func record(_ request: BodyMassReadingRequest, receivedAt: Date, for user: UserID) async throws -> BodyMassRecordResult {
        try BodyMassReadings.validate(request, now: receivedAt)
        return try await database.writer.write { db in
            try Task.checkCancellation()
            // Repeat at the writer boundary so no direct store caller can
            // bypass the finite timestamp/range/identity contract.
            try BodyMassReadings.validate(request, now: receivedAt)
            if let existing = try Row.fetchOne(db, sql: """
                SELECT kilograms, measured_at, source, projection_run_id
                FROM body_mass_reading WHERE user_id = ? AND reading_id = ?
                """, arguments: [user.rawValue, request.readingID]) {
                let measuredAt = existing["measured_at"] as Double, asked = request.measuredAt.timeIntervalSince1970
                let sameFigures = (existing["kilograms"] as Double) == request.kilograms && measuredAt == asked
                // One Health entry read by two devices: the first figure stands.
                let sameHealthEntry = request.source == .healthKit && abs(measuredAt - asked) <= sameOutingSeconds
                guard (existing["source"] as String) == request.source.rawValue,
                      sameFigures || sameHealthEntry else { return .conflict }
                guard let runID: Int64 = existing["projection_run_id"],
                      try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM projection_run WHERE user_id = ? AND id = ?)",
                                        arguments: [user.rawValue, runID]) == true else { throw SQLiteBodyMassError.invalidStoredReading }
                let result = try receipt(for: request, runID: runID, duplicate: true, replayed: false,
                                         at: receivedAt, in: db, user: user)
                try Task.checkCancellation()
                return .duplicate(result)
            }
            // One the player deleted here. By its id alone: a weigh-in corrected
            // in Health is a new entry, often for the same minute.
            if request.source == .healthKit, try isLeftOut(request.readingID, kind: .weight, in: db, for: user) {
                let run = try recordProjectionRun(reason: .weighIn, now: receivedAt, workoutsReplayed: 0, levelsChanged: [:],
                                                  in: db, for: user)
                return .duplicate(try receipt(for: request, runID: run.runID, duplicate: true, replayed: false,
                                              at: receivedAt, in: db, user: user))
            }
            if let runID = try sameWeighIn(as: request, in: db, for: user) {
                let result = try receipt(for: request, runID: runID, duplicate: true, replayed: false,
                                         at: receivedAt, in: db, user: user)
                try Task.checkCancellation()
                return .duplicate(result)
            }
            let before = try readTotals(in: db, for: user)
            try db.execute(sql: """
                INSERT INTO body_mass_reading (user_id, reading_id, kilograms, measured_at, source, received_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """, arguments: [user.rawValue, request.readingID, request.kilograms,
                                  request.measuredAt.timeIntervalSince1970, request.source.rawValue,
                                  receivedAt.timeIntervalSince1970])
            try checkpoint(.inserted, db)
            let replay = try performReplay(anchor: provider.firstChange(by: request, in: db, for: user), reason: .weighIn, now: receivedAt,
                in: db, for: user, bodyMassResolver: provider.resolver, beforeTotals: before,
                causeKey: "body-mass:\(request.source.rawValue):\(request.readingID)",
                deliveryCreationEnabled: deliveryCreationEnabled)
            try checkpoint(.replayed, db)
            try db.execute(sql: "UPDATE body_mass_reading SET projection_run_id = ? WHERE user_id = ? AND reading_id = ?",
                           arguments: [replay.runID, user.rawValue, request.readingID])
            let result = try receipt(for: request, runID: replay.runID, duplicate: false,
                replayed: replay.workoutsReplayed > 0, at: receivedAt, in: db, user: user)
            try Task.checkCancellation()
            return .recorded(result)
        }
    }

    /// The original replay of a Health weigh-in that another device has already
    /// sent under an ID of its own. The weight must match too: one corrected in
    /// Health is a new entry, often for the same minute, and still counts.
    private func sameWeighIn(as request: BodyMassReadingRequest, in db: Database, for user: UserID) throws -> Int64? {
        guard request.source == .healthKit else { return nil }
        let measuredAt = request.measuredAt.timeIntervalSince1970
        return try Int64.fetchOne(db, sql: """
            SELECT projection_run_id FROM body_mass_reading
            WHERE user_id = ? AND source = 'healthkit' AND projection_run_id IS NOT NULL
              AND measured_at BETWEEN ? AND ? AND ABS(kilograms - ?) <= 0.05
            ORDER BY received_at, id LIMIT 1
            """, arguments: [user.rawValue, measuredAt - sameOutingSeconds, measuredAt + sameOutingSeconds,
                             request.kilograms])
    }

    private func receipt(for request: BodyMassReadingRequest, runID: Int64, duplicate: Bool, replayed: Bool,
                         at date: Date, in db: Database, user: UserID) throws -> BodyMassReceiptPayload {
        guard let state = try provider.state(at: date, in: db, for: user) else { throw BodyMassNeverGiven() }
        return BodyMassReceiptPayload(readingID: request.readingID, kilograms: request.kilograms,
            measuredAt: request.measuredAt, source: request.source, duplicate: duplicate,
            replayed: replayed, projectionRunID: runID, state: state)
    }
}

private func readBodyMassState(at date: Date, in db: Database, for user: UserID,
                               configured: ProjectionBodyMassResolver) throws -> BodyMassStatePayload? {
    guard BodyMass.isRepresentable(date) else { throw BodyMassValidationError.invalidServerTime }
    guard let latestRow = try Row.fetchOne(db, sql: """
        SELECT reading_id, kilograms, measured_at, source FROM body_mass_reading
        WHERE user_id = ? AND measured_at <= ? ORDER BY measured_at DESC, reading_id DESC LIMIT 1
        """, arguments: [user.rawValue, date.timeIntervalSince1970]) else {
        if let mass = try configured(db, date, user), mass.isFinite, mass > 0 {
            return BodyMassStatePayload(asOf: date, averageKilograms: mass, latest: nil, source: .configured)
        }
        guard let first = try Row.fetchOne(db, sql: """
            SELECT reading_id, kilograms, measured_at, source FROM body_mass_reading
            WHERE user_id = ? ORDER BY measured_at, reading_id LIMIT 1
            """, arguments: [user.rawValue]) else {
            return try weightWasDeleted(in: db, for: user) ? BodyMassStatePayload(
                asOf: date, averageKilograms: BodyMass.neutralKilograms, latest: nil, source: .configured) : nil
        }
        let reading = try sample(first)
        guard let source = BodyMassSource(rawValue: first["source"]) else { throw SQLiteBodyMassError.invalidStoredReading }
        return BodyMassStatePayload(asOf: date, averageKilograms: reading.kilograms,
            latest: .init(readingID: reading.readingID, kilograms: reading.kilograms,
                          measuredAt: reading.measuredAt, source: source), source: .measured)
    }
    func sample(_ row: Row) throws -> BodyMassSample {
        let mass: Double = row["kilograms"]
        let measured = Date(timeIntervalSince1970: row["measured_at"])
        guard BodyMass.validate(kilograms: mass), BodyMass.isRepresentable(measured),
              BodyMassSource(rawValue: row["source"]) != nil else { throw SQLiteBodyMassError.invalidStoredReading }
        return BodyMassSample(readingID: row["reading_id"], kilograms: mass, measuredAt: measured)
    }
    let latest = try sample(latestRow)
    let lowerBound = date.addingTimeInterval(-BodyMass.windowSeconds)
    let readings: [BodyMassSample]
    if latest.measuredAt <= lowerBound {
        readings = [latest]
    } else {
        readings = try Row.fetchAll(db, sql: """
            SELECT reading_id, kilograms, measured_at, source FROM body_mass_reading
            WHERE user_id = ? AND measured_at > ? AND measured_at <= ? ORDER BY measured_at, reading_id
            """, arguments: [user.rawValue, lowerBound.timeIntervalSince1970, date.timeIntervalSince1970]).map(sample)
    }
    guard let summary = BodyMass.summary(readings: readings, endingAt: date),
          let source = BodyMassSource(rawValue: latestRow["source"]) else { throw SQLiteBodyMassError.invalidStoredReading }
    return BodyMassStatePayload(asOf: date, averageKilograms: summary.averageKilograms,
        latest: .init(readingID: latest.readingID, kilograms: latest.kilograms,
                      measuredAt: latest.measuredAt, source: source), source: .measured)
}
