import Testing
import IronroadCore

@testable import IronroadAppOrchestration

// `ShellDestinationTests` is declared in `ShellOverlayPresentationTests.swift`;
// these two are added to that same suite type rather than redeclaring it.
extension ShellDestinationTests {

    @Test("Watch keeps its established destinations while Friends stays on the phone and iPad")
    func watchParity() {
        // Written out, so a new tab on the iPhone cannot reach the Watch by itself.
        #expect(ShellDestination.watchDestinations
            == [.home, .skills, .adventureLog, .quests, .inventory, .wornEquipment, .settings])
        #expect(!ShellDestination.watchDestinations.contains(.bag))
        #expect(ShellDestination.watchDestinations.count == Set(ShellDestination.watchDestinations).count)
    }

    @Test("The bag keeps its original identity when Settings joins the shell")
    func bag() {
        #expect(ShellDestination.bag.seed == 2_007)
        // Labelled "Inventory" for the player (Ollie, 28 Sep 2026); its
        // identity (seed, asset, accessibility id) is unchanged.
        #expect(ShellDestination.bag.title == "Inventory")
        #expect(ShellDestination.bag.compactTitle == "INVENTORY")
        #expect(ShellDestination.bag.navigationAssetName == "NavInventory")
        #expect(ShellDestination.bag.accessibilityIDComponent == "bag")
        #expect(ShellDestination.map.seed == 2_000)
    }

    @Test("Train is the third of five at the foot, and is not there until it is switched on")
    func rows() {
        let today: [ShellDestination] = [.map, .home, .adventureLog, .settings]
        let top: [ShellDestination] = [.skills, .quests, .inventory, .wornEquipment, .friends]
        #expect(ShellDestination.tabs(inFight: false, showsTrain: false).bottom == today)
        #expect(ShellDestination.tabs(inFight: false, showsTrain: false).top == top)
        #expect(ShellDestination.tabs(inFight: false, showsTrain: true).bottom
            == [.map, .home, .train, .adventureLog, .settings])
        #expect(ShellDestination.tabs(inFight: false, showsTrain: true).top == top)
    }

    @Test("In a fight there is no top row and no Train, and the Map tile becomes the Bag tile", arguments: [false, true])
    func fightRows(showsTrain: Bool) {
        let tabs = ShellDestination.tabs(inFight: true, showsTrain: showsTrain)
        #expect(tabs.top.isEmpty)
        #expect(tabs.bottom == [.bag, .home, .adventureLog, .settings])
    }

    @Test("Train is added last, so no other tab's stone changes")
    func trainIdentity() {
        #expect(ShellDestination.friends.seed == 2_009)
        #expect(ShellDestination.train.seed == 2_010)
        #expect(ShellDestination.train.title == "Train")
        #expect(ShellDestination.train.compactTitle == "TRAIN")
        #expect(ShellDestination.train.navigationAssetName == "NavTrain")
        #expect(ShellDestination.train.accessibilityIDComponent == "train")
    }

    @Test("The Quests tab is called Challenges; its identifiers are unchanged (Ollie, 28 Sep 2026)")
    func noticeBoardRename() {
        #expect(ShellDestination.quests.title == "Challenges")
        #expect(ShellDestination.quests.compactTitle == "CHALLENGES")
        #expect(ShellDestination.quests.accessibilityIDComponent == "quests")
        #expect(ShellDestination.quests.navigationAssetName == "NavQuests")
    }

    @Test("Every registered shellDestinations string passes the app-wide speech rule")
    func registeredCopyPassesPolicy() {
        ShellDestination.registerDisplayStrings()
        let entries = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "shellDestinations" }
        #expect(!entries.isEmpty)
        for entry in entries {
            let violations = DisplayCopyPolicy.violations(in: entry.text, context: entry.context)
            #expect(violations.isEmpty, "\"\(entry.text)\" contains \(violations)")
        }
        // Every other tab stays under the strict rule, where this word fails.
        #expect(!entries.map(\.text).contains("Train"))
        #expect(!DisplayCopyPolicy.violations(in: "Train", context: "shellDestinations").isEmpty)
    }

    @Test("Train's title and every fixed sentence on its pages are registered and pass the looser rule for logging")
    func workoutLogCopy() {
        WorkoutLogCopy.registerDisplayStrings()
        let lines = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "workoutLog" }.map(\.text)
        #expect(lines.contains("Train") && lines.contains("TRAIN"))
        #expect(lines.contains("Your routines show here"))
        for line in lines {
            #expect(DisplayCopyPolicy.violations(in: line, context: "workoutLog").isEmpty, "\(line)")
            #expect(DeveloperWords.found(in: line).isEmpty, "\(line)")
        }
    }
}
