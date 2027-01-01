import Foundation
import Testing

/// Each player's rows carry their `user_id`. A statement about those tables that
/// never names it means everybody's, which is right for a few and a leak or a
/// lost history for the rest. It cannot tell a wrong use of the name from a right
/// one: `TwoPlayersEveryRouteTests` asks the server itself.
@Suite("Account scope scan")
struct AccountScopeScanTests {
    /// By file, then how the statement begins, then why it may.
    private static let everybodys: [(file: String, statement: String, because: String)] = [
        ("SQLiteAccountCommands", "SELECT label FROM account", "the operator's list of names, so that no two are alike"),
        ("SQLiteAccountCommands", "DELETE FROM watch_key", "the operator's way of ending every key at once"),
        ("SQLiteAccountCommands", "UPDATE account SET apple_subject = NULL", "for a copy that is no longer the real server"),
        ("SQLiteAccountCommands", "DELETE FROM hevy_connection", "for a copy that is no longer the real server"),
        ("SQLiteExerciseTemplateCache", "SELECT DISTINCT template_id FROM hevy_custom_exercise",
         "which exercises did not come from the owner's Hevy, whoever's they came from"),
        ("SQLiteExerciseTemplateCache", "DELETE FROM hevy_custom_exercise WHERE template_id = ?", "one found in the owner's Hevy is nobody else's"),
        ("SQLiteAccountErasure", "DELETE FROM \\(table.quotedDatabaseIdentifier) WHERE \\(Self.toThisAccountsPhones)",
         "what was sent to a phone before it was this account's: the condition names the player"),
        ("SQLiteCorrectionStore", "SELECT EXISTS (SELECT 1 FROM game_event WHERE event_id = ?)", "no two events share an id"),
        ("SQLiteDecayDigestStore", "SELECT EXISTS (SELECT 1 FROM game_event WHERE event_id = ?)", "no two events share an id"),
        ("SQLiteRandomEventStore", "SELECT EXISTS (SELECT 1 FROM game_event WHERE event_id = ?)", "no two events share an id"),
        ("SQLiteDevicePushRegistrationStore", "UPDATE device_push_registration SET enabled = 0",
         "a phone that passes to another player stops telling them the first one's news"),
        ("SQLiteNotificationOutbox", "UPDATE device_push_registration SET enabled = 0", "Apple has said that this one phone is gone"),
        ("SQLiteNotificationOutbox", "SELECT event_id, installation_id, platform", "one delivery, by the id the queue gave it"),
        ("SQLiteNotificationOutbox", "UPDATE \\(kind.deliveryTable) SET state = 'cancelled'", "the queue drops what is too old, whoever's it is"),
        ("SQLiteNotificationOutbox", "UPDATE \\(kind.deliveryTable) SET silent_sent = 1", "one delivery, by the id the queue gave it"),
        ("SQLiteNotificationOutbox", "UPDATE \\(kind.deliveryTable) SET state = ?, due_at", "one delivery, by the id the queue gave it"),
        ("SQLiteMonitoringStore", "SELECT state, created_at, platform", "the operator's count of what was not delivered"),
        ("SQLiteFightStore", "UPDATE fight SET abandoned_at", "a row just read as this player's"),
        ("SQLiteSessionDropStore", "SELECT status FROM recovery_energy_xp_outcome", "a workout just found to be this player's"),
        ("SQLiteRecoveryEnergyCheck", "SELECT COALESCE(MAX(rowid),0) FROM recovery_energy_xp_outcome",
         "where a round of everybody's ends: each row then names its player"),
        ("SQLiteWorkoutCalculationReceipt", "INSERT INTO workout_calculation_skill VALUES", "the player is the first value"),
        ("SQLiteWorkoutCalculationReceipt", "INSERT INTO workout_calculation_set VALUES", "the player is the first value"),
        ("SQLiteXPLogs", "SELECT skill, SUM(xp) AS xp FROM xp_history_entry WHERE \\(theirs)", "`theirs` begins with the player"),
        ("SQLiteXPLogs", "SELECT skill, SUM(xp + own_lines_xp) AS xp FROM xp_history WHERE \\(theirs)", "`theirs` begins with the player"),
        ("SQLiteXPLogs", "DELETE FROM \\(table) WHERE \\(theirs)", "`theirs` begins with the player")
    ]

    // The two workout tables use workout_id as their global primary key. The wager
    // table has the same global UNIQUE constraint. An occupied ID cannot back a new
    // practice visit, even on another account. Allow only this literal occupancy
    // check, with no selected fields and no extra predicates or table references.
    private static let occupiedPracticeID = [
        "SELECT 1 FROM logged_workout WHERE workout_id = ?",
        "UNION ALL SELECT 1 FROM workout_log WHERE workout_id = ?",
        "UNION ALL SELECT 1 FROM rook_wager WHERE workout_id = ?"
    ].joined(separator: " ")

    @Test("A statement about players' rows says whose, or is on the list of those that mean everybody's")
    func everyStatementNamesThePlayer() throws {
        let manifest = try SwiftLiteralMask.source("game/sources/IronroadPersistence/AccountTableManifest.swift")
        let tables = Set(manifest.matches(of: #/\.account\("(\w+)"\)/#).map { String($0.1) })
        #expect(tables.count > 120 && tables.isSuperset(of: ["xp_event", "workout_log", "fight", "body_mass_reading"]))

        var occupancyChecks = 0
        var unlisted: [String] = [], met: Set<Int> = []
        for file in try SwiftLiteralMask.swiftFiles(under: "game/sources")
        // A migration is for the whole database.
        where !file.path.hasSuffix("/Database.swift") && !file.path.hasSuffix("Migration.swift") {
            let name = String(file.path.split(separator: "/").last?.dropLast(".swift".count) ?? "")
            for statement in Self.strings(in: file.source) where Self.meansEverybody(statement, tables) {
                if name == "SQLiteRivalProfileStore", statement == Self.occupiedPracticeID {
                    occupancyChecks += 1
                    continue
                }
                let listed = Self.everybodys.indices.filter {
                    Self.everybodys[$0].file == name && statement.hasPrefix(Self.everybodys[$0].statement)
                }
                met.formUnion(listed)
                if listed.isEmpty { unlisted.append("\(file.path): \(statement.prefix(160))") }
            }
        }
        #expect(occupancyChecks == 1, "Review the workout ID collision check if its SQL changes")
        #expect(unlisted.isEmpty, "Add user_id, or say on the list why not:\n\(unlisted.joined(separator: "\n"))")
        let gone = Self.everybodys.indices.filter { !met.contains($0) }.map { Self.everybodys[$0] }
        #expect(gone.isEmpty, "On the list, but no longer in the code: \(gone)")
    }

    /// What the server does by itself is done for each player in turn, unless it says here why not.
    private static let once: [String: String] = [
        "AccountUpkeepService": "ends the sign-ins that have run out, whoever's they are",
        "PushDeliveryService": "one queue, and each notice in it names its player",
        "UsageRecordingService": "counts each player's use of the server",
        "RecoveryEnergyCheckService": "one round of everybody's workouts, and each names its player",
        "RecoveryEnergyXPTimeoutService": "one round of everybody's workouts, and each names its player",
        "HevyPlayersService": "starts the four below for each player who has given a Hevy key",
        "FailedWorkoutRetryService": "one for the owner, one that goes through `OthersLifts` for what everybody else logged, and one for each player with a Hevy key",
        "WorkoutImportService": "reads one player's Hevy, as above", "WorkoutReconciliationService": "reads one player's Hevy, as above",
        "LiftHistoryImportService": "reads one player's Hevy, as above", "HealthHeartbeatService": "tells the operator how the server is"
    ]

    @Test("What the server does by itself is done for every player, or is on the list")
    func everyServiceIsForEverybody() throws {
        var alone: Set<String> = []
        for file in try SwiftLiteralMask.swiftFiles(under: "game/sources/IronroadServer") {
            let code = String(decoding: SwiftLiteralMask.mask(file.source), as: UTF8.self)
            guard !code.contains("EveryPlayer") else { continue }
            alone.formUnion(code.matches(of: #/(?:struct|class|actor) (\w+): Service\b/#).map { String($0.1) })
        }
        #expect(alone.subtracting(Self.once.keys).sorted() == [], "Go through EveryPlayer, or say on the list why not")
        #expect(Set(Self.once.keys).subtracting(alone).sorted() == [], "On the list, but no longer in the code")
    }

    private static func meansEverybody(_ statement: String, _ tables: Set<String>) -> Bool {
        guard ["FROM ", "JOIN ", "INTO ", "UPDATE "].contains(where: { statement.contains($0) }),
              !statement.contains("user_id"), statement.contains(#/\b(?:SELECT|INSERT|UPDATE|DELETE|REPLACE|WITH)\b/#)
        else { return false }
        // A table named by a value could be any of them.
        return statement.matches(of: #/\b(?:FROM|JOIN|INTO|UPDATE)\s+(?:"?(\w+)|\\\()/#).contains { match in
            match.1.map { tables.contains(String($0)) } ?? true
        }
    }

    /// Every string in the code, on one line each. Those between three quotes
    /// come first, because the others are found by what is left.
    private static func strings(in source: String) -> [String] {
        let code = String(decoding: SwiftLiteralMask.mask(source, keepingStrings: true), as: UTF8.self)
        let halves = code.components(separatedBy: "\"\"\"").enumerated()
        let long = halves.filter { !$0.offset.isMultiple(of: 2) }.map(\.element)
        let short = halves.filter { $0.offset.isMultiple(of: 2) }.flatMap { half in
            half.element.components(separatedBy: "\n").flatMap { line in
                line.replacingOccurrences(of: "\\\"", with: " ").components(separatedBy: "\"").enumerated()
                    .filter { !$0.offset.isMultiple(of: 2) }.map(\.element)
            }
        }
        return (long + short).map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    }
}
