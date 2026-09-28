import Foundation
import Testing
import IronroadCore

@testable import IronroadAppOrchestration

@Suite("Lift record's Counts towards list")
struct DiaryCountsTowardsPresentationTests {
    private static func task(id: String, text: String, advancing: [String]?) -> DiaryTaskPayload {
        DiaryTaskPayload(id: id, text: text, detail: nil, completedAt: nil, evidence: nil,
                         progress: nil, strike: nil, advancingTemplateIDs: advancing)
    }

    private static func book(_ tasks: [DiaryTaskPayload]) -> DiariesPayload {
        let tier = DiaryTierPayload(tier: .easy, name: "Easy", tasks: tasks, completedCount: 0, taskCount: tasks.count,
                                    reward: DiaryRewardPayload(items: [], claimable: false, claimedAt: nil))
        let diary = DiaryPayload(id: "barbell", name: "Barbell", motto: "Iron sharpens iron.", icon: "barbell",
                                 tiers: [tier])
        return DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [diary], notices: [])
    }

    @Test("A task whose advancing set names this lift's variant appears, with the diary, tier and task text")
    func matchingTaskAppears() {
        let book = Self.book([Self.task(id: "t1", text: "Log a working set of the barbell bench press.",
                                        advancing: ["t-bench-bb"])])
        let rows = DiaryCountsTowardsPresentation.rows(book, variantTemplateIDs: ["t-bench-bb", "t-bench-db"])
        #expect(rows.count == 1)
        #expect(rows[0].diaryName == "Barbell")
        #expect(rows[0].tierName == "Easy")
        #expect(rows[0].taskText == "Log a working set of the barbell bench press.")
    }

    @Test("A task whose advancing set names none of this lift's variants is left out")
    func nonMatchingTaskIsExcluded() {
        let book = Self.book([Self.task(id: "t1", text: "Log a working set of the barbell squat.",
                                        advancing: ["t-squat-bb"])])
        #expect(DiaryCountsTowardsPresentation.rows(book, variantTemplateIDs: ["t-bench-bb"]).isEmpty)
    }

    // Whether a task is finished or struck is decided server-side
    // (`DiaryAdvancement`, `SQLiteDiaryStoreTests`) and reaches the phone as
    // a nil `advancingTemplateIDs`; this only proves the presentation layer
    // reads that signal. Put beside a task whose set does name the lift, so
    // a bug that stopped filtering by advancing set entirely — not only one
    // that happened to leave the whole result empty — fails this.
    @Test("A task with a nil advancing set (server: finished or struck) is left out, even beside a matching task")
    func nilAdvancingSetIsExcludedAmongOthers() {
        let book = Self.book([
            Self.task(id: "t1", text: "Log a working set of the barbell bench press.", advancing: nil),
            Self.task(id: "t2", text: "Squat your body mass for five repetitions.", advancing: ["t-bench-bb"])
        ])
        let rows = DiaryCountsTowardsPresentation.rows(book, variantTemplateIDs: ["t-bench-bb"])
        #expect(rows.map(\.id) == ["t2"])
    }

    @Test("No book, or no variant ids, means an empty list and no error")
    func emptyInputsProduceNoRows() {
        #expect(DiaryCountsTowardsPresentation.rows(nil, variantTemplateIDs: ["t-bench-bb"]).isEmpty)
        let book = Self.book([Self.task(id: "t1", text: "x", advancing: ["t-bench-bb"])])
        #expect(DiaryCountsTowardsPresentation.rows(book, variantTemplateIDs: []).isEmpty)
    }
}
