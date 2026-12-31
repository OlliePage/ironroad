import Foundation
import GRDB
import IronroadCore

/// Which tables hold one account's rows. `account-export` and `account-erase`
/// know about nothing else, so a table missing here would be left out of an
/// export and left behind by an erase.
///
/// Every migration that adds a table adds one line to `tables`, and one that
/// adds a column to a shared or special table adds it to that table's line.
/// `AccountTableManifestTests` fails until it does, and both commands refuse
/// to run against a database that does not match.
enum AccountTableManifest {
    struct Table: Sendable, Equatable {
        enum Holding: Sendable, Equatable {
            /// Each row belongs to the account in its `user_id` column.
            case account
            /// The same for everyone. Nothing in it is about a player.
            case shared
            /// Anything else, such as a table where only some rows belong to
            /// an account. The reason says what export and erase do with it.
            case special
        }

        let name: String
        let holding: Holding
        /// Why the rows are not one account's. Empty for `.account`.
        let reason: String
        /// Every column, so that a new one is looked at before an erase leaves
        /// it behind. Empty for `.account`, whose rows go whole.
        let columns: [String]

        static func account(_ name: String) -> Table { Table(name: name, holding: .account, reason: "", columns: []) }
        static func shared(_ name: String, _ reason: String, columns: [String]) -> Table {
            Table(name: name, holding: .shared, reason: reason, columns: columns)
        }
        static func special(_ name: String, _ reason: String, columns: [String]) -> Table {
            Table(name: name, holding: .special, reason: reason, columns: columns)
        }
    }

    /// A column that holds a credential, or something made from one. An export
    /// says it is there and never prints it.
    struct Redaction: Sendable, Equatable, Encodable {
        let table: String
        let column: String
        let reason: String
    }

    /// One line per table, in alphabetical order.
    static let tables: [Table] = [
        .account("access_key"),
        .account("account"),
        .account("account_usage_day"),
        .account("achievement_rank"),
        .account("activity"),
        .account("activity_award_skill"),
        .account("activity_correction_operation"),
        .account("activity_record"),
        .account("activity_revision"),
        .account("activity_settlement"),
        .account("activity_track"),
        .account("bag_item"),
        .account("body_mass_reading"),
        .account("bonus_weekend_notice"),
        .account("bonus_weekend_push_delivery"),
        .shared("bonus_weekend_schedule", "When each bonus weekend starts.", columns: ["starts_at", "year"]),
        .account("bonus_weekend_source"),
        .shared("bonus_weekend_state", "Whether bonus weekends are switched on, and the seed that places them.",
                columns: ["id", "enabled", "activated_at", "seed"]),
        .account("clue_scroll"),
        .account("comeback_source"),
        .shared("comeback_state", "Whether the comeback bonus is switched on, and since when.",
                columns: ["id", "enabled", "activated_at"]),
        .shared("content_version", "The game content the server has published.",
                columns: ["version", "published_at", "sha256", "body_json"]),
        .account("correction_event"),
        .account("correction_push_delivery"),
        .account("data_left_out"),
        .account("decay_digest_event"),
        .account("decay_digest_push_delivery"),
        .account("decay_pause"),
        .account("decay_speed"),
        .account("derived_award"),
        .account("device_push_registration"),
        .account("diary_notice"),
        .account("diary_outing"),
        .account("diary_reward_claim"),
        .account("diary_strike"),
        .account("diary_tier_notice"),
        .account("diary_tier_push_baseline"),
        .account("diary_tier_push_delivery"),
        .account("energy_history_adjustment"),
        .account("energy_history_origin_amount"),
        .account("energy_history_source"),
        .account("equipment_discovery"),
        .account("equipment_discovery_action"),
        .account("equipment_discovery_notice"),
        .account("equipment_discovery_push_delivery"),
        .account("equipment_drop"),
        .account("equipment_pilot_roll"),
        .account("event_receipt"),
        .special("exercise_template", """
            Ironroad's own list of exercises, kept up to date from Hevy's. It includes custom exercises, whose names \
            somebody typed. It does not record who, but hevy_custom_exercise does for those from a player's own Hevy \
            key. An export copies the custom exercises the account's own rows use or name. An erase removes every custom \
            exercise that no other account's rows use: one of them could be this account's, and the server fetches the \
            list again when it needs it, with whichever Hevy key it then has.
            """, columns: ["id", "title", "type", "primary_muscle_group", "secondary_muscle_groups", "is_custom", "fetched_at"]),
        .account("fight"),
        .account("fight_drop"),
        .account("friend_outfit"),
        .account("game_event"),
        .account("game_event_presentation"),
        .account("game_event_progression"),
        .account("game_event_reward"),
        .account("game_event_skill_award"),
        .account("gear_drop_roll"),
        .account("gear_wear"),
        .special("grdb_migrations", "The migrations this database has had. An export names the last one; an erase leaves them all.",
                 columns: ["identifier"]),
        .account("hevy_connection"),
        .account("hevy_custom_exercise"),
        .account("hevy_source_change"),
        .account("hevy_workout_left_out"),
        .account("ingest"),
        .account("item_drink_operation"),
        .account("item_drink_source"),
        .account("item_mix_operation"),
        .special("join_request", """
            People who have asked to play and have not been let in. None of them has an account, so an export leaves them \
            out and an erase leaves them alone. Each row goes when they are let in or refused, or after 14 days.
            """, columns: ["words", "apple_subject", "requested_at"]),
        .account("journey_gather"),
        .account("journey_node_event"),
        .account("journey_region"),
        .account("journey_spend"),
        .account("kinetics_forge"),
        .account("kinetics_ledger"),
        .shared("kinetics_policy", "When Kinetics was switched on for the server.", columns: ["id", "enabled_at"]),
        .account("lamp_spend"),
        .account("level_up_push_delivery"),
        .account("lift_history_exercise"),
        .account("lift_history_import"),
        .account("lift_history_set"),
        .account("lift_history_workout"),
        .account("lifting_reattribution_operation"),
        .account("logged_workout"),
        .account("logged_workout_repeat"),
        .account("muscle_memory_event"),
        .account("notification_preference"),
        .account("operator_item_grant"),
        .account("own_exercise"),
        .account("pile_item"),
        .account("player_name"),
        .account("projection_run"),
        .account("push_delivery"),
        .account("random_event"),
        .account("random_event_arrival_notice"),
        .account("random_event_capability"),
        .account("random_event_progress"),
        .account("random_event_push_delivery"),
        .account("random_event_reward"),
        .account("random_event_visitor_capability"),
        .account("reconciliation_cursor"),
        .account("recovery_energy_check"),
        .account("recovery_energy_debit_revision"),
        .shared("recovery_energy_rules_epoch", "Which Energy rules applied from when.",
                columns: ["effective_from", "schema_version", "recorded_at"]),
        .account("recovery_energy_snapshot"),
        .account("recovery_energy_workout_debit"),
        .account("recovery_energy_xp_outcome"),
        .account("rival_meeting"),
        .account("rival_profile"),
        .account("rolling_best"),
        .account("rook_result"),
        .account("rook_training"),
        .account("rook_wager"),
        .account("row_rival_outcome"),
        .account("scoring_rescore_operation"),
        .shared("server_usage_day", "How long the server ran each day, and the processor time that was nobody's in particular.",
                columns: ["day", "cpu_seconds", "running_seconds"]),
        .account("session_drop"),
        .account("session_drop_roll"),
        .account("shop_transaction"),
        .account("sign_in"),
        .account("skill_decay_event"),
        .account("skill_pet"),
        .shared("smith_gear", "The smith's product catalogue, used to set the terms of future offers.",
                columns: ["product_id", "bonus_percent", "workouts", "repair_cost"]),
        .account("smith_owned_gear"),
        .account("smith_wager"),
        .account("smith_wager_capability"),
        .special("sqlite_sequence", """
            SQLite's own count of the last row number used in each table. An erase leaves it, so a number is never used \
            twice: a phone may still hold the old one as its place in a list.
            """, columns: ["name", "seq"]),
        .account("train_library"),
        .account("train_library_folder"),
        .account("train_library_place"),
        .account("train_library_routine"),
        .account("train_routine"),
        .account("watch_key"),
        .account("whetstone_roll"),
        .shared("whetstone_state", "Whether Whetstones can be found and used, and since when.",
                columns: ["id", "enabled", "activated_at"]),
        .account("whetstone_use"),
        .account("workout_base_award"),
        .account("workout_calculation_receipt"),
        .account("workout_calculation_set"),
        .account("workout_calculation_skill"),
        .account("workout_exercise"),
        .account("workout_exercise_attribution"),
        .account("workout_import_queue"),
        .account("workout_import_state"),
        .account("workout_level_up_notice"),
        .account("workout_log"),
        .account("workout_revision"),
        .account("workout_revision_application"),
        .account("workout_scoring_input"),
        .account("workout_set"),
        .account("workout_set_xp"),
        .account("worn_gear_record"),
        .account("xp_award"),
        .account("xp_check"),
        .account("xp_event"),
        .account("xp_forecast_library"),
        .account("xp_forecast_nudge"),
        .account("xp_forecast_nudge_push_delivery"),
        .account("xp_forecast_plan"),
        .account("xp_history"),
        .account("xp_history_entry"),
        .account("xp_sent")
    ]

    static let redactions: [Redaction] = [
        Redaction(table: "access_key", column: "key_hash",
                  reason: "A fingerprint of a key this player's phone or Watch signs in with. The server keeps no key itself."),
        Redaction(table: "account", column: "apple_subject",
                  reason: "Apple's identifier for this person, which their sign-in is recognised by."),
        Redaction(table: "account", column: "local_tag",
                  reason: "The name of this player's files on their own phone. For the first player it is a fingerprint of a key."),
        Redaction(table: "device_push_registration", column: "token",
                  reason: "The address Apple delivers this device's notifications to."),
        Redaction(table: "hevy_connection", column: "fingerprint",
                  reason: "A fingerprint of the key to this player's Hevy account."),
        Redaction(table: "hevy_connection", column: "sealed_key",
                  reason: "The key to this player's Hevy account, sealed so that only the server can open it."),
        Redaction(table: "recovery_energy_check", column: "challenge",
                  reason: "The one-time code a phone returns with its Energy reading."),
        Redaction(table: "recovery_energy_xp_outcome", column: "challenge",
                  reason: "The one-time code a phone returns with its Energy reading."),
        Redaction(table: "watch_key", column: "key_hash",
                  reason: "A fingerprint of the key this player's Watch makes changes with. The server keeps no key itself."),
        Redaction(table: "watch_key", column: "made_by",
                  reason: "A fingerprint of the key their iPhone asked for it with."),
        Redaction(table: "xp_forecast_library", column: "connection",
                  reason: "A fingerprint of the Hevy API key.")
    ]

    /// Every account column that holds an exercise's id: the only record of
    /// whose workouts use a custom exercise, or whose Hevy it came from.
    static let exerciseReferences: [(table: String, column: String)] = [
        ("hevy_custom_exercise", "template_id"),
        ("lift_history_exercise", "template_id"),
        ("rolling_best", "exercise_id"),
        ("workout_exercise", "template_id")
    ]

    /// Where else an account's data can be. Neither command reaches any of it.
    /// An export gives a player this list, so it says where and not what to do:
    /// that is in docs/operations/account-data.md.
    static let outOfReach: [String] = [
        """
        Webhook archive files (WEBHOOK_ARCHIVE_DIR). Each holds whatever Hevy sent, so it can name the player. They are kept \
        until the workout is recovered, and then for 30 days.
        """,
        """
        The server's own settings, if they are this player's: HEVY_API_KEY, the key to their whole Hevy account, and \
        BODY_MASS_KG, their weight. Any other player's key is in the database, and goes with the account.
        """,
        "Copies of the database in /data, the server's own volume, such as those made to rehearse a repair.",
        "Fly volume snapshots, which are kept for 14 days.",
        """
        Manual snapshots, the encrypted backup kept off Fly, downloaded copies of the database, such as those in \
        .git/ironroad-rehearsals, and volumes left from rehearsals and restores.
        """,
        "Analyst extracts made with tools/scripts/analyst_export.py.",
        "Files made by account-export.",
        """
        Files on an operator's computer: .env can hold the player's Hevy key, push-config.json and the receipts in \
        .git/ironroad-updates/runs name their devices, and last-grant.json their account.
        """,
        "The database and settings of any other server, such as the dev server or a QA server (tools/qa/data).",
        """
        The source repository and its history, which can hold the player's workouts (tools/qa/fixtures and tools/qa/calibration/fixtures) \
        and, in some documents, their weight and results.
        """,
        """
        The player's iPhone and Watch: what the app stored there, its Keychain entries, which can outlive it, device \
        backups, and Apple Health.
        """,
        "App Store Connect: a TestFlight tester's details and feedback, and any copies saved from there.",
        "The player's Hevy account.",
        "Server logs, which hold user, workout and device ids."
    ]

    static var accountTables: [String] { tables.filter { $0.holding == .account }.map(\.name) }

    /// Every way this list and a real database disagree, each with the change
    /// that puts it right. Empty when they agree.
    static func problems(in db: Database, tables: [Table] = tables) throws -> [String] {
        // The schemas can only be compared once both have had the same
        // migrations. A newer one could also have added a credential column to
        // a listed table, which this build would export in full.
        let applied = try IronroadDatabase.migrator.appliedIdentifiers(db)
        let known = IronroadDatabase.registeredMigrationIdentifiers
        guard applied.isSubset(of: known) else {
            return ["This database was migrated by a newer build of the server. Use that build."]
        }
        if let missing = known.first(where: { !applied.contains($0) }) {
            return ["This database has not had migration \(missing) yet. Start this build of the server on it, or on a copy, first."]
        }

        let file = "game/sources/IronroadPersistence/AccountTableManifest.swift"
        let existing = try String.fetchSet(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
        var problems: [String] = []
        for name in existing.subtracting(tables.map(\.name)).sorted() {
            let columns = try db.columns(in: name).map { "\"\($0.name)\"" }.joined(separator: ", ")
            problems.append("""
                Table "\(name)" is not classified, so an export would leave it out and an erase would leave it behind. Add \
                one line to `tables` in \(file), in alphabetical order. Use .account("\(name)") if every row belongs to the \
                account in its `user_id` column. Use .shared("\(name)", "why it is the same for everyone", \
                columns: [\(columns)]) if no row is about a player. Otherwise use .special("\(name)", "what it holds, and \
                what export and erase do with it", columns: [\(columns)]). If a column holds a credential, or something made \
                from one, add it to `redactions` as well.
                """)
        }
        for table in tables {
            guard existing.contains(table.name) else {
                problems.append("""
                    Table "\(table.name)" is listed in \(file) but does not exist. Remove its line if a migration dropped the \
                    table, or rename the line if a migration renamed it.
                    """)
                continue
            }
            let columns = try db.columns(in: table.name)
            let user = columns.first { $0.name == "user_id" }
            if table.holding == .account {
                guard user?.isNotNull != true else { continue }
                problems.append("""
                    Table "\(table.name)" is listed as .account but can hold a row that names no account. Declare \
                    `user_id TEXT NOT NULL` in the migration that creates it. If only some rows belong to an account, list it \
                    in \(file) as .special instead, or as .shared if none do.
                    """)
                continue
            }
            for column in columns.map(\.name) where column != "user_id" && !table.columns.contains(column) {
                problems.append("""
                    Column "\(table.name).\(column)" is not listed, so nobody has checked whether it is about a player. Add it \
                    to `columns` on the table's line in \(file). If it is about a player, the table is .special, and its text \
                    must say what export and erase do with the column.
                    """)
            }
            // Only the text can say what should happen to the rows that are an
            // account's, when the rest are not.
            let explained = table.holding == .special && table.columns.contains("user_id")
                && table.reason.contains("user_id") && table.reason.contains("erase")
            if user?.isNotNull == true {
                problems.append("""
                    Table "\(table.name)" has a `user_id` column, so its rows belong to accounts. Change its line in \(file) \
                    to .account("\(table.name)").
                    """)
            } else if user != nil, !explained {
                problems.append("""
                    Table "\(table.name)" has a `user_id` that can be empty, so some of its rows belong to an account. List it in \
                    \(file) as .special, with "user_id" among its columns. An export copies the rows that name the account. Say \
                    in its text what an erase does with the rows that have a user_id, and make it do that: it fails while one \
                    still names the account.
                    """)
            }
        }
        var named = redactions.map { (list: "redactions", table: $0.table, column: $0.column) }
            + exerciseReferences.map { (list: "exerciseReferences", table: $0.table, column: $0.column) }
        for table in tables { named += table.columns.map { (list: "columns", table: table.name, column: $0) } }
        for (list, table, column) in named where existing.contains(table) {
            guard try !db.columns(in: table).contains(where: { $0.name == column }) else { continue }
            problems.append("""
                Column "\(table).\(column)" is listed under `\(list)` in \(file) but does not exist. Give the name it has \
                now, or remove it if the column is gone.
                """)
        }
        let circular = Set(accountTables).intersection(existing).subtracting(try deletionOrder(in: db)).sorted()
        if !circular.isEmpty {
            problems.append("""
                The foreign keys of \(circular.joined(separator: ", ")) go round in a circle, so there is no order an erase \
                could delete them in. Break the circle in the migration that made it.
                """)
        }
        return problems
    }

    /// The account tables, each before the ones it points at. The foreign
    /// keys are nearly all RESTRICT, which SQLite enforces row by row even
    /// while foreign keys are deferred, so nothing but the order lets an
    /// account go. It is read from the database rather than written down, so a
    /// new table needs nothing here. Tables in a circle are left out.
    static func deletionOrder(in db: Database) throws -> [String] {
        var waiting = try Set(accountTables.filter { try db.tableExists($0) })
        var pointingAt: [String: Set<String>] = [:]
        for table in waiting {
            for key in try db.foreignKeys(on: table) where key.destinationTable != table {
                pointingAt[key.destinationTable, default: []].insert(table)
            }
        }
        var order: [String] = []
        while true {
            let free = waiting.filter { pointingAt[$0, default: []].isDisjoint(with: waiting) }.sorted()
            guard !free.isEmpty else { return order }
            order += free
            waiting.subtract(free)
        }
    }

    /// Every table with a `user_id`: the account tables, and any special one
    /// where only some rows are an account's.
    static func tablesWithUser(in db: Database) throws -> [String] {
        try tables.map(\.name).filter { try db.columns(in: $0).contains { $0.name == "user_id" } }
    }

    /// The account's rows in each table with a `user_id`, tables with none
    /// included.
    static func rowCounts(for user: UserID, in db: Database) throws -> [String: Int] {
        var counts: [String: Int] = [:]
        for table in try tablesWithUser(in: db) {
            counts[table] = try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM \(table.quotedDatabaseIdentifier) WHERE user_id = ?", arguments: [user.rawValue])
        }
        return counts
    }

    enum Whose: String {
        case own = "="
        case others = "<>"
    }

    /// The custom exercises that this account's own rows use, or that anybody
    /// else's do. Some rows of the list carry no mark either way, and those
    /// count as custom: only a mark of 0 says that Hevy wrote the name.
    static func customExercises(usedBy whose: Whose, _ user: UserID, in db: Database) throws -> Set<String> {
        let used = exerciseReferences.map { "SELECT \($0.column) FROM \($0.table) WHERE user_id \(whose.rawValue) :user" }
        return try String.fetchSet(db, sql: """
            SELECT id FROM exercise_template WHERE is_custom IS NOT 0 AND id IN (\(used.joined(separator: " UNION ")))
            """, arguments: ["user": user.rawValue])
    }
}
