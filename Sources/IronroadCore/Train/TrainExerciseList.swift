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
    /// The best set of the newest workout that had the exercise. A hold or a
    /// run done only in the counted history has its day and no figure.
    public struct Last: Codable, Sendable, Equatable {
        public let at: Date
        public let weightKilograms: Double?
        public let repetitions: Int?
        public let durationSeconds: Double?
        public let distanceMetres: Double?

        public init(at: Date, weightKilograms: Double? = nil, repetitions: Int? = nil, durationSeconds: Double? = nil, distanceMetres: Double? = nil) {
            self.at = at
            self.weightKilograms = weightKilograms
            self.repetitions = repetitions
            self.durationSeconds = durationSeconds
            self.distanceMetres = distanceMetres
        }

        /// A warm-up is never the best.
        public init(at: Date, sets: [LoggedSet], kind: LiftEntryKind) {
            func figures(_ set: LoggedSet) -> (Double, Double) {
                let weight = set.weightKilograms ?? 0, repetitions = Double(set.repetitions ?? 0)
                return switch kind {
                case .weighted, .weightedBodyweight: (weight, repetitions)
                // Less help is better.
                case .assisted: (-weight, repetitions)
                case .bodyweight: (repetitions, 0)
                case .timed: (set.durationSeconds ?? 0, 0)
                case .distance: (set.distanceMetres ?? 0, set.durationSeconds ?? 0)
                }
            }
            let best = sets.filter { !$0.isWarmUp }.max { figures($0) < figures($1) }
            self.init(at: at, weightKilograms: best?.weightKilograms, repetitions: best?.repetitions,
                      durationSeconds: best?.durationSeconds, distanceMetres: best?.distanceMetres)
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

    public var mainSkills: [Skill] { main.compactMap(Skill.init) }
    public var otherSkills: [Skill] { other.compactMap(Skill.init) }

    public init(id: String, title: String, shortName: String? = nil, movement: String? = nil, mark: String? = nil,
                entryKind: LiftEntryKind, mainSkills: [Skill], otherSkills: [Skill] = [], last: Last? = nil) {
        self.id = id
        self.title = title
        self.shortName = shortName
        self.movement = movement
        self.mark = mark
        self.entryKind = entryKind
        main = mainSkills.map(\.rawValue)
        other = otherSkills.map(\.rawValue)
        self.last = last
    }
}

public enum TrainExerciseOrder {
    /// What may take the place of `current`: it works at least one of the same
    /// main muscles. The same movement with other kit comes first, then those
    /// done before, newest first, then those that share most.
    public static func same(as current: TrainExerciseListing, in all: [TrainExerciseListing]) -> [TrainExerciseListing] {
        let skills = Set(current.mainSkills)
        func isTimedOrRun(_ listing: TrainExerciseListing) -> Bool { listing.entryKind == .timed || listing.entryKind == .distance }
        return all.compactMap { listing -> (TrainExerciseListing, shared: Int)? in
            let shared = skills.intersection(listing.mainSkills).count
            // One counted by the clock cannot take over planned repetitions, nor the other way round.
            let isAlike = isTimedOrRun(current) || isTimedOrRun(listing) ? current.entryKind == listing.entryKind : true
            return shared > 0 && isAlike && listing.id != current.id ? (listing, shared) : nil
        }.sorted { first, second in
            let isSame = (first.0.movement != nil && first.0.movement == current.movement, second.0.movement != nil && second.0.movement == current.movement)
            if isSame.0 != isSame.1 { return isSame.0 }
            if first.0.last?.at != second.0.last?.at { return isNewer(first.0, second.0) }
            return first.shared == second.shared ? isEarlierByName(first.0, second.0) : first.shared > second.shared
        }.map(\.0)
    }

    /// Every word of `search` is somewhere in the title. Those done before come
    /// first, newest first, then the rest by name.
    public static func matching(_ search: String, skill: Skill? = nil, in all: [TrainExerciseListing]) -> [TrainExerciseListing] {
        let words = plain(search).split(whereSeparator: \.isWhitespace)
        return all.filter { listing in
            let title = plain(listing.title)
            return words.allSatisfy { title.contains($0) } && (skill.map { listing.mainSkills.contains($0) } ?? true)
        }.sorted { $0.last?.at == $1.last?.at ? isEarlierByName($0, $1) : isNewer($0, $1) }
    }

    private static func isNewer(_ first: TrainExerciseListing, _ second: TrainExerciseListing) -> Bool {
        (first.last?.at ?? .distantPast) > (second.last?.at ?? .distantPast)
    }

    private static func isEarlierByName(_ first: TrainExerciseListing, _ second: TrainExerciseListing) -> Bool {
        let names = (plain(first.title), plain(second.title))
        return names.0 == names.1 ? first.id < second.id : names.0 < names.1
    }

    private static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_GB"))
    }
}
