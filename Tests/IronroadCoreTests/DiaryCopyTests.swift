import Foundation
import Testing

@testable import IronroadCore

/// `DiaryCopy.noticeLines(_:)`'s collapsing rule, restored (fix round 1 of
/// pl-content-pipeline Task 4) after `DiaryCatalogueTests.noticeLines` was
/// deleted along with the rest of that file. `DiaryCopy.taskNotice`/
/// `tierNotice` read a `DiaryDefinition` now, not a closed `DiaryID` case
/// list, so this test builds its own hand-made definitions rather than
/// naming a real diary.
@Suite("Diary copy")
struct DiaryCopyTests {
    private static let road = DiaryDefinition(id: "road", name: "Road", motto: "Distance and pace on foot.", icon: "road")
    private static let water = DiaryDefinition(id: "water", name: "Water", motto: "Swim, row, paddle.", icon: "water")

    private func notice(_ id: String, tierMessage: String? = nil) -> DiaryNoticePayload {
        DiaryNoticePayload(taskID: id, diary: Self.road.id, tier: .easy, completedAt: Date(timeIntervalSince1970: 0),
                           message: DiaryCopy.taskNotice(Self.road, .easy), tierMessage: tierMessage)
    }

    @Test("Up to three task messages stand alone; more collapse, and tier messages always stay")
    func noticeLines() {
        let three = (1...3).map { notice("t\($0)") }
        #expect(DiaryCopy.noticeLines(three).count == 3)
        #expect(DiaryCopy.noticeLines(three).first == "Well done! You have completed an easy task in the Road Diary.")

        let five = (1...4).map { notice("t\($0)") } + [notice("t5", tierMessage: DiaryCopy.tierNotice(Self.road, .easy))]
        #expect(DiaryCopy.noticeLines(five) == [
            "You have completed 5 diary tasks.",
            "Congratulations! You have completed all of the easy tasks in the Road Diary."
        ])
        #expect(DiaryCopy.taskNotice(Self.water, .elite) == "Well done! You have completed an elite task in the Water Diary.")
    }
}
