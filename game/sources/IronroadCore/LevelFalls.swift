import Foundation

/// One level lost to atrophy, as `GET /skills` tells it.
public struct LevelFall: Codable, Sendable, Equatable {
    public let skill: Skill
    /// Days since 1970, UTC: the day the server evaluated it on.
    public let day: Int
    /// The level that was lost. The skill was left on the one below.
    public let level: Int
    public let lastTrainedAt: Date
    /// Nil while the skill has not been trained since.
    public let trainedAgainAt: Date?
    /// How many more of the hardest of the last few sessions would win the level
    /// back from where the skill is now, by the forecast's own sum. Nil when it is back,
    /// or when no session in the record pays the skill anything.
    public let sessionsToWinBack: Int?

    public init(skill: Skill, day: Int, level: Int, lastTrainedAt: Date, trainedAgainAt: Date? = nil, sessionsToWinBack: Int? = nil) {
        self.skill = skill
        self.day = day
        self.level = level
        self.lastTrainedAt = lastTrainedAt
        self.trainedAgainAt = trainedAgainAt
        self.sessionsToWinBack = sessionsToWinBack
    }

    /// The same for one fall however often and wherever it is read.
    public var id: String { "\(skill.rawValue).\(day).\(level)" }

    /// 29 December 2026, the day this went out. No level lost before it is ever announced.
    public static let announcedFrom = Date(timeIntervalSince1970: 1_798_502_400)
    /// How far back an answer goes: a year away is still told in full.
    public static let longestAbsence: TimeInterval = 366 * 86_400
    static let sessionsJudged = 5

    public static func since(_ now: Date) -> Date { max(announcedFrom, now.addingTimeInterval(-longestAbsence)) }

    /// What `state` noted, oldest first. `state` is `fold`'s own, taken at `now`, and `stream` is what was folded.
    public static func all(in state: ProjectionState, of fold: Projection.Accumulator, stream: [ProjectionEntry], at now: Date) -> [LevelFall] {
        guard !state.levelFalls.isEmpty else { return [] }
        // The fold's own order, which is by date.
        let trained = Dictionary(grouping: state.xpEvents.filter { $0.kind == .earned && $0.xp > 0 }, by: \.skill)
        // A session is folded after every one already there, whatever a phone's clock said.
        let next = max(now, stream.map(\.occurredAt).max()?.addingTimeInterval(1) ?? now)
        let rates = Dictionary(uniqueKeysWithValues: Set(state.levelFalls.map(\.skill)).map { skill -> (Skill, Double) in
            let hardest = trained[skill]?.suffix(sessionsJudged).max { $0.xp < $1.xp }
            let entry = hardest.flatMap { hardest in stream.first { $0.id == hardest.workoutID } }
            let paid = entry.flatMap { try? XPForecast.creditedAgain($0, after: fold, at: next) }
            return (skill, paid?[skill] ?? 0)
        })
        return state.levelFalls.map { fall in
            let sessions = trained[fall.skill] ?? []
            return LevelFall(skill: fall.skill, day: fall.evaluatedDay, level: fall.level, lastTrainedAt: fall.lastFedAt,
                             trainedAgainAt: sessions.first { $0.occurredAt > fall.lastFedAt }?.occurredAt,
                             sessionsToWinBack: state.totals[fall.skill].flatMap { winBack(fall.level, from: $0, rate: rates[fall.skill] ?? 0) })
        }
    }

    /// Sessions of `rate` XP from `held` up to `level`. Nil when it is held, or when a session pays nothing.
    private static func winBack(_ level: Int, from held: SkillTotals, rate: Double) -> Int? {
        guard held.level < level else { return nil }
        return XPForecast.repeats(remaining: Double(LevelCurve.xp(forLevel: level)) - held.total, rate: rate)
    }
}

/// Every level one device has yet to tell its player that they lost: one page,
/// the worst first.
public struct LevelsLost: Sendable, Equatable, Identifiable {
    public struct Row: Sendable, Equatable, Identifiable {
        public let skill: Skill
        /// Held before the first of these falls, and left after the last.
        public let from: Int
        public let to: Int
        /// Held at this moment, which training since may have raised.
        public let now: Int
        /// The best the skill has been, from which its stone is worn.
        public let best: Int
        public let daysUntrained: Int
        public let sessionsToWinBack: Int?

        public init(skill: Skill, from: Int, to: Int, now: Int, best: Int, daysUntrained: Int, sessionsToWinBack: Int?) {
            self.skill = skill
            self.from = from
            self.to = to
            self.now = now
            self.best = best
            self.daysUntrained = daysUntrained
            self.sessionsToWinBack = sessionsToWinBack
        }

        public var id: Skill { skill }
        public var levels: Int { from - to }
        public var isWonBack: Bool { now >= from }
    }

    public let rows: [Row]
    /// Which falls the page tells of, to be told once.
    public let fallIDs: Set<String>
    public let totalLevel: Int

    public var id: String { fallIDs.sorted().joined(separator: ",") }
    public var levels: Int { rows.reduce(0) { $0 + $1.levels } }
    /// The total level had none of these fallen.
    public var totalLevelBefore: Int { totalLevel + rows.reduce(0) { $0 + max(0, $1.from - $1.now) } }

    public init(rows: [Row], fallIDs: Set<String>, totalLevel: Int) {
        self.rows = rows
        self.fallIDs = fallIDs
        self.totalLevel = totalLevel
    }

    /// Nil when there is nothing left to tell. `isTold` answers for one fall on this device.
    public init?(_ payload: SkillsPayload, now: Date, isTold: (LevelFall) -> Bool) {
        let untold = (payload.levelFalls ?? []).filter { !isTold($0) }
        guard !untold.isEmpty else { return nil }
        let held = Dictionary(payload.skills.compactMap { entry in entry.resolvedSkill.map { ($0, entry) } }, uniquingKeysWith: { first, _ in first })
        let rows = Skill.allCases.compactMap { skill -> Row? in
            let own = untold.filter { $0.skill == skill }.sorted { ($0.day, -$0.level) < ($1.day, -$1.level) }
            guard let last = own.last, let highest = own.max(by: { $0.level < $1.level }) else { return nil }
            let days = Int((last.trainedAgainAt ?? now).timeIntervalSince(last.lastTrainedAt) / 86_400)
            return Row(skill: skill, from: highest.level, to: last.level - 1, now: held[skill]?.level ?? last.level - 1,
                       best: max(highest.level, held[skill]?.bestLevel ?? 0), daysUntrained: max(1, days), sessionsToWinBack: highest.sessionsToWinBack)
        }
        // The sort is stable by the order of the skills, for two as bad.
        self.init(rows: rows.enumerated().sorted { ($1.element.levels, $1.element.from, $0.offset) < ($0.element.levels, $0.element.from, $1.offset) }.map(\.element),
                  fallIDs: Set(untold.map(\.id)), totalLevel: payload.totalLevel)
    }
}

/// What the page says. It names the loss and never softens it.
public enum LevelsLostCopy {
    public static let totalLevel = "TOTAL LEVEL"
    public static let close = "Continue"
    public static let wonBack = "You have won it back."
    /// Above this a number says no more than that it is far.
    private static let mostCounted = 99

    /// "CHEST FELL TO 68", or for more than one skill "9 LEVELS LOST".
    public static func title(_ lost: LevelsLost) -> String {
        if lost.rows.count == 1, let row = lost.rows.first { return "\(row.skill.displayName.uppercased()) FELL TO \(row.to)" }
        return "\(lost.levels) LEVELS LOST"
    }

    /// "No chest work for 24 days."
    public static func why(_ row: LevelsLost.Row) -> String {
        let work = switch row.skill {
        case .prayer: "mindful minutes"
        case .flexibility: "stretching"
        default: "\(row.skill.displayName.lowercased()) work"
        }
        return "No \(work) for \(row.daysUntrained == 1 ? "1 day" : "\(row.daysUntrained) days")."
    }

    /// "Two hard chest sessions win it back."
    public static func winsBack(_ row: LevelsLost.Row) -> String {
        if row.isWonBack { return wonBack }
        let kind = switch row.skill {
        case .prayer: "long mindful"
        case .flexibility: "long stretching"
        default: "hard \(row.skill.displayName.lowercased())"
        }
        let left = row.from - row.now, it = left == 1 ? "it" : left == 2 ? "both" : "all \(left)"
        guard let count = row.sessionsToWinBack else {
            return switch row.skill {
            case .prayer: "Mindful minutes win \(it) back."
            case .flexibility: "Stretching wins \(it) back."
            default: "\(row.skill.displayName) work wins \(it) back."
            }
        }
        guard count <= mostCounted else { return "Over \(mostCounted) \(kind) sessions win \(it) back." }
        return count == 1 ? "One \(kind) session wins \(it) back." : "\(word(count)) \(kind) sessions win \(it) back."
    }

    /// The two for one row among many: "24 days untrained" and "2 hard sessions to win back".
    public static func shortWhy(_ row: LevelsLost.Row) -> String {
        "\(row.daysUntrained == 1 ? "1 day" : "\(row.daysUntrained) days") untrained"
    }

    public static func shortWinsBack(_ row: LevelsLost.Row) -> String {
        if row.isWonBack { return "Won back" }
        let hard = row.skill == .prayer || row.skill == .flexibility ? "long" : "hard"
        guard let count = row.sessionsToWinBack else { return "Train it to win it back" }
        guard count <= mostCounted else { return "Over \(mostCounted) \(hard) sessions to win back" }
        return "\(count) \(hard) \(count == 1 ? "session" : "sessions") to win back"
    }

    private static func word(_ count: Int) -> String {
        let words = ["Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"]
        return words.indices.contains(count - 2) ? words[count - 2] : "\(count)"
    }
}
