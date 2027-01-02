import Foundation

/// Home's Atrophy box: the skills in atrophy that nothing planned will save, the
/// planned workouts that save some, and the ones to save the rest with.
public struct AtrophyBoard: Equatable, Sendable {
    /// A planned workout, with the skills in atrophy that no earlier one saves.
    public struct Card: Equatable, Sendable, Identifiable {
        public let plan: HoldingPlan
        public let skills: [Skill]
        public var id: String { plan.id }
        public var worth: AtrophyWorth { .init(levelUps: plan.workout.levelUps ?? [], held: skills) }
    }

    public struct Suggestion: Equatable, Sendable, Identifiable {
        public let workout: HoldingWorkout
        public let skills: [Skill]
        public var id: String { workout.id }
        public var worth: AtrophyWorth { .init(levelUps: workout.levelUps ?? [], held: skills) }
    }

    /// A skill whose level goes before anything planned would save it.
    public struct Falling: Equatable, Sendable {
        public let skill: Skill
        /// The start of the day it goes. One that is overdue goes today.
        public let day: Date
    }

    /// The soonest to drop first.
    public let uncovered: [Skill]
    /// The soonest first, whether or not they are planned for too late.
    public let dropping: [Falling]
    public let planned: [Card]
    public let suggestions: [Suggestion]
    /// "2 drop today", "Chest drops Friday", or that everything is planned for.
    public let line: String?
    /// Everything in atrophy that can drop is planned for in time.
    public let isAllInTime: Bool

    public init(fading: [Skill: SkillFading], answer: HoldingWorkoutsPayload, now: Date, calendar: Calendar = .current, limit: Int = 4) {
        let inOrder = Self.soonestFirst(fading)
        var left = inOrder
        planned = (answer.planned ?? []).sorted { $0.plannedAt < $1.plannedAt }.compactMap { plan in
            let mine = left.filter(plan.workout.skills.contains)
            left.removeAll(where: mine.contains)
            return mine.isEmpty ? nil : Card(plan: plan, skills: mine)
        }
        uncovered = left
        let open = fading.filter { left.contains($0.key) }
        let taken = Set((answer.planned ?? []).map(\.workout.id))
        suggestions = HoldingWorkout.ranked(answer.workouts.filter { !taken.contains($0.id) }, fading: open).prefix(limit)
            .map { Suggestion(workout: $0, skills: $0.holds(open)) }

        // A skill whose level goes before its workout's day still drops, planned for or not.
        let plans = planned
        dropping = inOrder.compactMap { skill in
            guard let day = fading[skill]?.dropsAt.map({ calendar.startOfDay(for: max($0, now)) }) else { return nil }
            let inTime = plans.contains { $0.skills.contains(skill) && calendar.startOfDay(for: $0.plan.plannedAt) <= day }
            return inTime ? nil : Falling(skill: skill, day: day)
        }
        isAllInTime = dropping.isEmpty
        if let first = dropping.first {
            let count = dropping.filter { $0.day == first.day }.count
            line = "\(count == 1 ? "\(first.skill.displayName) drops" : "\(count) drop") \(FadingDay.name(of: first.day, now: now, calendar: calendar))"
        } else {
            line = !plans.isEmpty && left.isEmpty ? "All planned" : nil
        }
    }

    public static func soonestFirst(_ fading: [Skill: SkillFading]) -> [Skill] {
        Skill.allCases.enumerated().filter { fading[$1] != nil }.sorted {
            (fading[$0.element]?.dropsAt ?? .distantFuture, $0.offset) < (fading[$1.element]?.dropsAt ?? .distantFuture, $1.offset)
        }.map(\.element)
    }
}

/// What a workout does, counted. A skill it levels up is not counted as saved too.
public struct AtrophyWorth: Equatable, Sendable {
    public let levelUps: Int
    public let saves: Int

    public init(levelUps: [XPForecastLevelUpPayload], held: [Skill]) {
        self.levelUps = levelUps.count
        saves = held.filter { skill in !levelUps.contains { $0.skill == skill.rawValue } }.count
    }

    /// "3 level ups"
    public var levelWords: String? { levelUps == 0 ? nil : levelUps == 1 ? "1 level up" : "\(levelUps) level ups" }
    /// "saves 7", or "Saves 7" where it stands alone.
    public var savedWords: String? { saves == 0 ? nil : levelUps == 0 ? "Saves \(saves)" : "saves \(saves)" }
}

/// One workout on one day: what drops before it, what it levels up, what it
/// saves, and what it leaves in atrophy. No skill is in two of the last three.
public struct AtrophyVisit: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public let skill: Skill
        /// As it stands when that day begins.
        public let level: Int
        /// When it next drops, from that day on.
        public let dropsAt: Date?
        public var id: Skill { skill }
    }

    public struct Drop: Equatable, Sendable, Identifiable {
        public let skill: Skill
        public let from: Int
        public let to: Int
        public var id: Skill { skill }
    }

    public struct LevelUp: Equatable, Sendable, Identifiable {
        public let skill: Skill
        public let level: Int
        public let gained: Int
        public var id: Skill { skill }
    }

    public let dropsFirst: [Drop]
    public let levelUps: [LevelUp]
    public let saved: [Row]
    public let still: [Row]

    /// `paid` is every skill the workout pays.
    public init(paid: [Skill], levelUps rows: [XPForecastLevelUpPayload], levels: [Skill: Int], fading: [Skill: SkillFading],
                on day: Date, now: Date, calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: day), isLater = start > calendar.startOfDay(for: now)
        levelUps = rows.compactMap { row in
            Skill(rawValue: row.skill).map { LevelUp(skill: $0, level: row.to, gained: row.to - row.from) }
        }
        let up = Set(levelUps.map(\.skill))
        var drops: [Drop] = [], held: [Row] = [], left: [Row] = []
        for skill in AtrophyBoard.soonestFirst(fading) {
            guard let level = levels[skill], let all = fading[skill]?.drops else { continue }
            let gone = isLater ? all.filter { $0 < start }.count : 0
            if gone > 0 { drops.append(Drop(skill: skill, from: level, to: level - gone)) }
            guard !up.contains(skill) else { continue }
            let row = Row(skill: skill, level: level - gone, dropsAt: all.dropFirst(gone).first)
            if paid.contains(skill) { held.append(row) } else { left.append(row) }
        }
        dropsFirst = drops
        saved = held
        still = left
    }
}
