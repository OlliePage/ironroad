import Foundation

/// A name a player earns with achievement points.
public struct AchievementRank: Sendable, Equatable {
    public let name: String
    /// The score it is reached at.
    public let points: Int

    public init(_ name: String, at points: Int) {
        self.name = name
        self.points = points
    }
}

/// What the ticked tasks of the diaries are worth, and the ranks the score
/// climbs through (`docs/product/2026-12-28-points-and-wear.md`). The score is
/// always the sum of today's ticks. It pays nothing: no XP, lamps or finds.
public enum AchievementScore {
    /// Every rank, lowest first. The server reads this table and sends the
    /// names, so a new name or mark needs no new app. The ranks a player has had
    /// are stored by their place here: rename one freely, but add a new one only
    /// at the end.
    public static let ranks = [
        AchievementRank("Greenboot", at: 95),
        AchievementRank("Dustfoot", at: 240),
        AchievementRank("Packbearer", at: 570),
        AchievementRank("Hillbreaker", at: 1_140),
        AchievementRank("Roadwright", at: 1_900),
        AchievementRank("Legend of the Road", at: 2_860)
    ]

    /// What a feat of each tier is worth.
    private static func points(for tier: DiaryTier) -> Int {
        switch tier {
        case .easy: 5
        case .medium: 10
        case .hard: 25
        case .elite: 50
        }
    }

    /// Nothing for turning up. Doing a lift or an activity once is that, unless
    /// the lift is itself the feat, as a muscle-up is. So are a few weeks in a
    /// row; a longer run of them is worth half a feat.
    public static func points(for task: DiaryTask) -> Int {
        let feat = points(for: task.tier)
        return switch task.requirement {
        case .logLift: task.tier == .easy || task.tier == .medium ? 0 : feat
        case .distinctLifts, .logOuting, .logEachOuting: 0
        case .weeksInARow(_, let weeks, _): weeks <= 4 ? 0 : feat / 2
        default: feat
        }
    }

    public static func points(in diaries: [DiaryPayload]) -> Int {
        diaries.flatMap(\.tiers).flatMap(\.tasks).filter(\.isComplete).reduce(0) { $0 + ($1.points ?? 0) }
    }

    /// How many ranks a score reaches, which is also the number of the highest: 0 for none.
    public static func rank(at points: Int) -> Int { ranks.count(where: { $0.points <= points }) }

    /// The rank is read from the score, and falls with it. `reached` is the
    /// highest this player has had: under it the page says what they are back
    /// to, and a rank won back is not new. `isNew` until its page has been seen.
    public static func payload(points: Int, reached: Int = 0, isNew: Bool = false) -> AchievementScorePayload {
        let rank = self.rank(at: points), reached = min(reached, ranks.count)
        let next = ranks.dropFirst(rank).first
        return AchievementScorePayload(
            points: points, rank: rank, rankCount: ranks.count, rankName: rank > 0 ? ranks[rank - 1].name : nil,
            rankPoints: rank > 0 ? ranks[rank - 1].points : 0, nextRankName: next?.name, nextRankPoints: next?.points,
            newRankID: isNew && rank > 0 && rank >= reached ? noticeID(rank: rank) : nil, hasFallen: rank < reached)
    }

    private static let noticePrefix = "rank."

    /// What `POST /diaries/seen` calls a rank, beside the ids of tasks.
    static func noticeID(rank: Int) -> String { "\(noticePrefix)\(rank)" }

    /// The rank a seen id names. Nil for a task's.
    public static func rank(noticeID: String) -> Int? {
        noticeID.hasPrefix(noticePrefix) ? Int(noticeID.dropFirst(noticePrefix.count)) : nil
    }
}

/// The player's score and rank, on `GET /diaries`.
public struct AchievementScorePayload: Codable, Sendable, Equatable {
    public let points: Int
    /// 1 for the first rank, 0 for none yet.
    public let rank: Int
    public let rankCount: Int
    public let rankName: String?
    public let rankPoints: Int
    /// Nil at the highest rank.
    public let nextRankName: String?
    public let nextRankPoints: Int?
    /// What to mark seen once this rank has had its page. Nil when it has.
    public let newRankID: String?
    /// The player has had a higher rank, and the score no longer reaches it.
    public let hasFallen: Bool

    public init(points: Int, rank: Int, rankCount: Int, rankName: String?, rankPoints: Int, nextRankName: String?,
                nextRankPoints: Int?, newRankID: String?, hasFallen: Bool) {
        self.points = points
        self.rank = rank
        self.rankCount = rankCount
        self.rankName = rankName
        self.rankPoints = rankPoints
        self.nextRankName = nextRankName
        self.nextRankPoints = nextRankPoints
        self.newRankID = newRankID
        self.hasFallen = hasFallen
    }

    func removingNewRank(ifIn seen: Set<String>) -> Self {
        guard let newRankID, seen.contains(newRankID) else { return self }
        return Self(points: points, rank: rank, rankCount: rankCount, rankName: rankName, rankPoints: rankPoints,
                    nextRankName: nextRankName, nextRankPoints: nextRankPoints, newRankID: nil, hasFallen: hasFallen)
    }
}
