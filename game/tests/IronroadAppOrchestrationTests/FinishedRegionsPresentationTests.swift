import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("The page of finished regions")
struct FinishedRegionsPresentationTests {
    @Test("The last road finished is first, each with its boss, its day, its length and all that was lost there")
    func rows() throws {
        // Ten minutes to midnight in London, and the next day already in Paris.
        let ended = try Date("2027-06-14T22:50:00Z", strategy: .iso8601)
        let lost = [ItemStack(itemID: "bread", quantity: 3)]
        let archive = [
            JourneyArchivedRegionPayload(
                index: 0, regionID: "lowlands", name: nil, bossSpeciesID: "anvil", endedAt: ended, legs: 11, lost: lost),
            JourneyArchivedRegionPayload(
                index: 1, regionID: "r1", name: "Grey Fell", bossSpeciesID: "moss_witch", endedAt: ended, legs: 1, lost: [])
        ]
        let page = FinishedRegionsPresentation(archive: archive, timeZone: try #require(TimeZone(identifier: "Europe/London")))
        #expect(page.rows.map(\.name) == ["Grey Fell", WorldMapRegion.lowlands.name])
        #expect(page.rows.map(\.legs) == ["1 leg", "11 legs"])
        #expect(page.rows.last?.ended == "The Anvil was beaten on 14 June 2027.")
        #expect(page.rows.map(\.lossTitle) == ["Nothing was lost there.", "Lost there for good:"])
        #expect(page.rows.map(\.lost) == [[], lost])
        let abroad = FinishedRegionsPresentation(archive: archive, timeZone: try #require(TimeZone(identifier: "Europe/Paris")))
        #expect(abroad.rows.last?.ended == "The Anvil was beaten on 15 June 2027.")

        let words = [FinishedRegionsPresentation.title, FinishedRegionsPresentation.open, FinishedRegionsPresentation.close]
        for line in words + page.rows.flatMap({ [$0.ended, $0.legs, $0.lossTitle] }) {
            #expect(DisplayCopyPolicy.violations(in: line).isEmpty, "\(line)")
        }
    }
}
