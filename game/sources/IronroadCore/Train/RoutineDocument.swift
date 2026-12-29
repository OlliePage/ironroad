import Foundation

/// The name of the field, never its value.
public enum RoutineDocumentError: Error, Equatable { case invalid(String) }

/// A routine as Ironroad keeps it: one document, changed on the device and sent
/// whole. A routine of Hevy's and a ready-made one take this shape too, so that
/// one page shows all three, and become the player's own the first time they
/// are changed. Hevy's routine itself is never written to.
public struct RoutineDocument: Codable, Sendable, Equatable, Identifiable {
    public static let currentVersion = 1
    public static let ownPrefix = "ir-"
    public static let titleLength = 1...60
    /// Seconds.
    public static let rests = 0...600
    /// How many one player may keep.
    public static let maximumLive = 100
    public static let maximumBodyBytes = 131_072

    public struct PlannedSet: Codable, Sendable, Equatable, Identifiable {
        public let id: UUID
        public var set: LoggedSet
        /// When its weight was typed on the routine's own page. Until the
        /// exercise is next done, that weight is offered in place of last time's.
        public var weightTypedAt: Date?

        public init(id: UUID = UUID(), set: LoggedSet, weightTypedAt: Date? = nil) {
            self.id = id
            self.set = set
            self.weightTypedAt = weightTypedAt
        }
    }

    public struct Exercise: Codable, Sendable, Equatable, Identifiable {
        /// Its place in this routine. The same exercise may be in it twice.
        public let id: UUID
        public var templateID: String
        public var title: String
        public var notes: String?
        public var restSeconds: Int
        public var supersetID: Int?
        public var sets: [PlannedSet]

        public init(id: UUID = UUID(), templateID: String, title: String, notes: String? = nil, restSeconds: Int,
                    supersetID: Int? = nil, sets: [PlannedSet]) {
            self.id = id
            self.templateID = templateID
            self.title = title
            self.notes = notes
            self.restSeconds = restSeconds
            self.supersetID = supersetID
            self.sets = sets
        }
    }

    public var schemaVersion: Int
    /// "ir-" and a lowercase UUID the device makes, so that sending it again is
    /// the same routine; "starter-…"; or Hevy's own.
    public let id: String
    /// Hevy's routine that this one stands in place of.
    public let sourceRoutineID: String?
    public var title: String
    /// False while the name is made from what is in the routine.
    public var titleIsTyped: Bool
    /// Nought until the server has kept it.
    public var revision: Int
    public let createdAt: Date
    public var exercises: [Exercise]

    public init(schemaVersion: Int = RoutineDocument.currentVersion, id: String, sourceRoutineID: String? = nil, title: String,
                titleIsTyped: Bool = true, revision: Int = 0, createdAt: Date, exercises: [Exercise]) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.sourceRoutineID = sourceRoutineID
        self.title = title
        self.titleIsTyped = titleIsTyped
        self.revision = revision
        self.createdAt = createdAt
        self.exercises = exercises
    }

    public static func newID() -> String { ownPrefix + UUID().uuidString.lowercased() }

    public static func isOwn(_ id: String) -> Bool {
        guard id.hasPrefix(ownPrefix) else { return false }
        let rest = String(id.dropFirst(ownPrefix.count))
        return UUID(uuidString: rest)?.uuidString.lowercased() == rest
    }

    public var isOwn: Bool { Self.isOwn(id) }

    /// "16 sets": what a player counts, which is not the warm-ups.
    public var workingSetCount: Int { exercises.reduce(0) { $0 + $1.sets.count { !$0.set.isWarmUp } } }

    /// Whether it stands in place of one of Hevy's, and not of a ready-made one.
    public var isFromHevy: Bool { sourceRoutineID.map { !StarterRoutines.isStarter($0) } ?? false }

    /// The player's own copy. It remembers the one of Hevy's, or the ready-made
    /// one, that it stands in place of.
    public func ownVersion(id: String = RoutineDocument.newID(), at date: Date) -> RoutineDocument {
        RoutineDocument(id: id, sourceRoutineID: self.id, title: title, createdAt: date,
                        exercises: exercises)
    }

    /// The document with its name trimmed, if the server may keep it. A set may
    /// be empty, which a workout's may not: the player fills it in at the gym.
    public func validated() throws -> RoutineDocument {
        func require(_ holds: Bool, _ field: String) throws {
            guard holds else { throw RoutineDocumentError.invalid(field) }
        }
        // SQLite ends a text at a NUL.
        func isWhole(_ text: String?) -> Bool { !(text ?? "").utf8.contains(0) }
        try require(schemaVersion == Self.currentVersion, "schemaVersion")
        try require(isOwn, "id")
        if let sourceRoutineID {
            try require((1...128).contains(sourceRoutineID.count) && isWhole(sourceRoutineID) && !sourceRoutineID.hasPrefix(Self.ownPrefix),
                        "sourceRoutineID")
        }
        var kept = self
        kept.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        try require(Self.titleLength.contains(kept.title.count) && isWhole(kept.title), "title")
        try require(exercises.count <= LoggedWorkoutLimits.exercises, "exercises")
        try require(Set(exercises.map(\.id)).count == exercises.count, "exercises")
        let sets = exercises.flatMap(\.sets)
        try require(sets.count <= LoggedWorkoutLimits.sets && Set(sets.map(\.id)).count == sets.count, "sets")
        for exercise in exercises {
            try require(!exercise.templateID.isEmpty && isWhole(exercise.templateID), "templateID")
            try require(isWhole(exercise.title), "title")
            try require(isWhole(exercise.notes), "notes")
            try require(Self.rests.contains(exercise.restSeconds), "restSeconds")
            try require(exercise.sets.count <= LoggedWorkoutLimits.setsPerExercise, "sets")
            for planned in exercise.sets {
                if let field = planned.set.fieldOutOfBounds { throw RoutineDocumentError.invalid(field) }
            }
        }
        return kept
    }
}

extension LoggedSet {
    /// The first of its figures that a workout could not be sent with. A figure
    /// that is not there is allowed.
    public var fieldOutOfBounds: String? {
        // A comparison with NaN is false, so NaN is refused here too.
        if !LoggedWorkouts.kinds.contains(kind) { return "kind" }
        if let weightKilograms, !(weightKilograms >= 0 && weightKilograms <= LoggedWorkoutLimits.kilograms) { return "weightKilograms" }
        if let repetitions, !(1...LoggedWorkoutLimits.repetitions).contains(repetitions) { return "repetitions" }
        if let durationSeconds, !(durationSeconds >= LoggedWorkoutLimits.shortest && durationSeconds <= LoggedWorkoutLimits.length) {
            return "durationSeconds"
        }
        if let distanceMetres, !(distanceMetres > 0 && distanceMetres <= LoggedWorkoutLimits.metres) { return "distanceMetres" }
        return nil
    }
}
