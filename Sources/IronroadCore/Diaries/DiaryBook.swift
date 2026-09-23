import Foundation

/// Turns what the server has stored (completions, claims) and what the judge
/// sees now (standings) into the payload the phone reads. A stored
/// completion always wins over the judge: a tick never unticks, even when a
/// Hevy edit has since removed the set that earned it.
public enum DiaryBook {

    public struct StoredCompletion: Sendable, Equatable {
        public let taskID: String
        public let completedAt: Date
        public let summary: String
        public let seenAt: Date?

        public init(taskID: String, completedAt: Date, summary: String, seenAt: Date?) {
            self.taskID = taskID
            self.completedAt = completedAt
            self.summary = summary
            self.seenAt = seenAt
        }
    }

    public struct StoredClaim: Sendable, Equatable {
        public let diary: DiaryID
        public let tier: DiaryTier
        public let claimedAt: Date

        public init(diary: DiaryID, tier: DiaryTier, claimedAt: Date) {
            self.diary = diary
            self.tier = tier
            self.claimedAt = claimedAt
        }
    }

    public static func payload(
        standings: [DiaryStanding],
        completions: [StoredCompletion],
        claims: [StoredClaim],
        evidenceSince: Date?,
        tasks: [DiaryTask] = LegacyDiaryCatalogue.tasks
    ) -> DiariesPayload {
        let stored = Dictionary(completions.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        let standing = Dictionary(standings.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        let claimed = Dictionary(claims.map { (key($0.diary, $0.tier), $0) }, uniquingKeysWith: { first, _ in first })

        let diaries = DiaryID.legacyAll.map { diary -> DiaryPayload in
            let tiers = DiaryTier.allCases.compactMap { tier -> DiaryTierPayload? in
                let tierTasks = tasks.filter { $0.diary == diary && $0.tier == tier }
                guard !tierTasks.isEmpty else { return nil }
                let taskPayloads = tierTasks.map { task -> DiaryTaskPayload in
                    if let done = stored[task.id] {
                        return DiaryTaskPayload(id: task.id, text: task.text, detail: task.detail,
                                                completedAt: done.completedAt, evidence: done.summary, progress: nil)
                    }
                    let progress = standing[task.id]?.progress.map {
                        DiaryProgressPayload(fraction: $0.fraction, text: $0.text)
                    }
                    return DiaryTaskPayload(id: task.id, text: task.text, detail: task.detail,
                                            completedAt: nil, evidence: nil, progress: progress)
                }
                let completed = taskPayloads.filter(\.isComplete).count
                let claim = claimed[key(diary, tier)]
                let items = DiaryRewards.items(diary: diary, tier: tier).map {
                    DiaryRewardItemPayload(itemID: $0.rawValue, name: ItemCatalog.item($0)?.name ?? $0.rawValue)
                }
                let reward = DiaryRewardPayload(items: items, claimable: completed == taskPayloads.count && claim == nil,
                                                claimedAt: claim?.claimedAt)
                return DiaryTierPayload(tier: tier, name: DiaryCopy.tierName(tier), tasks: taskPayloads,
                                        completedCount: completed, taskCount: taskPayloads.count, reward: reward)
            }
            return DiaryPayload(id: diary, name: DiaryCopy.name(diary), motto: DiaryCopy.motto(diary), tiers: tiers)
        }
        return DiariesPayload(catalogueVersion: LegacyDiaryCatalogue.version, evidenceSince: evidenceSince,
                              diaries: diaries, notices: notices(completions: completions, tasks: tasks))
    }

    /// True when every task of the tier has a stored completion.
    public static func tierIsComplete(_ diary: DiaryID, _ tier: DiaryTier, completions: Set<String>,
                                      tasks: [DiaryTask] = LegacyDiaryCatalogue.tasks) -> Bool {
        let tierTasks = tasks.filter { $0.diary == diary && $0.tier == tier }
        return !tierTasks.isEmpty && tierTasks.allSatisfy { completions.contains($0.id) }
    }

    /// Unseen completions in the order they happened. The one that finished
    /// its tier also carries the tier's message.
    static func notices(completions: [StoredCompletion], tasks: [DiaryTask]) -> [DiaryNoticePayload] {
        let order = Dictionary(tasks.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let byTask = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let known = completions.filter { byTask[$0.taskID] != nil }
        let done = Set(known.map(\.taskID))
        func precedes(_ lhs: StoredCompletion, _ rhs: StoredCompletion) -> Bool {
            if lhs.completedAt != rhs.completedAt { return lhs.completedAt < rhs.completedAt }
            return (order[lhs.taskID] ?? 0) < (order[rhs.taskID] ?? 0)
        }

        var finishers = Set<String>()
        for diary in DiaryID.legacyAll {
            for tier in DiaryTier.allCases where tierIsComplete(diary, tier, completions: done, tasks: tasks) {
                let tierCompletions = known.filter { byTask[$0.taskID]?.diary == diary && byTask[$0.taskID]?.tier == tier }
                if let last = tierCompletions.max(by: precedes) { finishers.insert(last.taskID) }
            }
        }

        return known.filter { $0.seenAt == nil }.sorted(by: precedes).compactMap { completion in
            guard let task = byTask[completion.taskID] else { return nil }
            return DiaryNoticePayload(
                taskID: task.id, diary: task.diary, tier: task.tier, completedAt: completion.completedAt,
                message: DiaryCopy.taskNotice(task.diary, task.tier),
                tierMessage: finishers.contains(task.id) ? DiaryCopy.tierNotice(task.diary, task.tier) : nil)
        }
    }

    private static func key(_ diary: DiaryID, _ tier: DiaryTier) -> String { "\(diary.rawValue).\(tier.rawValue)" }
}
