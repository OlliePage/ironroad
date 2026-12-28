import Foundation

/// The name of the field, never its value.
public enum OwnExerciseError: Error, Equatable { case invalid(String) }

/// An exercise in no list, as the player who made it describes it.
public struct OwnExercise: Codable, Sendable, Equatable, Identifiable {
    /// The most any exercise in the built-in table has, so that no exercise can
    /// be made to pay every muscle.
    public static let maximumOthers = 5
    public static let nameLength = 1...60
    /// How many one player may keep, without those they have removed.
    public static let maximumKept = 200
    public static let maximumBodyBytes = 4_096

    /// What the player types for a set of it. Fixed once made, because the sets
    /// already done were typed in it.
    public enum Counted: String, Codable, CaseIterable, Sendable {
        case weightAndRepetitions, repetitions, time

        public var entryKind: LiftEntryKind {
            switch self {
            case .weightAndRepetitions: .weighted
            case .repetitions: .bodyweight
            case .time: .timed
            }
        }
    }

    public let id: String
    public var name: String
    /// Paid in full. Each of `others` is paid a third.
    public var main: Skill
    /// In the order the player chose them.
    public var others: [Skill]
    public let counted: Counted

    public init(id: String = OwnExerciseID.new(), name: String, main: Skill, others: [Skill] = [], counted: Counted) {
        self.id = id
        self.name = name
        self.main = main
        self.others = others
        self.counted = counted
    }

    /// The exercise with its name trimmed, if the server may keep it.
    public func validated() throws -> OwnExercise {
        func require(_ holds: Bool, _ field: String) throws {
            guard holds else { throw OwnExerciseError.invalid(field) }
        }
        var kept = self
        kept.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try require(OwnExerciseID.isWhole(id), "id")
        // SQLite ends a text at a NUL.
        try require(Self.nameLength.contains(kept.name.count) && !kept.name.utf8.contains(0), "name")
        try require(main.isLifting, "main")
        try require(others.count <= Self.maximumOthers && others.allSatisfy(\.isLifting) && Set(others + [main]).count == others.count + 1, "others")
        return kept
    }
}

/// The body of `PUT /train/exercises/:exerciseID`, and its answer.
public struct OwnExercisePayload: Codable, Sendable, Equatable {
    public static let keys: Set<String> = ["schemaVersion", "exercise"]

    public let schemaVersion: Int
    public let exercise: OwnExercise

    public init(schemaVersion: Int = 1, exercise: OwnExercise) {
        self.schemaVersion = schemaVersion
        self.exercise = exercise
    }
}

extension TrainExerciseListing {
    /// One the player made. Its name is theirs: nothing is read out of it, so it
    /// has no short name, no mark and no movement it shares with another.
    public init(_ own: OwnExercise, madeAt: Date, last: Last? = nil) {
        self.init(id: own.id, title: own.name, entryKind: own.counted.entryKind, mainSkills: [own.main], otherSkills: own.others,
                  last: last, madeAt: madeAt)
    }

    /// What the player said of it, to be corrected. Nil for one that is not theirs.
    public var own: OwnExercise? {
        guard madeAt != nil, let main = mainSkills.first, let counted = OwnExercise.Counted.allCases.first(where: { $0.entryKind == entryKind })
        else { return nil }
        return OwnExercise(id: id, name: title, main: main, others: otherSkills, counted: counted)
    }
}

extension RoutineDocument {
    /// With each exercise in `names`, by its ID, called that.
    public func calling(_ names: [String: String]) -> RoutineDocument {
        var document = self
        for index in document.exercises.indices {
            if let name = names[document.exercises[index].templateID] { document.exercises[index].title = name }
        }
        return document
    }
}
