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

    public init(id: DiaryTier, kind: DiaryTierMarkerKind, label: String) {
        self.id = id
        self.kind = kind
        self.label = label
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
    public let markers: [DiaryTierMarker]

    public init(id: DiaryID, name: String, icon: String, countText: String, markers: [DiaryTierMarker]) {
        self.id = id
        self.name = name
        self.icon = icon
        self.countText = countText
        self.markers = markers
    }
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
    public let detail: String?
    public let isDone: Bool
    /// "3 Sep 2026 · Bench Press (Barbell), 80 kg × 5": present when done.
    public let evidenceLine: String?
    public let progressFraction: Double?
    /// "8 of 10 lifts": present on an open task with recorded progress.
    public let progressText: String?
    /// The small "struck out" note naming the ignored evidence, present
    /// only while the task carries a strike and nothing has re-ticked it.
    public let struckNote: String?
    public let swipeAction: DiaryTaskSwipeAction

    public init(id: String, text: String, detail: String?, isDone: Bool, evidenceLine: String?,
                progressFraction: Double?, progressText: String?, struckNote: String?,
                swipeAction: DiaryTaskSwipeAction) {
        self.id = id
        self.text = text
        self.detail = detail
        self.isDone = isDone
        self.evidenceLine = evidenceLine
        self.progressFraction = progressFraction
        self.progressText = progressText
        self.struckNote = struckNote
        self.swipeAction = swipeAction
    }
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
        DiaryListRow(
            id: diary.id, name: diary.name, icon: icon(diary.icon),
            countText: DiaryCopy.taskCount(completed: diary.completedCount, of: diary.taskCount),
            markers: DiaryTier.allCases.map { marker(diary, $0) }
        )
    }

    private static func marker(_ diary: DiaryPayload, _ tier: DiaryTier) -> DiaryTierMarker {
        let name = DiaryCopy.tierName(tier)
        guard let tierPayload = diary.tiers.first(where: { $0.tier == tier }) else {
            return DiaryTierMarker(id: tier, kind: .notStarted, label: name)
        }
        if tierPayload.isComplete {
            return DiaryTierMarker(id: tier, kind: .done, label: name)
        }
        guard tierPayload.completedCount > 0 else {
            return DiaryTierMarker(id: tier, kind: .notStarted, label: name)
        }
        return DiaryTierMarker(
            id: tier, kind: .partial, label: "\(name) \(tierPayload.completedCount)/\(tierPayload.taskCount)"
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
                id: task.id, text: task.text, detail: task.detail, isDone: true,
                evidenceLine: evidenceLine(date: completedAt, evidence: task.evidence),
                progressFraction: nil, progressText: nil, struckNote: nil, swipeAction: .untick
            )
        }
        if let strike = task.strike {
            let line = evidenceLine(date: strike.struckAt, evidence: strike.evidence)
            return DiaryTaskRow(
                id: task.id, text: task.text, detail: task.detail, isDone: false,
                evidenceLine: nil, progressFraction: task.progress?.fraction, progressText: task.progress?.text,
                struckNote: DiaryCopy.struckNote(evidenceLine: line), swipeAction: .restore
            )
        }
        return DiaryTaskRow(
            id: task.id, text: task.text, detail: task.detail, isDone: false,
            evidenceLine: nil, progressFraction: task.progress?.fraction, progressText: task.progress?.text,
            struckNote: nil, swipeAction: .none
        )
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
