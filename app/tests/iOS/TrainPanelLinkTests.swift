import Foundation
import Testing

@testable import Ironroad

/// Any app on the phone can open a link of Ironroad's, so only the panel's own is taken.
@Suite("Lock Screen panel's link")
struct TrainPanelLinkTests {
    @Test("The panel's link is taken, and nothing beside it", arguments: [
        ("ironroad://train/workout", true), ("ironroad://train/workout?x=1", false), ("ironroad://train/workout#x", false),
        ("ironroad://train/workout/", false), ("ironroad://a@train/workout", false), ("ironroad://train:1/workout", false),
        ("ironroad://train/%77orkout", false), ("https://train/workout", false), ("ironroad://widget/skills", false),
    ])
    func accepts(_ link: String, _ isPanels: Bool) throws {
        let url = try #require(URL(string: link))
        #expect(TrainPanelLink.accepts(url) == isPanels)
        #expect(!SkillsWidgetContract.accepts(url) || link == "ironroad://widget/skills")
    }
}
