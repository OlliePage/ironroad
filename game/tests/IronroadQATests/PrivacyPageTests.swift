import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration
@testable import IronroadPersistence

/// The page a player reads before signing in has to own up to everything the
/// server keeps of them.
@Suite("The privacy page")
struct PrivacyPageTests {
    /// Each table with something of a player's in it, under the line of the page
    /// that says so. A new table goes under the line that covers it. If none
    /// does, the page needs new words, and so do the policy and the audit
    /// (`docs/product/2026-12-22-privacy-policy.md`). Some of these are still on
    /// their way from other branches.
    private static let tables: [PrivacyCopy.Line: [String]] = [
        .others: ["player_name", "friend_outfit"],
        .training: [
            "activity", "activity_correction_operation", "activity_revision", "activity_settlement",
            "lifting_reattribution_operation", "logged_workout", "logged_workout_repeat", "own_exercise", "rolling_best",
            "train_routine", "workout_calculation_receipt", "workout_calculation_set", "workout_calculation_skill",
            "workout_exercise", "workout_exercise_attribution", "workout_log", "workout_revision",
            "workout_revision_application", "workout_set", "xp_forecast_library", "xp_forecast_plan"
        ],
        .distances: ["activity_track"],
        .weight: ["body_mass_reading", "workout_scoring_input", "xp_check", "xp_sent"],
        .game: [
            "achievement_rank", "activity_award_skill", "bag_item", "bonus_weekend_source", "clue_scroll", "comeback_source",
            "correction_event", "decay_pause", "decay_speed", "diary_reward_claim", "diary_strike", "equipment_discovery",
            "equipment_discovery_action", "equipment_drop", "equipment_pilot_roll", "fight", "fight_drop", "game_event",
            "game_event_presentation", "game_event_progression", "game_event_reward", "game_event_skill_award",
            "gear_drop_roll", "gear_wear", "item_drink_operation", "item_drink_source", "item_mix_operation",
            "journey_gather", "journey_node_event", "journey_region", "journey_spend", "kinetics_forge", "kinetics_ledger",
            "lamp_spend", "muscle_memory_event", "operator_item_grant", "pile_item", "projection_run", "random_event",
            "random_event_progress", "random_event_reward", "random_event_visitor_capability", "scoring_rescore_operation",
            "rival_profile", "rival_meeting", "row_rival_outcome", "rook_training", "rook_wager", "rook_result",
            "session_drop", "session_drop_roll", "shop_transaction", "skill_decay_event", "skill_pet",
            "smith_owned_gear", "smith_wager", "smith_wager_capability", "whetstone_roll",
            "whetstone_use", "workout_base_award", "workout_set_xp", "worn_gear_record", "xp_award", "xp_event",
            "xp_history", "xp_history_entry"
        ],
        .account: ["access_key", "account", "sign_in", "watch_key"],
        .joining: ["join_request"],
        .devices: [
            "account_usage_day", "bonus_weekend_notice", "bonus_weekend_push_delivery", "correction_push_delivery",
            "decay_digest_event", "decay_digest_push_delivery", "device_push_registration", "diary_notice",
            "diary_tier_notice", "diary_tier_push_baseline", "diary_tier_push_delivery", "equipment_discovery_notice",
            "equipment_discovery_push_delivery", "event_receipt", "level_up_push_delivery", "notification_preference",
            "push_delivery", "random_event_arrival_notice", "random_event_push_delivery", "workout_level_up_notice",
            "xp_forecast_nudge", "xp_forecast_nudge_push_delivery"
        ],
        .healthSwitches: ["random_event_capability"],
        .healthWorkouts: ["activity_record", "diary_outing"],
        .mindfulness: ["derived_award"],
        .energy: [
            "energy_history_adjustment", "energy_history_origin_amount", "energy_history_source", "recovery_energy_check",
            "recovery_energy_debit_revision", "recovery_energy_snapshot", "recovery_energy_workout_debit",
            "recovery_energy_xp_outcome"
        ],
        .hevy: [
            "exercise_template", "hevy_custom_exercise", "ingest", "lift_history_exercise", "lift_history_import",
            "lift_history_set", "lift_history_workout", "reconciliation_cursor", "train_library", "train_library_folder",
            "train_library_place", "train_library_routine", "workout_import_queue", "workout_import_state"
        ],
        .hevyKey: ["hevy_connection"],
        .hevyOff: ["hevy_source_change", "hevy_workout_left_out"],
        .whatStays: ["data_left_out"]
    ]

    /// SQLite's own counters and the list of migrations.
    private static let aboutNobody: Set<String> = ["grdb_migrations", "sqlite_sequence"]

    @Test("It covers every table that holds something of a player's")
    func everyTable() {
        let covered = Set(Self.tables.values.joined())
        let kept = Set(AccountTableManifest.tables.filter { $0.holding != .shared }.map(\.name))
        let silent = kept.subtracting(covered).subtracting(Self.aboutNobody).sorted()
        #expect(silent.isEmpty, "The privacy page says nothing of \(silent). Put each under the line that covers it, or write one.")
    }

    @Test("Every line is on the page, once, in plain words")
    func everyLine() {
        let shown = PrivacyCopy.sections.flatMap(\.lines)
        #expect(shown.count == PrivacyCopy.Line.allCases.count)
        #expect(Set(shown) == Set(PrivacyCopy.Line.allCases))
        for line in shown {
            #expect(line.words.hasSuffix("."))
            #expect(!line.words.contains("—") && !line.words.contains("_"), "\(line.words)")
        }
    }

    @Test("It names every kind that can be deleted, and every switch", arguments: PlayerDataKind.allCases)
    func everyKind(kind: PlayerDataKind) {
        let name = switch kind {
        case .weight: "weigh-ins"
        case .healthWorkouts: "Apple Health"
        case .mindfulness: "mindful minutes"
        case .energy: "Energy readings"
        case .hevy: "Hevy"
        }
        #expect(PrivacyCopy.Line.deleteOne.words.contains(name))
        #expect(FirstRunHealthSource.allCases.count == 4)
    }

    @Test("It gives the policy's own address")
    func address() throws {
        let policy = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("docs/product/2026-12-22-privacy-policy.md")
        #expect(try String(contentsOf: policy, encoding: .utf8).contains(PrivacyCopy.contact))
    }

    @Test("It links to the whole policy only where that has an address on the web", arguments: [
        ("https://example.org/privacy/", true), (" https://example.org \n", true),
        ("", false), (" ", false), ("example.org/privacy", false), ("http://example.org/privacy", false), ("https://", false),
        ("https://localhost/privacy.html", false), ("https://example.org/our policy", false), ("$(IRONROAD_PRIVACY_POLICY)", false)
    ])
    func wholePolicy(address: String, isLinked: Bool) {
        #expect((PrivacyCopy.policy(at: address) != nil) == isLinked)
        #expect(PrivacyCopy.policy(at: nil) == nil)
    }

    @Test("Every address that a friends' build is let through with has its link on the page")
    func sameRuleAsTheRelease() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func text(_ path: String) throws -> String { try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) }
        let shape = #"https://[^\s/]+\.[^\s]+"#
        #expect(try text("tools/scripts/prepare_testflight.py").contains("re.fullmatch(r'\(shape)', str(info.get('IronroadPrivacyPolicy')"))
        #expect(try text("app/sources/Shared/Orchestration/PrivacyCopy.swift").contains("#/\(shape)/#"))
        // What the build of today says: nothing yet, or somewhere to go.
        let line = try #require(try text("app/project.yml").firstMatch(of: #/IronroadPrivacyPolicy: "([^"]*)"/#))
        #expect(line.1.isEmpty || PrivacyCopy.policy(at: String(line.1)) != nil)
    }
}
