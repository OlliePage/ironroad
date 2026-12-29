import Foundation
import GRDB
import IronroadCore
import IronroadServer

/// `pl-xp-history`: why a line of the history is there.
enum XPHistoryReason: String, CaseIterable, Sendable {
    case opening, workout, wonBack, fading, grant, correction, deletion
}

/// `v121-xp-history`. The books themselves (`xp_event` and its neighbours) are
/// written again whenever XP is worked out again, so what a skill had last week
/// is only here.
func migrateXPHistory(in db: Database) throws {
    let reasons = XPHistoryReason.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
    try db.execute(sql: """
        -- One line for each change to a skill's XP, never changed after. The sum of
        -- xp and own_lines_xp is the skill's XP. own_lines_xp is only on a deletion:
        -- what the deleted workout's own lines had come to, which went with it.
        CREATE TABLE xp_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            recorded_at DOUBLE NOT NULL,
            happened_at DOUBLE NOT NULL,
            skill TEXT NOT NULL,
            reason TEXT NOT NULL CHECK (reason IN (\(reasons))),
            source_id TEXT,
            xp DOUBLE NOT NULL,
            own_lines_xp DOUBLE NOT NULL DEFAULT 0,
            xp_after DOUBLE NOT NULL,
            level_after INTEGER NOT NULL
        );
        CREATE INDEX idx_xp_history_user ON xp_history (user_id, id);
        CREATE INDEX idx_xp_history_source ON xp_history (user_id, source_id);

        -- What the history has already told of each entry in the books, so that the
        -- next change to it can be told as a difference.
        CREATE TABLE xp_history_entry (
            user_id TEXT NOT NULL,
            reason TEXT NOT NULL,
            source_id TEXT NOT NULL,
            skill TEXT NOT NULL,
            xp DOUBLE NOT NULL,
            PRIMARY KEY (user_id, reason, source_id, skill)
        );

        -- What the phone was sent, fifteen rows at a time. history_id is the last
        -- line of the history at the time. body_mass_kg is the weight the first
        -- lifts were scored at, the only one a setting can change.
        CREATE TABLE xp_sent (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            sent_at DOUBLE NOT NULL,
            history_id INTEGER NOT NULL,
            skill TEXT NOT NULL,
            xp DOUBLE NOT NULL,
            level INTEGER NOT NULL,
            server_version TEXT NOT NULL,
            scoring_version INTEGER,
            body_mass_kg DOUBLE
        );
        CREATE INDEX idx_xp_sent_user ON xp_sent (user_id, id);

        -- Both figures for the same second, fifteen rows at a time. The rest is
        -- filled in where they differ: the first entry in which they part.
        CREATE TABLE xp_check (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_id TEXT NOT NULL,
            checked_at DOUBLE NOT NULL,
            occasion TEXT NOT NULL,
            server_version TEXT NOT NULL,
            skill TEXT NOT NULL,
            books_xp DOUBLE NOT NULL,
            phone_xp DOUBLE NOT NULL,
            parted_reason TEXT,
            parted_at DOUBLE,
            workout_id TEXT,
            books_entry_xp DOUBLE,
            phone_entry_xp DOUBLE,
            books_body_mass_kg DOUBLE,
            phone_body_mass_kg DOUBLE,
            books_scoring_version INTEGER,
            phone_scoring_version INTEGER
        );
        CREATE INDEX idx_xp_check_user ON xp_check (user_id, id);
        """)
}

/// One entry that a skill's XP is added up from. Fading is one for each skill.
private struct XPEntry: Hashable {
    let reason: XPHistoryReason
    let sourceID: String
    let skill: Skill

    /// The order of those that happened at the same moment.
    var order: (Int, String, String) { (XPHistoryReason.allCases.firstIndex(of: reason)!, sourceID, skill.rawValue) }
}

private typealias XPAmount = (xp: Double, at: Date)

/// Less than this is the rounding of a sum, not a change.
private let smallestXPChange = 1e-6

/// Every entry in the books, by the same rules as `readTotals`: a workout that
/// still waits for its Energy counts for nothing yet.
private func readXPBooks(in db: Database, for user: UserID) throws -> [XPEntry: XPAmount] {
    let rows = try Row.fetchAll(db, sql: """
        SELECT event.reason AS reason, event.workout_id AS source_id, event.skill AS skill,
               SUM(event.xp * (\(recoveryEnergyXPProgressionProjectionSQL))) AS xp, MIN(event.occurred_at) AS happened_at
        FROM (
            SELECT user_id, workout_id, skill, kind, CASE kind WHEN 'earned' THEN 'workout' ELSE 'grant' END AS reason, xp, occurred_at
            FROM xp_event WHERE user_id = :user
            UNION ALL
            SELECT user_id, workout_id, skill, 'earned', 'wonBack', xp_bonus, occurred_at FROM muscle_memory_event WHERE user_id = :user
        ) event
        LEFT JOIN recovery_energy_xp_outcome outcome ON \(activityAwareEnergyOutcomeJoinSQL())
        GROUP BY event.reason, event.workout_id, event.skill
        UNION ALL
        SELECT 'fading', '', skill, -SUM(xp_removed), MAX(occurred_at) FROM skill_decay_event WHERE user_id = :user GROUP BY skill
        """, arguments: ["user": user.rawValue])
    return try rows.reduce(into: [:]) { books, row in
        guard let skill = Skill(rawValue: row["skill"]), let reason = XPHistoryReason(rawValue: row["reason"]) else {
            throw Projection.Error.invalidEntry
        }
        books[XPEntry(reason: reason, sourceID: row["source_id"], skill: skill)] =
            (row["xp"], Date(timeIntervalSince1970: row["happened_at"]))
    }
}

private func addXPLine(_ reason: XPHistoryReason, _ skill: Skill, source: String? = nil, xp: Double, ownLines: Double = 0, after: Double,
                       happenedAt: Date, at now: Date, in db: Database, for user: UserID) throws {
    let standing = SkillTotals(skill: skill, earned: after, granted: 0)
    try db.execute(sql: """
        INSERT INTO xp_history (user_id, recorded_at, happened_at, skill, reason, source_id, xp, own_lines_xp, xp_after, level_after)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, arguments: [user.rawValue, now.timeIntervalSince1970, happenedAt.timeIntervalSince1970, skill.rawValue, reason.rawValue,
                         source, xp, ownLines, standing.total, standing.level])
}

private func tellXPEntry(_ entry: XPEntry, _ xp: Double, in db: Database, for user: UserID) throws {
    try db.execute(sql: """
        INSERT INTO xp_history_entry (user_id, reason, source_id, skill, xp) VALUES (?, ?, ?, ?, ?)
        ON CONFLICT (user_id, reason, source_id, skill) DO UPDATE SET xp = excluded.xp
        """, arguments: [user.rawValue, entry.reason.rawValue, entry.sourceID, entry.skill.rawValue, xp])
}

/// Brings the history up to the books: a line for each entry that is new, and
/// for each that has changed a line with the difference. True if it gained one.
///
/// The first time, an account gets its opening balances, one for each skill.
/// One that joined after the first log began opens at nothing, and all it has
/// is told.
func keepXPHistory(at now: Date, in db: Database, for user: UserID) throws -> Bool {
    let books = try readXPBooks(in: db, for: user)
    var gained = false
    if try !(Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM xp_history WHERE user_id = ?)", arguments: [user.rawValue]) ?? false) {
        let isNew = try Bool.fetchOne(db, sql: """
            SELECT EXISTS (SELECT 1 FROM account WHERE user_id = ? AND joined_at > (SELECT MIN(recorded_at) FROM xp_history))
            """, arguments: [user.rawValue]) ?? false
        let opening = isNew ? [:] : books.filter { abs($0.value.xp) > smallestXPChange }
        for (entry, amount) in opening { try tellXPEntry(entry, amount.xp, in: db, for: user) }
        for skill in Skill.allCases {
            let xp = opening.reduce(0.0) { $1.key.skill == skill ? $0 + $1.value.xp : $0 }
            try addXPLine(.opening, skill, xp: xp, after: xp, happenedAt: now, at: now, in: db, for: user)
        }
        gained = true
    }

    // A workout that Hevy or a phone took out is hidden, and has no XP left.
    let hidden = try Set(String.fetchAll(db, sql: """
        SELECT DISTINCT entry.source_id FROM xp_history_entry entry JOIN workout_log log
            ON log.user_id = entry.user_id AND log.workout_id = entry.source_id
        WHERE entry.user_id = ? AND log.deleted_at IS NOT NULL
        """, arguments: [user.rawValue]))
    let gone = hidden.subtracting(books.filter { $0.value.xp != 0 }.map(\.key.sourceID))
    if !gone.isEmpty {
        try clearXPHistory(of: gone, at: now, in: db, for: user)
        gained = true
    }

    var told: [XPEntry: Double] = [:]
    for row in try Row.fetchAll(db, sql: "SELECT reason, source_id, skill, xp FROM xp_history_entry WHERE user_id = ?",
                               arguments: [user.rawValue]) {
        guard let reason = XPHistoryReason(rawValue: row["reason"]), let skill = Skill(rawValue: row["skill"]) else { continue }
        told[XPEntry(reason: reason, sourceID: row["source_id"], skill: skill)] = row["xp"]
    }
    var after = told.reduce(into: [Skill: Double]()) { $0[$1.key.skill, default: 0] += $1.value }
    let all = Set(books.keys).union(told.keys).sorted {
        ($0.order.0, $0.order.1, $0.order.2) < ($1.order.0, $1.order.1, $1.order.2)
    }
    // Oldest first. Swift's sort keeps the order above for those of one moment.
    for entry in all.sorted(by: { (books[$0]?.at ?? now) < (books[$1]?.at ?? now) }) {
        let change = (books[entry]?.xp ?? 0) - (told[entry] ?? 0)
        guard abs(change) > smallestXPChange else { continue }
        let isFading = entry.reason == .fading
        let isAsItWas = isFading ? change < 0 : told[entry] == nil
        after[entry.skill, default: 0] += change
        try addXPLine(isAsItWas ? entry.reason : .correction, entry.skill, source: isFading ? nil : entry.sourceID, xp: change,
                      after: after[entry.skill]!, happenedAt: isAsItWas ? books[entry]?.at ?? now : now, at: now, in: db, for: user)
        try tellXPEntry(entry, books[entry]?.xp ?? 0, in: db, for: user)
        gained = true
    }
    return gained
}

/// Takes deleted workouts out of the history, with what a Whetstone paid on
/// them if that has gone too. Their own lines go. One line is left for each
/// skill, which says when, and how much XP went, and names no workout.
func clearXPHistory(of ids: some Collection<String>, at now: Date, in db: Database, for user: UserID) throws {
    let whetstone = Whetstone.itemID.rawValue + ":", session = whetstone.count + 1
    let theirs = """
        user_id = :user AND (source_id IN (SELECT value FROM json_each(:ids)) OR (
            source_id LIKE '\(whetstone)%'
            AND substr(source_id, \(session) + instr(substr(source_id, \(session)), ':')) IN (SELECT value FROM json_each(:ids))
            AND NOT EXISTS (SELECT 1 FROM xp_event paid WHERE paid.user_id = :user AND paid.workout_id = source_id)))
        """
    let arguments: StatementArguments = ["user": user.rawValue,
                                         "ids": String(decoding: try JSONEncoder().encode(ids.sorted()), as: UTF8.self)]
    func sums(_ sql: String, _ arguments: StatementArguments) throws -> [String: Double] {
        try Row.fetchAll(db, sql: sql, arguments: arguments).reduce(into: [:]) { $0[$1["skill"] as String] = $1["xp"] as Double }
    }
    let had = try sums("SELECT skill, SUM(xp) AS xp FROM xp_history_entry WHERE \(theirs) GROUP BY skill", arguments)
    let ownLines = try sums("SELECT skill, SUM(xp + own_lines_xp) AS xp FROM xp_history WHERE \(theirs) GROUP BY skill", arguments)
    let before = try sums("SELECT skill, SUM(xp) AS xp FROM xp_history_entry WHERE user_id = ? GROUP BY skill", [user.rawValue])
    for table in ["xp_history", "xp_history_entry"] { try db.execute(sql: "DELETE FROM \(table) WHERE \(theirs)", arguments: arguments) }
    for skill in Skill.allCases {
        let xp = had[skill.rawValue] ?? 0, lines = ownLines[skill.rawValue] ?? 0
        guard max(abs(xp), abs(lines)) > smallestXPChange else { continue }
        try addXPLine(.deletion, skill, xp: -xp, ownLines: lines, after: (before[skill.rawValue] ?? 0) - xp,
                      happenedAt: now, at: now, in: db, for: user)
    }
}

/// The two logs of every account, and what sets them side by side.
public struct SQLiteXPLogStore: XPLogStore {
    private let database: IronroadDatabase
    private let bodyMassResolver: ProjectionBodyMassResolver
    private let serverVersion: String

    /// - Parameter serverVersion: Fly names the image in `FLY_IMAGE_REF`.
    public init(database: IronroadDatabase, bodyMassResolver: @escaping ProjectionBodyMassResolver,
                serverVersion: String = ProcessInfo.processInfo.environment["FLY_IMAGE_REF"] ?? "local") {
        self.database = database
        self.bodyMassResolver = bodyMassResolver
        self.serverVersion = serverVersion
    }

    public func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let watched = DatabaseRegionObservation(tracking: Table("xp_event"), Table("muscle_memory_event"), Table("skill_decay_event"),
                                                    Table("recovery_energy_xp_outcome"))
                .start(in: database.writer, onError: { _ in continuation.finish() }, onChange: { _ in continuation.yield() })
            continuation.onTermination = { _ in watched.cancel() }
        }
    }

    public func keep(at now: Date, for user: UserID) async throws -> Bool {
        try await database.writer.write { db in try keepXPHistory(at: now, in: db, for: user) }
    }

    public func keepSent(_ totals: [SkillTotals], at now: Date, for user: UserID) async throws {
        let today = (now.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
        @Sendable func lastLine(_ db: Database) throws -> Int64 {
            try Int64.fetchOne(db, sql: "SELECT MAX(id) FROM xp_history WHERE user_id = ?", arguments: [user.rawValue]) ?? 0
        }
        @Sendable func isKept(_ db: Database) throws -> Bool {
            try Bool.fetchOne(db, sql: """
                SELECT history_id = ? AND sent_at >= ? FROM xp_sent WHERE user_id = ? ORDER BY id DESC LIMIT 1
                """, arguments: [try lastLine(db), today, user.rawValue]) ?? false
        }
        // Most answers are followed by no write at all.
        guard try await !database.writer.read(isKept) else { return }
        try await database.writer.write { db in
            guard try !isKept(db) else { return }
            let version = try Int.fetchOne(db, sql: """
                SELECT scoring_version FROM workout_log WHERE user_id = ? AND deleted_at IS NULL ORDER BY ended_at DESC LIMIT 1
                """, arguments: [user.rawValue])
            let firstLift = try Double.fetchOne(db, sql: """
                SELECT MIN(log.ended_at) FROM workout_log log JOIN workout_scoring_input input
                    ON input.user_id = log.user_id AND input.workout_id = log.workout_id
                WHERE log.user_id = ? AND log.deleted_at IS NULL
                """, arguments: [user.rawValue])
            let mass = try firstLift.flatMap { try bodyMassResolver(db, Date(timeIntervalSince1970: $0), user) }
            let line = try lastLine(db)
            for row in totals {
                try db.execute(sql: """
                    INSERT INTO xp_sent (user_id, sent_at, history_id, skill, xp, level, server_version, scoring_version, body_mass_kg)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [user.rawValue, now.timeIntervalSince1970, line, row.skill.rawValue, row.total, row.level,
                                     serverVersion, version, mass])
            }
        }
    }

    public func compare(_ occasion: XPCheckOccasion, at now: Date, for user: UserID) async throws -> [XPDifference] {
        // Worked out in a read, so that nobody's save waits for it.
        let (rows, parted) = try await database.writer.read { db -> ([Compared], [Skill: Parting]) in
            let phone = try readDecayedTotals(at: [now], in: db, for: user, bodyMassResolver: bodyMassResolver)[0]
            let rows = try readTotals(in: db, for: user).map { held -> Compared in
                let sent = phone[held.skill] ?? SkillTotals(skill: held.skill, earned: 0, granted: 0)
                let books = occasion.comparesFading ? held : SkillTotals(skill: held.skill, earned: held.earned, granted: held.granted,
                                                                        decayed: sent.decayed, muscleMemory: held.muscleMemory)
                return Compared(skill: held.skill, books: books.total, phone: sent.total)
            }
            let apart = Set(rows.filter(\.isApart).map(\.skill))
            guard !apart.isEmpty else { return (rows, [:]) }
            return (rows, try firstPartings(of: apart, occasion, at: now, in: db, for: user))
        }
        try await database.writer.write { db in
            for row in rows {
                let first = parted[row.skill]
                try db.execute(sql: """
                    INSERT INTO xp_check (user_id, checked_at, occasion, server_version, skill, books_xp, phone_xp, parted_reason, parted_at,
                        workout_id, books_entry_xp, phone_entry_xp, books_body_mass_kg, phone_body_mass_kg,
                        books_scoring_version, phone_scoring_version)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [user.rawValue, now.timeIntervalSince1970, occasion.rawValue, serverVersion, row.skill.rawValue,
                                     row.books, row.phone, first?.reason.rawValue, first?.at.timeIntervalSince1970, first?.workoutID,
                                     first?.books, first?.phone, first?.booksMass, first?.phoneMass, first?.booksVersion, first?.phoneVersion])
            }
        }
        return rows.filter(\.isApart).map {
            XPDifference(skill: $0.skill, booksXP: $0.books, phoneXP: $0.phone, partedAt: parted[$0.skill]?.at) }
    }

    private struct Compared {
        let skill: Skill
        let books: Double
        let phone: Double
        var isApart: Bool { abs(phone - books) > XPDifference.allowed }
    }

    private struct Parting {
        let reason: XPHistoryReason
        /// Nil for fading.
        let workoutID: String?
        let at: Date
        let books: Double
        let phone: Double
        var booksMass: Double?
        var phoneMass: Double?
        var booksVersion: Int?
        var phoneVersion: Int?
    }

    /// The first entry of each of these skills that the two have a different
    /// amount for. It works the phone's figure out a second time, so it is only
    /// asked for when they differ.
    private func firstPartings(of skills: Set<Skill>, _ occasion: XPCheckOccasion, at now: Date, in db: Database,
                               for user: UserID) throws -> [Skill: Parting] {
        let (stream, _) = try readProjectionStream(from: db, for: user, bodyMassResolver: bodyMassResolver)
        let pauses = SkillDecay.effectiveIntervals(try skillPauseIntervals(in: db, for: user), rules: .default, now: now)
        let state = try Projection.replay(stream: stream, versions: ScoringVersion.registry, evaluateDecayThrough: now,
                                          decayPauses: pauses, decaySpeeds: try decaySpeeds(in: db, for: user))
        // What the fold credits: a workout that waits for its Energy has none yet.
        var energy: [String: Double] = [:], mass: [String: Double] = [:], version: [String: Int] = [:]
        for entry in stream {
            switch entry {
            case .workout(let workout):
                energy[workout.id] = workout.energyMultiplier ?? 0
                mass[workout.id] = workout.bodyMassKilograms
                version[workout.id] = workout.scoringVersion
            case .derivedAward(let award):
                energy[award.id] = award.energyMultiplier ?? 0
                version[award.id] = award.scoringVersion
            case .grant: break
            }
        }
        var phone: [XPEntry: XPAmount] = [:]
        for row in state.xpEvents {
            phone[XPEntry(reason: .workout, sourceID: row.workoutID, skill: row.skill)] = (row.xp * (energy[row.workoutID] ?? 1), row.occurredAt)
        }
        for row in state.muscleMemoryEvents {
            phone[XPEntry(reason: .wonBack, sourceID: row.workoutID, skill: row.skill)] =
                (row.xpBonus * (energy[row.workoutID] ?? 1), row.occurredAt)
        }
        // Both sides read the same grants, so those cannot differ.
        var books = try readXPBooks(in: db, for: user).filter { $0.key.reason == .workout || $0.key.reason == .wonBack }
        if occasion.comparesFading {
            for row in state.decayEvents {
                phone[XPEntry(reason: .fading, sourceID: String(row.evaluatedDay), skill: row.skill)] = (-row.xpRemoved, row.occurredAt ?? now)
            }
            for row in try Row.fetchAll(db, sql: "SELECT skill, evaluated_day, xp_removed, occurred_at FROM skill_decay_event WHERE user_id = ?",
                                       arguments: [user.rawValue]) {
                guard let skill = Skill(rawValue: row["skill"]) else { continue }
                books[XPEntry(reason: .fading, sourceID: row["evaluated_day"], skill: skill)] =
                    (-(row["xp_removed"] as Double), Date(timeIntervalSince1970: row["occurred_at"]))
            }
        }

        var first: [Skill: (entry: XPEntry, at: Date)] = [:]
        for entry in Set(phone.keys).union(books.keys) where skills.contains(entry.skill) {
            guard abs((phone[entry]?.xp ?? 0) - (books[entry]?.xp ?? 0)) > 0.01, let at = books[entry]?.at ?? phone[entry]?.at else { continue }
            if let earliest = first[entry.skill], (earliest.at, earliest.entry.order.0) <= (at, entry.order.0) { continue }
            first[entry.skill] = (entry, at)
        }
        return try first.mapValues { found -> Parting in
            let (entry, at) = found
            let id = entry.reason == .fading ? nil : entry.sourceID
            var parting = Parting(reason: entry.reason, workoutID: id, at: at, books: books[entry]?.xp ?? 0, phone: phone[entry]?.xp ?? 0)
            guard let id else { return parting }
            parting.phoneMass = mass[id]
            parting.phoneVersion = version[id]
            parting.booksMass = try Double.fetchOne(db, sql: """
                SELECT json_extract(input_json, '$.bodyMassAtIngestKilograms') FROM workout_scoring_input WHERE user_id = ? AND workout_id = ?
                """, arguments: [user.rawValue, id])
            parting.booksVersion = try Int.fetchOne(db, sql: "SELECT scoring_version FROM workout_log WHERE user_id = ? AND workout_id = ?",
                                                    arguments: [user.rawValue, id])
            return parting
        }
    }
}
