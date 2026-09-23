import Foundation
import Testing

@testable import IronroadCore

@Suite("Diary catalogue")
struct DiaryCatalogueTests {

    private static let recordURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("docs/product/2026-09-22-diaries.md", isDirectory: false)

    /// The product record's task tables, diary by diary, in order.
    private func recordTables() throws -> [DiaryID: [(tier: String, text: String)]] {
        let text = try String(contentsOf: Self.recordURL, encoding: .utf8)
        var tables: [DiaryID: [(tier: String, text: String)]] = [:]
        var current: DiaryID?
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("## ") { current = nil; continue }
            if line.hasPrefix("### ") {
                let name = line.dropFirst(4).split(separator: " ").first.map(String.init)?.lowercased() ?? ""
                current = DiaryID(rawValue: name)
                continue
            }
            guard let diary = current, line.hasPrefix("| "), !line.hasPrefix("| Tier"), !line.hasPrefix("|---") else {
                continue
            }
            let cells = line.split(separator: "|", omittingEmptySubsequences: true)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count == 2, ["Easy", "Medium", "Hard", "Elite"].contains(cells[0]) else { continue }
            tables[diary, default: []].append((cells[0], cells[1]))
        }
        return tables
    }

    @Test("There are 125 tasks, with the product record's count in every tier")
    func counts() {
        #expect(LegacyDiaryCatalogue.tasks.count == 125)
        let expected: [DiaryID: [Int]] = [
            .barbell: [5, 5, 6, 5], .dumbbell: [5, 5, 5, 5], .calisthenics: [5, 6, 6, 5],
            .road: [4, 4, 4, 5], .hills: [3, 3, 3, 3], .water: [4, 5, 5, 5], .mobility: [4, 4, 3, 3]
        ]
        for diary in DiaryID.legacyAll {
            let counts = DiaryTier.allCases.map { LegacyDiaryCatalogue.tasks(in: diary, tier: $0).count }
            #expect(counts == expected[diary], "\(diary.rawValue)")
        }
    }

    @Test("Every task says, word for word and in order, what the product record says")
    func textMatchesTheRecord() throws {
        let tables = try recordTables()
        for diary in DiaryID.legacyAll {
            let record = tables[diary] ?? []
            let catalogue = LegacyDiaryCatalogue.tasks.filter { $0.diary == diary }
            #expect(record.count == catalogue.count, "\(diary.rawValue): record \(record.count), catalogue \(catalogue.count)")
            for (row, task) in zip(record, catalogue) {
                #expect(row.text == task.text, "\(task.id)")
                #expect(row.tier == DiaryCopy.tierName(task.tier), "\(task.id)")
            }
        }
    }

    @Test("Ids are unique, stable in shape and name their own diary and tier")
    func ids() {
        let ids = LegacyDiaryCatalogue.tasks.map(\.id)
        #expect(Set(ids).count == ids.count)
        for task in LegacyDiaryCatalogue.tasks {
            let parts = task.id.split(separator: ".").map(String.init)
            #expect(parts.count == 3, "\(task.id)")
            #expect(parts.first == task.diary.rawValue, "\(task.id)")
            #expect(parts.dropFirst().first == task.tier.rawValue, "\(task.id)")
            #expect(parts.last?.allSatisfy { $0.isLowercase || $0.isNumber || $0 == "-" } == true, "\(task.id)")
            #expect(LegacyDiaryCatalogue.task(task.id) == task)
        }
    }

    @Test("Tasks are grouped diary by diary and tier by tier")
    func ordering() {
        var seen: [(DiaryID, DiaryTier)] = []
        for task in LegacyDiaryCatalogue.tasks where seen.last.map({ $0 != (task.diary, task.tier) }) ?? true {
            seen.append((task.diary, task.tier))
        }
        let expected = DiaryID.legacyAll.flatMap { diary in DiaryTier.allCases.map { (diary, $0) } }
        #expect(seen.map(\.0) == expected.map(\.0))
        #expect(seen.map(\.1) == expected.map(\.1))
    }

    @Test("Every diary string passes the vocabulary rules at its tier")
    func copyPasses() {
        for text in DiaryCopy.recordStrings() {
            #expect(DisplayCopyPolicy.violations(in: text, context: "diaries").isEmpty, "\(text)")
        }
        for text in DiaryCopy.noticeStrings() {
            #expect(DisplayCopyPolicy.violations(in: text, context: "diaryNotices").isEmpty, "\(text)")
        }
        #expect(DisplayCopyPolicy.Contexts.tier(for: "diaries") == .record)
        #expect(DisplayCopyPolicy.Contexts.tier(for: "diaryNotices") == .instruction)
    }

    @Test("A tier pays its lamp, and Elite adds the diary's cosmetic in its slot")
    func rewards() {
        #expect(DiaryRewards.items(diary: .road, tier: .easy).map(\.rawValue) == ["lamp_lesser"])
        #expect(DiaryRewards.items(diary: .road, tier: .medium).map(\.rawValue) == ["lamp_standard"])
        #expect(DiaryRewards.items(diary: .road, tier: .hard).map(\.rawValue) == ["lamp_greater"])
        #expect(DiaryRewards.items(diary: .road, tier: .elite).map(\.rawValue) == ["lamp_radiant", "mile_eaters_leggings"])
        let slots: [DiaryID: WornSlot] = [
            .barbell: .body, .dumbbell: .hands, .calisthenics: .cape, .road: .legs,
            .hills: .head, .water: .neck, .mobility: .ring
        ]
        for diary in DiaryID.legacyAll {
            let cosmetic = DiaryRewards.cosmetic(for: diary)
            #expect(cosmetic != nil, "\(diary.rawValue)")
            let item = cosmetic.flatMap(ItemCatalog.item)
            #expect(item?.kind == .cosmetic, "\(diary.rawValue)")
            #expect(item?.slot == slots[diary], "\(diary.rawValue)")
        }
        for tier in DiaryTier.allCases {
            #expect(ItemCatalog.item(DiaryRewards.lamp(for: tier))?.kind == .lamp)
        }
    }

    @Test("Up to three task messages stand alone; more collapse, and tier messages always stay")
    func noticeLines() {
        func notice(_ id: String, tierMessage: String? = nil) -> DiaryNoticePayload {
            DiaryNoticePayload(taskID: id, diary: .road, tier: .easy, completedAt: Date(timeIntervalSince1970: 0),
                               message: DiaryCopy.taskNotice(.road, .easy), tierMessage: tierMessage)
        }
        let three = (1...3).map { notice("t\($0)") }
        #expect(DiaryCopy.noticeLines(three).count == 3)
        #expect(DiaryCopy.noticeLines(three).first == "Well done! You have completed an easy task in the Road Diary.")

        let five = (1...4).map { notice("t\($0)") } + [notice("t5", tierMessage: DiaryCopy.tierNotice(.road, .easy))]
        #expect(DiaryCopy.noticeLines(five) == [
            "You have completed 5 diary tasks.",
            "Congratulations! You have completed all of the easy tasks in the Road Diary."
        ])
        #expect(DiaryCopy.taskNotice(.water, .elite) == "Well done! You have completed an elite task in the Water Diary.")
    }

    @Test("Every requirement's movements and kinds are ones the judge can see")
    func requirementsAreJudgeable() {
        for task in LegacyDiaryCatalogue.tasks {
            switch task.requirement {
            case .distinctLifts(_, let count): #expect(count > 1, "\(task.id)")
            case .weeksInARow(_, let weeks, let minimum): #expect(weeks > 1 && minimum > 0, "\(task.id)")
            case .outingPace(_, let metres, let seconds): #expect(metres > 0 && seconds > 0, "\(task.id)")
            case .estimatedTotal(let matchers, let ratio): #expect(matchers.count == 3 && ratio > 0, "\(task.id)")
            default: break
            }
        }
    }
}
