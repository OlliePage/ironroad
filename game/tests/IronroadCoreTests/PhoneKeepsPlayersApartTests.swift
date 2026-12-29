import Foundation
import Testing

/// Two people may sign in on one iPhone, one after the other, and what a device
/// keeps must then not pass from the first to the second. Most of it is named
/// after the player (`ConnectionSettings.accountScope`). This finds what is not,
/// and wants to hear why.
@Suite("A device keeps its players apart")
struct PhoneKeepsPlayersApartTests {
    /// Saved names that are the same whoever is signed in.
    private static let sharedNames: [String: String] = {
        let connection = "the connection itself, which a sign-in replaces and a sign-out empties"
        let healthSwitch = "set again from the player's own file as soon as it opens"
        let device = "a setting of this device"
        let shown = "what has been shown here already, by an id no two players share"
        return [
            "ironroad.serverURL": connection, "ironroad.readKey": connection, "ironroad.appWriteKey": connection,
            "ironroad.phoneCredentials.v1": connection, "ironroad.phoneConnectionProfile.v2": connection,
            "ironroad.phoneConnectionProfile.v3": connection, "ironroad.phoneConnectionProfile.v3.migrated": connection,
            "ironroad.watchConnectionProfile.v1": connection, "ironroad.watchConnectionProfile.v2": connection,
            "ironroad.watchConnectionProfile.v2.migrated": connection, "ironroad.connectivityGeneration.v1": connection,
            "ironroad.recoveryEnergySnapshot": "an older build's, which a launch moves to a file (`BodyFigures`)",
            "ironroad.serverWorlds.v1": "each server's keys, which a sign-in there replaces and a sign-out forgets",
            "ironroad.signOutsOwed.v1": "sign-outs the server has still to hear of, each with its own key",
            "ironroad.signIn.waitingWords.v1": "what this phone shows while it waits to be let in, before there is a player",
            "ironroad.watchGrant.phone.v1": "carries the player it was made for, and is ended for any other",
            "ironroad.watchGrant.v1": "carries the player it was made for, and is used for no other",
            "ironroad.watchSignIn.v1": "carries the player it was made for, and is used for no other",
            "ironroad.cardioAwardsEnabled": healthSwitch, "ironroad.prayerAwardsEnabled": healthSwitch,
            "ironroad.bodyMassHealthSyncEnabled": healthSwitch,
            "ironroad.sleepRecoveryChoices.v1": "one choice for each player inside",
            "ironroad.sleepRecoveryEnabled": "an older build's, which the first player to open settles as theirs",
            "ironroad.notificationInstallation.\\(platform.rawValue).v1": "names this install, which the server passes to whoever signs in",
            "ironroad.train.device": "names this install",
            "ironroad.firstRun.completedVersion": "whether the opening screens have been seen here",
            "ironroad.firstRun.asksForAlerts": "alerts are this device's to allow, and each welcome sets it again",
            "ironroad.personal-best.sheen-history.v1": "each entry carries its player", "ironroad.train.recordedRuns": shown,
            "ironroad.train.alertsOffShown": "alerts are this device's to allow",
            "ironroad.train.machines": "an older build's, which a launch moves to a file (`BodyFigures`)",
            "ironroad.shell.resource.horizontal": device, "ironroad.shell.resource.vertical": device,
            "ironroad.sound.phone.v1": device, "ironroad.sound.watch.v1": device, "ironroad.vibration.enabled": device,
            "ironroad.settings.developer.shown": "whether this device shows Developer settings, which never show a player's own keys",
            "ironroad.train.run-view": device, "ironroad.train.run-shows-road": device,
            "ironroad.watch.run.\\(what).\\(activity.rawValue)": "how the last run was set up on this Watch, and no result of it",
            "ironroad.xpForecastEnabled": "switches the part off on one phone"
        ]
    }()

    /// Files that keep something and never say whose.
    private static let sharedFiles: [String: String] = [
        "LevelUpNotificationService": "which notices this device has shown, by ids no two players share",
        "NotificationInstallation": "names this install", "AppSoundPreference": "a setting of this device",
        "Vibration": "a setting of this device",
        "RecordedRuns": "the ids of the runs recorded here, and nothing else about them",
        "TrialRecordFile": "times and faults for mending the app, with no name in it; it goes with a deleted account",
        "MachineRawLogFile": "what a machine sent, with no name in it; it goes with a deleted account",
        "SkillsWidgetSharedContainer": "the one picture the widget draws, which a change of player empties",
        "WatchComplicationStore": "what the clock face reads with, which follows the connection",
        "HealthKitWorkoutClient": "set again from the player's own file", "HealthKitBodyMassClient": "set again from the player's own file",
        "HealthKitMindfulClient": "set again from the player's own file",
        "PhoneKineticsForgeView": "reads the sound switch",
        "FightEndingView": "reads the sound switch",
        "SettingsPlace": "whether this device shows Developer settings",
        "SettingsLockScreenPanelRow": "a setting of this device",
        "TrainPanelController": "a setting of this device, and the panel now on it", "TrainRunHost": "how the page of a run is drawn here",
        "MorningEnergyMoment": "one time for each account inside",
        "WorldRunPhone": "how fast this phone drew the closed world, and nothing of a player; only iOS clears it"
    ]

    @Test("A saved name says whose it is, or is on the list of those that are nobody's")
    func names() throws {
        var found: [String: String] = [:]
        for file in try Self.code() {
            // A queue has a name too, and keeps nothing.
            for line in file.code.components(separatedBy: "\n")
            where Self.holds(line, "\"ironroad.") && !Self.namesAPlayer(line) && !Self.holds(line, "DispatchQueue(label:") {
                for match in line.matches(of: #/"(ironroad\.[^"]*)"/#) { found[String(match.1)] = file.path }
            }
        }
        let unlisted = found.filter { Self.sharedNames[$0.key] == nil }.map { "\($0.key) in \($0.value)" }.sorted()
        #expect(unlisted.isEmpty, "Name it after ConnectionSettings.accountScope, or say on the list why not:\n\(unlisted.joined(separator: "\n"))")
        #expect(Self.sharedNames.keys.filter { found[$0] == nil }.sorted() == [],
                "On the list, but no longer in the code")
    }

    @Test("A file that keeps something says whose it is, or is on the list")
    func files() throws {
        let saves = ["defaults.set(", "preferences.set(", ".standard.set(", "@AppStorage(", "SecItemAdd(", ".applicationSupportDirectory",
                     ".cachesDirectory", ".documentDirectory", "containerURL("]
        let found = Set(try Self.code().filter { file in saves.contains { Self.holds(file.code, $0) } && !Self.namesAPlayer(file.code) }
            .map { String($0.path.split(separator: "/").last?.dropLast(".swift".count) ?? "") })
        #expect(found.subtracting(Self.sharedFiles.keys).sorted() == [], "Keep it under ConnectionSettings.accountScope, or say on the list why not")
        #expect(Set(Self.sharedFiles.keys).subtracting(found).sorted() == [], "On the list, but no longer in the code")
    }

    /// iCloud carries one deletion to every device of that player, so whoever signs out
    /// or makes way on one of them must keep it. The owner is offered no deletion.
    @Test("The keys that a player's devices share go with a deleted account, the iPhone's also when they turn it off, and for nothing else")
    func sharedKey() throws {
        let code = try Self.code()
        let deletions = code.flatMap { file in
            file.code.components(separatedBy: "\n").filter { $0.contains(#/[kK]eys?(?:\.keychain)?\.delete\b/#) }
                .map { "\(file.path): \($0.trimmingCharacters(in: .whitespaces))" }
        }
        #expect(deletions.sorted() == ["app/sources/Shared/ConnectionSettings.swift: if isDeleted { nearbyKeys.delete(scope) }",
                                       "app/sources/Shared/ConnectionSettings.swift: if isDeleted { nearbyWatchKey.delete(scope) }",
                                       "app/sources/Shared/ConnectionSettings.swift: nearbyWatchKey.keys.delete(scope)",
                                       "app/sources/Shared/Train/NearbyWatchKey.swift: keys.delete(player)",
                                       "app/sources/iOS/Train/NearbyHeart.swift: services.keys.delete(player)"])
        let settings = try #require(code.first { $0.path == "app/sources/Shared/ConnectionSettings.swift" }).code
        #expect(Self.holds(settings, "deleted = defaults.string(forKey: Keys.deletedPlayer)") && Self.holds(settings, "let isDeleted = scope == deleted\n"))
        // The one without a question is the Watch's, whose copy iCloud does not know of.
        #expect(Self.holds(settings, "#elseif os(watchOS)\n") && settings.components(separatedBy: "#elseif os(watchOS)\n").contains {
            $0.split(separator: "#endif").first?.contains("nearbyWatchKey.keys.delete(scope)") == true
        })
        let keychain = try #require(code.first { $0.path == "app/sources/Shared/Train/NearbyKey.swift" }).code
        #expect(keychain.contains(#/#if os\(watchOS\)\s+private static let goesToOthers = false\s+#else/#))
        // Nothing else can empty the Keychain of them.
        #expect(Set(code.filter { Self.holds($0.code, "SecItemDelete") }.map(\.path))
            == ["app/sources/Shared/Train/NearbyKey.swift", "app/sources/WatchComplicationSupport/WatchComplicationStore.swift"])
    }

    private static func holds(_ code: String, _ words: String) -> Bool { code.range(of: words, options: .literal) != nil }

    private static func namesAPlayer(_ code: String) -> Bool {
        ["scope", "player"].contains { code.range(of: $0, options: .caseInsensitive) != nil }
    }

    /// The apps without their comments, and without the pages that only a test or a review opens.
    private static func code() throws -> [(path: String, code: String)] {
        try SwiftLiteralMask.swiftFiles(under: "app/sources")
            .filter { !$0.path.contains(#/(?:Proof|Fixture|Demo|Review|Samples|Practice|Scripted)\w*\.swift$/#) }
            .map { ($0.path, String(decoding: SwiftLiteralMask.mask($0.source, keepingStrings: true), as: UTF8.self)) }
    }
}
