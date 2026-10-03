import Testing

@testable import IronroadAppOrchestration

/// Audit 3 Oct 2026, F45: Collections used to render nothing at all unless
/// both the item log and the pet store were present.
@Suite("Log Collections presentation")
struct LogCollectionsPresentationTests {
    @Test("The tab opens straight onto the item collection, then Pets")
    func opensOntoItemsThenPets() {
        let expected: [LogCollectionsPresentation.Section] = [.items, .pets]
        #expect(LogCollectionsPresentation.sections(hasItemLog: true, hasPets: true) == expected)
    }

    @Test("A missing store costs only its own section, which says so plainly",
          arguments: [(true, false), (false, true)])
    func missingStoreKeepsTheOther(hasItemLog: Bool, hasPets: Bool) {
        let sections = LogCollectionsPresentation.sections(hasItemLog: hasItemLog, hasPets: hasPets)
        #expect(LogCollectionsPresentation.showsTab(hasItemLog: hasItemLog, hasPets: hasPets))
        let expected: [LogCollectionsPresentation.Section] = [
            hasItemLog ? .items : .unavailable(.items),
            hasPets ? .pets : .unavailable(.pets)
        ]
        let shown: LogCollectionsPresentation.Section = hasItemLog ? .items : .pets
        #expect(sections == expected)
        #expect(sections.contains(shown))
    }

    @Test("Whenever the tab is offered it has content, whatever is missing",
          arguments: [(true, true), (true, false), (false, true), (false, false)])
    func neverEmpty(hasItemLog: Bool, hasPets: Bool) {
        let sections = LogCollectionsPresentation.sections(hasItemLog: hasItemLog, hasPets: hasPets)
        #expect(sections.count == 2)
        for section in sections {
            if case .unavailable(let part) = section {
                #expect(!LogCollectionsPresentation.unavailableMessage(part).isEmpty)
            }
        }
        #expect(LogCollectionsPresentation.showsTab(hasItemLog: hasItemLog, hasPets: hasPets)
                == (hasItemLog || hasPets))
    }

    @Test("Each missing part has its own plain message")
    func messagesDiffer() {
        #expect(LogCollectionsPresentation.unavailableMessage(.items)
                != LogCollectionsPresentation.unavailableMessage(.pets))
    }
}
