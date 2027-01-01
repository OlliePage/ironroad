import Foundation

public enum RivalDifficulty: String, Codable, Sendable {
    case easy, normal, hardcore
}

public struct RivalDay: Codable, Equatable, Sendable {
    public let day, xp, minutes, sleepHours, energy: Int
    public let kind: String
    public var workout: RivalSession?
}

/// Fictional training only. The planner has no input for the player's workouts or the score.
/// Keep the generator stable across devices, Swift releases and delayed reads.
struct RivalTraining: Codable, Sendable {
    private var seed: UInt64
    private var energy = 100
    private var form = 0.0
    private var ambition = 0.0
    private var restUntil = 0
    private var easingBack = false
    private var previousSession = false
    private var schedule = [RivalDay]()
    private var movement = 0
    private var cadenceChange = 0
    private(set) var daysPerWeek: Int
    private(set) var weeklyXP: Int
    private(set) var elapsedDays = 0
    var difficulty: RivalDifficulty

    init(seed: UInt64, daysPerWeek: Int, weeklyXP: Int, difficulty: RivalDifficulty) {
        self.seed = seed
        self.difficulty = difficulty
        self.daysPerWeek = min(7, max(1, daysPerWeek))
        self.weeklyXP = weeklyXP > 0 ? min(weeklyXP, 100_000_000) : 1000 * self.daysPerWeek
    }

    private mutating func draw() -> Double {
        seed &+= 0x9E3779B97F4A7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
    }

    /// Move only a quarter of the way to a sustained change, at most 5% per season.
    mutating func renew(daysPerWeek days: Int, weeklyXP average: Int) {
        guard average > 0 else { return }
        let limit = max(1, weeklyXP / 20)
        weeklyXP += min(limit, max(-limit, (min(100_000_000, average) - weeklyXP) / 4))
        daysPerWeek += min(1, max(-1, min(7, max(1, days)) - daysPerWeek))
    }

    mutating func next() -> (day: RivalDay, movement: Int) {
        if elapsedDays % 7 == 0 { planWeek() }
        let day = schedule[elapsedDays % 7]
        elapsedDays += 1
        return (day, movement)
    }

    private mutating func planWeek() {
        let week = elapsedDays / 7
        if week % 12 == 0 {
            // A good or poor stretch lasts longer than one workout.
            ambition = (draw() + draw() + draw() - 1.5) * (daysPerWeek == 1 ? 0.12 : daysPerWeek == 2 ? 0.19 : 0.235)
        }
        form = min(0.16, max(-0.16, 0.6 * form + (draw() - 0.5) * 0.18))
        movement = Int(draw() * 4)
        let away = draw()
        let breakWeek = week > 0 && week >= restUntil && away < 0.042
        let returning = easingBack
        easingBack = breakWeek
        var count = daysPerWeek
        if breakWeek {
            restUntil = week + 6
            count = 0
        } else if returning {
            count = (count + 1) / 2
        } else {
            // After a packed week he often takes it easy, and vice versa.
            let roll = draw() - Double(cadenceChange) * 0.24
            let adjustment = daysPerWeek == 1
                ? (roll < 0.115 ? -1 : roll > 0.89 ? 1 : 0)
                : (roll < 0.18 ? -1 : roll > 0.96 ? 2 : roll > 0.79 ? 1 : 0)
            count = max(0, min(7, count + adjustment))
        }
        cadenceChange = breakWeek || returning ? 0 : count - daysPerWeek
        schedule.removeAll(keepingCapacity: true)
        for index in 0..<7 {
            let train = draw() < Double(count) / Double(7 - index)
            if train { count -= 1 }
            let sleep = draw() < 0.16 ? 4 + Int(draw() * 2) : 6 + Int(draw() * 4)
            // Daily approximation to v3 Energy, with no measured sleep continuity.
            energy = min(100, energy + 8 + min(sleep, 8) * 3)
            let before = energy
            var kind = breakWeek ? (away < 0.011 ? "Injury" : "Holiday") : "Rest"
            var minutes = 0, xp = 0
            if train {
                let push = draw()
                let light = returning || push < 0.10 + (sleep < 6 ? 0.20 : 0) + (previousSession ? 0.06 : 0)
                let hard = !light && push > 0.73
                kind = light ? "Light" : hard ? "Hard" : "Regular"
                let base = Double(weeklyXP) / Double(daysPerWeek)
                let intensity = (light ? 0.65 : hard ? 1.18 : 1) * (1 + form + ambition + (draw() - 0.5) * 0.16)
                let effort = intensity * trainingLoad
                minutes = max(1, Int((65 * effort).rounded()))
                let recovery = before == 100 ? 1.10 : before < 10 ? 0.25 : before < 30 ? 0.75 : 1.0
                xp = Int((base * effort * recovery / 1.10).rounded())
                energy = max(-25, energy - min(35, 8 + (minutes + 2) / 5))
            }
            previousSession = train
            schedule.append(RivalDay(day: elapsedDays % 84 + index + 1, xp: xp, minutes: minutes,
                                     sleepHours: sleep, energy: before, kind: kind))
        }
    }

    private var trainingLoad: Double {
        // Correct for missed days, returns and the seven-day ceiling at each cadence.
        let load = [1.092, 1.071, 1.084, 1.099, 1.104, 1.128, 1.155][daysPerWeek - 1]
        switch difficulty {
        case .easy: return load * 0.925
        case .normal: return load
        case .hardcore: return load * 1.095
        }
    }
}

public struct RivalPlan: Codable, Equatable, Sendable {
    public let date: Date
    public let title: String
    public let activity: ActivityType?
}

/// A single dated intention. Separate streams keep changing the reward
/// catalogue from also changing the next set, sleep or attendance.
struct RivalSlot {
    let plan: RivalPlan?
    let day, sleep, challenge: Int
    let performance, rewards: RivalStream
}

struct RivalStream {
    private var state: UInt64

    init(_ seed: UInt64, _ key: String) {
        state = key.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    func keyed(_ key: String) -> Self { .init(state, key) }

    mutating func draw() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
    }
}

extension RivalTraining {
    /// A stable weekly shuffle gives him the same number of opportunities
    /// even if he misses one. Neither a weekly XP target nor an opponent's
    /// training affects the sessions he chooses.
    mutating func nextPlan(at date: Date) -> RivalSlot {
        let index = elapsedDays
        elapsedDays += 1
        var week = RivalStream(seed, "week-\(index / 7)")
        var daily = RivalStream(seed, "day-\(index)")
        var remaining = daysPerWeek
        var chosen = false
        for i in 0...(index % 7) {
            chosen = week.draw() < Double(remaining) / Double(7 - i)
            if chosen { remaining -= 1 }
        }
        let challenge = difficulty == .easy ? -1 : difficulty == .normal ? 0 : 1
        let sleep = daily.draw() < 0.16 ? 4 + Int(daily.draw() * 2) : 6 + Int(daily.draw() * 4)
        let misses = daily.draw() < 0.055 - 0.035 * Double(challenge)
        var plan: RivalPlan?
        if chosen && !misses {
            let choice = Int(daily.draw() * 9)
            if choice < 6 {
                plan = RivalPlan(date: date, title: StarterRoutines.all[choice % 3].title, activity: nil)
            } else {
                let cardio: [(String, ActivityType)] = [("Run", .running), ("Ride", .cycling), ("Row", .rowing)]
                let (title, activity) = cardio[choice - 6]
                plan = RivalPlan(date: date, title: title, activity: activity)
            }
        }
        return RivalSlot(plan: plan, day: index % 84 + 1, sleep: sleep, challenge: challenge,
                         performance: RivalStream(seed, "work-\(index)"), rewards: RivalStream(seed, "reward-\(index)"))
    }
}
