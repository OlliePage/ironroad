import Foundation

/// Turns what the judge sees right now (standings) plus the three small,
/// genuinely stateful tables a server keeps — strikes, remembered notice
/// evidence and claims — into the payload the phone reads. Nothing here is
/// a permanent tick: `payload(catalogue:catalogueVersion:…)` rebuilds the
/// whole book from live evidence every time it is called (spec §3, *Live
/// judging*: "nothing is locked in"). A stored *claim* is the one thing that
/// is kept forever, exactly as before. `SQLiteDiaryStore` (Task 6) is built
/// on this API; the completions-based API it replaced (`DiaryBook
/// +PermanentCompletions.swift`) is gone.
public enum DiaryBook {

    /// A task struck against one piece of evidence: the judge then ignores
    /// that evidence for that task only (`DiaryJudge.evaluate(strikes:)`,
    /// fed by `strikeMap`), and — while nothing else ticks the task —
    /// `payload` shows it as the task's `strike`.
    public struct Strike: Sendable, Equatable {
        public let taskID: String
        public let evidenceRef: String
        public let evidenceSummary: String
        public let struckAt: Date

        public init(taskID: String, evidenceRef: String, evidenceSummary: String, struckAt: Date) {
            self.taskID = taskID
            self.evidenceRef = evidenceRef
            self.evidenceSummary = evidenceSummary
            self.struckAt = struckAt
        }
    }

    /// The evidence a task's notice last announced, and whether the phone
    /// has seen it. `linkedRefs` remembers the activity's whole known
    /// duplicate cluster as of the last announcement or re-point — not just
    /// today's `DiaryCompletion.linkedRefs` — so a copy the state has once
    /// seen *alongside* another, overlapping one can later be deleted from
    /// evidence entirely, and the notice still recognises the copy that
    /// remains (fix round 2, it-diaries, 2026-09-23). That needs an
    /// intervening `noticeUpdates` pass that saw both copies together to
    /// fold the second one in first: if a second copy arrives and the
    /// originally-announced one is deleted with no read in between, the
    /// state was never widened to include it, the survivor shares no id
    /// with what the state remembers, and the activity is announced again.
    /// Kept even while the task is unticked, so evidence that re-syncs to
    /// the same result (a Hevy resync, a strike restored) announces nothing
    /// twice.
    public struct NoticeState: Sendable, Equatable {
        public let taskID: String
        public let evidenceRef: String
        public let linkedRefs: Set<String>
        public let noticedAt: Date
        public let seenAt: Date?

        public init(taskID: String, evidenceRef: String, linkedRefs: Set<String>, noticedAt: Date, seenAt: Date?) {
            self.taskID = taskID
            self.evidenceRef = evidenceRef
            self.linkedRefs = linkedRefs
            self.noticedAt = noticedAt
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

    /// `DiaryJudge.evaluate(strikes:)`'s own input shape, built from however
    /// many `Strike` rows are on record, so a caller never assembles this
    /// dictionary by hand.
    public static func strikeMap(_ strikes: [Strike]) -> [String: Set<String>] {
        var map: [String: Set<String>] = [:]
        for strike in strikes { map[strike.taskID, default: []].insert(strike.evidenceRef) }
        return map
    }

    /// The `NoticeState` rows to upsert after a fresh judge pass. A ticked
    /// task with no state, or whose state's `linkedRefs` shares nothing with
    /// the tick's `linkedRefs` (a genuinely different activity), is
    /// announced: a new state carrying the tick's `evidenceRef` and
    /// `linkedRefs`, `noticedAt` set to `date` and `seenAt` nil — an entry
    /// whose `noticedAt` equals `date` is always a new announcement (Task 6
    /// counts only these as newly completed). When the two sets overlap —
    /// the same activity, however its evidence has moved — the state is
    /// returned *re-pointed* whenever the tick's `evidenceRef` differs from
    /// the state's, or the tick's `linkedRefs` names an id the state does
    /// not yet hold: the tick's `evidenceRef`, `linkedRefs` widened to the
    /// *union* of the two (so a copy the state has once seen is remembered
    /// even after it is later deleted from evidence and drops out of the
    /// live `linkedRefs` — this is what lets a re-point survive the
    /// originally-announced copy going away, which `DiaryCompletion
    /// .linkedRefs` alone cannot: it only ever reflects today's evidence),
    /// `noticedAt` and `seenAt` carried over unchanged — an entry whose
    /// `noticedAt` is earlier than `date` is always a re-point, never a new
    /// completion. Otherwise — evidence unchanged and nothing new to
    /// remember — nothing. An unticked task is left exactly as it was: its
    /// state keeps its set, so a returning copy of the same activity is
    /// still recognised — unticking, whether from a strike or a raised
    /// target, is never itself a reason to touch its notice state.
    public static func noticeUpdates(standings: [DiaryStanding], states: [NoticeState], at date: Date) -> [NoticeState] {
        let stateByTask = Dictionary(states.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        return standings.compactMap { standing -> NoticeState? in
            guard let completion = standing.completion else { return nil }
            guard let existing = stateByTask[standing.taskID], !existing.linkedRefs.isDisjoint(with: completion.linkedRefs) else {
                return NoticeState(taskID: standing.taskID, evidenceRef: completion.evidenceRef,
                                   linkedRefs: completion.linkedRefs, noticedAt: date, seenAt: nil)
            }
            let union = existing.linkedRefs.union(completion.linkedRefs)
            guard existing.evidenceRef != completion.evidenceRef || union != existing.linkedRefs else { return nil }
            return NoticeState(taskID: standing.taskID, evidenceRef: completion.evidenceRef,
                               linkedRefs: union, noticedAt: existing.noticedAt, seenAt: existing.seenAt)
        }
    }

    /// True when every task of the tier is ticked by `standings` right now;
    /// false for a tier the catalogue defines no tasks for.
    public static func tierIsComplete(_ diary: DiaryID, _ tier: DiaryTier, standings: [DiaryStanding],
                                      catalogue: DiaryCatalogue) -> Bool {
        let tierTasks = catalogue.tasks(in: diary, tier: tier)
        guard !tierTasks.isEmpty else { return false }
        let standingByTask = Dictionary(standings.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        return tierTasks.allSatisfy { standingByTask[$0.id]?.completion != nil }
    }

    /// The live book: every diary and tier the catalogue defines now, ticked
    /// exactly as `standings` judges the evidence today, a strike shown on
    /// whichever of its task is not currently ticked, claims kept forever,
    /// and notices for whatever a ticked task's remembered state has not yet
    /// announced as seen. A strike, notice or claim row naming a task, tier
    /// or diary the catalogue no longer has is simply never matched to
    /// anything — the judge's own "bad data is skipped, never thrown" rule
    /// (spec §3, *List changes*).
    public static func payload(
        catalogue: DiaryCatalogue,
        catalogueVersion: Int,
        standings: [DiaryStanding],
        strikes: [Strike],
        noticeStates: [NoticeState],
        claims: [StoredClaim],
        evidenceSince: Date?,
        library: [DiaryLibraryTemplate] = [],
        guides: [String: DiaryGuidePayload] = [:]
    ) -> DiariesPayload {
        let standingByTask = Dictionary(standings.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        let claimed = Dictionary(claims.map { (key($0.diary, $0.tier), $0) }, uniquingKeysWith: { first, _ in first })
        let latestStrike = latestStrikeByTask(strikes)
        let advancement = DiaryAdvancement.templateIDs(
            tasks: catalogue.tasks, standings: standings, struckTaskIDs: Set(latestStrike.keys), library: library)

        let diaries = catalogue.diaries.map { definition -> DiaryPayload in
            let tiers = DiaryTier.allCases.compactMap { tier -> DiaryTierPayload? in
                let tierTasks = catalogue.tasks(in: definition.id, tier: tier)
                guard !tierTasks.isEmpty else { return nil }
                let taskPayloads = tierTasks.map { task -> DiaryTaskPayload in
                    let standing = standingByTask[task.id]
                    if let completion = standing?.completion {
                        return DiaryTaskPayload(id: task.id, text: task.text, detail: task.detail,
                                                completedAt: completion.occurredAt, evidence: completion.summary,
                                                progress: nil, strike: nil, points: AchievementScore.points(for: task))
                    }
                    let progress = standing?.progress.map {
                        DiaryProgressPayload(fraction: $0.fraction, text: $0.text, counted: cappedCounted($0.counted))
                    }
                    let strike = latestStrike[task.id].map {
                        DiaryStrikePayload(evidence: $0.evidenceSummary, struckAt: $0.struckAt)
                    }
                    let advancingIDs = advancement[task.id].map { $0.sorted() }
                    return DiaryTaskPayload(id: task.id, text: task.text, detail: task.detail,
                                            completedAt: nil, evidence: nil, progress: progress, strike: strike,
                                            advancingTemplateIDs: advancingIDs, guide: guides[task.id],
                                            points: AchievementScore.points(for: task))
                }
                let completed = taskPayloads.filter(\.isComplete).count
                let claim = claimed[key(definition.id, tier)]
                let items = catalogue.rewards(diary: definition.id, tier: tier).map {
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
        return DiariesPayload(catalogueVersion: catalogueVersion, evidenceSince: evidenceSince, diaries: diaries,
                              notices: notices(standings: standings, states: noticeStates, catalogue: catalogue))
    }

    /// `counted` capped to `maximumCountedNames` real names, with a trailing
    /// "and N more" note when it overflows — never more than
    /// `maximumCountedNames + 1` entries reach the wire.
    private static let maximumCountedNames = 8

    static func cappedCounted(_ names: [String]?) -> [String]? {
        guard let names, names.count > maximumCountedNames else { return names }
        return Array(names.prefix(maximumCountedNames)) + [DiaryCopy.andMoreNote(names.count - maximumCountedNames)]
    }

    /// The most recently struck evidence per task, ties broken arbitrarily —
    /// a real caller never stores two strikes on one task with the same
    /// instant, and `payload` only ever shows one of them anyway.
    private static func latestStrikeByTask(_ strikes: [Strike]) -> [String: Strike] {
        var latest: [String: Strike] = [:]
        for strike in strikes {
            if let current = latest[strike.taskID], current.struckAt >= strike.struckAt { continue }
            latest[strike.taskID] = strike
        }
        return latest
    }

    /// A notice is pending for a task that is ticked now and whose
    /// remembered state's `linkedRefs` overlaps the tick's `linkedRefs` —
    /// the same activity by either's account, so a state that has not yet
    /// been re-pointed to a new duplicate copy (`noticeUpdates` runs first
    /// in the normal flow, but this stays correct even a beat behind it)
    /// still reads as the same pending notice rather than a phantom new one
    /// — and whose `seenAt` is nil. Pending notices are ordered by
    /// completion date, then catalogue order;
    /// the tier message rides on the notice of the tier's latest completion
    /// while the tier is complete (by the same live standings, not by which
    /// of its notices happen to still be pending).
    private static func notices(standings: [DiaryStanding], states: [NoticeState],
                                catalogue: DiaryCatalogue) -> [DiaryNoticePayload] {
        let order = Dictionary(catalogue.tasks.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let byTask = Dictionary(catalogue.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let stateByTask = Dictionary(states.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })

        let ticked: [(taskID: String, completion: DiaryCompletion)] = standings.compactMap { standing in
            guard let completion = standing.completion, byTask[standing.taskID] != nil else { return nil }
            return (standing.taskID, completion)
        }
        func precedes(_ lhs: (taskID: String, completion: DiaryCompletion),
                     _ rhs: (taskID: String, completion: DiaryCompletion)) -> Bool {
            if lhs.completion.occurredAt != rhs.completion.occurredAt { return lhs.completion.occurredAt < rhs.completion.occurredAt }
            return (order[lhs.taskID] ?? 0) < (order[rhs.taskID] ?? 0)
        }

        var finishers = Set<String>()
        for definition in catalogue.diaries {
            for tier in DiaryTier.allCases where tierIsComplete(definition.id, tier, standings: standings, catalogue: catalogue) {
                let tierTicked = ticked.filter { byTask[$0.taskID]?.diary == definition.id && byTask[$0.taskID]?.tier == tier }
                if let last = tierTicked.max(by: precedes) { finishers.insert(last.taskID) }
            }
        }

        let pending = ticked.filter { entry in
            guard let state = stateByTask[entry.taskID] else { return false }
            return !state.linkedRefs.isDisjoint(with: entry.completion.linkedRefs) && state.seenAt == nil
        }
        return pending.sorted(by: precedes).compactMap { entry in
            guard let task = byTask[entry.taskID], let definition = catalogue.definition(task.diary) else { return nil }
            return DiaryNoticePayload(
                taskID: task.id, diary: task.diary, tier: task.tier, completedAt: entry.completion.occurredAt,
                message: DiaryCopy.taskNotice(definition, task.tier),
                tierMessage: finishers.contains(task.id) ? DiaryCopy.tierNotice(definition, task.tier) : nil)
        }
    }

    /// Shared with `DiaryBook+PermanentCompletions.swift`'s own claim lookup
    /// so the two payload builders never diverge on the dictionary key.
    static func key(_ diary: DiaryID, _ tier: DiaryTier) -> String { "\(diary.rawValue).\(tier.rawValue)" }
}
