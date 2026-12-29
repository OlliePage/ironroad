import Foundation

/// A ready-made routine for a player who has none. It holds exercises by their
/// IDs alone; the names come from `CanonicalLiftMovements`.
public struct StarterRoutine: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let exercises: [(templateID: String, sets: Int, restSeconds: Int)]

    /// None of them ever changes, so its ID says which it is.
    public static func == (one: Self, other: Self) -> Bool { one.id == other.id }

    /// Ten repetitions a set, and no weight: that is the player's to say.
    public func document(at date: Date) -> RoutineDocument {
        RoutineDocument(id: id, title: title, createdAt: date, exercises: exercises.map { exercise in
            RoutineDocument.Exercise(
                templateID: exercise.templateID,
                title: CanonicalLiftMovements.entry(for: exercise.templateID)?.capturedTitle ?? "Exercise",
                restSeconds: exercise.restSeconds,
                sets: (0..<exercise.sets).map { _ in
                    .init(set: LoggedSet(kind: "normal", repetitions: RoutineEdits.newRepetitions))
                })
        })
    }
}

public enum StarterRoutines {
    /// In the order they are shown.
    public static let all = [
        StarterRoutine(id: "starter-push", title: "Push",
                       exercises: [("79D0BB3A", 4, 150), ("07B38369", 3, 120), ("7B8D84E8", 3, 120), ("94B7239B", 3, 90)]),
        StarterRoutine(id: "starter-pull", title: "Pull",
                       exercises: [("6A6C31A5", 3, 120), ("55E6546F", 4, 120), ("BE640BA0", 3, 60), ("37FCC2BB", 3, 90)]),
        StarterRoutine(id: "starter-legs", title: "Legs",
                       exercises: [("D04AC939", 4, 180), ("2B4B7310", 3, 150), ("C7973E0E", 3, 150), ("062AB91A", 3, 60)]),
    ]

    public static func routine(id: String) -> StarterRoutine? { all.first { $0.id == id } }
    public static func isStarter(_ id: String) -> Bool { routine(id: id) != nil }
}
