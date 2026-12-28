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
    /// names, so a new name or mark needs no new app. A player keeps a rank by
    /// its place here: rename one freely, but add a new one only at the end.
    public static let ranks = [
        AchievementRank("Greenboot", at: 100),
        AchievementRank("Dustfoot", at: 250),
        AchievementRank("Packbearer", at: 600),
        AchievementRank("Hillbreaker", at: 1_200),
        AchievementRank("Roadwright", at: 2_000),
        AchievementRank("Legend of the Road", at: 3_000)
    ]

    public static func points(for tier: DiaryTier) -> Int {
        switch tier {
        case .easy: 5
        case .medium: 10
        case .hard: 25
        case .elite: 50
        }
    }

    public static func points(in diaries: [DiaryPayload]) -> Int {
        diaries.flatMap(\.tiers).reduce(0) { $0 + $1.completedCount * points(for: $1.tier) }
    }

    /// How many ranks a score reaches, which is also the number of the highest: 0 for none.
    public static func rank(at points: Int) -> Int { ranks.count(where: { $0.points <= points }) }

    /// `kept` is the highest rank this player has ever reached. It stands when
    /// the score has fallen since.
    public static func payload(points: Int, kept: Int, reachedWith: [String] = []) -> AchievementScorePayload {
        let rank = min(max(kept, self.rank(at: points)), ranks.count)
        let next = ranks.dropFirst(rank).first
        return AchievementScorePayload(
            points: points, rank: rank, rankCount: ranks.count, rankName: rank > 0 ? ranks[rank - 1].name : nil,
            rankPoints: rank > 0 ? ranks[rank - 1].points : 0, nextRankName: next?.name, nextRankPoints: next?.points,
            reachedWith: reachedWith)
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
    /// The tasks that reached this rank, while the player has yet to see them ticked.
    public let reachedWith: [String]

    public init(points: Int, rank: Int, rankCount: Int, rankName: String?, rankPoints: Int, nextRankName: String?,
                nextRankPoints: Int?, reachedWith: [String]) {
        self.points = points
        self.rank = rank
        self.rankCount = rankCount
        self.rankName = rankName
        self.rankPoints = rankPoints
        self.nextRankName = nextRankName
        self.nextRankPoints = nextRankPoints
        self.reachedWith = reachedWith
    }
}
