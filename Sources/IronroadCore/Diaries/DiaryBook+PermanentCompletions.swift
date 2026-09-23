import Foundation

/// The permanent-completion book `SQLiteDiaryStore` still reads: a stored
/// tick or claim never unwinds, even once the live judge (`DiaryBook.swift`)
/// no longer sees the evidence that earned it — enforced by never reading a
/// stored completion back out of the judge's standings. Behaviour is
/// unchanged from before live judging; a later task deletes this file once
/// the store is rewritten around `DiaryBook`'s live API, so nothing here
/// should gain a feature of its own.
extension DiaryBook {

    /// Until the store publishes its own catalogue version, the built-in
    /// list always reports this version — the server seeds itself with the
    /// same number for the built-in list, so a stored completion's
    /// `catalogue_version` column and a fresh payload's `catalogueVersion`
    /// agree from the first release.
    public static let builtInCatalogueVersion = 0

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

    public static func payload(
        standings: [DiaryStanding],
        completions: [StoredCompletion],
        claims: [StoredClaim],
        evidenceSince: Date?,
        tasks: [DiaryTask] = DiaryCatalogue.builtIn.tasks
    ) -> DiariesPayload {
        let stored = Dictionary(completions.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        let standing = Dictionary(standings.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        let claimed = Dictionary(claims.map { (key($0.diary, $0.tier), $0) }, uniquingKeysWith: { first, _ in first })

        let diaries = DiaryCatalogue.builtIn.diaries.map { definition -> DiaryPayload in
            let tiers = DiaryTier.allCases.compactMap { tier -> DiaryTierPayload? in
                let tierTasks = tasks.filter { $0.diary == definition.id && $0.tier == tier }
                guard !tierTasks.isEmpty else { return nil }
                let taskPayloads = tierTasks.map { task -> DiaryTaskPayload in
                    if let done = stored[task.id] {
                        return DiaryTaskPayload(id: task.id, text: task.text, detail: task.detail,
                                                completedAt: done.completedAt, evidence: done.summary, progress: nil,
                                                strike: nil)
                    }
                    let progress = standing[task.id]?.progress.map {
                        DiaryProgressPayload(fraction: $0.fraction, text: $0.text)
                    }
                    return DiaryTaskPayload(id: task.id, text: task.text, detail: task.detail,
                                            completedAt: nil, evidence: nil, progress: progress, strike: nil)
                }
                let completed = taskPayloads.filter(\.isComplete).count
                let claim = claimed[key(definition.id, tier)]
                // One payload item per reward line, quantity read straight
                // off the content file's own reward row.
                let items = DiaryCatalogue.builtIn.rewards(diary: definition.id, tier: tier).map {
                    DiaryRewardItemPayload(itemID: $0.itemID.rawValue,
                                           name: ItemCatalog.item($0.itemID)?.name ?? $0.itemID.rawValue,
                                           quantity: $0.quantity)
                }
                let reward = DiaryRewardPayload(items: items, claimable: completed == taskPayloads.count && claim == nil,
                                                claimedAt: claim?.claimedAt)
                return DiaryTierPayload(tier: tier, name: DiaryCopy.tierName(tier), tasks: taskPayloads,
                                        completedCount: completed, taskCount: taskPayloads.count, reward: reward)
            }
            return DiaryPayload(id: definition.id, name: definition.name, motto: definition.motto,
                                icon: definition.icon, tiers: tiers)
        }
        return DiariesPayload(catalogueVersion: builtInCatalogueVersion, evidenceSince: evidenceSince,
                              diaries: diaries, notices: notices(completions: completions, tasks: tasks))
    }

    /// True when every task of the tier has a stored completion.
    public static func tierIsComplete(_ diary: DiaryID, _ tier: DiaryTier, completions: Set<String>,
                                      tasks: [DiaryTask] = DiaryCatalogue.builtIn.tasks) -> Bool {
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
        for definition in DiaryCatalogue.builtIn.diaries {
            for tier in DiaryTier.allCases where tierIsComplete(definition.id, tier, completions: done, tasks: tasks) {
                let tierCompletions = known.filter {
                    byTask[$0.taskID]?.diary == definition.id && byTask[$0.taskID]?.tier == tier
                }
                if let last = tierCompletions.max(by: precedes) { finishers.insert(last.taskID) }
            }
        }

        // A task whose diary the catalogue no longer defines is skipped,
        // the same "bad data is skipped, never thrown" rule the judge
        // itself follows — it should never happen for a built-in task, but
        // a notice is not the place to find out otherwise.
        return known.filter { $0.seenAt == nil }.sorted(by: precedes).compactMap { completion in
            guard let task = byTask[completion.taskID], let definition = DiaryCatalogue.builtIn.definition(task.diary)
            else { return nil }
            return DiaryNoticePayload(
                taskID: task.id, diary: task.diary, tier: task.tier, completedAt: completion.completedAt,
                message: DiaryCopy.taskNotice(definition, task.tier),
                tierMessage: finishers.contains(task.id) ? DiaryCopy.tierNotice(definition, task.tier) : nil)
        }
    }
}
