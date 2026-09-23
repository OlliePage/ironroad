import Foundation

/// `GET /diaries`: every diary with its tiers and tasks, the unseen
/// completion messages, and where the evidence starts.
public struct DiariesPayload: Codable, Sendable, Equatable {
    public let catalogueVersion: Int
    /// The earliest stored workout's end; the phone reads Health outings from here.
    public let evidenceSince: Date?
    public let diaries: [DiaryPayload]
    public let notices: [DiaryNoticePayload]

    public init(catalogueVersion: Int, evidenceSince: Date?, diaries: [DiaryPayload], notices: [DiaryNoticePayload]) {
        self.catalogueVersion = catalogueVersion
        self.evidenceSince = evidenceSince
        self.diaries = diaries
        self.notices = notices
    }

    public func removingNotices(_ taskIDs: Set<String>) -> DiariesPayload {
        DiariesPayload(catalogueVersion: catalogueVersion, evidenceSince: evidenceSince, diaries: diaries,
                       notices: notices.filter { !taskIDs.contains($0.taskID) })
    }
}

public struct DiaryPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: DiaryID
    public let name: String
    public let motto: String
    public let tiers: [DiaryTierPayload]

    public init(id: DiaryID, name: String, motto: String, tiers: [DiaryTierPayload]) {
        self.id = id
        self.name = name
        self.motto = motto
        self.tiers = tiers
    }

    public var completedCount: Int { tiers.reduce(0) { $0 + $1.completedCount } }
    public var taskCount: Int { tiers.reduce(0) { $0 + $1.taskCount } }
}

public struct DiaryTierPayload: Codable, Sendable, Equatable, Identifiable {
    public let tier: DiaryTier
    public let name: String
    public let tasks: [DiaryTaskPayload]
    public let completedCount: Int
    public let taskCount: Int
    public let reward: DiaryRewardPayload

    public init(tier: DiaryTier, name: String, tasks: [DiaryTaskPayload], completedCount: Int, taskCount: Int,
                reward: DiaryRewardPayload) {
        self.tier = tier
        self.name = name
        self.tasks = tasks
        self.completedCount = completedCount
        self.taskCount = taskCount
        self.reward = reward
    }

    public var id: DiaryTier { tier }
    public var isComplete: Bool { taskCount > 0 && completedCount == taskCount }
}

public struct DiaryTaskPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let text: String
    public let detail: String?
    public let completedAt: Date?
    public let evidence: String?
    public let progress: DiaryProgressPayload?

    public init(id: String, text: String, detail: String?, completedAt: Date?, evidence: String?,
                progress: DiaryProgressPayload?) {
        self.id = id
        self.text = text
        self.detail = detail
        self.completedAt = completedAt
        self.evidence = evidence
        self.progress = progress
    }

    public var isComplete: Bool { completedAt != nil }
}

public struct DiaryProgressPayload: Codable, Sendable, Equatable {
    public let fraction: Double
    public let text: String

    public init(fraction: Double, text: String) {
        self.fraction = fraction
        self.text = text
    }
}

public struct DiaryRewardItemPayload: Codable, Sendable, Equatable, Identifiable {
    public let itemID: String
    public let name: String

    public init(itemID: String, name: String) {
        self.itemID = itemID
        self.name = name
    }

    public var id: String { itemID }
}

public struct DiaryRewardPayload: Codable, Sendable, Equatable {
    public let items: [DiaryRewardItemPayload]
    public let claimable: Bool
    public let claimedAt: Date?

    public init(items: [DiaryRewardItemPayload], claimable: Bool, claimedAt: Date?) {
        self.items = items
        self.claimable = claimable
        self.claimedAt = claimedAt
    }
}

/// A stored completion the phone has not shown yet, in OSRS words.
public struct DiaryNoticePayload: Codable, Sendable, Equatable, Identifiable {
    public let taskID: String
    public let diary: DiaryID
    public let tier: DiaryTier
    public let completedAt: Date
    public let message: String
    /// Present on the notice whose task finished its tier.
    public let tierMessage: String?

    public init(taskID: String, diary: DiaryID, tier: DiaryTier, completedAt: Date, message: String,
                tierMessage: String?) {
        self.taskID = taskID
        self.diary = diary
        self.tier = tier
        self.completedAt = completedAt
        self.message = message
        self.tierMessage = tierMessage
    }

    public var id: String { taskID }
}

/// `POST /diaries/outings`: summaries of recorded Health workouts. The kind,
/// times, duration, distance and ascent only; never a raw sample.
public struct DiaryOutingPayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let kind: DiaryOutingKind
    public let startedAt: Date
    public let endedAt: Date
    public let durationSeconds: Double
    public let distanceMetres: Double?
    public let ascentMetres: Double?

    public init(id: String, kind: DiaryOutingKind, startedAt: Date, endedAt: Date, durationSeconds: Double,
                distanceMetres: Double?, ascentMetres: Double?) {
        self.id = id
        self.kind = kind
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.distanceMetres = distanceMetres
        self.ascentMetres = ascentMetres
    }

    /// The reason the route refuses this outing, or nil when it is sound.
    public func validate(now: Date, rules: DiaryRules = .default) -> String? {
        guard let uuid = UUID(uuidString: id), uuid.uuidString.lowercased() == id else { return "invalid_id" }
        let start = startedAt.timeIntervalSince1970
        let end = endedAt.timeIntervalSince1970
        guard start.isFinite, end.isFinite, start <= end,
              end - start <= rules.maximumOutingSeconds,
              end <= now.timeIntervalSince1970 + rules.maximumFutureSkewSeconds
        else { return "invalid_dates" }
        guard durationSeconds.isFinite, durationSeconds > 0, durationSeconds <= rules.maximumOutingSeconds,
              durationSeconds <= end - start + 60
        else { return "invalid_duration" }
        if let distanceMetres {
            guard distanceMetres.isFinite, distanceMetres >= 0, distanceMetres <= rules.maximumOutingMetres
            else { return "invalid_distance" }
        }
        if let ascentMetres {
            guard ascentMetres.isFinite, ascentMetres >= 0, ascentMetres <= rules.maximumAscentMetres
            else { return "invalid_ascent" }
        }
        return nil
    }

    public var evidence: DiaryOutingEvidence {
        DiaryOutingEvidence(id: id, source: .health, kind: kind, startedAt: startedAt, endedAt: endedAt,
                            durationSeconds: durationSeconds, distanceMetres: distanceMetres, ascentMetres: ascentMetres)
    }
}

public struct DiaryOutingSubmission: Codable, Sendable, Equatable {
    public let outings: [DiaryOutingPayload]

    public init(outings: [DiaryOutingPayload]) {
        self.outings = outings
    }
}

public struct DiaryOutingReceipt: Codable, Sendable, Equatable {
    public let recorded: Int
    public let duplicates: Int
    /// Ids already stored with a different summary; left as they were.
    public let conflicts: [String]
    public let newlyCompleted: [String]

    public init(recorded: Int, duplicates: Int, conflicts: [String], newlyCompleted: [String]) {
        self.recorded = recorded
        self.duplicates = duplicates
        self.conflicts = conflicts
        self.newlyCompleted = newlyCompleted
    }
}

/// `POST /diaries/seen`: the notices the phone has shown.
public struct DiaryAcknowledgement: Codable, Sendable, Equatable {
    public let taskIDs: [String]

    public init(taskIDs: [String]) {
        self.taskIDs = taskIDs
    }
}

public struct DiaryAcknowledgementReceipt: Codable, Sendable, Equatable {
    public let acknowledged: Int

    public init(acknowledged: Int) {
        self.acknowledged = acknowledged
    }
}

/// `POST /diaries/{diary}/{tier}/claim`.
public struct DiaryRewardClaimReceipt: Codable, Sendable, Equatable {
    public let diary: DiaryID
    public let tier: DiaryTier
    public let items: [DiaryRewardItemPayload]
    public let claimedAt: Date
    public let duplicate: Bool

    public init(diary: DiaryID, tier: DiaryTier, items: [DiaryRewardItemPayload], claimedAt: Date, duplicate: Bool) {
        self.diary = diary
        self.tier = tier
        self.items = items
        self.claimedAt = claimedAt
        self.duplicate = duplicate
    }
}
