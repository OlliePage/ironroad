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

    public var plan: [RivalPlan]?
    public var sessions: [RivalSession]?

    public static let initialGear: [String] = []
}

/// A private simulation. This value stays on the server. Only completed days
/// and intentions are sent to the owner. Rolls and seeds stay private.
public struct RivalCareer: Codable, Sendable {
    private var training: RivalTraining
    private var progress: RivalProgress?
    public var lastReceipt: RivalReceipt? { progress?.lastReceipt }

    /// Late human sync can change the standings, never the other athlete.
    public mutating func updatePlayerXP(_ xp: Int) { player = max(0, xp) }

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

    /// Only for replay of historical days with no recorded inputs.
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
        if progress == nil { training.renew(daysPerWeek: daysPerWeek, weeklyXP: weeklyXP) }
    }

    /// Preview the same sequence the next catch-up will consume. No scoring or draws.
    public func forecast(from start: Date, days: Int, sessionOffset: TimeInterval = 0) -> [RivalPlan] {
        var planner = training
        let calendar = SkillWeeklyXP.calendar
        return (0..<max(0, days)).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return planner.nextPlan(at: date.addingTimeInterval(sessionOffset)).plan
        }
    }

    @discardableResult
    public mutating func advance(
        playerXP: Int, at date: Date, equipped: [String], sharedLifts: [String: [RookLift]]? = nil,
        bonusWeekend: Bool = false
    ) throws -> RivalDay {
        var planner = training
        let slot = planner.nextPlan(at: date)
        var athlete = progress ?? RivalProgress(opening: bank, at: date)
        if athlete.lastDay == date, let last = recent.last { return last }
        let day = try athlete.train(slot, at: date, equipped: equipped, sharedLifts: sharedLifts,
                                    bonusWeekend: bonusWeekend)
        training = planner
        progress = athlete
        bank = athlete.balances
        player += max(0, playerXP)
        rival += day.xp
        recent.append(day)
        if recent.count > 7 { recent.removeFirst() }
        return day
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
