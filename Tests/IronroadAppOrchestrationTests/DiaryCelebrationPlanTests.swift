import Foundation
import Testing
import IronroadCore

@testable import IronroadAppOrchestration

@Suite("Diary celebration plan")
struct DiaryCelebrationPlanTests {
    private static func task(
        id: String, text: String = "Bench press your body mass for 5 repetitions", completedAt: Date? = Date(),
        points: Int? = nil
    ) -> DiaryTaskPayload {
        DiaryTaskPayload(id: id, text: text, detail: nil, completedAt: completedAt, evidence: completedAt == nil ? nil : "done",
                         progress: nil, strike: nil, points: points)
    }

    private static func tier(
        _ tier: DiaryTier, tasks: [DiaryTaskPayload], claimedAt: Date? = nil, lampName: String = "Standard Lamp"
    ) -> DiaryTierPayload {
        let completed = tasks.filter(\.isComplete).count
        return DiaryTierPayload(
            tier: tier, name: DiaryCopy.tierName(tier), tasks: tasks, completedCount: completed, taskCount: tasks.count,
            reward: DiaryRewardPayload(
                items: [DiaryRewardItemPayload(itemID: "lamp", name: lampName, quantity: 1)],
                claimable: completed == tasks.count && !tasks.isEmpty, claimedAt: claimedAt))
    }

    private static func diary(id: DiaryID = "barbell", name: String = "Barbell", tiers: [DiaryTierPayload]) -> DiaryPayload {
        DiaryPayload(id: id, name: name, motto: "Iron sharpens iron.", icon: "barbell", tiers: tiers)
    }

    private static func notice(taskID: String, diary: DiaryID, tier: DiaryTier, tierMessage: String? = nil) -> DiaryNoticePayload {
        DiaryNoticePayload(taskID: taskID, diary: diary, tier: tier, completedAt: Date(),
                           message: "Well done!", tierMessage: tierMessage)
    }

    // MARK: - Task pages

    @Test("A single task notice becomes one page with one row and no session pager")
    func singleTask() {
        let book = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [
            Self.diary(tiers: [Self.tier(.easy, tasks: [Self.task(id: "e1"), Self.task(id: "e2", completedAt: nil)])])
        ], notices: [])
        let notices = [Self.notice(taskID: "e1", diary: "barbell", tier: .easy)]
        let pages = DiaryCelebrationPlan.pages(notices: notices, book: book)
        #expect(pages.count == 1)
        guard case .task(let page) = pages[0] else { Issue.record("expected a task page"); return }
        #expect(page.rows.count == 1)
        #expect(page.pageCount == 1)
        #expect(page.tickedRowID == "e1")
        #expect(!page.isCollapsed)
        #expect(page.summaryLine == nil)
    }

    @Test("Three task notices from one workout become three ordered pages, each ticking the next row")
    func threeTaskSession() {
        let tasks = ["a1", "a2", "a3"].map { Self.task(id: $0) }
        let book = Self.diary(tiers: [Self.tier(.easy, tasks: tasks)])
        let payload = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [book], notices: [])
        let notices = ["a1", "a2", "a3"].map { Self.notice(taskID: $0, diary: "barbell", tier: .easy) }
        let pages = DiaryCelebrationPlan.pages(notices: notices, book: payload)
        #expect(pages.count == 3)
        for (index, page) in pages.enumerated() {
            guard case .task(let taskPage) = page else { Issue.record("expected a task page"); continue }
            #expect(taskPage.rows.count == 3)
            #expect(taskPage.pageNumber == index + 1)
            #expect(taskPage.rows[index].state == .current)
            #expect(taskPage.rows.prefix(index).allSatisfy { $0.state == .done })
        }
        guard case .task(let last) = pages[2] else { Issue.record("expected a task page"); return }
        #expect(last.isLastPage)
        #expect(last.summaryLine == "3 tasks ticked this visit")
    }

    @Test("Each session row's progress line counts the tier as of that row's own tick, not the whole visit")
    func sessionProgressLinesCountAtEachTick() {
        // Four of six medium tasks were already ticked before the visit;
        // the visit ticks m4 and m5, so the book now says five of six.
        let tasks = (1...6).map { Self.task(id: "m\($0)", completedAt: $0 <= 5 ? Date() : nil) }
        let book = DiariesPayload(catalogueVersion: 1, evidenceSince: nil,
                                  diaries: [Self.diary(tiers: [Self.tier(.medium, tasks: tasks)])], notices: [])
        let notices = ["m4", "m5"].map { Self.notice(taskID: $0, diary: "barbell", tier: .medium) }
        let pages = DiaryCelebrationPlan.pages(notices: notices, book: book)
        guard case .task(let page) = pages.last else { Issue.record("expected a task page"); return }
        #expect(page.rows.map(\.progressLine) == [
            "4 of 6 medium · 2 more for the Standard Lamp",
            "5 of 6 medium · 1 more for the Standard Lamp"
        ])
    }

    @Test("More than three task notices collapse into one already-ticked page")
    func collapsedSession() {
        let tasks = (1...4).map { Self.task(id: "t\($0)") }
        let book = Self.diary(tiers: [Self.tier(.easy, tasks: tasks)])
        let payload = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [book], notices: [])
        let notices = (1...4).map { Self.notice(taskID: "t\($0)", diary: "barbell", tier: .easy) }
        let pages = DiaryCelebrationPlan.pages(notices: notices, book: payload)
        #expect(pages.count == 1)
        guard case .task(let page) = pages[0] else { Issue.record("expected a task page"); return }
        #expect(page.isCollapsed)
        #expect(page.rows.allSatisfy { $0.state == .done })
        #expect(page.chatLine == DiaryCopy.collapsedNotice(count: 4))
        #expect(page.summaryLine == DiaryCopy.sessionSummary(count: 4))
    }

    @Test("A notice whose task has since unticked drops silently from the plan")
    func unTickedNoticeDrops() {
        let tasks = [Self.task(id: "e1", completedAt: nil), Self.task(id: "e2")]
        let book = Self.diary(tiers: [Self.tier(.easy, tasks: tasks)])
        let payload = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [book], notices: [])
        let notices = [Self.notice(taskID: "e1", diary: "barbell", tier: .easy),
                       Self.notice(taskID: "e2", diary: "barbell", tier: .easy)]
        let pages = DiaryCelebrationPlan.pages(notices: notices, book: payload)
        #expect(pages.count == 1)
        guard case .task(let page) = pages[0] else { Issue.record("expected a task page"); return }
        #expect(page.rows.map(\.id) == ["e2"])
    }

    // MARK: - Tier / Elite / diary pages

    @Test("A tier-finishing notice never produces its own task page; it becomes a tier page naming the last task")
    func tierFold() {
        let tasks = (1...5).map { Self.task(id: "m\($0)") }
        // Easy and Hard stay incomplete so the diary itself is not done —
        // isolating "this tier finished" from "the whole diary finished".
        let book = Self.diary(tiers: [
            Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: nil)]),
            Self.tier(.medium, tasks: tasks),
            Self.tier(.hard, tasks: [Self.task(id: "h1", completedAt: nil)])
        ])
        let payload = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [book], notices: [])
        let notices = [Self.notice(taskID: "m5", diary: "barbell", tier: .medium,
                                   tierMessage: "Congratulations! You have completed all of the medium tasks in the Barbell Diary.")]
        let pages = DiaryCelebrationPlan.pages(notices: notices, book: payload)
        #expect(pages.count == 1)
        guard case .tier(let page) = pages[0] else { Issue.record("expected a tier page"); return }
        #expect(page.intensity == .tier)
        #expect(page.lastTaskText == DiaryCopy.lastTaskLine("Bench press your body mass for 5 repetitions"))
        #expect(page.headline == DiaryCopy.tierCompleteHeadline(.medium))
    }

    @Test("An Elite tier gets the biggest variant even when the diary is not yet complete elsewhere")
    func eliteIsBiggest() {
        let easy = Self.tier(.easy, tasks: [Self.task(id: "e1", completedAt: nil)])
        let elite = Self.tier(.elite, tasks: [Self.task(id: "x1")])
        let book = Self.diary(tiers: [easy, elite])
        let payload = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [book], notices: [])
        let notices = [Self.notice(taskID: "x1", diary: "barbell", tier: .elite, tierMessage: "Congratulations!")]
        let pages = DiaryCelebrationPlan.pages(notices: notices, book: payload)
        guard case .tier(let page) = pages[0] else { Issue.record("expected a tier page"); return }
        #expect(page.intensity == .eliteOrDiary)
        #expect(!page.isDiaryComplete)
    }

    @Test("Finishing the whole diary reads as complete, carries the second chat line, and sorts to the end of the batch")
    func wholeDiaryLast() {
        let easyTasks = [Self.task(id: "e1")]
        let hardTasks = [Self.task(id: "h1")]
        let easy = Self.tier(.easy, tasks: easyTasks)
        let hard = Self.tier(.hard, tasks: hardTasks)
        let book = Self.diary(name: "Hills", tiers: [easy, hard])
        let payload = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [book], notices: [])
        // Arrival order puts the diary-completing notice first; the plan
        // must still play it last (DESIGN.md §2 rule 2).
        let notices = [
            Self.notice(taskID: "h1", diary: "barbell", tier: .hard, tierMessage: "Congratulations!"),
            Self.notice(taskID: "e1", diary: "barbell", tier: .easy, tierMessage: "Congratulations!")
        ]
        let pages = DiaryCelebrationPlan.pages(notices: notices, book: payload)
        #expect(pages.count == 2)
        guard case .tier(let first) = pages[0], case .tier(let last) = pages[1] else {
            Issue.record("expected two tier pages"); return
        }
        #expect(first.tier == .easy)
        #expect(last.tier == .hard)
        #expect(last.isDiaryComplete)
        #expect(last.headline == DiaryCopy.diaryCompleteHeadline)
        #expect(last.secondChatLine == DiaryCopy.diaryCompleteNotice(
            DiaryCatalogue.builtIn.diaries.first { $0.id == "barbell" }!))
    }

    @Test("More than three tiers at once produce one catch-up page instead of a fireworks marathon")
    func catchUpThreshold() {
        let ids: [DiaryID] = ["barbell", "dumbbell", "road", "hills"]
        var diaries: [DiaryPayload] = []
        var notices: [DiaryNoticePayload] = []
        for id in ids {
            let t = Self.tier(.easy, tasks: [Self.task(id: "\(id.rawValue)-1")])
            diaries.append(Self.diary(id: id, name: id.rawValue.capitalized, tiers: [t]))
            notices.append(Self.notice(taskID: "\(id.rawValue)-1", diary: id, tier: .easy, tierMessage: "Congratulations!"))
        }
        let payload = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: diaries, notices: [])
        let pages = DiaryCelebrationPlan.pages(notices: notices, book: payload)
        #expect(pages.count == 1)
        guard case .catchUp(let page) = pages[0] else { Issue.record("expected a catch-up page"); return }
        #expect(page.items.count == 4)
    }

    // MARK: - Acknowledgement

    @Test("Each page's acknowledged task ids cover exactly the notices it stands for")
    func acknowledgedIDs() {
        let tasks = (1...5).map { Self.task(id: "m\($0)") }
        let book = Self.diary(tiers: [Self.tier(.medium, tasks: tasks)])
        let payload = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [book], notices: [])
        let notices = [Self.notice(taskID: "m5", diary: "barbell", tier: .medium, tierMessage: "Congratulations!")]
        let pages = DiaryCelebrationPlan.pages(notices: notices, book: payload)
        #expect(pages[0].acknowledgedTaskIDs == ["m5"])
    }

    // MARK: - A new rank

    @Test("A new rank has the last page to itself, and comes alone when the app closed before it")
    func newRank() {
        let book = DiariesPayload(catalogueVersion: 1, evidenceSince: nil, diaries: [
            Self.diary(tiers: [Self.tier(.medium, tasks: [Self.task(id: "m1", points: 10), Self.task(id: "m2", points: 0), Self.task(id: "m3", completedAt: nil)])])
        ], notices: [])
        let rank = AchievementScore.ranks[2]
        let scored = book.scoring(AchievementScore.payload(points: rank.points + 10, reached: 3, isNew: true))
        let notices = ["m1", "m2"].map { Self.notice(taskID: $0, diary: "barbell", tier: .medium) }

        let pages = DiaryCelebrationPlan.pages(notices: notices, book: scored)
        #expect(pages.count == 3)
        guard case .task(let task) = pages[0], case .tier(let page) = pages[2] else {
            Issue.record("expected the tasks, then the rank")
            return
        }
        #expect(task.rows[0].rowLabel == "Barbell · Medium · +10 points" && task.rows[0].points == 10)
        #expect(page.rank == DiaryCelebrationRank(number: 3, count: AchievementScore.ranks.count))
        #expect(page.headline == rank.name.uppercased() && page.kicker == DiaryCopy.newRank && page.isGold)
        #expect(page.chatLine == DiaryCopy.rankNotice(rank.name))
        #expect(page.rewardItems.isEmpty)
        #expect(pages[2].id == "rank.3" && pages[2].acknowledgedTaskIDs == ["rank.3"])

        #expect(scored.unseenIDs == ["rank.3"])
        #expect(DiaryCelebrationPlan.pages(notices: [], book: scored) == [pages[2]])
        let seen = scored.removingNotices(["rank.3"])
        #expect(seen.unseenIDs.isEmpty && seen.score?.rank == 3)
        #expect(DiaryCelebrationPlan.pages(notices: [], book: seen).isEmpty)
        guard case .task(let turnedUp) = pages[1] else { return }
        #expect(turnedUp.rows[1].rowLabel == "Barbell · Medium")
    }
}
