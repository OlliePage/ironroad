import Foundation
import IronroadCore

/// What the player has said so far of an exercise of their own, before it is
/// made or while one is being corrected.
struct OwnExerciseForm: Equatable {
    /// Made with the page, so that pressing ADD again after an answer that was
    /// lost is the same exercise.
    let id: String
    /// As it was kept, on the page that corrects one.
    let kept: OwnExercise?
    var name: String {
        didSet {
            name = String(name.prefix(OwnExercise.nameLength.upperBound))
            if name != oldValue { problem = nil }
        }
    }
    /// In the order tapped. The first is the main one.
    private(set) var muscles: [Skill]
    private(set) var counted: OwnExercise.Counted
    /// Why it is not kept yet, until something on the page is changed. What was
    /// typed stays through all of them.
    var problem: OwnExerciseProblem?

    /// What was searched for is its name, and the muscle the list was lit for its main one.
    init(search: String = "", skill: Skill? = nil, id: String = OwnExerciseID.new()) {
        self.id = id
        kept = nil
        let words = search.split(whereSeparator: \.isWhitespace).map { $0.prefix(1).uppercased() + $0.dropFirst() }
        name = String(words.joined(separator: " ").prefix(OwnExercise.nameLength.upperBound))
        muscles = [skill].compactMap { $0 }
        counted = .weightAndRepetitions
    }

    init(correcting exercise: OwnExercise) {
        id = exercise.id
        kept = exercise
        name = exercise.name
        muscles = [exercise.main] + exercise.others
        counted = exercise.counted
    }

    /// The main one and as many others as an exercise may have.
    var isFull: Bool { muscles.count > OwnExercise.maximumOthers }

    /// In at the end, or out, when the next in order takes its place.
    mutating func tap(_ skill: Skill) {
        problem = nil
        if muscles.contains(skill) { muscles.removeAll { $0 == skill } } else if !isFull { muscles.append(skill) }
    }

    /// Fixed once it is made, for the sets already done were typed in it.
    mutating func count(_ counted: OwnExercise.Counted) {
        guard kept == nil else { return }
        self.counted = counted
        problem = nil
    }

    /// Nil until it has a name and a main muscle.
    var exercise: OwnExercise? {
        guard let main = muscles.first else { return nil }
        return try? OwnExercise(id: id, name: name, main: main, others: Array(muscles.dropFirst()), counted: counted).validated()
    }
}
