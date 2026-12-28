import Foundation
import IronroadCore

/// How big a moment reads: fireworks, particle count, duration and haptic
/// weight all scale off this one value (DESIGN.md §1). `.eliteOrDiary`
/// covers both an Elite tier finishing and a whole diary finishing, since
/// the prototype's biggest variant is shared by the two.
public enum DiaryCelebrationIntensity: String, Sendable, Equatable, Hashable {
    case task
    case tier
    case eliteOrDiary
    case catchUp
}

/// One row of a task checklist card (DESIGN.md §1, "Task card").
public struct DiaryCelebrationChecklistRow: Identifiable, Sendable, Equatable {
    public enum State: Sendable, Equatable { case upcoming, current, done }

    public let id: String
    public let diaryName: String
    public let tier: DiaryTier
    public let taskText: String
    public var state: State
    /// What the tick is worth; nil from a server without achievement points.
    public let points: Int?
    /// Present once the row is current or done: "4 of 6 medium · 2 more for
    /// the Standard Lamp", or "Medium tier complete".
    public let progressLine: String

    public init(id: String, diaryName: String, tier: DiaryTier, taskText: String, state: State, points: Int? = nil,
                progressLine: String) {
        self.id = id
        self.diaryName = diaryName
        self.tier = tier
        self.taskText = taskText
        self.state = state
        self.points = points
        self.progressLine = progressLine
    }

    public var rowLabel: String { DiaryCopy.checklistRowLabel(diaryName: diaryName, tier: tier, points: points) }
}

/// A single or multi-task checklist page (DESIGN.md §1 and §3, "Task card").
public struct DiaryCelebrationTaskPage: Sendable, Equatable {
    public let workoutName: String
    /// Every task this workout ticked, in order; ticked rows stay ticked as
    /// the session advances (`DiaryCelebrationPlan` never rebuilds this
    /// per page — the queue only moves `pageNumber`).
    public let rows: [DiaryCelebrationChecklistRow]
    /// The row this page ticks; nil for a pre-collapsed (>3 tasks) page,
    /// where every row already reads as ticked.
    public let tickedRowID: String?
    public let pageNumber: Int
    public let pageCount: Int
    public let chatLine: String
    public let isCollapsed: Bool
    public let summaryLine: String?

    public var isLastPage: Bool { pageNumber == pageCount }
    public var isSession: Bool { pageCount > 1 }
}

/// A tier, Elite or whole-diary hero (DESIGN.md §1 and §3).
public struct DiaryCelebrationTierPage: Sendable, Equatable {
    public let diaryID: DiaryID
    public let diaryName: String
    /// The diary's icon name (`ContentChecker.diaryIcons`), so the hero's
    /// coin can show the same crest glyph the Achievements list uses.
    public let icon: String
    public let tier: DiaryTier
    public let intensity: DiaryCelebrationIntensity
    public let isDiaryComplete: Bool
    public let headline: String
    public let chatLine: String
    public let secondChatLine: String?
    public let lastTaskText: String?
    public let rewardItems: [DiaryRewardItemPayload]
    public let alreadyClaimed: Bool
    /// The diary's own four-tier bar, in its state *after* this tier
    /// completed — the same `DiaryTierMarker`s the Achievements list and
    /// diary page draw with `DiaryProgressBarView` (coordinator review,
    /// 28 Sep: "the tier bar belongs between the coin and the headline").
    public let tierMarkers: [DiaryTierMarker]
    /// The task whose notice finished this tier — never shown as its own
    /// checklist row (DESIGN.md §1: "A task that finishes a tier never
    /// gets its own card"), but still owed an acknowledgement.
    public let finishingTaskID: String
    /// The rank this page celebrates in place of a tier.
    public var rank: DiaryCelebrationRank?

    public var kicker: String { rank == nil ? "\(diaryName.uppercased()) DIARY" : DiaryCopy.newRank }
    /// Whether the crest is the gold one.
    public var isGold: Bool { tier == .elite || isDiaryComplete || rank != nil }
}

/// A new rank among all there are, for the bar under the crest.
public struct DiaryCelebrationRank: Sendable, Equatable {
    public let number: Int
    public let count: Int
}

/// More than three tiers waiting at once collapse into one page: a small
/// bar per diary, Claim all, and a single burst (DESIGN.md §2 rule 4).
public struct DiaryCelebrationCatchUpPage: Sendable, Equatable {
    public struct Item: Sendable, Equatable, Identifiable {
        public let diaryID: DiaryID
        public let diaryName: String
        public let tier: DiaryTier
        public let rewardItems: [DiaryRewardItemPayload]
        public let alreadyClaimed: Bool
        public let finishingTaskID: String
        public var id: String { "\(diaryID.rawValue).\(tier.rawValue)" }
    }
    public let items: [Item]
}

public enum DiaryCelebrationPage: Identifiable, Sendable, Equatable {
    case task(DiaryCelebrationTaskPage)
    case tier(DiaryCelebrationTierPage)
    case catchUp(DiaryCelebrationCatchUpPage)

    public var id: String {
        switch self {
        case .task(let page): "task.\(page.pageNumber).\(page.rows.map(\.id).joined(separator: ","))"
        case .tier(let page):
            page.rank.map { "rank.\($0.number)" } ?? "tier.\(page.diaryID.rawValue).\(page.tier.rawValue)"
        case .catchUp(let page): "catchUp." + page.items.map(\.id).joined(separator: ",")
        }
    }

    public var intensity: DiaryCelebrationIntensity {
        switch self {
        case .task: .task
        case .tier(let page): page.intensity
        case .catchUp: .catchUp
        }
    }

    /// Task ids this page acknowledges once the player advances past it
    /// (DESIGN.md §2 rule 5, posted to `PhoneDiaryStore`'s seen route).
    public var acknowledgedTaskIDs: [String] {
        switch self {
        case .task(let page):
            guard let id = page.tickedRowID else { return page.rows.map(\.id) }
            return [id]
        // The pages before a new rank have answered for its tasks.
        case .tier(let page): return page.rank == nil ? [page.finishingTaskID] : []
        case .catchUp(let page): return page.items.map(\.finishingTaskID)
        }
    }
}

/// Turns unseen `DiaryNoticePayload`s and the current book into ordered
/// celebration pages (DESIGN.md "What a native SwiftUI build needs"). Pure
/// and side-effect free: the queue coordinator (`PhoneDiaryCelebrationQueue`)
/// calls this once per batch and never re-reads the book mid-session.
public enum DiaryCelebrationPlan {

    public static func pages(notices: [DiaryNoticePayload], book: DiariesPayload, workoutName: String = "Today")
    -> [DiaryCelebrationPage] {
        // Rule 7: a notice whose task has since unticked drops silently.
        let live = notices.filter { notice in
            guard let task = task(id: notice.taskID, in: book) else { return false }
            return task.isComplete
        }
        let taskNotices = live.filter { $0.tierMessage == nil }
        let tierNotices = live.filter { $0.tierMessage != nil }

        var pages: [DiaryCelebrationPage] = []
        pages += taskPages(for: taskNotices, book: book, workoutName: workoutName)

        if tierNotices.count > 3 {
            pages.append(.catchUp(catchUpPage(for: tierNotices, book: book)))
        } else {
            // Two tiers of the *same* diary can land in one batch (an easy
            // and a hard tier both ticking off the same workout). The book
            // is a final snapshot, so every tier of an already-complete
            // diary would otherwise read as "the one that finished it" —
            // only the batch's highest tier per diary (DiaryTier is
            // ordered easy < medium < hard < elite, matching "usually
            // Elite is last") actually gets credited with completing it.
            let highestTierByDiary = Dictionary(grouping: tierNotices, by: \.diary)
                .compactMapValues { $0.map(\.tier).max() }
            // Rule: "a diary completion comes last, so the biggest moment
            // ends the session" — a stable sort keeps arrival order among
            // same-weight notices and only pulls a diary-completing one to
            // the back.
            let ordered = tierNotices.enumerated().sorted { lhs, rhs in
                let lhsComplete = isDiaryComplete(diary: lhs.element.diary, book: book, highestTierByDiary: highestTierByDiary, notice: lhs.element)
                let rhsComplete = isDiaryComplete(diary: rhs.element.diary, book: book, highestTierByDiary: highestTierByDiary, notice: rhs.element)
                if lhsComplete != rhsComplete { return !lhsComplete }
                return lhs.offset < rhs.offset
            }.map(\.element)
            for notice in ordered {
                pages.append(.tier(tierPage(for: notice, book: book, highestTierByDiary: highestTierByDiary)))
            }
        }
        if let score = book.score, let last = live.last(where: { score.reachedWith.contains($0.taskID) }),
           let page = rankPage(score, after: last) {
            pages.append(.tier(page))
        }
        return pages
    }

    /// A new rank ends the session, on the page a finished tier has: the gold
    /// crest, a bar with a part for each rank, and nothing to claim.
    private static func rankPage(_ score: AchievementScorePayload, after notice: DiaryNoticePayload) -> DiaryCelebrationTierPage? {
        guard let name = score.rankName, score.rank > 0, score.rankCount >= score.rank else { return nil }
        return .init(
            diaryID: notice.diary, diaryName: "", icon: "book", tier: notice.tier,
            intensity: score.rank == score.rankCount ? .eliteOrDiary : .tier, isDiaryComplete: false,
            headline: name.uppercased(), chatLine: DiaryCopy.rankNotice(name), secondChatLine: nil,
            lastTaskText: "\(DiaryCopy.score(score.points)) · \(DiariesPresentation.nextRank(score))",
            rewardItems: [], alreadyClaimed: true, tierMarkers: [], finishingTaskID: notice.taskID,
            rank: .init(number: score.rank, count: score.rankCount))
    }

    // MARK: - Task pages

    private static func taskPages(for notices: [DiaryNoticePayload], book: DiariesPayload, workoutName: String)
    -> [DiaryCelebrationPage] {
        guard !notices.isEmpty else { return [] }
        // The book is the state after the whole visit, so each row's count
        // takes off the ticks of the same tier still to come after it:
        // "4 of 6", then "5 of 6", never "5 of 6" twice.
        let allRows = notices.indices.map { index in
            let notice = notices[index]
            let laterTicks = notices[(index + 1)...].filter { $0.diary == notice.diary && $0.tier == notice.tier }.count
            return row(for: notice, book: book, state: .upcoming, laterTicks: laterTicks)
        }

        if notices.count > 3 {
            // ">3 tasks collapse into one card ... a long list scrolls
            // inside the card" (DESIGN.md §1): every row already ticked.
            let done = allRows.map { row -> DiaryCelebrationChecklistRow in
                var row = row
                row.state = .done
                return row
            }
            let page = DiaryCelebrationTaskPage(
                workoutName: workoutName, rows: done, tickedRowID: nil, pageNumber: 1, pageCount: 1,
                chatLine: DiaryCopy.collapsedNotice(count: notices.count), isCollapsed: true,
                summaryLine: DiaryCopy.sessionSummary(count: notices.count))
            return [.task(page)]
        }

        return notices.indices.map { index in
            let notice = notices[index]
            let rows = allRows.enumerated().map { rowIndex, row -> DiaryCelebrationChecklistRow in
                var row = row
                row.state = rowIndex < index ? .done : rowIndex == index ? .current : .upcoming
                return row
            }
            let definition = DiaryCatalogue.builtIn.diaries.first { $0.id == notice.diary }
            let chatLine = definition.map { DiaryCopy.taskNotice($0, notice.tier) } ?? notice.message
            let page = DiaryCelebrationTaskPage(
                workoutName: workoutName, rows: rows, tickedRowID: notice.taskID,
                pageNumber: index + 1, pageCount: notices.count, chatLine: chatLine, isCollapsed: false,
                summaryLine: index == notices.count - 1 && notices.count > 1
                    ? DiaryCopy.sessionSummary(count: notices.count) : nil)
            return .task(page)
        }
    }

    private static func row(for notice: DiaryNoticePayload, book: DiariesPayload, state: DiaryCelebrationChecklistRow.State,
                            laterTicks: Int) -> DiaryCelebrationChecklistRow {
        let diaryName = book.diaries.first { $0.id == notice.diary }?.name ?? notice.diary.rawValue.capitalized
        let taskText = task(id: notice.taskID, in: book)?.text ?? notice.message
        let progress = progressLine(diary: notice.diary, tier: notice.tier, book: book, laterTicks: laterTicks)
        return .init(id: notice.taskID, diaryName: diaryName, tier: notice.tier, taskText: taskText,
                     state: state, points: book.score == nil ? nil : AchievementScore.points(for: notice.tier),
                     progressLine: progress)
    }

    // MARK: - Tier / Elite / diary pages

    private static func tierPage(for notice: DiaryNoticePayload, book: DiariesPayload,
                                 highestTierByDiary: [DiaryID: DiaryTier]) -> DiaryCelebrationTierPage {
        let diaryPayload = book.diaries.first { $0.id == notice.diary }
        let diaryName = diaryPayload?.name ?? notice.diary.rawValue.capitalized
        let definition = DiaryCatalogue.builtIn.diaries.first { $0.id == notice.diary }
        let tierPayload = diaryPayload?.tiers.first { $0.tier == notice.tier }
        let diaryDone = isDiaryComplete(diary: notice.diary, book: book, highestTierByDiary: highestTierByDiary, notice: notice)
        let intensity: DiaryCelebrationIntensity = (notice.tier == .elite || diaryDone) ? .eliteOrDiary : .tier
        let chatLine = definition.map { DiaryCopy.tierNotice($0, notice.tier) } ?? (notice.tierMessage ?? notice.message)
        let secondLine = diaryDone ? definition.map(DiaryCopy.diaryCompleteNotice) : nil
        let headline = diaryDone ? DiaryCopy.diaryCompleteHeadline : DiaryCopy.tierCompleteHeadline(notice.tier)
        let lastTaskText = task(id: notice.taskID, in: book)?.text
        let markers = diaryPayload.map { DiariesPresentation.listRow($0).markers } ?? []
        return .init(
            diaryID: notice.diary, diaryName: diaryName, icon: diaryPayload.map { DiariesPresentation.icon($0.icon) } ?? "book",
            tier: notice.tier, intensity: intensity,
            isDiaryComplete: diaryDone, headline: headline, chatLine: chatLine, secondChatLine: secondLine,
            lastTaskText: lastTaskText.map(DiaryCopy.lastTaskLine),
            rewardItems: tierPayload?.reward.items ?? [],
            alreadyClaimed: tierPayload?.reward.claimedAt != nil,
            tierMarkers: markers,
            finishingTaskID: notice.taskID)
    }

    private static func catchUpPage(for notices: [DiaryNoticePayload], book: DiariesPayload) -> DiaryCelebrationCatchUpPage {
        let items = notices.map { notice -> DiaryCelebrationCatchUpPage.Item in
            let diaryPayload = book.diaries.first { $0.id == notice.diary }
            let tierPayload = diaryPayload?.tiers.first { $0.tier == notice.tier }
            return .init(diaryID: notice.diary, diaryName: diaryPayload?.name ?? notice.diary.rawValue.capitalized,
                        tier: notice.tier, rewardItems: tierPayload?.reward.items ?? [],
                        alreadyClaimed: tierPayload?.reward.claimedAt != nil, finishingTaskID: notice.taskID)
        }
        return .init(items: items)
    }

    // MARK: - Shared lookups

    private static func task(id: String, in book: DiariesPayload) -> DiaryTaskPayload? {
        for diary in book.diaries {
            for tier in diary.tiers {
                if let task = tier.tasks.first(where: { $0.id == id }) { return task }
            }
        }
        return nil
    }

    /// Whether the diary is complete *and* `notice` is the batch's highest
    /// tier for that diary — otherwise an earlier-tier notice landing in
    /// the same batch as the diary's true finishing tier would also read
    /// as the diary completing (see the two-tiers-at-once comment above).
    private static func isDiaryComplete(diary id: DiaryID, book: DiariesPayload,
                                        highestTierByDiary: [DiaryID: DiaryTier], notice: DiaryNoticePayload) -> Bool {
        guard let diary = book.diaries.first(where: { $0.id == id }) else { return false }
        guard diary.taskCount > 0, diary.completedCount == diary.taskCount else { return false }
        return highestTierByDiary[id] == notice.tier
    }

    private static func progressLine(diary id: DiaryID, tier: DiaryTier, book: DiariesPayload, laterTicks: Int) -> String {
        guard let diary = book.diaries.first(where: { $0.id == id }),
              let tierPayload = diary.tiers.first(where: { $0.tier == tier }) else {
            return ""
        }
        let lampName = tierPayload.reward.items.first?.name ?? "reward"
        return DiaryCopy.checklistRowProgress(tier: tier, completed: max(0, tierPayload.completedCount - laterTicks),
                                              total: tierPayload.taskCount, lampName: lampName)
    }
}
