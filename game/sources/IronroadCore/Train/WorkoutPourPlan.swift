import Foundation

/// How one result pours into its skills: every figure, bar and banner at any
/// moment, worked out from the server's figures alone. The view only draws it.
public struct WorkoutPourPlan: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public let skill: Skill
        /// What has reached it so far.
        public let xp: Double
        public let level: Int
        public let progress: Double
        public let hasRisen: Bool
        /// Where the skill stood before any of it.
        public let levelBefore: Int
    }

    public struct Frame: Equatable, Sendable {
        /// What is left to pour, and the whole workout again once it is finished.
        public let total: Double
        public let rows: [Row]
        /// The row being filled. Nil while a banner is up.
        public let pouring: Skill?
        public let banner: LevelUpNotificationPreview?
        public let bannerElapsed: TimeInterval
        /// The won pet being named, once all else has poured.
        public let pet: Skill?
        public let petElapsed: TimeInterval
        public let isFinished: Bool
    }

    private enum Step: Equatable, Sendable {
        /// A row goes from one share of its way to another.
        case fill(row: Int, from: Double, to: Double)
        case banner(LevelUpNotificationPreview)
        case pet(Skill)
    }

    private struct TimedStep: Equatable, Sendable {
        let start: TimeInterval
        let end: TimeInterval
        let step: Step
    }

    private static let opening: TimeInterval = 0.3
    private static let rowTime: TimeInterval = 1.2
    private static let bannerTime: TimeInterval = 2
    /// What the rows and banners may take together, so that the whole is about 8 seconds.
    private static let longest: TimeInterval = 7.7
    /// How long each won pet stays. It comes so seldom that it is never hurried, and takes none of the others' time.
    public static let petTime: TimeInterval = 2.6

    public let duration: TimeInterval
    /// How long each banner stays, its way in and out included.
    public let bannerTime: TimeInterval
    /// One for each raised skill and Power, in the order they drop.
    public let levelUps: [LevelUpNotificationPreview]
    private let awards: [WorkoutOutcomeSkillAward]
    private let steps: [TimedStep]
    private let totalXP: Double
    private let extraXP: Double

    /// - Parameters:
    ///   - order: the rows as the finish shows them. An awarded skill it does not name follows.
    ///   - extraXP: what the runs, rides and rows inside the workout were paid by themselves.
    ///   - pets: the won pets to name at the end, by a screen that shows them.
    public init(_ outcome: WorkoutOutcomePayload, order: [Skill], extraXP: Double = 0, pets: [Skill] = []) {
        var seen: Set<Skill> = []
        let awards = (order + Skill.allCases).filter { seen.insert($0).inserted }
            .compactMap { skill in outcome.skillAwards.first { $0.skill == skill } }
        let notices = (try? LevelUpNotificationContent.notices(for: outcome)) ?? []
        let ofRows = awards.map { award in notices.first { $0.subject.skill == award.skill } }
        let others = notices.filter { !ofRows.contains($0) }
        let levelUps = ofRows.compactMap(\.self) + others

        let wanted = Self.rowTime * Double(awards.count) + Self.bannerTime * Double(levelUps.count)
        let scale = min(1, Self.longest / max(wanted, 1))
        let rowTime = max(0.3, Self.rowTime * scale), bannerTime = max(0.5, Self.bannerTime * scale)

        var steps: [TimedStep] = [], clock = Self.opening
        func add(_ step: Step, for time: TimeInterval) {
            steps.append(TimedStep(start: clock, end: clock + time, step: step))
            clock += time
        }
        for (row, notice) in ofRows.enumerated() {
            let turn = notice.map { Self.share(of: awards[row], reaching: $0.finalLevel) } ?? 1
            add(.fill(row: row, from: 0, to: turn), for: rowTime * turn)
            if let notice { add(.banner(notice), for: bannerTime) }
            if turn < 1 { add(.fill(row: row, from: turn, to: 1), for: rowTime * (1 - turn)) }
        }
        for notice in others { add(.banner(notice), for: bannerTime) }
        for pet in pets { add(.pet(pet), for: Self.petTime) }

        self.awards = awards
        self.levelUps = levelUps
        self.steps = steps
        self.bannerTime = bannerTime
        duration = steps.isEmpty ? 0 : clock
        totalXP = outcome.totalXP
        self.extraXP = extraXP
    }

    public func frame(at elapsed: TimeInterval) -> Frame {
        guard elapsed < duration else {
            return Frame(total: totalXP + extraXP, rows: awards.map { Self.row($0, at: 1) }, pouring: nil,
                         banner: nil, bannerElapsed: 0, pet: nil, petElapsed: 0, isFinished: true)
        }
        var shares = [Double](repeating: 0, count: awards.count)
        var pouring: Skill?, banner: LevelUpNotificationPreview?, bannerElapsed: TimeInterval = 0
        var pet: Skill?, petElapsed: TimeInterval = 0
        for timed in steps where timed.start <= elapsed {
            let isNow = elapsed < timed.end
            switch timed.step {
            case .fill(let row, let from, let to):
                shares[row] = isNow ? from + (to - from) * (elapsed - timed.start) / (timed.end - timed.start) : to
                if isNow { pouring = awards[row].skill }
            case .banner(let notice):
                if isNow { (banner, bannerElapsed) = (notice, elapsed - timed.start) }
            case .pet(let skill):
                if isNow { (pet, petElapsed) = (skill, elapsed - timed.start) }
            }
        }
        let rows = zip(awards, shares).map(Self.row)
        return Frame(total: max(0, totalXP - rows.reduce(0) { $0 + $1.xp }), rows: rows, pouring: pouring,
                     banner: banner, bannerElapsed: bannerElapsed, pet: pet, petElapsed: petElapsed, isFinished: false)
    }

    /// How much more than last time, in the whole numbers the player reads, or
    /// how much less, below zero. Nil only where there was no last time.
    public static func gainOnLastTime(total: Double, last: Double?) -> Int? {
        guard let last else { return nil }
        let more = total.rounded(.toNearestOrEven) - last.rounded(.toNearestOrEven)
        return abs(more) < 1e15 ? Int(more) : nil
    }

    /// Where the total did not rise, the bar stands still and only the figure counts up.
    private static func row(_ award: WorkoutOutcomeSkillAward, at share: Double) -> Row {
        // Whole XP decides a level, and a hair under one must not hold back the level the banner names.
        let onItsWay = award.totalXPBefore + (award.totalXPAfter - award.totalXPBefore) * share + 1e-6
        let total = award.totalXPAfter > award.totalXPBefore ? min(onItsWay, award.totalXPAfter) : award.totalXPAfter
        let level = LevelCurve.level(forXP: Int(total))
        return Row(skill: award.skill, xp: award.xpAwarded * share, level: level,
                   progress: LevelCurve.progressThroughLevel(fromXP: Int(total)), hasRisen: level > award.levelBefore,
                   levelBefore: award.levelBefore)
    }

    /// How far along its way a row reaches a level, or its end if it never does.
    private static func share(of award: WorkoutOutcomeSkillAward, reaching level: Int) -> Double {
        let way = award.totalXPAfter - award.totalXPBefore
        guard way > 0 else { return 1 }
        return min(max((Double(LevelCurve.xp(forLevel: level)) - award.totalXPBefore) / way, 0), 1)
    }
}
