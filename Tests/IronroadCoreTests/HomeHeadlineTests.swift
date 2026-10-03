import Foundation
import Testing
@testable import IronroadCore

/// Audit finding F03: the phone Home led with Power level and the Watch Home
/// with Total level. Both now render from `HomeHeadline`.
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

    @Test("two surfaces built from the same inputs agree")
    func surfacesAgree() {
        let phone = HomeHeadline(power: 42, total: 480)
        let watch = HomeHeadline(levelsBySkill: Self.levels)
        #expect(HomeHeadline(power: watch.power, total: watch.total) == watch)
        #expect(phone.primaryValue == 42 && phone.secondaryValue == 480)
    }

    private static func appSource(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    /// Limits: a source check that both Home screens read the shared model and
    /// neither names Total level as its hero; it cannot see rendered output.
    @Test("phone and Watch Home both render from the shared headline")
    func homeScreensUseTheSharedModel() throws {
        let phone = try Self.appSource("Apps/iOS/PhoneHomeScreen.swift")
        let watch = try Self.appSource("Apps/watchOS/WatchCharacterHomeScreen.swift")
        for (name, source) in [("phone", phone), ("watch", watch)] {
            #expect(source.contains("headline.primaryValue"), "\(name) Home must render headline.primaryValue")
            #expect(source.contains("HomeHeadline.primaryTitle"), "\(name) Home must use the shared title")
            #expect(!source.contains("\"TOTAL LEVEL\""), "\(name) Home must not lead with Total level")
        }
    }
}
