import Foundation
import IronroadCore

/// The words of TRAIN and of a workout logged in Ironroad, in one table so
/// that `DisplayCopyRegistry` can judge them. They register under
/// `workoutLog`, which may name an exercise, a load and a set, because logging
/// one has to; the rest of the app may not.
public enum WorkoutLogCopy {
    public static let title = ShellDestination.train.title
    public static let compactTitle = ShellDestination.train.compactTitle
    public static let start = "START"
    public static let inReach = "IN REACH TODAY"
    public static let noRoutines = "Your routines show here"
    public static let noSignal = "No signal"
    public static let serverBusy = "Ironroad isn't answering"
    public static let tryAgain = "Try again"
    public static let warmUp = "Warm-up set"
    public static let sessionPays = "This session pays"
    /// Until a set can be logged (`TrainBuild.canLog`), and the way out where Finish will stand.
    public static let firstLook = "You can log your sets here in the next update. Nothing is saved yet."
    public static let leave = "Leave"

    /// What is wrong with the workout kept on `device` ("iPhone").
    public static func updateToFinish(on device: String) -> String { "Update Ironroad to finish the workout already on this \(device)." }
    public static func damagedAndKept(on device: String) -> String {
        "The last workout on this \(device) could not be read. Its file has been kept."
    }
    public static func couldNotOpen(on device: String) -> String { "This \(device) could not open your last workout. Try again." }
    public static func couldNotKeep(on device: String) -> String { "This \(device) could not keep your last change." }

    public static func sets(_ count: Int) -> String { count == 1 ? "1 set" : "\(count) sets" }

    /// "16 sets, about 52 min", or the sets alone when it has never been done.
    public static func size(sets count: Int, minutes: Int?) -> String {
        sets(count) + (minutes.map { ", about \($0) min" } ?? "")
    }

    public static func lastTime(_ xp: String) -> String { "Last time \(xp) XP" }
    public static func setNumber(_ number: Int, of count: Int) -> String { "Set \(number) of \(count)" }

    /// "24:10", and "1:04:10" past the hour. A clock never goes below nought.
    public static func clock(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds.rounded(.down)))
        let parts = (whole / 3_600, whole % 3_600 / 60, whole % 60)
        let tail = parts.2 < 10 ? "0\(parts.2)" : "\(parts.2)"
        guard parts.0 > 0 else { return "\(parts.1):\(tail)" }
        return "\(parts.0):\(parts.1 < 10 ? "0" : "")\(parts.1):\(tail)"
    }

    /// "4 sets, 80 kg × 8": how many working sets an exercise has, and what the
    /// first of them asks for.
    public static func plan(_ targets: [LoggedSet], kind: LiftEntryKind?) -> String {
        let working = targets.filter { $0.kind != "warmup" }
        let counted = working.isEmpty ? targets : working
        let first = counted.first.flatMap { target($0, kind: kind) }
        return sets(counted.count) + (first.map { ", \($0)" } ?? "")
    }

    /// What one set asks for, or nil when the routine says nothing of it.
    private static func target(_ set: LoggedSet, kind: LiftEntryKind?) -> String? {
        switch kind {
        case .distance: return set.distanceMetres.map { "\(number($0)) m" } ?? set.durationSeconds.map { "\(number($0)) s" }
        case .timed: return set.durationSeconds.map { "\(number($0)) s" }
        case .bodyweight: return set.repetitions.map { $0 == 1 ? "1 rep" : "\($0) reps" }
        case .weighted, .weightedBodyweight, .assisted, nil: break
        }
        // As the set table writes them: weight added has a plus, help a minus.
        let sign = kind == .weightedBodyweight ? "+" : kind == .assisted ? "−" : ""
        let weight = set.weightKilograms.map { "\(sign)\(number($0)) kg" }
        guard let repetitions = set.repetitions else { return weight }
        return weight.map { "\($0) × \(repetitions)" } ?? (repetitions == 1 ? "1 rep" : "\(repetitions) reps")
    }

    /// 80, 27.5: no figure after the point that says nothing.
    private static func number(_ value: Double) -> String {
        let kept = (value * 100).rounded() / 100
        return kept == kept.rounded() ? String(Int(kept)) : String(kept)
    }

    static var all: [String] {
        [title, compactTitle, start, inReach, noRoutines, noSignal, serverBusy, tryAgain, warmUp, sessionPays, firstLook, leave,
         size(sets: 1, minutes: nil), size(sets: 16, minutes: 52), lastTime("11,571"), setNumber(4, of: 4),
         updateToFinish(on: "iPhone"), damagedAndKept(on: "iPhone"), couldNotOpen(on: "iPhone"), couldNotKeep(on: "iPhone"),
         plan([.init(kind: "normal", weightKilograms: 80, repetitions: 8)], kind: .weighted)]
    }

    /// Registers this table under `workoutLog`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "workoutLog") { all }
    }
}
