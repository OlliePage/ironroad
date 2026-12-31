import Crypto
import IronroadCore
import Foundation
import Testing

@testable import IronroadServer

private let strongSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
private let strongReadKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
private let strongWriteKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
private let strongNotificationKey = "notify-key-5a7d82c4f19e46b308d7c2a91e64f8b3"

private func environment(
    key: String? = "hevy-key",
    secret: String? = strongSecret,
    extra: [String: String] = [:]
) -> [String: String] {
    var environment: [String: String] = [
        "BODY_MASS_KG": "80",
        "READ_API_KEY": strongReadKey,
        "APP_WRITE_API_KEY": strongWriteKey,
        "NOTIFICATION_WRITE_API_KEY": strongNotificationKey
    ]
    environment.merge(extra) { _, new in new }
    if let key { environment["HEVY_API_KEY"] = key }
    if let secret { environment["HEVY_WEBHOOK_SECRET"] = secret }
    return environment
}

/// What the live server starts with: the `[env]` section of `fly.toml`.
private func productionEnvironment() throws -> [String: String] {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let lines = try String(contentsOf: root.appendingPathComponent("game/deploy/fly.toml"), encoding: .utf8)
        .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    let section = lines.drop { $0 != "[env]" }.dropFirst().prefix { !$0.hasPrefix("[") }
    return section.filter { !$0.hasPrefix("#") }.reduce(into: [:]) { settings, line in
        let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"")) }
        if parts.count == 2 { settings[parts[0]] = parts[1] }
    }
}

@Suite("Server configuration")
struct ServerConfigurationTests {
    /// Ollie switched them on on 22 December 2026 (`pr-bonus-weekends-on`).
    @Test("The live server runs bonus weekends")
    func productionRunsBonusWeekends() throws {
        // Sending pushes needs Apple's keys, which are not in the repository.
        let live = try productionEnvironment().merging(["PUSH_ENABLED": "false"]) { _, new in new }
        #expect(live["PORT"] == "8080")
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: live)).bonusWeekendsEnabled)
    }

    /// The last two that were built and left off. Both waited for the app build
    /// that goes out with this server (`pr-comeback-shakes-on`).
    @Test("The live server runs the comeback bonus and creatine shakes")
    func productionRunsComebacksAndShakes() throws {
        let live = try productionEnvironment().merging(["PUSH_ENABLED": "false"]) { _, new in new }
        let configuration = try ServerConfiguration.fromEnvironment(environment(extra: live))
        #expect(configuration.comebackBonusEnabled)
        #expect(configuration.mixingEnabled)
    }

    @Test("The live server finds and takes Whetstones")
    func productionRunsWhetstones() throws {
        let live = try productionEnvironment().merging(["PUSH_ENABLED": "false"]) { _, new in new }
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: live)).whetstonesEnabled)
    }

    /// Ollie, 27 December 2026: "Let's try and deliver a slice at a time". An
    /// unknown name here would stop the live server starting.
    @Test("The live server has Train's lifts, runs, Lock Screen, Watch, Watch runs, machines and stretches on, and nothing unbuilt")
    func productionRunsTrainsFinishedParts() throws {
        let live = try productionEnvironment().merging(["PUSH_ENABLED": "false"]) { _, new in new }
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: live)).trainParts
            == [.lift, .run, .lockScreen, .watch, .watchRun, .machines, .stretch])
    }

    /// New workouts are scored under version 9, which outfits bring. Version 8
    /// is what they fall back to if outfits are ever turned off, so the neglect
    /// bonus, the custom lifts and the repetition limit stay.
    @Test func productionRunsOutfitsAndFallsBackToVersionEight() throws {
        let live = try productionEnvironment().merging(["PUSH_ENABLED": "false"]) { _, new in new }
        let configuration = try ServerConfiguration.fromEnvironment(environment(extra: live))
        #expect(configuration.outfits == .live)
        #expect(configuration.scoringVersion == .v8)
    }

    @Test func bonusWeekendsRequireExplicitActivation() throws {
        #expect(try !ServerConfiguration.fromEnvironment(environment()).bonusWeekendsEnabled)
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_BONUS_WEEKENDS": "true"])).bonusWeekendsEnabled)
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_BONUS_WEEKENDS": "yes"]))
        }
    }

    @Test func comebackBonusRequiresExplicitActivation() throws {
        #expect(try !ServerConfiguration.fromEnvironment(environment()).comebackBonusEnabled)
        for (value, expected) in [("true", true), ("TRUE", true), ("1", true), ("false", false), ("0", false)] {
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_COMEBACK_BONUS": value])).comebackBonusEnabled == expected)
        }
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_COMEBACK_BONUS": "yes"]))
        }
    }

    @Test func whetstonesRequireExplicitActivation() throws {
        #expect(try !ServerConfiguration.fromEnvironment(environment()).whetstonesEnabled)
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_WHETSTONE": "true"])).whetstonesEnabled)
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_WHETSTONE": "yes"]))
        }
    }

    @Test("Gear wears out on the live server")
    func productionWearsGear() throws {
        let live = try productionEnvironment()
        #expect(ServerConfiguration.gearWears(live, logger: LogCapture().logger))
    }

    @Test("Gear wears out only when that is asked for, and a slip in typing it is logged and never stops the server", arguments: [
        ("true", true, 0), (" On\n", true, 0), ("1", true, 0),
        (nil, false, 0), ("", false, 0), ("false", false, 0), ("off", false, 0), ("0", false, 0),
        ("ture", false, 1), ("yes", false, 1)
    ] as [(String?, Bool, Int)])
    func gearWear(value: String?, isOn: Bool, errors: Int) throws {
        let logs = LogCapture(), extra = value.map { ["IRONROAD_GEAR_WEAR": $0] } ?? [:]
        #expect(ServerConfiguration.gearWears(extra, logger: logs.logger) == isOn)
        #expect(logs.lines.count == errors && logs.lines.allSatisfy { $0.hasPrefix("error") && $0.contains("IRONROAD_GEAR_WEAR") })
        _ = try ServerConfiguration.fromEnvironment(environment(extra: extra))
    }

    @Test("The parts of Train are off until they are named, and a name nobody knows stops the server")
    func trainParts() throws {
        for (value, expected) in [(nil, []), ("", []), ("lift", [.lift]), ("lift, run,lockScreen", [.lift, .run, .lockScreen])]
            as [(String?, Set<TrainPart>)] {
            let extra = value.map { ["IRONROAD_TRAIN_PARTS": $0] } ?? [:]
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: extra)).trainParts == expected)
        }
        for value in ["lifts", "lift,", "Lift"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_TRAIN_PARTS": value]))
            }
        }
    }

    /// The phone can draw only the Lowlands, so nobody may be sent past them by a server that was not told to.
    @Test func regionTiersDefaultOffAndParseOnlyAnExplicitBoolean() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).regionTiersEnabled == false)
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_REGION_TIERS": "true"])).regionTiersEnabled)
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_REGION_TIERS": "yes"]))
        }
    }

    @Test func mixingDefaultsOffAndParsesOnlyAnExplicitBoolean() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).mixingEnabled == false)
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_ITEM_MIXING": "true"])).mixingEnabled)
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_ITEM_MIXING": "yes"]))
        }
    }

    @Test func theShopIsShutUnlessToldOtherwise() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).shopOpen == false)
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_SHOP_OPEN": "true"])).shopOpen)
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_SHOP_OPEN": "yes"]))
        }
    }

    @Test func energyCheckCadence() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).energyCheckIntervalSeconds == 300)
        for seconds in [0, 1, 47, 300] {
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["ENERGY_CHECK_INTERVAL_SECONDS": String(seconds)])).energyCheckIntervalSeconds == seconds)
        }
        for raw in ["-1", "1.5", "", "abc", "9999999999999999999999"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: ["ENERGY_CHECK_INTERVAL_SECONDS": raw]))
            }
        }
    }

    @Test func energyChecksDefaultOnAndExplicitDisable() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).energyChecksEnabled)
        for (value, enabled) in [("true", true), ("1", true), ("false", false), ("0", false)] {
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["ENERGY_CHECKS_ENABLED": value])).energyChecksEnabled == enabled)
        }
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["ENERGY_CHECKS_ENABLED": "yes"]))
        }
    }

    @Test func energyRulesDefaultToV2AndCanBeHeldAtV1() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).energyRulesVersion == 2)
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["ENERGY_RULES_VERSION": "1"])).energyRulesVersion == 1)
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["ENERGY_RULES_VERSION": "3"])).energyRulesVersion == 3)
        for raw in ["0", "4", "v2", ""] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: ["ENERGY_RULES_VERSION": raw]))
            }
        }
    }

    @Test("IRONROAD_SCORING_VERSION is 7 unless it says 8, and anything else refuses to boot")
    func scoringVersionSwitch() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).scoringVersion == .v7)
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_SCORING_VERSION": "7"])).scoringVersion == .v7)
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_SCORING_VERSION": "8"])).scoringVersion == .v8)
        for raw in ["0", "6", "9", "10", "v8", "8.0", " 8", "true", ""] {
            #expect(throws: ServerConfiguration.ConfigurationError.invalid(
                variable: "IRONROAD_SCORING_VERSION", reason: "must be a whole number from 7 to 8"
            ), "\(raw)") {
                try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_SCORING_VERSION": raw]))
            }
        }
    }

    /// Read off disk because the entrypoint is in the executable, which no
    /// test can import.
    @Test("Production hands the switch to the server it composes and to the XP Forecast")
    func productionPassesTheScoringVersionOn() throws {
        let entrypoint = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("game/sources/ironroad-server/Entrypoint.swift")
        let source = try String(contentsOf: entrypoint, encoding: .utf8)
        for call in ["ServerSettings(", "XPForecastService("] {
            let after = try #require(source.components(separatedBy: call).dropFirst().first, "\(call)")
            #expect(after.prefix(2_500).contains("scoringVersion: configuration.scoringVersion"), "\(call)")
        }
        // Twice in all, so neither check above found the other call's.
        #expect(source.components(separatedBy: "scoringVersion: configuration.scoringVersion").count == 3)
    }

    /// Without it the plan would read a tenth low while a shake waits, or count
    /// one that no workout will spend.
    @Test("Production tells the XP Forecast whether shakes can be drunk")
    func productionTellsTheForecastAboutShakes() throws {
        let entrypoint = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("game/sources/ironroad-server/Entrypoint.swift")
        let source = try String(contentsOf: entrypoint, encoding: .utf8)
        let store = try #require(source.components(separatedBy: "SQLiteXPForecastStore(").dropFirst().first)
        #expect(store.prefix(250).contains("mixingEnabled: configuration.mixingEnabled"))
    }

    @Test("The rival visitor is independent of the lifting and Health switches")
    func rookVisitFlag() throws {
        #expect(try !ServerConfiguration.fromEnvironment(environment()).rookVisitsEnabled)
        let on = try ServerConfiguration.fromEnvironment(environment(extra: ["ROOK_VISITS_ENABLED": "true"]))
        #expect(on.rookVisitsEnabled && !on.liftingVisitorsEnabled && !on.roadwardenEnabled)
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["ROOK_VISITS_ENABLED": "yes"]))
        }
    }

    @Test("Roadwarden requires a valid explicit opt-in independent of lifting visitors")
    func roadwardenGate() throws {
        let defaults = try ServerConfiguration.fromEnvironment(environment())
        #expect(!defaults.roadwardenEnabled)
        #expect(!defaults.liftingVisitorsEnabled)
        for (raw, expected) in [("true", true), ("TRUE", true), ("1", true), ("false", false), ("FALSE", false), ("0", false)] {
            let configuration = try ServerConfiguration.fromEnvironment(environment(extra: ["ROADWARDEN_ENABLED": raw]))
            #expect(configuration.roadwardenEnabled == expected)
            #expect(!configuration.liftingVisitorsEnabled)
        }
        let liftingOnly = try ServerConfiguration.fromEnvironment(environment(extra: ["LIFTING_VISITORS_ENABLED": "true"]))
        #expect(liftingOnly.liftingVisitorsEnabled)
        #expect(!liftingOnly.roadwardenEnabled)
        let both = try ServerConfiguration.fromEnvironment(environment(extra: [
            "ROADWARDEN_ENABLED": "true", "LIFTING_VISITORS_ENABLED": "true"
        ]))
        #expect(both.roadwardenEnabled)
        #expect(both.liftingVisitorsEnabled)
    }


    @Test("Roadwarden rejects ambiguous activation values", arguments: ["", "yes", "2", " true "])
    func invalidRoadwardenGate(_ raw: String) {
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["ROADWARDEN_ENABLED": raw]))
        }
        guard case .invalid(let variable, _) = error else {
            Issue.record("Expected an invalid Roadwarden activation value")
            return
        }
        #expect(variable == "ROADWARDEN_ENABLED")
    }

    @Test("Decay digest emission requires an explicit valid opt-in")
    func decayDigestGate() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).decayDigestEnabled == false)
        for value in ["true", "1"] {
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["DECAY_DIGEST_ENABLED": value])).decayDigestEnabled)
        }
        for value in ["false", "0"] {
            #expect(try !ServerConfiguration.fromEnvironment(environment(extra: ["DECAY_DIGEST_ENABLED": value])).decayDigestEnabled)
        }
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["DECAY_DIGEST_ENABLED": "perhaps"]))
        }
    }

    @Test("Diaries emission requires an explicit valid opt-in")
    func diariesGate() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).diariesEnabled == false)
        for value in ["true", "1"] {
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["DIARIES_ENABLED": value])).diariesEnabled)
        }
        for value in ["false", "0"] {
            #expect(try !ServerConfiguration.fromEnvironment(environment(extra: ["DIARIES_ENABLED": value])).diariesEnabled)
        }
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["DIARIES_ENABLED": "yes"]))
        }
    }

    @Test("Activity scoring stays off unless explicitly enabled, and rejects junk")
    func activityScoringFlagDefaultsOffAndRejectsJunk() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).activityScoringEnabled == false)
        for value in ["true", "TRUE", "1"] {
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["ACTIVITY_SCORING_ENABLED": value])).activityScoringEnabled)
        }
        for value in ["false", "FALSE", "0"] {
            #expect(try !ServerConfiguration.fromEnvironment(environment(extra: ["ACTIVITY_SCORING_ENABLED": value])).activityScoringEnabled)
        }
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["ACTIVITY_SCORING_ENABLED": "yes"]))
        }
        guard case .invalid(let variable, _) = error else {
            Issue.record("Expected an invalid activity scoring activation value")
            return
        }
        #expect(variable == "ACTIVITY_SCORING_ENABLED")
    }

    @Test("Lifting visitors stay off until explicitly enabled")
    func liftingVisitorGate() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).liftingVisitorsEnabled == false)
        for value in ["true", "TRUE", "1"] {
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["LIFTING_VISITORS_ENABLED": value])).liftingVisitorsEnabled)
        }
        for value in ["false", "0"] {
            #expect(try !ServerConfiguration.fromEnvironment(environment(extra: ["LIFTING_VISITORS_ENABLED": value])).liftingVisitorsEnabled)
        }
        for value in ["yes", ""] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: ["LIFTING_VISITORS_ENABLED": value]))
            }
        }
    }

    @Test("The Health visitors stay off until explicitly enabled, whatever the other visitors do")
    func healthVisitorGate() throws {
        let others = try ServerConfiguration.fromEnvironment(environment(extra: [
            "ROADWARDEN_ENABLED": "true", "LIFTING_VISITORS_ENABLED": "true"
        ]))
        #expect(!others.healthVisitorsEnabled)
        let alone = try ServerConfiguration.fromEnvironment(environment(extra: ["HEALTH_VISITORS_ENABLED": "true"]))
        #expect(alone.healthVisitorsEnabled && !alone.roadwardenEnabled && !alone.liftingVisitorsEnabled)
        for value in ["yes", ""] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: ["HEALTH_VISITORS_ENABLED": value]))
            }
        }
    }

    @Test("The lift history importer defaults to on, unlike every other opt-in flag")
    func liftHistoryImportGate() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).liftHistoryImportEnabled == true)
        for value in ["true", "TRUE", "1"] {
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_LIFT_HISTORY_IMPORT": value])).liftHistoryImportEnabled)
        }
        for value in ["false", "0"] {
            #expect(try !ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_LIFT_HISTORY_IMPORT": value])).liftHistoryImportEnabled)
        }
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_LIFT_HISTORY_IMPORT": "maybe"]))
        }
    }


    @Test("Source discovery defaults to five minutes and accepts its disable and bound values")
    func workoutImportCadence() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).workoutImportIntervalSeconds == 300)
        for seconds in [0, 30, 300, 86_400] {
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: [
                "IRONROAD_IMPORT_INTERVAL_SECONDS": String(seconds)
            ])).workoutImportIntervalSeconds == seconds)
        }
    }

    @Test("Invalid source discovery cadence refuses boot", arguments: ["", "-1", "1", "29", "86401", "NaN", "1.5"])
    func invalidWorkoutImportCadence(value: String) {
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_IMPORT_INTERVAL_SECONDS": value]))
        }
        guard case .invalid(let variable, _) = error else {
            Issue.record("Expected an invalid import interval")
            return
        }
        #expect(variable == "IRONROAD_IMPORT_INTERVAL_SECONDS")
    }

    @Test("Unknown or blank workout XP policies refuse to boot", arguments: ["", " ", "neutral", "immediateneutral"])
    func unknownWorkoutXPPolicyRejected(_ raw: String) {
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: [
                "WORKOUT_XP_FINALIZATION_POLICY": raw
            ]))
        }
        guard case .invalid(let variable, _) = error else {
            Issue.record("Expected policy configuration rejection")
            return
        }
        #expect(variable == "WORKOUT_XP_FINALIZATION_POLICY")
    }

    @Test("Workout XP policy defaults to evidence and accepts each exact configured value")
    func workoutXPPolicy() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).workoutXPFinalizationPolicy == .energyEvidence)
        for policy in WorkoutXPFinalizationPolicy.allCases {
            let configuration = try ServerConfiguration.fromEnvironment(environment(extra: [
                "WORKOUT_XP_FINALIZATION_POLICY": policy.rawValue
            ]))
            #expect(configuration.workoutXPFinalizationPolicy == policy)
            #expect(configuration.energyXPGracePeriodSeconds == 86_400)
        }
    }

    @Test("A complete environment produces a configuration with sensible defaults")
    func defaults() throws {
        let configuration = try ServerConfiguration.fromEnvironment(environment())

        #expect(configuration.hevyAPIKey == "hevy-key")
        #expect(configuration.webhookSecret == strongSecret)
        #expect(configuration.bodyMassKilograms == 80)
        #expect(configuration.readAPIKey == strongReadKey)
        #expect(configuration.appWriteAPIKey == strongWriteKey)
        #expect(configuration.notificationWriteAPIKey == strongNotificationKey)
        #expect(configuration.pushEnabled == false)
        #expect(configuration.apnsTeamID == nil)
        #expect(configuration.apnsKeyID == nil)
        #expect(configuration.apnsPrivateKeyPEM == nil)
        #expect(configuration.pushBatchSize == 20)
        #expect(configuration.pushPollIntervalSeconds == 2)
        #expect(configuration.pushLeaseTTLSeconds == 30)
        #expect(configuration.pushMaximumConcurrency == 4)
        #expect(configuration.pushMaximumAttempts == 20)
        #expect(configuration.pushShutdownTimeoutSeconds == 10)
        #expect(configuration.databasePath == "./ironroad.sqlite")
        #expect(configuration.failedIngestRetryIntervalSeconds == 300)
        #expect(configuration.energyXPGracePeriodSeconds == 86_400)
        #expect(configuration.workoutReconciliationIntervalSeconds == 21_600)
        #expect(configuration.shopRules == ShopRules(
            rotatingGearCount: 3, rotationSeconds: 86_400, buyPriceMultiplier: 4
        ))
        #expect(configuration.journeyNodeRules == JourneyNodeRules(eventLampPerMille: 500))
        #expect(configuration.port == 8080)
        #expect(configuration.webhookPath == "/webhooks/hevy")
        // Loopback would make the server unreachable from outside a container.
        #expect(configuration.host == "0.0.0.0")
    }

    @Test("A missing Hevy key refuses to boot")
    func missingAPIKey() {
        // The alternative is a server that answers 200 to every delivery and
        // scores nothing — the silent failure the spec forbids.
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(key: nil))
        }
        guard case .missing(let variable, _) = error else {
            Issue.record("Expected .missing, got \(String(describing: error))")
            return
        }
        #expect(variable == "HEVY_API_KEY")
    }

    @Test("A missing webhook secret refuses to boot")
    func missingSecret() {
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(secret: nil))
        }
        guard case .missing(let variable, _) = error else {
            Issue.record("Expected .missing, got \(String(describing: error))")
            return
        }
        #expect(variable == "HEVY_WEBHOOK_SECRET")
    }

    @Test("Without Hevy no key is needed, and nobody knows the secret of its webhook")
    func withoutHevy() throws {
        let bare = environment(key: nil, secret: nil, extra: ["IRONROAD_HEVY": "false"])
        let configuration = try ServerConfiguration.fromEnvironment(bare)
        #expect(configuration.hevyAPIKey == nil)
        #expect(try configuration.webhookSecret != ServerConfiguration.fromEnvironment(bare).webhookSecret)
        #expect(WebhookAuthenticator.validateSecretStrength(configuration.webhookSecret) == [])
        // Nor is a key that is there used.
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_HEVY": "0"])).hevyAPIKey == nil)
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["IRONROAD_HEVY": "maybe"]))
        }
    }

    @Test("A blank value counts as missing")
    func blankIsMissing() {
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(key: "   "))
        }
    }

    @Test("A weak webhook secret refuses to boot")
    func weakSecretRejected() {
        // This is the value that gets set to something short during setup and
        // never revisited, on a public endpoint where forged ingest is
        // permanent.
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(secret: "Bearer myauthtoken"))
        }
        guard case .weakWebhookSecret = error else {
            Issue.record("Expected .weakWebhookSecret, got \(String(describing: error))")
            return
        }
    }

    @Test("A weak secret can be allowed explicitly, for local work")
    func weakSecretOverride() throws {
        let configuration = try ServerConfiguration.fromEnvironment(
            environment(secret: "Bearer myauthtoken", extra: ["ALLOW_WEAK_WEBHOOK_SECRET": "1"])
        )
        #expect(configuration.webhookSecret == "Bearer myauthtoken")
    }

    @Test("PORT is read when set", arguments: [("3000", 3_000), ("80", 80)])
    func portIsRead(raw: String, expected: Int) throws {
        let configuration = try ServerConfiguration.fromEnvironment(
            environment(extra: ["PORT": raw])
        )
        #expect(configuration.port == expected)
    }

    @Test("A nonsense PORT is rejected", arguments: ["", "eighty", "0", "70000", "-1"])
    func badPortRejected(raw: String) {
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["PORT": raw]))
        }
    }

    @Test("The failed-ingest retry interval is configurable and bounded")
    func failedIngestRetryInterval() throws {
        let configured = try ServerConfiguration.fromEnvironment(
            environment(extra: ["FAILED_INGEST_RETRY_INTERVAL_SECONDS": "90"])
        )
        #expect(configured.failedIngestRetryIntervalSeconds == 90)

        for value in ["", "quickly", "0", "29", "86401", "-1"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(
                    environment(extra: ["FAILED_INGEST_RETRY_INTERVAL_SECONDS": value])
                )
            }
        }
    }

    @Test("The Energy XP grace period is configurable and bounded")
    func energyXPGracePeriod() throws {
        let configured = try ServerConfiguration.fromEnvironment(
            environment(extra: ["ENERGY_XP_GRACE_PERIOD_SECONDS": "7200"])
        )
        #expect(configured.energyXPGracePeriodSeconds == 7_200)

        for value in ["", "later", "0", "59", "604801", "-1"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(
                    environment(extra: ["ENERGY_XP_GRACE_PERIOD_SECONDS": value])
                )
            }
        }
    }

    @Test("The workout reconciliation interval is configurable, bounded, and can be disabled")
    func workoutReconciliationInterval() throws {
        let configured = try ServerConfiguration.fromEnvironment(
            environment(extra: ["IRONROAD_RECONCILE_INTERVAL_SECONDS": "3600"])
        )
        #expect(configured.workoutReconciliationIntervalSeconds == 3_600)

        // Zero is the documented disable switch, not a value the bounded
        // range should ever reject.
        let disabled = try ServerConfiguration.fromEnvironment(
            environment(extra: ["IRONROAD_RECONCILE_INTERVAL_SECONDS": "0"])
        )
        #expect(disabled.workoutReconciliationIntervalSeconds == 0)

        for value in ["", "later", "1", "299", "604801", "-1"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(
                    environment(extra: ["IRONROAD_RECONCILE_INTERVAL_SECONDS": value])
                )
            }
        }
    }

    @Test("The activity settlement sweep defaults to five minutes and zero disables it")
    func activitySettlementIntervalDefaultsToFiveMinutesAndZeroDisables() throws {
        let defaults = try ServerConfiguration.fromEnvironment(environment())
        #expect(defaults.activitySettlementIntervalSeconds == 300)

        let configured = try ServerConfiguration.fromEnvironment(
            environment(extra: ["ACTIVITY_SETTLEMENT_INTERVAL_SECONDS": "600"])
        )
        #expect(configured.activitySettlementIntervalSeconds == 600)

        // Zero is the documented disable switch, not a value the bounded
        // range should ever reject.
        let disabled = try ServerConfiguration.fromEnvironment(
            environment(extra: ["ACTIVITY_SETTLEMENT_INTERVAL_SECONDS": "0"])
        )
        #expect(disabled.activitySettlementIntervalSeconds == 0)

        for value in ["", "later", "1", "59", "86401", "-1"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(
                    environment(extra: ["ACTIVITY_SETTLEMENT_INTERVAL_SECONDS": value])
                )
            }
        }
    }

    @Test("The shop's rotating gear count is configurable and bounded 1...20")
    func shopRotatingGearCountIsConfigurableAndBounded() throws {
        let configured = try ServerConfiguration.fromEnvironment(
            environment(extra: ["IRONROAD_SHOP_ROTATING_GEAR_COUNT": "5"])
        )
        #expect(configured.shopRules.rotatingGearCount == 5)

        for bound in ["1", "20"] {
            let atBound = try ServerConfiguration.fromEnvironment(
                environment(extra: ["IRONROAD_SHOP_ROTATING_GEAR_COUNT": bound])
            )
            #expect(atBound.shopRules.rotatingGearCount == Int(bound))
        }

        for value in ["", "many", "0", "21", "-1"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(
                    environment(extra: ["IRONROAD_SHOP_ROTATING_GEAR_COUNT": value])
                )
            }
        }
    }

    @Test("The shop's rotation period is configurable and bounded 3,600...604,800 seconds")
    func shopRotationSecondsIsConfigurableAndBounded() throws {
        let configured = try ServerConfiguration.fromEnvironment(
            environment(extra: ["IRONROAD_SHOP_ROTATION_SECONDS": "7200"])
        )
        #expect(configured.shopRules.rotationSeconds == 7_200)

        for bound: (String, Double) in [("3600", 3_600), ("604800", 604_800)] {
            let atBound = try ServerConfiguration.fromEnvironment(
                environment(extra: ["IRONROAD_SHOP_ROTATION_SECONDS": bound.0])
            )
            #expect(atBound.shopRules.rotationSeconds == bound.1)
        }

        for value in ["", "a day", "3599", "604801", "-1"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(
                    environment(extra: ["IRONROAD_SHOP_ROTATION_SECONDS": value])
                )
            }
        }
    }

    @Test("The shop's buy price multiplier is configurable and bounded 1...100")
    func shopBuyPriceMultiplierIsConfigurableAndBounded() throws {
        let configured = try ServerConfiguration.fromEnvironment(
            environment(extra: ["IRONROAD_SHOP_BUY_PRICE_MULTIPLIER": "7"])
        )
        #expect(configured.shopRules.buyPriceMultiplier == 7)

        for bound in ["1", "100"] {
            let atBound = try ServerConfiguration.fromEnvironment(
                environment(extra: ["IRONROAD_SHOP_BUY_PRICE_MULTIPLIER": bound])
            )
            #expect(atBound.shopRules.buyPriceMultiplier == Int(bound))
        }

        for value in ["", "quadruple", "0", "101", "-1"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(
                    environment(extra: ["IRONROAD_SHOP_BUY_PRICE_MULTIPLIER": value])
                )
            }
        }
    }

    @Test("The event node's lamp chance is configurable and bounded 0...1,000 per mille")
    func journeyEventLampPerMilleIsConfigurableAndBounded() throws {
        let configured = try ServerConfiguration.fromEnvironment(
            environment(extra: ["IRONROAD_JOURNEY_EVENT_LAMP_PER_MILLE": "250"])
        )
        #expect(configured.journeyNodeRules.eventLampPerMille == 250)

        for bound in ["0", "1000"] {
            let atBound = try ServerConfiguration.fromEnvironment(
                environment(extra: ["IRONROAD_JOURNEY_EVENT_LAMP_PER_MILLE": bound])
            )
            #expect(atBound.journeyNodeRules.eventLampPerMille == Int(bound))
        }

        for value in ["", "half", "-1", "1001"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(
                    environment(extra: ["IRONROAD_JOURNEY_EVENT_LAMP_PER_MILLE": value])
                )
            }
        }
    }

    @Test("A webhook path must be rooted")
    func webhookPathMustBeRooted() {
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(
                environment(extra: ["HEVY_WEBHOOK_PATH": "webhooks/hevy"])
            )
        }
    }

    @Test("The webhook path can be overridden")
    func webhookPathOverride() throws {
        let configuration = try ServerConfiguration.fromEnvironment(
            environment(extra: ["HEVY_WEBHOOK_PATH": "/hooks/x9f2"])
        )
        #expect(configuration.webhookPath == "/hooks/x9f2")
    }

    @Test("Body mass is required and must be a positive weight")
    func bodyMassRequired() {
        var withoutBodyMass = environment()
        withoutBodyMass["BODY_MASS_KG"] = nil
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(withoutBodyMass)
        }

        for value in ["0", "-1", "heavy", "nan", "infinity"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: ["BODY_MASS_KG": value]))
            }
        }
    }

    @Test("A valid body mass, read key and database path are read")
    func scoringConfigurationIsRead() throws {
        let configuration = try ServerConfiguration.fromEnvironment(environment(extra: [
            "BODY_MASS_KG": "82.5",
            "READ_API_KEY": strongReadKey,
            "DATABASE_PATH": "/data/ironroad.sqlite"
        ]))

        #expect(configuration.bodyMassKilograms == 82.5)
        #expect(configuration.readAPIKey == strongReadKey)
        #expect(configuration.databasePath == "/data/ironroad.sqlite")
    }

    @Test("The read key is required, strong and separate from the webhook secret")
    func readKeyIsProtected() {
        var withoutReadKey = environment()
        withoutReadKey["READ_API_KEY"] = nil
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(withoutReadKey)
        }
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["READ_API_KEY": "short-key"]))
        }
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["READ_API_KEY": strongSecret]))
        }
    }

    @Test("The app write key is required, strong, and separate")
    func appWriteKeyIsProtected() {
        var missing = environment()
        missing["APP_WRITE_API_KEY"] = nil
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(missing)
        }
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: [
                "APP_WRITE_API_KEY": "short"
            ]))
        }
        for duplicate in [strongReadKey, strongSecret] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: [
                    "APP_WRITE_API_KEY": duplicate
                ]))
            }
        }
    }

    @Test("The notification write key is mandatory, strong, and pairwise distinct")
    func notificationWriteKeyIsProtected() {
        var missing = environment()
        missing["NOTIFICATION_WRITE_API_KEY"] = nil
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(missing)
        }
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: [
                "NOTIFICATION_WRITE_API_KEY": "short"
            ]))
        }
        for duplicate in [strongReadKey, strongWriteKey, strongSecret, "hevy-key"] {
            let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: [
                    "NOTIFICATION_WRITE_API_KEY": duplicate
                ]))
            }
            #expect(!String(describing: error).contains(strongNotificationKey))
        }
        for (variable, duplicate) in [
            ("READ_API_KEY", "hevy-key"),
            ("APP_WRITE_API_KEY", "hevy-key")
        ] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: [
                    variable: duplicate
                ]))
            }
        }
    }

    @Test("The content-publish key is optional, but strong and distinct when set")
    func contentPublishKeyIsOptionalButProtected() throws {
        // Absent entirely: boot succeeds, publishing stays unavailable.
        let withoutKey = try ServerConfiguration.fromEnvironment(environment())
        #expect(withoutKey.contentPublishAPIKey == nil)

        let strongPublishKey = "publish-key-7c3a92d15e08b46f8ac1de70b95c4f21"
        let configured = try ServerConfiguration.fromEnvironment(environment(extra: [
            "CONTENT_PUBLISH_API_KEY": strongPublishKey
        ]))
        #expect(configured.contentPublishAPIKey == strongPublishKey)

        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: [
                "CONTENT_PUBLISH_API_KEY": "short"
            ]))
        }
        for duplicate in [strongReadKey, strongWriteKey, strongNotificationKey, strongSecret, "hevy-key"] {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: [
                    "CONTENT_PUBLISH_API_KEY": duplicate
                ]))
            }
        }
    }

    @Test("The operator key is optional, but strong and distinct when set")
    func operatorKeyIsOptionalButProtected() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).operatorAPIKey == nil)
        // A Fly secret set to nothing means "not set", as it does for the
        // publishing key, and must not stop the server starting.
        for blank in ["", "   ", "\n"] {
            #expect(try ServerConfiguration.fromEnvironment(environment(extra: ["OPERATOR_API_KEY": blank])).operatorAPIKey == nil)
        }

        let strongPublishKey = "publish-key-7c3a92d15e08b46f8ac1de70b95c4f21"
        let strongOperatorKey = "operator-key-2b7d90e4c81f45a6b39c06fd17e85a42"
        let configured = try ServerConfiguration.fromEnvironment(environment(extra: [
            "CONTENT_PUBLISH_API_KEY": strongPublishKey, "OPERATOR_API_KEY": strongOperatorKey
        ]))
        #expect(configured.operatorAPIKey == strongOperatorKey)
        #expect(configured.contentPublishAPIKey == strongPublishKey)

        let tooShort = String(strongOperatorKey.prefix(31))
        for weak in ["short", tooShort, String(repeating: "abc", count: 20)] {
            let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: ["OPERATOR_API_KEY": weak]))
            }
            #expect(error == .invalid(variable: "OPERATOR_API_KEY", reason: "must be a random value of at least 32 characters"))
        }
        // Long enough to be refused for being the same and for nothing else.
        let strongHevyKey = "hevy-key-1f8e62b70c4d49a5b3e7d0962ca4f518"
        for duplicate in [strongReadKey, strongWriteKey, strongNotificationKey, strongPublishKey, strongSecret, strongHevyKey] {
            let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(key: strongHevyKey, extra: [
                    "CONTENT_PUBLISH_API_KEY": strongPublishKey, "OPERATOR_API_KEY": duplicate
                ]))
            }
            let message = String(describing: error)
            #expect(message.contains("must be different from every other configured credential"))
            #expect(!message.contains(duplicate))
        }
    }

    // MARK: Signing in

    private static let publicURL = "https://ironroad.fly.dev"

    /// The setting a refusal names. A refusal must never repeat a value, which
    /// may be a secret in the wrong place.
    private func refused(_ environment: [String: String], _ comment: Comment? = nil) -> String? {
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self, comment) {
            try ServerConfiguration.fromEnvironment(environment)
        }
        switch error {
        case .invalid(let variable, _), .missing(let variable, _): return variable
        case .weakWebhookSecret, nil: return nil
        }
    }

    @Test("Sign-in is off and the shared keys are on unless a setting says otherwise")
    func signInDefaults() throws {
        let configuration = try ServerConfiguration.fromEnvironment(environment())
        #expect(configuration.signIn == .off)
        #expect(configuration.publicURL == nil)
        #expect(configuration.readAPIKey == strongReadKey)
        #expect(configuration.appWriteAPIKey == strongWriteKey)
        #expect(configuration.notificationWriteAPIKey == strongNotificationKey)
        #expect(configuration.ownersReadKey == strongReadKey)
    }

    @Test("Every way of running sign-in, with the shared keys and without them", arguments: [
        ("off", "true", SignInMode.off, true), ("owner", "true", .owner, true), ("Owner", "TRUE", .owner, true),
        ("closed", "1", .closed, true), ("owner", "false", .owner, false), ("friends", "false", .friends, false),
        ("closed", "0", .closed, false)
    ])
    func signInSettings(signIn: String, sharedKeys: String, mode: SignInMode, sharedKeysAreOn: Bool) throws {
        let configuration = try ServerConfiguration.fromEnvironment(environment(extra: [
            "IRONROAD_SIGN_IN": signIn, "IRONROAD_SHARED_KEYS": sharedKeys, "IRONROAD_PUBLIC_URL": Self.publicURL
        ]))
        #expect(configuration.signIn == mode)
        #expect(configuration.publicURL == Self.publicURL)
        #expect(configuration.readAPIKey == (sharedKeysAreOn ? strongReadKey : nil))
        #expect(configuration.appWriteAPIKey == (sharedKeysAreOn ? strongWriteKey : nil))
        #expect(configuration.notificationWriteAPIKey == (sharedKeysAreOn ? strongNotificationKey : nil))
        #expect(configuration.ownersReadKey == strongReadKey)
    }

    @Test("A server nobody could use, or that friends could not use safely, does not start", arguments: [
        ("nobody can get in", ["IRONROAD_SHARED_KEYS": "false"], "IRONROAD_SIGN_IN"),
        ("friends beside keys that open the owner's record", ["IRONROAD_SIGN_IN": "friends"], "IRONROAD_SIGN_IN"),
        ("anybody beside keys that open the owner's record", ["IRONROAD_SIGN_IN": "open"], "IRONROAD_SIGN_IN"),
        ("owner, with no address", ["IRONROAD_SIGN_IN": "owner", "IRONROAD_PUBLIC_URL": nil], "IRONROAD_PUBLIC_URL"),
        ("closed, with no address", ["IRONROAD_SIGN_IN": "closed", "IRONROAD_PUBLIC_URL": " "], "IRONROAD_PUBLIC_URL"),
        ("friends, with no address",
         ["IRONROAD_SIGN_IN": "friends", "IRONROAD_SHARED_KEYS": "false", "IRONROAD_PUBLIC_URL": nil], "IRONROAD_PUBLIC_URL"),
        ("a blank sign-in setting", ["IRONROAD_SIGN_IN": ""], "IRONROAD_SIGN_IN"),
        ("an unknown sign-in setting", ["IRONROAD_SIGN_IN": "on"], "IRONROAD_SIGN_IN"),
        ("a sign-in setting with a space", ["IRONROAD_SIGN_IN": "owner "], "IRONROAD_SIGN_IN"),
        ("a blank shared keys setting", ["IRONROAD_SHARED_KEYS": ""], "IRONROAD_SHARED_KEYS"),
        ("an unknown shared keys setting", ["IRONROAD_SHARED_KEYS": "off"], "IRONROAD_SHARED_KEYS")
    ] as [(String, [String: String?], String)])
    func signInRefusals(name: String, changes: [String: String?], variable: String) {
        var values = environment(extra: ["IRONROAD_PUBLIC_URL": Self.publicURL])
        for (key, value) in changes { values[key] = value }
        #expect(refused(values, "\(name)") == variable)
    }

    /// The phone signs in to this exact text, so one that differs at all would
    /// refuse everybody.
    @Test("The server's own address is https and a name, with nothing after it", arguments: [
        ("https://ironroad.fly.dev", true), ("https://ironroad-dev.fly.dev", true), ("https://192.168.1.20:8443", true),
        ("http://ironroad.fly.dev", false), ("https://ironroad.fly.dev/", false), ("https://ironroad.fly.dev/auth", false),
        ("https://ironroad.fly.dev?", false), ("https://ironroad.fly.dev#top", false), ("https://Ironroad.fly.dev", false),
        ("HTTPS://ironroad.fly.dev", false), ("https://name:secret@ironroad.fly.dev", false), ("https://ironroad.fly.dev:", false),
        (" https://ironroad.fly.dev", false), ("https://iron road.fly.dev", false), ("https://", false), ("ironroad.fly.dev", false)
    ])
    func publicAddress(address: String, isAccepted: Bool) throws {
        // Checked whenever it is set, so a slip shows before sign-in is on.
        for signIn in ["off", "owner"] {
            let values = environment(extra: ["IRONROAD_SIGN_IN": signIn, "IRONROAD_PUBLIC_URL": address])
            if isAccepted {
                #expect(try ServerConfiguration.fromEnvironment(values).publicURL == address)
            } else {
                #expect(refused(values, "\(address)") == "IRONROAD_PUBLIC_URL")
            }
        }
    }

    @Test("With the shared keys off none of the three is needed, and a read key left behind serves only the owner's account")
    func sharedKeysOff() throws {
        var values = environment(extra: [
            "IRONROAD_SIGN_IN": "owner", "IRONROAD_SHARED_KEYS": "false", "IRONROAD_PUBLIC_URL": Self.publicURL
        ])
        // The Fly secrets are deleted one by one, some time after the switch.
        for deleted in [nil, "APP_WRITE_API_KEY", "NOTIFICATION_WRITE_API_KEY", "READ_API_KEY"] {
            if let deleted { values[deleted] = nil }
            let configuration = try ServerConfiguration.fromEnvironment(values)
            #expect(configuration.readAPIKey == nil)
            #expect(configuration.appWriteAPIKey == nil)
            #expect(configuration.notificationWriteAPIKey == nil)
            #expect(configuration.ownersReadKey == values["READ_API_KEY"])
        }
        // A secret set to nothing is not a key, and half a key would give the
        // owner's files the wrong name.
        values["READ_API_KEY"] = " "
        #expect(try ServerConfiguration.fromEnvironment(values).ownersReadKey == nil)
        values["READ_API_KEY"] = String(strongReadKey.prefix(20))
        #expect(refused(values) == "READ_API_KEY")
    }

    /// `irk1_` is what sends a key to be looked up among the players' own, and
    /// `irw1_` among their Watches'.
    @Test("No configured key may begin like a player's own or a Watch's", arguments: [
        "READ_API_KEY", "APP_WRITE_API_KEY", "NOTIFICATION_WRITE_API_KEY", "CONTENT_PUBLISH_API_KEY", "OPERATOR_API_KEY",
        "HEVY_WEBHOOK_SECRET"
    ], ["irk1_", "irw1_"])
    func keyThatLooksLikeAPlayers(variable: String, prefix: String) {
        var values = environment()
        values[variable] = prefix + "8f2b41c07e9d4a6583ba1e7c9d05f3a26f2a9c31"
        #expect(refused(values) == variable)
        // Not even for local work, where a weak secret may be allowed.
        values["ALLOW_WEAK_WEBHOOK_SECRET"] = "1"
        let error = #expect(throws: ServerConfiguration.ConfigurationError.self) { try ServerConfiguration.fromEnvironment(values) }
        #expect(error.map { "\($0)" }?.contains("8f2b41c0") == false)
    }

    /// A server that started with half a secret would seal keys it could never
    /// open again, so it does not start. One with none takes nobody's key.
    @Test("What seals players' Hevy keys is optional, and exactly 32 random bytes when it is set")
    func hevyKeySecret() throws {
        let name = "HEVY_KEY_ENCRYPTION_KEY_BASE64"
        for unset in [environment(), environment(extra: [name: ""]), environment(extra: [name: " \n"])] {
            #expect(try ServerConfiguration.fromEnvironment(unset).hevyKeyVault == nil)
        }
        let secret = Data((0..<32).map { UInt8($0 * 7 % 251) }).base64EncodedString()
        #expect(try ServerConfiguration.fromEnvironment(environment(extra: [name: secret + "\n"])).hevyKeyVault != nil)

        let short = Data((0..<31).map { UInt8($0) }).base64EncodedString()
        for wrong in ["not base64 at all!", short, Data(repeating: 7, count: 32).base64EncodedString()] {
            let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: [name: wrong]))
            }
            let message = String(describing: error)
            #expect(message.contains(name) && !message.contains(wrong))
        }
    }

    /// The one way back for every Watch at once, so a slip in it must not pass
    /// for either answer.
    @Test("Watch keys are on unless the setting says otherwise, and the live server has them on")
    func watchKeys() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).watchKeysEnabled)
        for (value, expected) in [("true", true), ("TRUE", true), ("1", true), ("false", false), ("False", false), ("0", false)] {
            let values = environment(extra: ["WATCH_KEYS_ENABLED": value])
            #expect(try ServerConfiguration.fromEnvironment(values).watchKeysEnabled == expected)
        }
        for value in ["", "off", "no", "false "] {
            #expect(refused(environment(extra: ["WATCH_KEYS_ENABLED": value]), "\(value)") == "WATCH_KEYS_ENABLED")
        }
        #expect(try productionEnvironment()["WATCH_KEYS_ENABLED"] == "true")
    }

    @Test("Push startup obeys the disabled and enabled credential truth table")
    func pushTruthTable() throws {
        let disabled = try ServerConfiguration.fromEnvironment(environment(extra: [
            "PUSH_ENABLED": "false",
            "APNS_TEAM_ID": "ignored",
            "APNS_KEY_ID": "ignored",
            "APNS_PRIVATE_KEY_BASE64": "not base64"
        ]))
        #expect(!disabled.pushEnabled)
        #expect(disabled.apnsTeamID == nil)
        #expect(disabled.apnsPrivateKeyPEM == nil)

        for missingVariable in [
            "APNS_TEAM_ID", "APNS_KEY_ID", "APNS_PRIVATE_KEY_BASE64"
        ] {
            var enabled = environment(extra: [
                "PUSH_ENABLED": "true",
                "APNS_TEAM_ID": "TEAM123",
                "APNS_KEY_ID": "KEY123",
                "APNS_PRIVATE_KEY_BASE64": "cHJpdmF0ZSBrZXk="
            ])
            enabled[missingVariable] = nil
            let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(enabled)
            }
            guard case .missing(let variable, _) = error else {
                Issue.record("Expected missing APNs variable")
                continue
            }
            #expect(variable == missingVariable)
        }

        let enabled = try ServerConfiguration.fromEnvironment(environment(extra: [
            "PUSH_ENABLED": "1",
            "APNS_TEAM_ID": "TEAM123",
            "APNS_KEY_ID": "KEY123",
            "APNS_PRIVATE_KEY_BASE64": "cHJpdmF0ZSBrZXk="
        ]))
        #expect(enabled.pushEnabled)
        #expect(enabled.apnsTeamID == "TEAM123")
        #expect(enabled.apnsKeyID == "KEY123")
        #expect(enabled.apnsPrivateKeyPEM == "private key")

        for invalidPrivateKey in ["not-base64", "/w=="] {
            let error = #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: [
                    "PUSH_ENABLED": "true",
                    "APNS_TEAM_ID": "TEAM123",
                    "APNS_KEY_ID": "KEY123",
                    "APNS_PRIVATE_KEY_BASE64": invalidPrivateKey
                ]))
            }
            #expect(!String(describing: error).contains(invalidPrivateKey))
        }
    }

    @Test("The key for having Apple forget a player is whole or not there at all, and is never repeated in an error")
    func appleRemovalKey() throws {
        #expect(try ServerConfiguration.fromEnvironment(environment()).appleRemovalKey == nil)
        let pem = P256.Signing.PrivateKey().pemRepresentation
        let whole = environment(extra: [
            "APNS_TEAM_ID": "TEAM123", "APPLE_SIGN_IN_KEY_ID": "KEY456",
            "APPLE_SIGN_IN_PRIVATE_KEY_BASE64": Data(pem.utf8).base64EncodedString()
        ])
        let key = try #require(try ServerConfiguration.fromEnvironment(whole).appleRemovalKey)
        #expect(key == (try AppleRemoval.Key(teamID: "TEAM123", keyID: "KEY456", privateKeyPEM: pem)))
        for missing in ["APNS_TEAM_ID", "APPLE_SIGN_IN_KEY_ID", "APPLE_SIGN_IN_PRIVATE_KEY_BASE64"] {
            var part = whole
            part[missing] = nil
            #expect(refused(part, "without \(missing)") == missing)
        }
        for bad in ["not base64", Data("not a key".utf8).base64EncodedString()] {
            let values = whole.merging(["APPLE_SIGN_IN_PRIVATE_KEY_BASE64": bad]) { $1 }
            let error = #expect(throws: ServerConfiguration.ConfigurationError.self) { try ServerConfiguration.fromEnvironment(values) }
            #expect(error.map { "\($0)" }?.contains(bad) == false)
        }
    }

    @Test("Push worker tuning accepts only its pinned ranges")
    func pushTuning() throws {
        let configured = try ServerConfiguration.fromEnvironment(environment(extra: [
            "PUSH_BATCH_SIZE": "100",
            "PUSH_POLL_INTERVAL_SECONDS": "0.25",
            "PUSH_LEASE_TTL_SECONDS": "300",
            "PUSH_MAX_CONCURRENCY": "16",
            "PUSH_MAX_ATTEMPTS": "100",
            "PUSH_SHUTDOWN_TIMEOUT_SECONDS": "60"
        ]))
        #expect(configured.pushBatchSize == 100)
        #expect(configured.pushPollIntervalSeconds == 0.25)
        #expect(configured.pushLeaseTTLSeconds == 300)
        #expect(configured.pushMaximumConcurrency == 16)
        #expect(configured.pushMaximumAttempts == 100)
        #expect(configured.pushShutdownTimeoutSeconds == 60)

        let invalid: [(String, String)] = [
            ("PUSH_BATCH_SIZE", "101"),
            ("PUSH_POLL_INTERVAL_SECONDS", "0.24"),
            ("PUSH_LEASE_TTL_SECONDS", "4.9"),
            ("PUSH_MAX_CONCURRENCY", "17"),
            ("PUSH_MAX_ATTEMPTS", "0"),
            ("PUSH_SHUTDOWN_TIMEOUT_SECONDS", "61"),
            ("PUSH_ENABLED", "perhaps")
        ]
        for (key, value) in invalid {
            #expect(throws: ServerConfiguration.ConfigurationError.self) {
                try ServerConfiguration.fromEnvironment(environment(extra: [key: value]))
            }
        }
    }

    @Test("A malformed heartbeat address never stops the server from starting", arguments: ["", "http://example.com", "?"])
    func heartbeatAddressNeverStopsTheServer(value: String) throws {
        _ = try ServerConfiguration.fromEnvironment(environment(extra: ["HEALTH_HEARTBEAT_URL": value]))
    }

    @Test("An explicitly blank database path is rejected")
    func blankDatabasePathRejected() {
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: ["DATABASE_PATH": "   "]))
        }
    }
}

@Suite("Per-user body mass")
struct BodyMassPerUserTests {
    private func configuration() throws -> ServerConfiguration {
        try ServerConfiguration.fromEnvironment([
            "HEVY_API_KEY": "hevy-key",
            "HEVY_WEBHOOK_SECRET": "Bearer 7Kq2xVn4Pz9LmR6tWc3JhY8bDs5FgAe1Uo0i",
            "READ_API_KEY": "9Zb4Nq7Xm2Kd8Rt5Vw3Yc6Jf1Hp0LsGe2Ui7Ao",
            "APP_WRITE_API_KEY": "4Tg8Mv2Qx7Bn5Kc9Wr3Zd6Yj1Fs0HlPi3Ea6Ou",
            "NOTIFICATION_WRITE_API_KEY": "6Rk1Cw9Ft4Xz7Mb2Ne5Ju8Hq3Vd0SgYp2Li5Ao",
            "BODY_MASS_KG": "82.5"
        ])
    }

    @Test("The owner's body mass comes from the configured value")
    func ownerMassIsConfigured() throws {
        #expect(try configuration().bodyMassKilograms(for: .owner) == 82.5)
    }

    @Test("Nobody else is given the owner's body mass, nor a zero in its place")
    func nobodyElsesMassIsConfigured() throws {
        #expect(try configuration().bodyMassKilograms(for: UserID("second")) == nil)
    }
}
