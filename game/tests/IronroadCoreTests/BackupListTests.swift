import Foundation
import Testing

/// Most backups of an iPhone are in iCloud, and an iPhone's has its Watch in it.
/// Apple lets no app keep health information there (App Review Guideline 5.1.3), so
/// each place that the apps write to is named here: in a backup or not, and why.
///
/// A new file belongs under `OutOfBackups.makeFolder` when it holds anything from
/// Apple Health or anything of the player's body: weight, sleep, heart rate, workouts,
/// how far or how fast. Settings are always in a backup, and no setting can be left out.
@Suite("What a device's backup has")
struct BackupListTests {
    private enum Place {
        /// iOS is told to leave it out.
        case leftOut
        /// It is where no backup looks, or where only this device can read it.
        case never(String)
        /// A backup has it, and why it may.
        case kept(String)
    }

    private static let files: [String: Place] = [
        // From Apple Health, or of the player's body.
        "OutOfBackups": .leftOut, // The last Energy changes, the heart rates, and what each gym machine had counted.
        "RecoveryEnergyPersistence": .leftOut, // Energy, and when sleep ended.
        "CardioAwardPersistence": .leftOut, // Outings and workouts from Health, and those still to be sent. Health has them too.
        "BodyMassHealthSyncPersistence": .leftOut, "PhoneBodyMassIntentPersistence": .leftOut, // Weights.
        "PrayerAwardPersistence": .leftOut, // Mindful minutes.
        "PhoneDiaryPersistence": .leftOut, "PhoneDiaryOutingLedger": .leftOut, // Steps, walks and runs.
        "PhoneRandomEventPersistence": .leftOut, // When somebody has moved.
        "WatchOutingFiles": .leftOut, // Outings on the Watch.
        // The workout in hand, and what waits to be sent. A copy of each finished one stays in a backup, or a
        // new iPhone could not send it: `LiveRunTests` and `SaveWorkoutTests` try that.
        "LiveWorkoutFiles": .leftOut,
        "WardrobeCache": .leftOut, // Downloaded layers fitted to the player’s build.
        "RouteFile": .leftOut, // Where a run went.
        "HeartTraceFiles": .leftOut, // Every heart-rate reading of a ride.
        "RunsToRace": .leftOut, // Past runs with their tracks.
        "MachineRawLogFile": .leftOut, "TrialRecordFile": .leftOut, // What a gym machine sent, and the times of a trial.
        "ReadSnapshotCache": .leftOut, // What the server said last, weight and workouts too.
        "PhoneNotificationArchive": .leftOut, // Which workout brought what.
        "SkillsWidgetData": .leftOut, // The widget's picture, with the name of a workout.

        "WorldRunPhone": .never("a picture of the land, in the caches"),
        "LevelUpNotificationService": .never("a picture for a notice, in the temporary folder"),
        "ConnectionSettings": .never("the connection's keys, in this device's Keychain"),
        "NotificationInstallation": .never("the name of this install, in this device's Keychain"),
        "WatchComplicationStore": .never("what the clock face reads with, in this device's Keychain"),
        "NearbyKey": .never("a key that the player's own devices share, in their Keychain, and no heart rate"),

        "PhoneOutcomeReceiptPersistence": .kept("ids of results that have been seen"),
        "ItemMixIntentStorage": .kept("one mixing of items that nobody has answered"),
        "PhoneLampSpendBook": .kept("one lamp's rub that nobody has answered"),
        "PhoneShopStore": .kept("one purchase that nobody has answered"),
        "RegionDocumentFiles": .kept("maps of the game's lands"),
    ]

    /// Saved among the settings, or in the Keychain, by what they are.
    private static let settings: [String: [String]] = [
        "the connection, and who is signed in": [
            "ironroad.serverURL", "ironroad.readKey", "ironroad.appWriteKey", "ironroad.phoneCredentials.v1",
            "ironroad.phoneConnectionProfile.v2", "ironroad.phoneConnectionProfile.v3", "ironroad.phoneConnectionProfile.v3.migrated",
            "ironroad.watchConnectionProfile.v1", "ironroad.watchConnectionProfile.v2", "ironroad.watchConnectionProfile.v2.migrated",
            "ironroad.connectivityGeneration.v1", "ironroad.serverWorlds.v1", "ironroad.signOutsOwed.v1", "ironroad.signIn.waitingWords.v1",
            "ironroad.signedInPlayers.v1", "ironroad.watchGrant.phone.v1", "ironroad.watchGrant.v1", "ironroad.watchSignIn.v1",
            "ironroad.watch.lastPlayers.v1", "ironroad.deletedPlayer.v1", "ironroad.playerDeletionAsked.v1", "ironroad.playersToClear.v1",
            "ironroad.newPlayerNeedsInstallation.v1", "ironroad.notificationInstallation.\\(platform.rawValue).v1",
        ],
        "a switch, or how a page is shown": [
            "ironroad.bodyMassHealthSyncEnabled", "ironroad.cardioAwardsEnabled", "ironroad.prayerAwardsEnabled",
            "ironroad.sleepRecoveryChoices.v1", "ironroad.sleepRecoveryEnabled", "ironroad.firstRun.asksForAlerts",
            "ironroad.firstRun.completedVersion", "ironroad.settings.developer.shown", "ironroad.shell.resource.horizontal",
            "ironroad.shell.resource.vertical", "ironroad.sound.phone.v1", "ironroad.sound.watch.v1", "ironroad.vibration.enabled",
            "ironroad.train.alertsOffShown",
            "ironroad.train.run-shows-road", "ironroad.train.run-view", "ironroad.train.parts.\\(scope)",
            "ironroad.medalSwitches.", "ironroad.train.medal-ghosts.\\(name(scope)).\\(activity.rawValue)",
            "ironroad.train.medal-ghosts.\\(name(scope)).revision", "ironroad.friends.order.\\(scope)", "ironroad.xpForecastEnabled",
            "ironroad.xpForecast.hasPlanned.\\(scope)", "ironroad.xpForecast.open.\\($0)", "ironroad.xpForecast.open.\\(connection.scope)",
            "ironroad.xpForecast.openFolders.\\($0)", "ironroad.xpForecast.padFoldedFolders.\\($0)", "ironroad.xpForecast.revealSeen.\\($0)",
            "ironroad.xpForecast.revealSeen.\\(connection.scope)",
        ],
        "how the next workout is set up, and no result of one": [
            "ironroad.train.ghost-pace.\\(Self.name(services.scope())).\\(activity.rawValue)",
            "ironroad.train.rematch.\\(Self.name(services.scope())).\\(activity.rawValue)", "ironroad.watch.run.\\(what).\\(activity.rawValue)",
        ],
        "the game: pets, gear, levels, fights and the road": [
            "ironroad.activePet.", "ironroad.fight.finished.\\(scope())", "ironroad.inventoryArrangement.",
            "ironroad.inventoryCompanionAcceptedAt.", "ironroad.journey.pendingSpend", "ironroad.journey.pendingSpend.\\(player)",
            "ironroad.journey.toldLostFight.\\(player)", "ironroad.journey.untoldWalk.\\(player)", "ironroad.lampRelay.outstandingByScope.v1",
            "ironroad.levels-lost.v1.\\(scope)", "ironroad.equipmentDiscovery.action.\\(scope).\\(id)",
        ],
        "Watch rival receipts by player, with the row ID, queue date and acknowledgement": [
            "ironroad.watch.rowReturns.",
        ],
        "ids, and nothing else of what they name": [
            "ironroad.personal-best.sheen-history.v1", "ironroad.train.recordedRuns", "ironroad.train.device",
        ],
        "an older build's, which a launch moves to a file that no backup has": [
            "ironroad.heartReference.", "ironroad.recoveryEnergySnapshot", "ironroad.train.machines",
        ],
    ]

    /// Files that save a setting and write its name another way.
    private static let otherSettings: [String: String] = [
        "MorningEnergyMoment": "when the morning's Energy was shown, and never when somebody woke",
        "RunPresentation": "how far or how long the next run is to be",
        "LevelUpNotificationService": "ids of the notices this device has shown",
        "TrainPanelController": "whether the panel is on, and the id and start of the workout that is on it",
        "SettingsLockScreenPanelRow": "whether the panel is on",
        "SettingsPlace": "whether this device shows Developer settings",
        "PhoneFirstRunHost": "whether the opening screens have been seen",
        "WatchLampRitualStore": "a lamp's rub that waits for its answer, under the name in PlayerTraces",
        "ChooserBoards": "whether the player has planned before, for the drawings",
        "FightEndingView": "the sound switch", "PhoneDiaryCelebrationView": "the sound switch", "PhoneKineticsForgeView": "the sound switch",
        "WorldMusicSpeaker": "the sound switch",
    ]

    @Test("Every file that writes to the disk or the Keychain is on the list")
    func everyFile() throws {
        let writes = [".write(to:", "createFile(atPath:", "createDirectory(", "FileHandle(forWritingTo:", "FileHandle(forUpdating:", ".moveItem(",
                      ".copyItem(", ".replaceItem", "OutputStream(", "SecItemAdd(", "ModelContainer(", "NSPersistentContainer(", "OutOfBackups.makeFolder("]
        let found = try Self.code().filter { file in writes.contains { Self.holds(file.code, $0) } }
        #expect(Set(found.map(\.name)).subtracting(Self.files.keys).sorted() == [],
                "Is anything in it from Apple Health, or of the player's body? Then make its folder with OutOfBackups.makeFolder. Say on the list which it is.")
        #expect(Set(Self.files.keys).subtracting(found.map(\.name)).sorted() == [], "On the list, but no longer in the code")
        for file in found {
            let isTold = Self.holds(file.code, "OutOfBackups.makeFolder(") || Self.holds(file.code, "isExcludedFromBackup = true")
            switch Self.files[file.name] {
            case .leftOut: #expect(isTold, "iOS is never told to leave out what \(file.name) writes")
            case .never:
                #expect([".cachesDirectory", "temporaryDirectory", "SecItemAdd("].contains { Self.holds(file.code, $0) }, "\(file.name)")
            case .kept: #expect(!isTold, "\(file.name) is left out, and the list says that it is in")
            case nil: continue
            }
        }
    }

    @Test("Every setting is on the list, because a backup has them all")
    func everySetting() throws {
        var found: Set<String> = [], unnamed: Set<String> = []
        let saves = ["defaults.set(", "defaults?.set(", "preferences.set(", ".standard.set(", "@AppStorage(", "@SceneStorage("]
        for file in try Self.code() {
            // A queue has a name too, and keeps nothing.
            let names = file.code.components(separatedBy: "\n").filter { Self.holds($0, "\"ironroad.") && !Self.holds($0, "DispatchQueue(label:") }
                .flatMap { $0.matches(of: #/"(ironroad\.[^"]*)"/#).map { String($0.1) } }
            found.formUnion(names)
            if names.isEmpty, saves.contains(where: { Self.holds(file.code, $0) }) { unnamed.insert(file.name) }
        }
        let listed = Set(Self.settings.values.joined())
        #expect(found.subtracting(listed).sorted() == [],
                "Does it say anything from Apple Health, or of the player's body? Then it is no setting: keep it in BodyFigures. Say on the list what it is.")
        #expect(listed.subtracting(found).sorted() == [], "On the list, but no longer in the code")
        #expect(listed.count == Self.settings.values.map(\.count).reduce(0, +), "One is on the list twice")
        #expect(unnamed.subtracting(Self.otherSettings.keys).sorted() == [], "Say on the list what it saves")
        #expect(Set(Self.otherSettings.keys).subtracting(unnamed).sorted() == [], "On the list, but no longer in the code")
    }

    @Test("Nothing is put in iCloud by the apps themselves")
    func noCloud() throws {
        for file in try Self.code() {
            for word in ["NSUbiquitousKeyValueStore", "CKContainer", "forUbiquityContainerIdentifier"] {
                #expect(!Self.holds(file.code, word), "\(file.name)")
            }
        }
    }

    private static func holds(_ code: String, _ words: String) -> Bool { code.range(of: words, options: .literal) != nil }

    /// The apps without their comments, and without the pages that only a test or a review opens.
    private static func code() throws -> [(name: String, code: String)] {
        try SwiftLiteralMask.swiftFiles(under: "app/sources")
            .filter { !$0.path.contains(#/(?:Proof|Fixture|Demo|Review|Samples|Practice|Scripted)\w*\.swift$/#) }
            .map { file in
                (String(file.path.split(separator: "/").last?.dropLast(".swift".count) ?? ""),
                 String(decoding: SwiftLiteralMask.mask(file.source, keepingStrings: true), as: UTF8.self))
            }
    }
}
