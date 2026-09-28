import Foundation
import IronroadCore

/// One line of a lift record's "Counts towards" list: which diary, which
/// tier, and the task's own words.
public struct DiaryCountsTowardsRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let diaryName: String
    public let tierName: String
    public let taskText: String

    public init(id: String, diaryName: String, tierName: String, taskText: String) {
        self.id = id
        self.diaryName = diaryName
        self.tierName = tierName
        self.taskText = taskText
    }
}

/// `PhoneLiftRecordScreen`'s "Counts towards" list (it-diaries-polish task
/// 3): every open, non-struck task whose `advancingTemplateIDs` names one
/// of this lift's equipment variants — the same union
/// `LogLiftsPresentation`'s Lifts-list mark reads, read here per lift
/// instead of merged across the whole book.
public enum DiaryCountsTowardsPresentation {
    public static func rows(_ book: DiariesPayload?, variantTemplateIDs: Set<String>) -> [DiaryCountsTowardsRow] {
        guard let book, !variantTemplateIDs.isEmpty else { return [] }
        var rows: [DiaryCountsTowardsRow] = []
        for diary in book.diaries {
            for tier in diary.tiers {
                for task in tier.tasks {
                    guard let advancing = task.advancingTemplateIDs,
                          !Set(advancing).isDisjoint(with: variantTemplateIDs)
                    else { continue }
                    rows.append(DiaryCountsTowardsRow(
                        id: task.id, diaryName: diary.name, tierName: DiaryCopy.tierName(tier.tier), taskText: task.text))
                }
            }
        }
        return rows
    }
}
