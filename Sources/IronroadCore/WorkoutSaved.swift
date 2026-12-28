import Foundation

/// A skill that was fading until a workout trained it.
public struct SavedSkill: Codable, Equatable, Sendable, Identifiable {
    public let skill: Skill
    /// What it had faded to when the workout began.
    public let levelBefore: Int
    public let levelAfter: Int
    /// The best it had been before that workout.
    public let bestLevel: Int

    public var id: Skill { skill }
    public var isBackToBest: Bool { levelBefore < bestLevel && levelAfter >= bestLevel }

    public init(skill: Skill, levelBefore: Int, levelAfter: Int, bestLevel: Int) {
        self.skill = skill
        self.levelBefore = levelBefore
        self.levelAfter = levelAfter
        self.bestLevel = bestLevel
    }
}

public struct StillFadingSkill: Codable, Equatable, Sendable, Identifiable {
    public let skill: Skill
    public let levelsLost: Int
    public var id: Skill { skill }

    public init(skill: Skill, levelsLost: Int) {
        self.skill = skill
        self.levelsLost = levelsLost
    }
}

/// What one workout did about fading, as things stood when it ended.
public struct WorkoutSavedPayload: Codable, Equatable, Sendable {
    public let saved: [SavedSkill]
    public let stillFading: [StillFadingSkill]
    /// The player's own workout that would hold most of what is left, and what
    /// it would hold. Nil for an old workout, and when none is known.
    public let next: HoldingWorkout?

    public init(saved: [SavedSkill], stillFading: [StillFadingSkill], next: HoldingWorkout? = nil) {
        self.saved = saved
        self.stillFading = stillFading
        self.next = next
    }

    public func suggesting(_ next: HoldingWorkout?) -> Self { Self(saved: saved, stillFading: stillFading, next: next) }
}

/// The words of the notices about fading.
public enum FadingNoticeCopy {
    public struct Words: Equatable, Sendable {
        public let title: String
        public let body: String

        public init(title: String, body: String) {
            self.title = title
            self.body = body
        }
    }

    public struct Drop: Equatable, Sendable {
        public let skill: Skill
        public let level: Int
        public let date: Date

        public init(skill: Skill, level: Int, date: Date) {
            self.skill = skill
            self.level = level
            self.date = date
        }
    }

    /// The weekly warning: the soonest drop and its day, what else drops, and
    /// the player's own workouts that hold them. Nil when nothing drops.
    public static func warning(drops: [Drop], workouts: [HoldingWorkout], now: Date, calendar: Calendar = london) -> Words? {
        let drops = drops.enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }.map(\.element)
        guard let first = drops.first else { return nil }
        let day = FadingDay.name(of: first.date, now: now, calendar: calendar)
        let title = "\(first.skill.displayName) drops to \(first.level) \(["today", "tomorrow"].contains(day) ? day : "on " + day)"

        var sentences: [String] = []
        let others = drops.dropFirst().map(\.skill)
        if !others.isEmpty { sentences.append("\(list(others)) \(others.count == 1 ? "drops" : "drop") too.") }
        var left = drops.map(\.skill)
        for _ in 0..<2 where !left.isEmpty {
            // The one that holds most. The first to drop settles a tie.
            guard let best = workouts.enumerated().map({ (offset: $0, workout: $1, held: left.filter($1.skills.contains)) })
                .filter({ !$0.held.isEmpty })
                .max(by: { (one, two) in
                    (one.held.count, one.held[0] == left[0] ? 1 : 0, -one.offset) < (two.held.count, two.held[0] == left[0] ? 1 : 0, -two.offset)
                }) else { break }
            let what = best.held.count < drops.count ? list(best.held) : drops.count == 1 ? "it" : drops.count == 2 ? "both" : "them all"
            sentences.append("\(best.workout.title) holds \(what).")
            left.removeAll(where: best.held.contains)
        }
        if left.count == drops.count {
            sentences.append(drops.count == 1 ? DecayDigestContentV1.practiceHint(for: first.skill) : "Practise them to hold them.")
        }
        return Words(title: title, body: sentences.joined(separator: " "))
    }

    /// What a workout saved. A new best, or loot, keeps its own title and
    /// words, and the saving is added after them. Nil when it saved nothing.
    public static func saved(_ payload: WorkoutSavedPayload, workoutTitle: String, keeping words: Words? = nil) -> Words? {
        guard !payload.saved.isEmpty else { return nil }
        let left = payload.stillFading.count
        let body = "\(workoutTitle) saved \(list(payload.saved.map(\.skill))). "
            + (left == 0 ? "Nothing is in atrophy now." : left == 1 ? "1 skill is still in atrophy." : "\(left) skills are still in atrophy.")
        if let words { return Words(title: words.title, body: words.body + " " + body) }
        let back = payload.saved.filter(\.isBackToBest)
        let title = switch back.count {
        case 0: payload.saved.count == 1 ? "\(payload.saved[0].skill.displayName) is holding" : "\(payload.saved.count) skills saved"
        case 1: "\(back[0].skill.displayName) is back to \(back[0].levelAfter)"
        case 2: "\(list(back.map(\.skill))) are back to their best"
        default: "\(back.count) skills are back to their best"
        }
        return Words(title: title, body: body)
    }

    /// "Back", "Back and Core", "Back, Core and Quads", "Back, Core and 4 more".
    static func list(_ skills: [Skill]) -> String {
        let names = skills.map(\.displayName)
        switch names.count {
        case 0...1: return names.first ?? ""
        case 2...3: return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        default: return "\(names[0]), \(names[1]) and \(names.count - 2) more"
        }
    }

    /// The one zone every notice names its day in, as the weekly receipt does.
    public static let london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        guard let zone = TimeZone(identifier: "Europe/London") else { preconditionFailure("Europe/London is missing.") }
        calendar.timeZone = zone
        return calendar
    }()
}
