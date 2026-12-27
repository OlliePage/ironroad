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
    public static let sessionPays = "This session pays"

    public static func sets(_ count: Int) -> String { count == 1 ? "1 set" : "\(count) sets" }

    /// "16 sets, about 52 min", or the sets alone when it has never been done.
    public static func size(sets count: Int, minutes: Int?) -> String {
        sets(count) + (minutes.map { ", about \($0) min" } ?? "")
    }

    public static func lastTime(_ xp: String) -> String { "Last time \(xp) XP" }
    public static func setNumber(_ number: Int, of count: Int) -> String { "Set \(number) of \(count)" }

    static var all: [String] {
        [title, compactTitle, start, inReach, noRoutines, noSignal, serverBusy, tryAgain, sessionPays,
         size(sets: 1, minutes: nil), size(sets: 16, minutes: 52), lastTime("11,571"), setNumber(4, of: 4)]
    }

    /// Registers this table under `workoutLog`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "workoutLog") { all }
    }
}
