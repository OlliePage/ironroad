import Foundation
import IronroadCore

/// Why an exercise of the player's own is not kept yet. What was typed stays on
/// the page through all of them.
enum OwnExerciseProblem: CaseIterable { case noSignal, serverBusy, tooMany, refused }

/// The words of the exercise list. By themselves, because `WorkoutLogCopy` also goes into the Lock Screen panel.
extension WorkoutLogCopy {
    static let swap = "Swap", swapExercise = "Swap exercise", cancel = "Cancel", sameMuscles = "Works the same muscles"
    /// The Watch adds one at a time.
    static let addExercise = "Add exercise"
    static let allExercises = "All exercises", exercisesHead = "Exercises", addExercises = "Add exercises", search = "Search", laterToday = "Later today: do it now"
    static let inThisRoutine = "In this routine", newToYou = "New to you", workout = "Workout", emptyWorkout = "EMPTY WORKOUT"
    static func add(_ count: Int) -> String { "ADD \(count)" }
    /// The buttons under the muscles.
    static func equipment(_ equipment: ExerciseEquipment) -> String {
        switch equipment {
        case .barbell: "Barbell"
        case .dumbbell: "Dumbbell"
        case .machine: "Machine"
        case .cable: "Cable"
        case .bodyweight: "Body weight"
        case .kettlebell: "Kettlebell"
        case .band: "Band"
        case .other: "Other"
        }
    }

    /// One of the player's own: the way to it at the end of the list, and its page.
    static let makeOwn = "Make your own", notHere = "If yours is not here", makeThisOwn = "Make this your own exercise"
    static let ownExercise = "Your own exercise", name = "Name", whatItWorks = "What does it work?", whatYouCount = "What do you count?"
    static let mainOneFirst = "Tap the main one first, then any others.", addOne = "ADD", saveOne = "SAVE", removeExercise = "Remove exercise"
    static func counted(_ counted: OwnExercise.Counted) -> String {
        switch counted {
        case .weightAndRepetitions: "kg and reps"
        case .repetitions: "Reps"
        case .time: "Time"
        }
    }
    static func ownExerciseProblem(_ problem: OwnExerciseProblem) -> String {
        switch problem {
        case .noSignal: "That needs a signal. Nothing here is lost."
        case .serverBusy: "\(serverBusy). Nothing here is lost."
        case .tooMany: "You have \(OwnExercise.maximumKept) of your own. Remove one to make another."
        case .refused: "Ironroad could not keep that. Nothing here is lost."
        }
    }

    static func lastTimeWas(_ words: String) -> String { "Last time \(words)" }

    /// "Last done 12 May", with its year where that is another.
    static func lastDone(_ date: Date, now: Date, calendar: Calendar) -> String {
        var day = Date.FormatStyle(locale: Locale(identifier: "en_GB"), calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) { day = day.year() }
        return "Last done \(day.format(date))"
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
        var lines: [String] = [
            swap, swapExercise, cancel, sameMuscles, allExercises, exercisesHead, addExercise, addExercises, search, laterToday, inThisRoutine, newToYou,
            workout, emptyWorkout, add(2), makeOwn, notHere, makeThisOwn, ownExercise, name, whatItWorks, whatYouCount, mainOneFirst, addOne, saveOne, removeExercise,
            lastDone(Date(timeIntervalSince1970: 1_798_394_400), now: Date(timeIntervalSince1970: 0), calendar: .current),
        ]
        lines += ExerciseEquipment.allCases.map(equipment)
        lines += OwnExercise.Counted.allCases.map(counted) + OwnExerciseProblem.allCases.map(ownExerciseProblem)
        lines += LiftEntryKind.allCases.compactMap { kind in
            best(.init(kind: "normal", weightKilograms: 12.5, repetitions: 8, durationSeconds: 45, distanceMetres: 1_200), kind: kind).map(lastTimeWas)
        }
        return lines
    }
}
