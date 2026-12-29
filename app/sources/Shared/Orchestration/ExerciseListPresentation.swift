import Foundation
import IronroadCore

/// What the list of exercises says and offers: for a swap, for adding, and for one to do by itself.
struct ExerciseListPresentation: Equatable {
    enum Choice: Equatable {
        /// Something in place of this block.
        case swap(UUID)
        case add
        /// One, which is then the whole workout.
        case only
    }

    enum State: Equatable {
        case open
        /// It comes later in this workout, with nothing logged.
        case laterToday
        /// It has sets still to do here, so it is not added again.
        case alreadyHere
    }

    let choice: Choice
    /// Nil where there is none yet, before `only`.
    let workout: LiveWorkout?
    let exercises: [TrainExerciseListing]
    /// It is for a routine's page, where an exercise is in it or not and there is no later today.
    var isRoutine = false

    var leaving: LiveWorkout.Block? { if case .swap(let id) = choice { workout?.block(id) } else { nil } }

    /// The one that leaves, as the list knows it, or as the workout does where the list has none.
    var leavingListing: TrainExerciseListing? {
        guard let leaving else { return nil }
        if let known = exercises.first(where: { $0.id == leaving.templateID }) { return known }
        let figures = workout?.figures.exercises.first { $0.templateID == leaving.templateID }
        let shares = figures?.shares ?? [], most = shares.map(\.share).max()
        return TrainExerciseListing(id: leaving.templateID, title: leaving.title, entryKind: figures?.entryKind ?? .weighted,
                                    mainSkills: shares.filter { $0.share == most }.compactMap { Skill(rawValue: $0.skill) },
                                    otherSkills: shares.filter { $0.share != most }.compactMap { Skill(rawValue: $0.skill) })
    }

    /// The muscles beside "Works the same muscles", the main ones first.
    var skills: [Skill] { leavingListing.map { Array(($0.mainSkills + $0.otherSkills).prefix(3)) } ?? [] }

    /// Under its name: the set it is at, or its sets once they are all done.
    var leavingLine: String {
        guard let leaving, let listing = leavingListing, let workout else { return "" }
        return LiveWorkoutPresentation.place(in: leaving, kind: listing.entryKind)
            ?? LiveWorkoutPresentation(workout: workout, reading: nil, road: nil).facts(leaving)
    }

    /// The four nearest that work the same muscles. Every other is behind "All
    /// exercises". One already done today is offered last time's way like any other.
    var alike: [TrainExerciseListing] {
        leavingListing.map { Array(TrainExerciseOrder.same(as: $0, in: exercises).prefix(Self.mostAlike)) } ?? []
    }
    static let mostAlike = 4

    func matching(_ search: String, skill: Skill?, equipment: ExerciseEquipment? = nil) -> [TrainExerciseListing] {
        TrainExerciseOrder.matching(search, skill: skill, equipment: equipment, in: exercises).filter { $0.id != leaving?.templateID }
    }

    /// The equipment there is something for, which has a button each.
    var equipment: [ExerciseEquipment] {
        let here = Set(exercises.compactMap(\.equipment))
        return ExerciseEquipment.allCases.filter(here.contains)
    }

    /// Nothing logged in it, so it can be taken out whole.
    var canRemove: Bool { leaving?.loggedCount == 0 }

    func state(_ listing: TrainExerciseListing) -> State {
        guard let workout else { return .open }
        let here = workout.blocks.filter { $0.templateID == listing.id }
        if isRoutine { return here.isEmpty ? .open : .alreadyHere }
        switch choice {
        case .swap: return here.contains { $0.loggedCount == 0 } ? .laterToday : .open
        case .only: return .open
        case .add: return here.contains { $0.loggedCount < $0.rows.count } ? .alreadyHere : .open
        }
    }

    func line(_ listing: TrainExerciseListing, calendar: Calendar = .current) -> String {
        if state(listing) == .laterToday { return WorkoutLogCopy.laterToday }
        if isRoutine, state(listing) == .alreadyHere { return WorkoutLogCopy.inThisRoutine }
        guard let last = listing.last else { return WorkoutLogCopy.newToYou }
        return listing.lastBest.flatMap { WorkoutLogCopy.best($0, kind: listing.entryKind) }.map(WorkoutLogCopy.lastTimeWas)
            ?? WorkoutLogCopy.lastDone(last.at, now: workout?.startedAt ?? .now, calendar: calendar)
    }

    /// The order chosen: a tap puts one at the end, and another takes it out.
    static func toggled(_ id: String, in chosen: [String]) -> [String] {
        chosen.contains(id) ? chosen.filter { $0 != id } : chosen + [id]
    }
}
