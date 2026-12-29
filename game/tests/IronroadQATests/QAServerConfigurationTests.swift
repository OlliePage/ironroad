import Foundation
import Testing
import IronroadCore
import IronroadServer

@testable import IronroadQA

// Reuses the same strong values `ServerConfigurationTests` uses, so a
// credential that is strong enough for production is also strong enough
// here — the whole point of delegating rather than restating the rules.
private let strongSecret = "Bearer 6f2a9c31d84b47e5af0c8b1e5d3746a29e7c05b8"
private let strongReadKey = "read-key-8f2b41c07e9d4a6583ba1e7c9d05f3a2"
private let strongWriteKey = "write-key-4f9c61a3e28d47b6a05e2c7d91f84b30"
private let strongNotificationKey = "notify-key-2b7e94f1a6c8d05e3f9b17a4c2e60d8b"

private func environment(extra: [String: String] = [:]) -> [String: String] {
    var environment: [String: String] = [
        "HEVY_WEBHOOK_SECRET": strongSecret,
        "READ_API_KEY": strongReadKey,
        "APP_WRITE_API_KEY": strongWriteKey,
        "NOTIFICATION_WRITE_API_KEY": strongNotificationKey,
        "BODY_MASS_KG": "80"
    ]
    environment.merge(extra) { _, new in new }
    return environment
}

/// A `fileExists` stub that reports every path present, for tests that are
/// not exercising the TLS-file check.
private let alwaysExists: @Sendable (String) -> Bool = { _ in true }

/// Asserts that `QAServerConfiguration.fromEnvironment` rejects `overrides`
/// with exactly the `ServerConfiguration.ConfigurationError` that
/// `ServerConfiguration.fromEnvironment` itself throws for the same
/// environment plus a placeholder `HEVY_API_KEY` — proving the rejection is
/// production's own validation reached by delegation, not a reimplementation
/// of it.
private func expectSameErrorAsProduction(_ overrides: [String: String]) {
    let env = environment(extra: overrides)
    var withPlaceholder = env
    withPlaceholder["HEVY_API_KEY"] = QAServerConfiguration.Defaults.default.absentHevyKeyPlaceholder

    let expected = #expect(throws: ServerConfiguration.ConfigurationError.self) {
        try ServerConfiguration.fromEnvironment(withPlaceholder)
    }
    let actual = #expect(throws: ServerConfiguration.ConfigurationError.self) {
        try QAServerConfiguration.fromEnvironment(env, fileExists: alwaysExists)
    }
    #expect(actual == expected)
}

@Suite("QA server configuration")
struct QAServerConfigurationTests {
    @Test func energyCheckCadenceReachesQAComposition() throws {
        for seconds in [0, 47, 300] {
            let configuration = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["ENERGY_CHECK_INTERVAL_SECONDS": String(seconds), "ENERGY_CHECKS_ENABLED": "false"]), fileExists: alwaysExists)
            let settings = configuration.serverSettings(for: .owner, energyXPDeadlinePolicy: .default)
            #expect(settings.energyCheckIntervalSeconds == seconds)
            #expect(!settings.energyChecksEnabled)
        }
    }

    @Test func energyCheckFlagReachesQAComposition() throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).energyChecksEnabled)
        let configuration = try QAServerConfiguration.fromEnvironment(
            environment(extra: ["ENERGY_CHECKS_ENABLED": "false"]), fileExists: alwaysExists)
        #expect(!configuration.energyChecksEnabled)
    }

    @Test(arguments: [IronroadCore.WorkoutXPFinalizationPolicy.immediateNeutral, .energyEvidence])
    func livePolicyReachesComposition(policy: IronroadCore.WorkoutXPFinalizationPolicy) throws {
        let configuration = try QAServerConfiguration.fromEnvironment(
            environment(extra: ["WORKOUT_XP_FINALIZATION_POLICY": policy.rawValue]), fileExists: alwaysExists)
        let settings = configuration.serverSettings(for: .owner, energyXPDeadlinePolicy: .default)
        #expect(settings.workoutXPFinalizationPolicy == policy)
    }

    @Test("QA Roadwarden follows the production flag independently of lifting visitors")
    func roadwardenGate() throws {
        let defaults = try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists)
        #expect(!defaults.roadwardenEnabled)
        #expect(!defaults.liftingVisitorsEnabled)
        for (raw, expected) in [("true", true), ("TRUE", true), ("1", true), ("false", false), ("FALSE", false), ("0", false)] {
            let configuration = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["ROADWARDEN_ENABLED": raw]), fileExists: alwaysExists)
            #expect(configuration.roadwardenEnabled == expected)
            #expect(!configuration.liftingVisitorsEnabled)
        }
        let liftingOnly = try QAServerConfiguration.fromEnvironment(
            environment(extra: ["LIFTING_VISITORS_ENABLED": "true"]), fileExists: alwaysExists)
        #expect(liftingOnly.liftingVisitorsEnabled)
        #expect(!liftingOnly.roadwardenEnabled)
    }

    @Test("QA rejects ambiguous Roadwarden opt-in through production validation", arguments: ["", "yes", "2", " true "])
    func invalidRoadwardenGate(_ raw: String) {
        expectSameErrorAsProduction(["ROADWARDEN_ENABLED": raw])
    }

    @Test("QA decay digests remain disabled unless explicitly enabled")
    func decayDigestGate() throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).decayDigestEnabled == false)
        for (raw, expected) in [("true", true), ("1", true), ("false", false), ("0", false)] {
            let configuration = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["DECAY_DIGEST_ENABLED": raw]), fileExists: alwaysExists)
            #expect(configuration.decayDigestEnabled == expected)
        }
    }

    @Test("QA lifting visitors follow the production flag and default to off")
    func liftingVisitorGate() throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).liftingVisitorsEnabled == false)
        for (raw, expected) in [("true", true), ("1", true), ("false", false), ("0", false)] {
            let configuration = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["LIFTING_VISITORS_ENABLED": raw]), fileExists: alwaysExists)
            #expect(configuration.liftingVisitorsEnabled == expected)
        }
        expectSameErrorAsProduction(["LIFTING_VISITORS_ENABLED": "yes"])
    }

    @Test("QA Health visitors follow the production flag and default to off")
    func healthVisitorGate() throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).healthVisitorsEnabled == false)
        #expect(try QAServerConfiguration.fromEnvironment(
            environment(extra: ["HEALTH_VISITORS_ENABLED": "true"]), fileExists: alwaysExists).healthVisitorsEnabled)
        expectSameErrorAsProduction(["HEALTH_VISITORS_ENABLED": "yes"])
    }

    @Test("The next region after a boss follows the production flag here, and both entrypoints pass it on")
    func regionTiersGate() throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).regionTiersEnabled == false)
        #expect(try QAServerConfiguration.fromEnvironment(
            environment(extra: ["IRONROAD_REGION_TIERS": "1"]), fileExists: alwaysExists).regionTiersEnabled)
        expectSameErrorAsProduction(["IRONROAD_REGION_TIERS": "yes"])

        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("game/sources")
        for server in ["ironroad-server", "ironroad-qa-server"] {
            let source = try String(
                contentsOf: sources.appendingPathComponent("\(server)/Entrypoint.swift"), encoding: .utf8)
            #expect(source.contains("regionTiersEnabled: configuration.regionTiersEnabled"), "\(server)")
            #expect(source.contains("openEarnedRegions("), "\(server)")
        }
    }

    /// Without it nobody could mix or drink on a dev server before production does.
    @Test("QA mixing and drinking follow the production flag and default to off, and the entrypoint passes it to both its takers")
    func itemMixingGate() throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).mixingEnabled == false)
        for (raw, expected) in [("true", true), ("1", true), ("false", false), ("0", false)] {
            let configuration = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["IRONROAD_ITEM_MIXING": raw]), fileExists: alwaysExists)
            #expect(configuration.mixingEnabled == expected)
        }
        expectSameErrorAsProduction(["IRONROAD_ITEM_MIXING": "yes"])

        // The stores drop the ingredients and spend the boost, the plan counts one that waits, and the
        // composition serves the routes.
        let entrypoint = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("game/sources/ironroad-qa-server/Entrypoint.swift")
        let source = try String(contentsOf: entrypoint, encoding: .utf8)
        #expect(source.components(separatedBy: "mixingEnabled: configuration.mixingEnabled").count == 4)
    }

    /// The practice server is where the shop is tried before it opens to players.
    @Test("QA's shop follows production's switch and rules, is shut by default, and the entrypoint passes both on")
    func shopGate() throws {
        let unset = try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists)
        #expect(unset.shopOpen == false)
        #expect(unset.shopRules == .default)
        for (raw, expected) in [("true", true), ("1", true), ("false", false), ("0", false)] {
            let configuration = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["IRONROAD_SHOP_OPEN": raw]), fileExists: alwaysExists)
            #expect(configuration.shopOpen == expected)
        }
        let ruled = try QAServerConfiguration.fromEnvironment(
            environment(extra: ["IRONROAD_SHOP_ROTATING_GEAR_COUNT": "5"]), fileExists: alwaysExists)
        #expect(ruled.shopRules.rotatingGearCount == 5)
        expectSameErrorAsProduction(["IRONROAD_SHOP_OPEN": "yes"])

        let entrypoint = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("game/sources/ironroad-qa-server/Entrypoint.swift")
        let source = try String(contentsOf: entrypoint, encoding: .utf8)
        #expect(source.contains("shopRules: configuration.shopRules"))
        #expect(source.contains("shopOpen: configuration.shopOpen"))
    }

    @Test("QA rejects ambiguous digest opt-in through production validation")
    func invalidDecayDigestGate() {
        expectSameErrorAsProduction(["DECAY_DIGEST_ENABLED": "yes"])
        expectSameErrorAsProduction(["DECAY_DIGEST_ENABLED": ""])
    }

    @Test("QA diaries default on, unlike production, and still honour an explicit override")
    func diariesGate() throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).diariesEnabled == true)
        for (raw, expected) in [("true", true), ("1", true), ("false", false), ("0", false)] {
            let configuration = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["DIARIES_ENABLED": raw]), fileExists: alwaysExists)
            #expect(configuration.diariesEnabled == expected)
        }
    }

    /// Without the forecast every read of it answers 503, so a report about it
    /// could not be replayed.
    @Test("QA serves the forecast by default, unlike production, and still honours an explicit override")
    func xpForecastGate() async throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).xpForecastEnabled)
        for (raw, expected) in [("true", true), ("1", true), ("false", false), ("0", false)] {
            let configuration = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["IRONROAD_XP_FORECAST": raw]), fileExists: alwaysExists)
            #expect(configuration.xpForecastEnabled == expected)
        }
        expectSameErrorAsProduction(["IRONROAD_XP_FORECAST": "yes"])

        // The stash has workouts to plan again but no Hevy routines.
        let stash = FixtureStash(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        #expect(try await stash.routineLibrary(fetchedAt: .now).isEmpty)
    }

    @Test("QA can log a lift, a run, a row on a machine and a stretch by default, on the iPhone and on the Watch, unlike production, and still honours an explicit override")
    func trainParts() throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).trainParts == [.lift, .run, .watch, .watchRun, .machines, .stretch])
        #expect(try QAServerConfiguration.fromEnvironment(
            environment(extra: ["IRONROAD_TRAIN_PARTS": ""]), fileExists: alwaysExists).trainParts == [])
        expectSameErrorAsProduction(["IRONROAD_TRAIN_PARTS": "lifts"])
    }

    /// The QA server once built its `ServerSettings` without
    /// `activityScoringEnabled`, so `ServerComposition.build` refused to boot
    /// it as soon as `ScoringVersion.current` carried activity rules. This
    /// checks the settings the entrypoint actually boots with against the
    /// very function `build` calls, under the current version and under v6
    /// explicitly (so it still bites if `current` ever moves back and
    /// forward again).
    @Test("QA activity scoring gate: the default QA settings pass ServerComposition.build's boot check")
    func activityScoringGate() throws {
        let configuration = try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists)
        #expect(configuration.activityScoringEnabled)
        let settings = configuration.serverSettings(for: .owner, energyXPDeadlinePolicy: .default)
        #expect(settings.activityScoringEnabled)
        #expect(throws: Never.self) { try settings.validateActivityScoringGate() }
        #expect(throws: Never.self) { try settings.validateActivityScoringGate(scoringVersion: .v6) }

        // An explicit value still reaches production's parser, and `false`
        // reproduces production's refusal rather than being papered over.
        for (raw, expected) in [("true", true), ("1", true), ("false", false), ("0", false)] {
            let explicit = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["ACTIVITY_SCORING_ENABLED": raw]), fileExists: alwaysExists)
            #expect(explicit.activityScoringEnabled == expected)
            let explicitSettings = explicit.serverSettings(for: .owner, energyXPDeadlinePolicy: .default)
            #expect(explicitSettings.activityScoringEnabled == expected)
            if !expected {
                #expect(throws: ServerCompositionError.activityScoringVersionAheadOfFlag) {
                    try explicitSettings.validateActivityScoringGate(scoringVersion: .v6)
                }
            }
        }
        expectSameErrorAsProduction(["ACTIVITY_SCORING_ENABLED": "yes"])

        // The check above is only worth anything if the entrypoint boots
        // with these settings rather than building its own by hand again.
        let source = try entrypointSource()
        #expect(source.contains("configuration.serverSettings("))
        #expect(!source.contains("ServerSettings("))
    }

    /// The forecast scores the whole history again. At the configured weight,
    /// and not the one weighed in that day, it would disagree with the Log.
    @Test("The QA forecast weighs the player as its own scorer does")
    func forecastReadsWeighIns() throws {
        #expect(try entrypointSource().contains(
            "SQLiteXPForecastStore(database: database, bodyMassResolver: storeSet.bodyMassProvider.resolver,"))
    }

    private func entrypointSource() throws -> String {
        let entrypoint = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("game/sources/ironroad-qa-server/Entrypoint.swift")
        return try String(contentsOf: entrypoint, encoding: .utf8)
    }

    @Test("QA runs with the lifting outfits unless they are turned off, as production does")
    func outfits() throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).outfits == .live)
        #expect(try QAServerConfiguration.fromEnvironment(
            environment(extra: ["IRONROAD_GEAR_ENGINE": "false"]), fileExists: alwaysExists).outfits == nil)
        expectSameErrorAsProduction(["IRONROAD_GEAR_ENGINE": "yes"])
    }

    /// Everything that takes outfits also runs without them, so a server that
    /// forgot to pass them would start, score as before and say nothing.
    @Test("Both servers give the outfits to every part that uses them",
          arguments: [("ironroad-server", ["SQLiteStoreSet(", "XPForecastService(", "ServerComposition.build("]),
                      ("ironroad-qa-server", ["SQLiteStoreSet(", "ServerComposition.build("])])
    func outfitsReachTheServer(target: String, parts: [String]) throws {
        let entrypoint = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("game/sources/\(target)/Entrypoint.swift")
        let source = try String(contentsOf: entrypoint, encoding: .utf8)
        for part in parts {
            // The last call: production's earlier store sets serve operator commands.
            let call = try #require(source.components(separatedBy: part).last)
            let next = try #require(call.range(of: "\n        )") ?? call.range(of: "\n            )"))
            #expect(call[..<next.lowerBound].contains("outfits: configuration.outfits"), "\(target): \(part)")
        }
    }

    /// Without it a server set to 8 would score under 8 and forecast under 7.
    @Test("Both servers forecast under the version they score under", arguments: ["ironroad-server", "ironroad-qa-server"])
    func scoringVersionReachesTheForecast(target: String) throws {
        let entrypoint = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("game/sources/\(target)/Entrypoint.swift")
        let source = try String(contentsOf: entrypoint, encoding: .utf8)
        let call = try #require(source.components(separatedBy: "XPForecastService(").last?.components(separatedBy: "bonusWeekends:").first)
        #expect(call.contains("scoringVersion: configuration.scoringVersion"), "\(target)")
    }

    @Test("QA scores new workouts under production's own switch: 7 unless it says 8, and never anything else")
    func scoringVersionSwitch() throws {
        for (extra, version) in [([:], ScoringVersion.v7), (["IRONROAD_SCORING_VERSION": "7"], .v7), (["IRONROAD_SCORING_VERSION": "8"], .v8)] {
            let configuration = try QAServerConfiguration.fromEnvironment(environment(extra: extra), fileExists: alwaysExists)
            #expect(configuration.scoringVersion == version)
            let settings = configuration.serverSettings(for: .owner, energyXPDeadlinePolicy: .default)
            #expect(settings.scoringVersion == version)
            #expect(throws: Never.self) { try settings.validateActivityScoringGate() }
        }
        for raw in ["6", "9", "v8", ""] { expectSameErrorAsProduction(["IRONROAD_SCORING_VERSION": raw]) }
    }

    @Test("QA rejects ambiguous diaries opt-in through production validation")
    func invalidDiariesGate() {
        expectSameErrorAsProduction(["DIARIES_ENABLED": "yes"])
        expectSameErrorAsProduction(["DIARIES_ENABLED": ""])
    }

    /// The entrypoint reads the value itself, trusting this to have refused
    /// anything but true, false, 1 or 0.
    @Test("QA rejects an ambiguous comeback bonus opt-in through production validation")
    func invalidComebackGate() {
        expectSameErrorAsProduction(["IRONROAD_COMEBACK_BONUS": "yes"])
        expectSameErrorAsProduction(["IRONROAD_COMEBACK_BONUS": ""])
        expectSameErrorAsProduction(["IRONROAD_WHETSTONE": "yes"])
    }


    @Test("QA source discovery is manually triggered by default and permits explicit periodic opt-in")
    func sourceDiscoveryCadence() throws {
        #expect(try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists).workoutImportIntervalSeconds == 0)
        #expect(try QAServerConfiguration.fromEnvironment(environment(extra: [
            "IRONROAD_IMPORT_INTERVAL_SECONDS": "30"
        ]), fileExists: alwaysExists).workoutImportIntervalSeconds == 30)
    }

    @Test("QA rejects unknown workout XP policy through production validation")
    func unknownWorkoutXPPolicyRejected() {
        expectSameErrorAsProduction(["WORKOUT_XP_FINALIZATION_POLICY": "unknown"])
    }

    @Test("QA forwards both production workout XP policies with evidence as default")
    func workoutXPPolicyPassesThrough() throws {
        let configuration = try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists)
        #expect(configuration.workoutXPFinalizationPolicy == .energyEvidence)
        for policy in WorkoutXPFinalizationPolicy.allCases {
            let selected = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["WORKOUT_XP_FINALIZATION_POLICY": policy.rawValue]),
                fileExists: alwaysExists
            )
            #expect(selected.workoutXPFinalizationPolicy == policy)
        }
    }

    @Test("A complete QA environment needs no Hevy key")
    func completeEnvironmentNeedsNoHevyKey() throws {
        let configuration = try QAServerConfiguration.fromEnvironment(
            environment(),
            fileExists: alwaysExists
        )

        #expect(configuration.port == 8_443)
        #expect(configuration.host == "127.0.0.1")
        #expect(configuration.webhookPath == "/webhooks/hevy")
        #expect(configuration.dataDirectory.path.hasSuffix("tools/qa/data"))
        #expect(configuration.databasePath.hasSuffix("tools/qa/data/qa.sqlite"))
        #expect(configuration.stashDirectory.lastPathComponent == "stash")
        #expect(configuration.clockStateFile.lastPathComponent == "clock.json")
        #expect(configuration.environmentFile.lastPathComponent == "qa.env")
    }

    @Test("CONTENT_PUBLISH_API_KEY passes through when set, and stays nil when absent")
    func contentPublishKeyPassesThrough() throws {
        let withoutKey = try QAServerConfiguration.fromEnvironment(environment(), fileExists: alwaysExists)
        #expect(withoutKey.contentPublishAPIKey == nil)

        let strongPublishKey = "publish-key-3f8a61d94e02b57c8fd6a1907e3cb4a5"
        let withKey = try QAServerConfiguration.fromEnvironment(
            environment(extra: ["CONTENT_PUBLISH_API_KEY": strongPublishKey]),
            fileExists: alwaysExists
        )
        #expect(withKey.contentPublishAPIKey == strongPublishKey)
    }

    @Test("OPERATOR_API_KEY reaches the settings the server starts with, and stays nil when absent")
    func operatorKeyPassesThrough() throws {
        func settings(_ extra: [String: String]) throws -> ServerSettings {
            try QAServerConfiguration.fromEnvironment(environment(extra: extra), fileExists: alwaysExists)
                .serverSettings(for: .owner, energyXPDeadlinePolicy: .default)
        }
        #expect(try settings([:]).operatorAPIKey == nil)
        let strongOperatorKey = "operator-key-9d4c17f2a86e4b03b5e1c72f80a3d649"
        #expect(try settings(["OPERATOR_API_KEY": strongOperatorKey]).operatorAPIKey == strongOperatorKey)
    }

    @Test("Sign-in is off on the test server too, and its settings reach the server that starts")
    func signInPassesThrough() throws {
        func configuration(_ extra: [String: String]) throws -> QAServerConfiguration {
            try QAServerConfiguration.fromEnvironment(environment(extra: extra), fileExists: alwaysExists)
        }
        func settings(_ extra: [String: String]) throws -> ServerSettings {
            try configuration(extra).serverSettings(for: .owner, energyXPDeadlinePolicy: .default)
        }
        #expect(try settings([:]).signIn == .off)
        #expect(try settings([:]).readAPIKey == strongReadKey)

        let address = ["IRONROAD_PUBLIC_URL": "https://ironroad-dev.fly.dev"]
        let alone = ["IRONROAD_SIGN_IN": "owner", "IRONROAD_SHARED_KEYS": "false"].merging(address) { $1 }
        #expect(try settings(alone).signIn == .owner)
        #expect(try settings(alone).publicURL == "https://ironroad-dev.fly.dev")
        #expect(try settings(alone).readAPIKey == nil)
        #expect(try settings(alone).appWriteAPIKey == nil)
        #expect(try settings(alone).notificationWriteAPIKey == nil)
        #expect(try configuration(alone).ownersReadKey == strongReadKey)

        // The players here are made up, so the shared keys, which the tools
        // that drive this server use, may stay beside them.
        let friends = ["IRONROAD_SIGN_IN": "friends"].merging(address) { $1 }
        #expect(try settings(friends).signIn == .friends)
        #expect(try settings(friends).readAPIKey == strongReadKey)
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: friends.merging(["HEVY_API_KEY": "hevy-key"]) { $1 }))
        }
    }

    @Test("Watch keys are on here too, and the switch for them reaches the server that starts")
    func watchKeysPassThrough() throws {
        for (value, isOn) in [(nil, true), ("true", true), ("false", false)] as [(String?, Bool)] {
            let settings = try QAServerConfiguration.fromEnvironment(
                environment(extra: value.map { ["WATCH_KEYS_ENABLED": $0] } ?? [:]), fileExists: alwaysExists
            ).serverSettings(for: .owner, energyXPDeadlinePolicy: .default)
            #expect(settings.watchKeysEnabled == isOn)
        }
        expectSameErrorAsProduction(["WATCH_KEYS_ENABLED": "on"])
    }

    @Test("QA refuses every other sign-in setting that production refuses", arguments: [
        ["IRONROAD_SHARED_KEYS": "false"], ["IRONROAD_SIGN_IN": "owner"], ["IRONROAD_SIGN_IN": "on"], ["IRONROAD_SHARED_KEYS": ""],
        ["IRONROAD_PUBLIC_URL": "http://ironroad-dev.fly.dev"], ["READ_API_KEY": "irk1_8f2b41c07e9d4a6583ba1e7c9d05f3a26f2a9c31"]
    ])
    func signInRefusals(changes: [String: String]) {
        expectSameErrorAsProduction(changes)
    }

    @Test("A Hevy key in the environment is ignored, blank or not")
    func hevyKeyIgnoredBlankOrNot() throws {
        // Production rejects a blank HEVY_API_KEY outright. The QA server
        // has no Hevy-key field to read it into in the first place, so this
        // must succeed regardless.
        let blank = try QAServerConfiguration.fromEnvironment(
            environment(extra: ["HEVY_API_KEY": "   "]),
            fileExists: alwaysExists
        )
        #expect(blank.webhookSecret == strongSecret)

        // A real-looking key is overwritten unconditionally, not only when
        // the supplied value would otherwise fail production's blank check.
        // Proven with a probe value production's own validation *would*
        // reject if it were actually read: `strongReadKey` conflicts with
        // READ_API_KEY's own value under production's three-way
        // distinctness rule (`ServerConfiguration.fromEnvironment`'s
        // `scopedCredentials` loop, `credential.1 == apiKey`). If the
        // overwrite were conditional — forwarding a non-blank HEVY_API_KEY
        // instead of always replacing it — this would throw
        // `.invalid(variable: "READ_API_KEY", reason: "must be different
        // from every other configured credential")` instead of succeeding.
        let real = try QAServerConfiguration.fromEnvironment(
            environment(extra: ["HEVY_API_KEY": strongReadKey]),
            fileExists: alwaysExists
        )
        #expect(real.webhookSecret == strongSecret)
    }

    @Test("What seals players' own Hevy keys is not even looked at, so this server takes nobody's")
    func takesNoPlayersHevyKey() throws {
        // Production does not start with a secret that is not one.
        let extra = ["HEVY_KEY_ENCRYPTION_KEY_BASE64": "not a secret"]
        #expect(throws: ServerConfiguration.ConfigurationError.self) {
            try ServerConfiguration.fromEnvironment(environment(extra: extra.merging(["HEVY_API_KEY": "hevy-key"]) { $1 }))
        }
        let configuration = try QAServerConfiguration.fromEnvironment(environment(extra: extra), fileExists: alwaysExists)
        #expect(configuration.webhookSecret == strongSecret)
    }

    @Test("HOST is not configurable")
    func hostIsNotConfigurable() throws {
        let configuration = try QAServerConfiguration.fromEnvironment(
            environment(extra: ["HOST": "0.0.0.0"]),
            fileExists: alwaysExists
        )
        #expect(configuration.host == "127.0.0.1")
    }

    @Test("A weak read key is rejected with production's error")
    func weakCredentialsRejectedWithProductionsError() throws {
        // A weak read key.
        expectSameErrorAsProduction(["READ_API_KEY": "short"])

        // An app write key equal to the read key.
        expectSameErrorAsProduction(["APP_WRITE_API_KEY": strongReadKey])

        // A weak webhook secret — and ALLOW_WEAK_WEBHOOK_SECRET=1 lifts it,
        // exactly as it does in production.
        expectSameErrorAsProduction(["HEVY_WEBHOOK_SECRET": "Bearer myauthtoken"])
        let overridden = try QAServerConfiguration.fromEnvironment(
            environment(extra: [
                "HEVY_WEBHOOK_SECRET": "Bearer myauthtoken",
                "ALLOW_WEAK_WEBHOOK_SECRET": "1"
            ]),
            fileExists: alwaysExists
        )
        #expect(overridden.webhookSecret == "Bearer myauthtoken")

        // A bad port.
        expectSameErrorAsProduction(["PORT": "not-a-port"])

        // A non-positive body mass.
        expectSameErrorAsProduction(["BODY_MASS_KG": "-1"])
    }

    @Test("QA_DATA_DIR relocates every path")
    func qaDataDirRelocatesEveryPath() throws {
        let configuration = try QAServerConfiguration.fromEnvironment(
            environment(extra: ["QA_DATA_DIR": "/tmp/elsewhere"]),
            fileExists: alwaysExists
        )

        #expect(configuration.dataDirectory.path == "/tmp/elsewhere")
        #expect(configuration.databasePath == "/tmp/elsewhere/qa.sqlite")
        #expect(configuration.clockStateFile.path == "/tmp/elsewhere/clock.json")
        #expect(configuration.stashDirectory.path == "/tmp/elsewhere/stash")
        #expect(configuration.archiveDirectory.path == "/tmp/elsewhere/webhook-archive")
        #expect(configuration.environmentFile.path == "/tmp/elsewhere/qa.env")
    }

    @Test("A QA_DATA_DIR containing .. is collapsed the same way QAToolSettings collapses it")
    func qaDataDirWithDotDotIsStandardized() throws {
        // Must agree with `QAToolSettingsTests.dataDirectoryWithDotDotIsStandardized`
        // exactly — the server and the CLI resolving `QA_DATA_DIR` to two
        // different (if equivalent-on-disk) `.path` strings is precisely
        // the drift hazard 2 exists to rule out (Task 24 review, Important 6).
        let configuration = try QAServerConfiguration.fromEnvironment(
            environment(extra: ["QA_DATA_DIR": "/tmp/elsewhere/stash/.."]),
            fileExists: alwaysExists
        )
        #expect(configuration.dataDirectory.path == "/tmp/elsewhere")
    }

    @Test("A blank or whitespace-only QA_DATA_DIR falls back to the default, not the working directory")
    func blankQADataDirFallsBackToDefault() throws {
        let currentDirectory = FileManager.default.currentDirectoryPath
        for value in ["", "   "] {
            let configuration = try QAServerConfiguration.fromEnvironment(
                environment(extra: ["QA_DATA_DIR": value]),
                fileExists: alwaysExists
            )
            // A blank QA_DATA_DIR must not resolve to the current working
            // directory (what `URL(fileURLWithPath: "")` alone would give):
            // `qa reset` deletes everything under `dataDirectory` wholesale,
            // and that must never be the repository root.
            #expect(configuration.dataDirectory.path != currentDirectory)
            #expect(configuration.dataDirectory.path.hasSuffix("tools/qa/data"))
            #expect(configuration.databasePath.hasSuffix("tools/qa/data/qa.sqlite"))
        }
    }

    @Test("A missing certificate or key refuses to start")
    func missingCertificateOrKeyRefusesToStart() {
        let missingCertificate = #expect(throws: QAServerConfiguration.ConfigurationError.self) {
            try QAServerConfiguration.fromEnvironment(
                environment(),
                fileExists: { path in !path.hasSuffix("localhost.crt") }
            )
        }
        #expect(missingCertificate == .missingTLSFile(
            variable: "QA_TLS_CERTIFICATE",
            path: "tools/qa/certs/localhost.crt"
        ))

        let missingKey = #expect(throws: QAServerConfiguration.ConfigurationError.self) {
            try QAServerConfiguration.fromEnvironment(
                environment(),
                fileExists: { path in !path.hasSuffix("localhost.key") }
            )
        }
        #expect(missingKey == .missingTLSFile(
            variable: "QA_TLS_PRIVATE_KEY",
            path: "tools/qa/certs/localhost.key"
        ))

        // An overridden path names the override in the error, not the default.
        let missingOverriddenKey = #expect(throws: QAServerConfiguration.ConfigurationError.self) {
            try QAServerConfiguration.fromEnvironment(
                environment(extra: ["QA_TLS_PRIVATE_KEY": "/custom/key.pem"]),
                fileExists: { path in !path.hasSuffix("key.pem") }
            )
        }
        #expect(missingOverriddenKey == .missingTLSFile(
            variable: "QA_TLS_PRIVATE_KEY",
            path: "/custom/key.pem"
        ))
    }

    @Test("Body mass is looked up per user, as in production")
    func bodyMassLookedUpPerUser() throws {
        let configuration = try QAServerConfiguration.fromEnvironment(
            environment(),
            fileExists: alwaysExists
        )
        #expect(configuration.bodyMassKilograms(for: .owner) == 80)
        #expect(try configuration.bodyMassKilograms(for: UserID("second")) == nil)
    }
}
