import Foundation
import IronroadCore

/// Which action a swipe performs on a task row, if any: a ticked task
/// swipes left to untick; a struck (not-done) task swipes right to restore;
/// an open task with neither state is not swipeable at all.
public enum DiaryTaskSwipeAction: Equatable, Sendable {
    case untick
    case restore
    case none
}

/// The Achievements list's per-tier stone marker (`design/…/Main.dc.html`):
/// a green tick when the tier is complete, a yellow half-mark naming the
/// tier and its fraction while it is partly done, and a muted ring when
/// nothing in the tier is ticked yet.
public enum DiaryTierMarkerKind: Equatable, Sendable {
    case done
    case partial
    case notStarted
}

public struct DiaryTierMarker: Identifiable, Equatable, Sendable {
    public let id: DiaryTier
    public let kind: DiaryTierMarkerKind
    /// Always present, labelling which tier this marker is (drawing:
    /// "✓ Easy", "◐ Medium 4/5", "○ Hard", "○ Elite"): the tier name alone
    /// for `.done`/`.notStarted`, the tier name plus its fraction for
    /// `.partial`.
    public let label: String
    public let completedCount: Int
    public let taskCount: Int

    public init(id: DiaryTier, kind: DiaryTierMarkerKind, label: String, completedCount: Int = 0, taskCount: Int = 0) {
        self.id = id
        self.kind = kind
        self.label = label
        self.completedCount = completedCount
        self.taskCount = taskCount
    }

    /// The OSRS-style bar segment's fill, 0 to 1: 1 for a complete tier, 0
    /// for one with nothing ticked or no tasks defined, the raw fraction
    /// otherwise.
    public var fillFraction: Double {
        switch kind {
        case .done: 1
        case .notStarted: 0
        case .partial: taskCount > 0 ? Double(completedCount) / Double(taskCount) : 0
        }
    }
}

/// One stone row of the Achievements list: a diary's name, its overall
/// count and its four tier markers, always in `DiaryTier` order regardless
/// of which tiers the diary actually defines.
public struct DiaryListRow: Identifiable, Equatable, Sendable {
    public let id: DiaryID
    public let name: String
    /// One of `ContentChecker.diaryIcons`, or `"book"` for a name the app
    /// does not recognise (spec §4).
    public let icon: String
    public let countText: String
    /// "12/21": the OSRS-style row's compact done/total count, game font.
    public let fractionText: String
    public let markers: [DiaryTierMarker]
    /// True once every tier's tasks are complete: the row's name and count
    /// turn green.
    public let isComplete: Bool
    /// A tier in it is finished and its reward has not been claimed.
    public let rewardWaiting: Bool

    public init(id: DiaryID, name: String, icon: String, countText: String, fractionText: String,
                markers: [DiaryTierMarker], isComplete: Bool, rewardWaiting: Bool) {
        self.id = id
        self.name = name
        self.icon = icon
        self.countText = countText
        self.fractionText = fractionText
        self.markers = markers
        self.isComplete = isComplete
        self.rewardWaiting = rewardWaiting
    }
}

/// One of the tasks finished last, listed under the diaries.
public struct DiaryFinishedRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let diary: DiaryID
    public let text: String
    /// "Barbell · 12 Sep 2026".
    public let whenText: String
}

/// One line of the notices over the list.
public struct DiaryNoticeLine: Equatable, Sendable {
    public let text: String
    public let finishesTier: Bool
}

/// The player's rank and score, over the diaries.
public struct AchievementScoreRow: Equatable, Sendable {
    public let rankText: String
    /// "1,135 points".
    public let pointsText: String
    /// "65 to Hillbreaker".
    public let nextText: String
    /// How full each rank's part of the bar is, lowest first.
    public let fills: [Double]
}

public struct DiaryRewardItemRow: Identifiable, Equatable, Sendable {
    public let id: String
    /// "Lamp (Standard)", or "Lamp (Standard) × 3" for a quantity above one.
    public let text: String

    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

public struct DiaryRewardRow: Equatable, Sendable {
    public let items: [DiaryRewardItemRow]
    public let claimable: Bool
    /// "Claimed 13 Sep 2026"; nil while the tier's reward is still unclaimed.
    public let claimedText: String?

    public init(items: [DiaryRewardItemRow], claimable: Bool, claimedText: String?) {
        self.items = items
        self.claimable = claimable
        self.claimedText = claimedText
    }
}

/// One task row of a diary page, formatted for display
/// (`design/…/Barbell.dc.html`, `Calisthenics.dc.html`).
public struct DiaryTaskRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let text: String
    public let isDone: Bool
    /// "3 Sep 2026 · Bench Press (Barbell), 80 kg × 5": present when done.
    public let evidenceLine: String?
    /// The bar under an open task with recorded progress; the words that go
    /// with it are on its `DiaryTaskSheet`.
    public let progressFraction: Double?
    /// The small "struck out" note naming the ignored evidence, present
    /// only while the task carries a strike and nothing has re-ticked it.
    public let struckNote: String?
    public let swipeAction: DiaryTaskSwipeAction

    /// An open task's row opens its `DiaryTaskSheet`; a done one already
    /// names what ticked it.
    public var opensSheet: Bool { !isDone }

    public init(id: String, text: String, isDone: Bool, evidenceLine: String?, progressFraction: Double?,
                struckNote: String?, swipeAction: DiaryTaskSwipeAction) {
        self.id = id
        self.text = text
        self.isDone = isDone
        self.evidenceLine = evidenceLine
        self.progressFraction = progressFraction
        self.struckNote = struckNote
        self.swipeAction = swipeAction
    }
}

/// What an open task's row opens: the task in full, how far along it is and,
/// from the server's guide, what would tick it.
public struct DiaryTaskSheet: Identifiable, Equatable, Sendable {
    public let id: String
    public let text: String
    public let detail: String?
    public let progressFraction: Double?
    /// "8 of 10 lifts".
    public let progressText: String?
    /// "Your best is Pull Up, 8 repetitions. It is 7 reps short."
    public let shortfall: String?
    /// "Counted: Bench Press (Barbell), Deadlift (Barbell)": which distinct
    /// things already count (it-diaries-polish task 2).
    public let countedLine: String?
    /// Nil without a guide, or with one from a later server that this build
    /// cannot step.
    public let example: DiaryExample?
    /// The exercise the example is shown for; nil where the example names
    /// its own lifts, or there is none.
    public let exampleExercise: String?
    public let note: String?
    public let exercisesHeading: String
    public let exercises: [String]
    /// "and 4 more".
    public let moreExercises: String?
}

public struct DiaryTierSection: Identifiable, Equatable, Sendable {
    public let id: DiaryTier
    public let name: String
    public let countText: String
    public let isComplete: Bool
    public let tasks: [DiaryTaskRow]
    public let reward: DiaryRewardRow

    public init(id: DiaryTier, name: String, countText: String, isComplete: Bool, tasks: [DiaryTaskRow],
                reward: DiaryRewardRow) {
        self.id = id
        self.name = name
        self.countText = countText
        self.isComplete = isComplete
        self.tasks = tasks
        self.reward = reward
    }
}

/// A whole diary page (`design/…/Barbell.dc.html`): title, motto, overall
/// count, then one section per tier the catalogue defines for it, in the
/// server's own order.
public struct DiaryPageRow: Identifiable, Equatable, Sendable {
    public let id: DiaryID
    public let name: String
    public let motto: String
    public let icon: String
    public let countText: String
    public let tiers: [DiaryTierSection]

    public init(id: DiaryID, name: String, motto: String, icon: String, countText: String,
                tiers: [DiaryTierSection]) {
        self.id = id
        self.name = name
        self.motto = motto
        self.icon = icon
        self.countText = countText
        self.tiers = tiers
    }
}

/// Pure formatting for the Achievements list and a diary's page, over the
/// `DiariesPayload` the server sends (spec §4, plan it-diaries phone
/// screens). Keeps the server's order throughout: nothing here re-sorts a
/// diary's tiers or a tier's tasks.
public enum DiariesPresentation {

    public static func icon(_ name: String) -> String {
        ContentChecker.diaryIcons.contains(name) ? name : "book"
    }

    public static func listRows(_ payload: DiariesPayload) -> [DiaryListRow] {
        payload.diaries.map(listRow)
    }

    public static func listRow(_ diary: DiaryPayload) -> DiaryListRow {
        // Only the tiers this diary actually defines: a tier the catalogue
        // gives no tasks at all (`DiaryBook.payload` never emits one) would
        // otherwise draw a segment that can never fill for a tier that does
        // not exist (review finding 8). Every one of the 8 live diaries defines all four today; this
        // only guards the content checker's allowance for fewer.
        let markers = DiaryTier.allCases.compactMap { tier in marker(diary, tier) }
        let isComplete = diary.taskCount > 0 && diary.completedCount == diary.taskCount
        return DiaryListRow(
            id: diary.id, name: diary.name, icon: icon(diary.icon),
            countText: DiaryCopy.taskCount(completed: diary.completedCount, of: diary.taskCount),
            fractionText: "\(diary.completedCount)/\(diary.taskCount)",
            markers: markers, isComplete: isComplete, rewardWaiting: diary.tiers.contains { $0.reward.claimable }
        )
    }

    /// "57/146", over every diary.
    public static func total(_ payload: DiariesPayload) -> String {
        "\(payload.diaries.reduce(0) { $0 + $1.completedCount })/\(payload.diaries.reduce(0) { $0 + $1.taskCount })"
    }

    /// Nil until the server sends a score.
    public static func score(_ payload: DiariesPayload) -> AchievementScoreRow? {
        payload.score.map { score in
            AchievementScoreRow(
                rankText: rank(score), pointsText: DiaryCopy.score(score.points),
                nextText: nextRank(score), fills: (0..<max(0, score.rankCount)).map { fill($0, of: score) })
        }
    }

    /// "Dustfoot", or "Back to Dustfoot" once the score has fallen out of a higher one.
    private static func rank(_ score: AchievementScorePayload) -> String {
        guard score.hasFallen else { return score.rankName ?? DiaryCopy.noRank }
        return score.rankName.map(DiaryCopy.backTo) ?? DiaryCopy.backToNoRank
    }

    static func nextRank(_ score: AchievementScorePayload) -> String {
        guard let name = score.nextRankName, let mark = score.nextRankPoints else { return DiaryCopy.highestRank }
        return DiaryCopy.toRank(name, points: mark - score.points)
    }

    /// The ranks the score reaches are full.
    private static func fill(_ index: Int, of score: AchievementScorePayload) -> Double {
        guard index >= score.rank else { return 1 }
        guard index == score.rank, let mark = score.nextRankPoints, mark > score.rankPoints else { return 0 }
        return min(1, max(0, Double(score.points - score.rankPoints) / Double(mark - score.rankPoints)))
    }

    /// The tasks finished last, newest first. One workout can finish several
    /// at the same moment: those keep the server's order.
    public static func lastFinished(_ payload: DiariesPayload, limit: Int = 3) -> [DiaryFinishedRow] {
        let finished = payload.diaries.flatMap { diary in
            diary.tiers.flatMap(\.tasks).compactMap { task in
                task.completedAt.map { (diary: diary, task: task, at: $0) }
            }
        }
        return finished.enumerated()
            .sorted { ($0.element.at, $1.offset) > ($1.element.at, $0.offset) }
            .prefix(limit)
            .map { _, last in
                DiaryFinishedRow(id: last.task.id, diary: last.diary.id, text: last.task.text,
                                 whenText: "\(last.diary.name) · \(SkillLiftsPresentation.date(last.at))")
            }
    }

    /// Nil when `diary` defines no tasks at all for `tier` — the tier does
    /// not exist for this diary, rather than reading as an untouched one.
    private static func marker(_ diary: DiaryPayload, _ tier: DiaryTier) -> DiaryTierMarker? {
        guard let tierPayload = diary.tiers.first(where: { $0.tier == tier }) else { return nil }
        let name = DiaryCopy.tierName(tier)
        if tierPayload.isComplete {
            return DiaryTierMarker(id: tier, kind: .done, label: name,
                                   completedCount: tierPayload.completedCount, taskCount: tierPayload.taskCount)
        }
        guard tierPayload.completedCount > 0 else {
            return DiaryTierMarker(id: tier, kind: .notStarted, label: name,
                                   completedCount: 0, taskCount: tierPayload.taskCount)
        }
        return DiaryTierMarker(
            id: tier, kind: .partial, label: "\(name) \(tierPayload.completedCount)/\(tierPayload.taskCount)",
            completedCount: tierPayload.completedCount, taskCount: tierPayload.taskCount
        )
    }

    public static func page(_ diary: DiaryPayload) -> DiaryPageRow {
        DiaryPageRow(
            id: diary.id, name: diary.name, motto: diary.motto, icon: icon(diary.icon),
            countText: DiaryCopy.taskCount(completed: diary.completedCount, of: diary.taskCount),
            tiers: diary.tiers.map(tierSection)
        )
    }

    private static func tierSection(_ tier: DiaryTierPayload) -> DiaryTierSection {
        DiaryTierSection(
            id: tier.tier, name: DiaryCopy.tierName(tier.tier),
            countText: DiaryCopy.taskCount(completed: tier.completedCount, of: tier.taskCount),
            isComplete: tier.isComplete, tasks: tier.tasks.map(taskRow), reward: rewardRow(tier.reward)
        )
    }

    public static func taskRow(_ task: DiaryTaskPayload) -> DiaryTaskRow {
        if let completedAt = task.completedAt {
            return DiaryTaskRow(
                id: task.id, text: task.text, isDone: true,
                evidenceLine: evidenceLine(date: completedAt, evidence: task.evidence),
                progressFraction: nil, struckNote: nil, swipeAction: .untick
            )
        }
        let struck = task.strike != nil
        return DiaryTaskRow(
            id: task.id, text: task.text, isDone: false, evidenceLine: nil, progressFraction: task.progress?.fraction,
            struckNote: struck ? DiaryCopy.struckHint : nil, swipeAction: struck ? .restore : .none
        )
    }

    /// The words over the list, at most `limit` lines of them: enough to greet
    /// the player without pushing the diaries out of sight. Lines are counted,
    /// not notices, because one that finishes a tier brings two.
    public static func latestNotices(_ notices: [DiaryNoticePayload], limit: Int = 3) -> [DiaryNoticeLine] {
        let tierLines = Set(notices.compactMap(\.tierMessage))
        return DiaryCopy.noticeLines(notices).suffix(limit)
            .map { DiaryNoticeLine(text: $0, finishesTier: tierLines.contains($0)) }
    }

    /// What opens for a task of `diary`, as the server last sent it.
    public static func taskSheet(for taskID: String, in diary: DiaryPayload) -> DiaryTaskSheet? {
        diary.tiers.lazy.flatMap(\.tasks).first { $0.id == taskID }.flatMap { sheet($0) }
    }

    /// Nil for a done task: its row already names what ticked it.
    public static func sheet(_ task: DiaryTaskPayload) -> DiaryTaskSheet? {
        guard !task.isComplete else { return nil }
        let guide = task.guide
        let example = guide?.example.flatMap { $0.isReadable ? $0 : nil }
        let exercises = guide?.exercises ?? []
        let namesItsLifts = example?.numbers.contains { $0.name != nil } ?? true
        let shown = namesItsLifts ? nil : exercises.first
        // A task with no body weight to go on opens its progress with the same words.
        let note = guide?.note.flatMap { task.progress?.text.hasPrefix($0) == true ? nil : $0 }
        return DiaryTaskSheet(
            id: task.id, text: task.text, detail: task.detail,
            progressFraction: task.progress?.fraction, progressText: task.progress?.text, shortfall: guide?.shortfall,
            countedLine: countedLine(task.progress), example: example, exampleExercise: shown, note: note,
            exercisesHeading: shown == nil ? DiaryCopy.exercisesHeading : DiaryCopy.otherExercisesHeading,
            exercises: Array(exercises.dropFirst(shown == nil ? 0 : 1)),
            moreExercises: guide.flatMap { $0.moreExercises > 0 ? DiaryCopy.andMoreNote($0.moreExercises) : nil })
    }

    private static func countedLine(_ progress: DiaryProgressPayload?) -> String? {
        guard let names = progress?.counted, !names.isEmpty else { return nil }
        return DiaryCopy.countedLine(names)
    }

    private static func evidenceLine(date: Date, evidence: String?) -> String {
        guard let evidence, !evidence.isEmpty else { return SkillLiftsPresentation.date(date) }
        return "\(SkillLiftsPresentation.date(date)) · \(evidence)"
    }

    private static func rewardRow(_ reward: DiaryRewardPayload) -> DiaryRewardRow {
        let items = reward.items.map { item -> DiaryRewardItemRow in
            let text = item.quantity > 1 ? "\(item.name) × \(item.quantity)" : item.name
            return DiaryRewardItemRow(id: item.id, text: text)
        }
        let claimedText = reward.claimedAt.map { "\(DiaryCopy.claimed) \(SkillLiftsPresentation.date($0))" }
        return DiaryRewardRow(items: items, claimable: reward.claimable, claimedText: claimedText)
    }
}
