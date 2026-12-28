import Foundation
import IronroadCore

/// The words of the exercise list. By themselves, because `WorkoutLogCopy` also goes into the Lock Screen panel.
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
