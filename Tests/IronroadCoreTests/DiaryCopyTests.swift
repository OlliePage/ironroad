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

    @Test("Push copy: tier title/body, whole-diary title/body, and Elite's two-reward grammar")
    func pushCopy() {
        let barbell = DiaryDefinition(id: "barbell", name: "Barbell", motto: "Move real weight.", icon: "barbell")
        #expect(DiaryCopy.pushTierTitle(barbell, .medium) == "Barbell Diary: Medium complete")
        #expect(DiaryCopy.pushTierBody(barbell, .medium, rewardNames: ["Standard Lamp"]) ==
            "Congratulations! You have completed all of the medium tasks in the Barbell Diary. "
            + "Your Standard Lamp is ready to claim.")
        #expect(DiaryCopy.pushTierBody(barbell, .elite, rewardNames: ["Radiant Lamp", "Barbell Cape"]) ==
            "Congratulations! You have completed all of the elite tasks in the Barbell Diary. "
            + "Your Radiant Lamp and Barbell Cape are ready to claim.")
        #expect(DiaryCopy.pushDiaryCompleteTitle(barbell) == "Barbell Diary complete")
        #expect(DiaryCopy.pushDiaryCompleteBody(barbell) ==
            "You have completed every task in the Barbell Diary. Your rewards are ready to claim.")
    }
}
