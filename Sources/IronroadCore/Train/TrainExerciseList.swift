import Foundation

// `GET /train/exercises`: every exercise the player may put in a workout, and
// the rules for what is offered first and what a search finds. The phone keeps
// a copy, so the same rules serve it with no signal.

public struct TrainExerciseListPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let exercises: [TrainExerciseListing]

    public init(schemaVersion: Int, exercises: [TrainExerciseListing]) {
        self.schemaVersion = schemaVersion
        self.exercises = exercises
    }
}

public struct TrainExerciseListing: Codable, Sendable, Equatable, Identifiable {
    /// The newest workout that had the exercise. A hold or a run done only in
    /// the counted history has its day and no figures.
    public struct Last: Codable, Sendable, Equatable {
        public let at: Date
        /// Every set of it, in order, so that one can join a workout with no signal.
        public let sets: [LoggedSet]

        public init(at: Date, sets: [LoggedSet] = []) {
            self.at = at
            self.sets = sets
        }
    }

    public let id: String
    public let title: String
    /// The movement's own name, its key and its two-letter mark ("DB"), when they are known.
    public let shortName: String?
    public let movement: String?
    public let mark: String?
    public let entryKind: LiftEntryKind
    /// By name, because an older app must not lose the list over a skill it does not know.
    private let main: [String]
    private let other: [String]
    /// Nil for one never done.
    public let last: Last?
    /// When the player made it. Nil for every exercise that is not their own.
    public let madeAt: Date?

    public var mainSkills: [Skill] { main.compactMap(Skill.init) }
    public var otherSkills: [Skill] { other.compactMap(Skill.init) }

    /// The best of last time's sets. A warm-up is never that.
    public var lastBest: LoggedSet? {
        func figures(_ set: LoggedSet) -> (Double, Double) {
            let weight = set.weightKilograms ?? 0, repetitions = Double(set.repetitions ?? 0)
            return switch entryKind {
            case .weighted, .weightedBodyweight: (weight, repetitions)
            // Less help is better.
            case .assisted: (-weight, repetitions)
            case .bodyweight: (repetitions, 0)
            case .timed: (set.durationSeconds ?? 0, 0)
            case .distance: (set.distanceMetres ?? 0, set.durationSeconds ?? 0)
            }
        }
        return last?.sets.filter { !$0.isWarmUp }.max { figures($0) < figures($1) }
    }

    public init(id: String, title: String, shortName: String? = nil, movement: String? = nil, mark: String? = nil,
                entryKind: LiftEntryKind, mainSkills: [Skill], otherSkills: [Skill] = [], last: Last? = nil, madeAt: Date? = nil) {
        self.id = id
        self.title = title
        self.shortName = shortName
        self.movement = movement
        self.mark = mark
        self.entryKind = entryKind
        main = mainSkills.map(\.rawValue)
        other = otherSkills.map(\.rawValue)
        self.last = last
        self.madeAt = madeAt
    }

    /// When it was last done, or made: one just made is wanted at the top.
    fileprivate var newestAt: Date? { last?.at ?? madeAt }
}

public enum TrainExerciseOrder {
    /// What may take the place of `current`: it works at least one of the same
    /// main muscles. The same movement with other kit comes first, then those
    /// that work most of its muscles, the lesser ones counted, and of those the
    /// ones done or made before, newest first.
    public static func same(as current: TrainExerciseListing, in all: [TrainExerciseListing]) -> [TrainExerciseListing] {
        let skills = Set(current.mainSkills), every = skills.union(current.otherSkills)
        func isTimedOrRun(_ listing: TrainExerciseListing) -> Bool { listing.entryKind == .timed || listing.entryKind == .distance }
        return all.compactMap { listing -> (TrainExerciseListing, shared: Int)? in
            let isShared = !skills.isDisjoint(with: listing.mainSkills), shared = every.intersection(listing.mainSkills + listing.otherSkills).count
            // One counted by the clock cannot take over planned repetitions, nor the other way round.
            let isAlike = isTimedOrRun(current) || isTimedOrRun(listing) ? current.entryKind == listing.entryKind : true
            return isShared && isAlike && listing.id != current.id ? (listing, shared) : nil
        }.sorted { first, second in
            let isSame = (first.0.movement != nil && first.0.movement == current.movement, second.0.movement != nil && second.0.movement == current.movement)
            if isSame.0 != isSame.1 { return isSame.0 }
            if first.shared != second.shared { return first.shared > second.shared }
            return first.0.newestAt == second.0.newestAt ? isEarlierByName(first.0, second.0) : isNewer(first.0, second.0)
        }.map(\.0)
    }

    /// Every word of `search` is somewhere in the title, or begins a word for its
    /// equipment or a main muscle: "barbell" finds Front Squat. Those done or made
    /// before come first, newest first. Of the rest, those whose title has every
    /// word come first, then by name.
    public static func matching(_ search: String, skill: Skill? = nil, equipment: ExerciseEquipment? = nil,
                                in all: [TrainExerciseListing]) -> [TrainExerciseListing] {
        let words = plain(search).split(whereSeparator: \.isWhitespace)
        let found = all.compactMap { listing -> (listing: TrainExerciseListing, isNamed: Bool)? in
            if let skill, !listing.mainSkills.contains(skill) { return nil }
            if let equipment, listing.equipment != equipment { return nil }
            let title = plain(listing.title)
            let others = words.filter { !title.contains($0) }
            if others.isEmpty { return (listing, true) }
            let known = listing.alsoFoundBy
            guard others.allSatisfy({ word in known.contains { $0.hasPrefix(word) } }) else { return nil }
            return (listing, false)
        }
        return found.sorted { first, second in
            if first.listing.newestAt != second.listing.newestAt { return isNewer(first.listing, second.listing) }
            return first.isNamed == second.isNamed ? isEarlierByName(first.listing, second.listing) : first.isNamed
        }.map { $0.listing }
    }

    private static func isNewer(_ first: TrainExerciseListing, _ second: TrainExerciseListing) -> Bool {
        (first.newestAt ?? .distantPast) > (second.newestAt ?? .distantPast)
    }

    private static func isEarlierByName(_ first: TrainExerciseListing, _ second: TrainExerciseListing) -> Bool {
        let names = (plain(first.title), plain(second.title))
        return names.0 == names.1 ? first.id < second.id : names.0 < names.1
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_GB"))
    }
}
