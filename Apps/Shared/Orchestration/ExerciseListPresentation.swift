import Foundation
import IronroadCore

/// What the list of exercises says and offers, for a swap and for adding.
struct ExerciseListPresentation: Equatable {
    enum Choice: Equatable {
        /// Something in place of this block.
        case swap(UUID)
        case add
    }

    enum State: Equatable {
        case open
        /// It comes later in this workout, with nothing logged.
        case laterToday
        /// It has sets still to do here, so it is not added again.
        case alreadyHere
    }

    let choice: Choice
    let workout: LiveWorkout
    let exercises: [TrainExerciseListing]
    /// It is for a routine's page, where an exercise is in it or not and there is no later today.
    var isRoutine = false

    var leaving: LiveWorkout.Block? { if case .swap(let id) = choice { workout.block(id) } else { nil } }

    /// The one that leaves, as the list knows it, or as the workout does where the list has none.
    var leavingListing: TrainExerciseListing? {
        guard let leaving else { return nil }
        if let known = exercises.first(where: { $0.id == leaving.templateID }) { return known }
        let figures = workout.figures.exercises.first { $0.templateID == leaving.templateID }
        let shares = figures?.shares ?? [], most = shares.map(\.share).max()
        return TrainExerciseListing(id: leaving.templateID, title: leaving.title, entryKind: figures?.entryKind ?? .weighted,
                                    mainSkills: shares.filter { $0.share == most }.compactMap { Skill(rawValue: $0.skill) },
                                    otherSkills: shares.filter { $0.share != most }.compactMap { Skill(rawValue: $0.skill) })
    }

    /// The muscles beside "Works the same muscles", the main ones first.
    var skills: [Skill] { leavingListing.map { Array(($0.mainSkills + $0.otherSkills).prefix(3)) } ?? [] }

    /// What works the same muscles. One already done today is offered last time's way like any other.
    var alike: [TrainExerciseListing] { leavingListing.map { TrainExerciseOrder.same(as: $0, in: exercises) } ?? [] }

    func matching(_ search: String, skill: Skill?) -> [TrainExerciseListing] {
        TrainExerciseOrder.matching(search, skill: skill, in: exercises).filter { $0.id != leaving?.templateID }
    }

    /// Nothing logged in it, so it can be taken out whole.
    var canRemove: Bool { leaving?.loggedCount == 0 }

    func state(_ listing: TrainExerciseListing) -> State {
        let here = workout.blocks.filter { $0.templateID == listing.id }
        if isRoutine { return here.isEmpty ? .open : .alreadyHere }
        switch choice {
        case .swap: return here.contains { $0.loggedCount == 0 } ? .laterToday : .open
        case .add: return here.contains { $0.loggedCount < $0.rows.count } ? .alreadyHere : .open
        }
    }

    func line(_ listing: TrainExerciseListing, calendar: Calendar = .current) -> String {
        if state(listing) == .laterToday { return WorkoutLogCopy.laterToday }
        if isRoutine, state(listing) == .alreadyHere { return WorkoutLogCopy.inThisRoutine }
        guard let last = listing.last else { return WorkoutLogCopy.newToYou }
        return listing.lastBest.flatMap { WorkoutLogCopy.best($0, kind: listing.entryKind) }.map(WorkoutLogCopy.lastTimeWas)
            ?? WorkoutLogCopy.lastDone(last.at, now: workout.startedAt, calendar: calendar)
    }

    /// The order chosen: a tap puts one at the end, and another takes it out.
    static func toggled(_ id: String, in chosen: [String]) -> [String] {
        chosen.contains(id) ? chosen.filter { $0 != id } : chosen + [id]
    }
}

extension WorkoutLogCopy {
    static let swap = "Swap", swapExercise = "Swap exercise", cancel = "Cancel", sameMuscles = "Works the same muscles"
    static let allExercises = "All exercises", addExercises = "Add exercises", search = "Search", laterToday = "Later today: do it now"
    static let inThisRoutine = "In this routine", newToYou = "New to you", workout = "Workout", emptyWorkout = "EMPTY WORKOUT", nothingFound = "No exercise has that name"
    static func add(_ count: Int) -> String { "ADD \(count)" }
    static func lastTimeWas(_ words: String) -> String { "Last time \(words)" }

    /// "Last done 12 May", with its year where that is another.
    static func lastDone(_ date: Date, now: Date, calendar: Calendar) -> String {
        var day = Date.FormatStyle(locale: Locale(identifier: "en_GB"), calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) { day = day.year() }
        return "Last done \(date.formatted(day))"
    }

    /// "65 kg × 10", "10 kg added × 8", "20 kg of help × 8", "8 reps", "0:45",
    /// "1.2 km". Nil when the set says nothing.
    static func best(_ set: LoggedSet, kind: LiftEntryKind) -> String? {
        let count = set.repetitions
        switch kind {
        case .timed: return set.durationSeconds.map(clock)
        case .distance:
            return set.distanceMetres.map { $0 < 1_000 ? "\(number($0)) m" : "\(number($0 / 1_000)) km" } ?? set.durationSeconds.map(clock)
        case .bodyweight: return count.map(reps)
        case .weighted, .weightedBodyweight, .assisted:
            guard let kilograms = set.weightKilograms, kilograms > 0 else { return count.map(reps) }
            let what = kind == .weightedBodyweight ? " \(added)" : kind == .assisted ? " \(ofHelp)" : ""
            return "\(number(kilograms)) kg\(what)" + (count.map { " × \($0)" } ?? "")
        }
    }

    static var exerciseList: [String] {
        [swap, swapExercise, cancel, sameMuscles, allExercises, addExercises, search, laterToday, inThisRoutine, newToYou, workout, emptyWorkout, nothingFound, add(2),
         lastDone(Date(timeIntervalSince1970: 1_798_394_400), now: Date(timeIntervalSince1970: 0), calendar: .current)]
            + LiftEntryKind.allCases.compactMap { kind in
                best(.init(kind: "normal", weightKilograms: 12.5, repetitions: 8, durationSeconds: 45, distanceMetres: 1_200), kind: kind).map(lastTimeWas)
            }
    }
}
