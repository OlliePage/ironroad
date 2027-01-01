import Foundation
import Testing
@testable import IronroadCore

/// Audit finding F03: the phone Home led with Power level and the Watch Home
/// with Total level. Power now leads the Home surfaces (phone, Watch, widget
/// and complication) from `HomeHeadline`; both Skills tabs lead with Total
/// level, the OSRS skills-tab sum (Ollie, 3 and 4 Oct 2026).
@Suite("Home headline")
struct HomeHeadlineTests {
    private static let levels: [Skill: Int] = Dictionary(
        uniqueKeysWithValues: Skill.allCases.enumerated().map { ($1, 20 + $0 * 4) })

    @Test("the headline leads with Power and carries the total second")
    func powerIsPrimary() {
        let headline = HomeHeadline(levelsBySkill: Self.levels)
        #expect(headline.primaryValue == HeadlineNumbers.powerLevel(levelsBySkill: Self.levels))
        #expect(headline.secondaryValue == HeadlineNumbers.totalLevel(levelsBySkill: Self.levels))
        #expect(headline.primaryValue != headline.secondaryValue)
        #expect(HomeHeadline.primaryTitle == "Power level")
    }

    @Test("an untrained account reads Power 1 and Total 15, and the pair is kept as given")
    func untrainedAndExplicitValues() {
        let untrained = HomeHeadline(levelsBySkill: [:])
        #expect(untrained.primaryValue == 1)
        #expect(untrained.secondaryValue == Skill.allCases.count)
        let given = HomeHeadline(power: 42, total: 480)
        #expect(given.primaryValue == 42 && given.secondaryValue == 480)
    }

    private static func appSource(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    /// Limits: a source check that both Home screens read the shared model and
    /// neither names Total level as its hero; it cannot see rendered output.
    @Test("Power leads the Home surfaces and Total leads both Skills tabs, all from the shared headline")
    func homeScreensUseTheSharedModel() throws {
        let phone = try Self.appSource("app/sources/iOS/PhoneHomeScreen.swift")
        let watch = try Self.appSource("app/sources/watchOS/WatchCharacterHomeScreen.swift")
        // The Skills tabs lead with Total level on both devices.
        let watchSkills = try Self.appSource("app/sources/watchOS/WatchSkillGridScreen.swift")
        let phoneSkills = try Self.appSource("app/sources/iOS/PhoneSkillGridScreen.swift")
        // The Watch launcher's Home tile (WatchWorkoutsRootScreen passes it the headline).
        let launcher = try Self.appSource("app/sources/watchOS/WatchWorkoutDashboard.swift")
        // The complication reads its value and title through the headline too,
        // both when the Watch publishes it and when the widget reads it itself.
        let complication = SwiftLiteralMask.maskedLines(
            try Self.appSource("app/sources/WatchComplicationSupport/WatchComplicationData.swift")).joined(separator: "\n")
        let publisher = SwiftLiteralMask.maskedLines(
            try Self.appSource("app/sources/watchOS/WatchComplicationPublisher.swift")).joined(separator: "\n")
        // The iPhone Skills widget (view and its gallery description) leads with Power too.
        let widgetView = try Self.appSource("app/sources/SkillsWidgetSupport/SkillsWidgetView.swift")
        let widgetEntry = try Self.appSource("app/sources/SkillsWidgets/IronroadSkillsWidget.swift")
        #expect(widgetView.contains("headline.primaryValue"), "the widget must render headline.primaryValue")
        #expect(widgetView.contains("headline.secondaryValue"), "the widget must carry the total beneath, from the headline")
        #expect(widgetView.contains("HomeHeadline.primaryTitle"), "the widget must use the shared title")
        #expect(widgetView.contains("HomeHeadline.secondaryTitle"), "the widget must use the shared secondary title")
        #expect(!widgetView.contains("\"TOTAL LEVEL\""), "the widget must not lead with Total level")
        #expect(!widgetView.contains("snapshot.totalLevel"), "the widget must read the headline, not the bare total")
        #expect(!widgetEntry.contains("total level with"), "the widget description must lead with Power level")
        #expect(complication.contains("headline.primaryValue"), "the complication's Power reading must come from HomeHeadline")
        #expect(complication.contains(".fitness: Self.headline(HomeHeadline("), "stats must build the Power reading with headline(HomeHeadline(...))")
        #expect(complication.contains("HomeHeadline.primaryShortTitle"), "the complication's title must come from HomeHeadline")
        #expect(!complication.contains("powerLevel(levelsBySkill"), "the complication must not compute Power itself")
        #expect(publisher.contains(".headline(skills.headline"), "the published reading must be built from the headline")
        #expect(!publisher.contains("fitnessLevel"), "the publisher must not read Power around the headline")
        #expect(!launcher.contains("\"Total level"), "Watch launcher Home tile must lead with Power level")
        #expect(!launcher.contains("totalLevel"), "Watch launcher Home tile must take the headline, not a bare total")
        #expect(watch.contains("HomeHeadline.secondaryTitle"), "Watch Home keeps Total level beneath Power")
        #expect(watchSkills.contains("HomeHeadline.secondaryTitle") && watchSkills.contains("headline.secondaryValue"),
                "Watch Skills tab must lead with Total level from the shared headline")
        #expect(!watchSkills.contains("HomeHeadline.primaryTitle"), "Watch Skills tab must not lead with Power")
        #expect(!watchSkills.contains("totalLevel: viewModel.totalLevel"), "Watch Skills tab must build from viewModel.headline")
        #expect(phoneSkills.contains("TotalLevelLine(grid: viewModel") && phoneSkills.contains("FriendsCopy.totalLevel(grid.totalLevel)"),
                "phone Skills shows the current total")
        #expect(phone.contains("EquipmentWeapon") && !phone.contains("HomeHeadline.primaryTitle") && !phone.contains("bestFitnessLevel"))
        for (name, source) in [("phone", phone), ("watch", watch), ("watch launcher", launcher)] {
            #expect(source.contains("headline.primaryValue") || source.contains("headline?.primaryValue"), "\(name) Home must render headline.primaryValue")
            if name != "phone" {
                #expect(source.contains("HomeHeadline.primaryTitle"), "\(name) Home must use the shared title")
            }
            #expect(!source.contains("\"TOTAL LEVEL\""), "\(name) Home must not lead with Total level")
        }
    }
}
