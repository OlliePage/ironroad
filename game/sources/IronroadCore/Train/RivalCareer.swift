import Foundation

public struct RivalResult: Codable, Equatable, Sendable {
    public let number, playerXP, rivalXP: Int
}

public struct RivalSeason: Codable, Equatable, Sendable {
    public let number, week, playerXP, rivalXP, daysPerWeek: Int
    public let levels: FriendLevels
    public let recent: [RivalDay]
    public let previous: RivalResult?
    public var equipped: [String]

    public static let initialGear = OutfitLadder.live.pieces(in: .end).map { $0.id.rawValue }
}

/// A private simulation. This value stays on the server. Only completed days
/// and current standings are sent to the owner, never a seed or future plan.
public struct RivalCareer: Codable, Sendable {
    private var training: RivalTraining
    private var bank: [String: Int]
    private var player = 0, rival = 0
    private var recent: [RivalDay] = []
    private var previous: RivalResult?
    public var elapsedDays: Int { training.elapsedDays }
    public var difficulty: RivalDifficulty {
        get { training.difficulty }
        set { training.difficulty = newValue }
    }
    public init(seed: UInt64, daysPerWeek: Int, weeklyXP: Int, levels: [FriendSkillLevel], difficulty: RivalDifficulty) {
        training = RivalTraining(seed: seed, daysPerWeek: daysPerWeek, weeklyXP: weeklyXP, difficulty: difficulty)
        bank = [:]
        for entry in levels { bank[entry.skill] = LevelCurve.xp(forLevel: entry.level) }
    }

    private static let groups: [[Skill]] = [
        [.chest, .shoulders, .triceps, .core],
        [.back, .biceps, .forearms, .core],
        [.quads, .hamstrings, .glutes, .calves],
        [.endurance, .conditioning]
    ]

    @discardableResult
    public mutating func advance(playerXP: Int) -> Int {
        let (day, movement) = training.next()
        player += max(0, playerXP)
        rival += day.xp
        recent.append(day)
        if recent.count > 7 { recent.removeFirst() }
        let group = Self.groups[movement]
        for (i, skill) in group.enumerated() where day.xp > 0 {
            bank[skill.rawValue, default: 0] += day.xp / group.count + (i < day.xp % group.count ? 1 : 0)
        }
        return day.xp
    }

    public mutating func renew(daysPerWeek: Int, weeklyXP: Int) {
        guard elapsedDays > 0, elapsedDays.isMultiple(of: 84), previous?.number != elapsedDays / 84 else { return }
        previous = RivalResult(number: elapsedDays / 84, playerXP: player, rivalXP: rival)
        player = 0
        rival = 0
        recent.removeAll()
        training.renew(daysPerWeek: daysPerWeek, weeklyXP: weeklyXP)
    }

    public var season: RivalSeason {
        var levels: [Skill: Int] = [:]
        for skill in Skill.allCases { levels[skill] = LevelCurve.level(forXP: bank[skill.rawValue, default: 0]) }
        return RivalSeason(number: elapsedDays / 84 + 1, week: elapsedDays % 84 / 7 + 1,
                           playerXP: player, rivalXP: rival, daysPerWeek: training.daysPerWeek,
                           levels: FriendLevels(levelsBySkill: levels), recent: recent,
                           previous: previous, equipped: RivalSeason.initialGear)
    }
}
