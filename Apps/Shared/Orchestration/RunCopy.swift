import Foundation
import IronroadCore

/// The words of a run or a walk recorded in Ironroad. They register as
/// `trainRun`, which may say how far and how fast, as TRAIN's own words may.
public enum RunCopy {
    public static let run = "Run", walk = "Walk", rowingMachine = "Rowing machine", stationaryBike = "Stationary bike"

    // Before START.
    public static let howFar = "How far", noDistance = "No distance"
    public static func kilometres(_ whole: Int) -> String { "\(whole) km" }
    /// "5,000 m".
    public static func metres(_ metres: Double) -> String { "\(XPFormat.whole(metres)) m" }
    /// "Outdoor run".
    public static func name(_ kind: WorkoutRecordingKind) -> String {
        switch kind.activity {
        case .rowing: rowingMachine
        case .cycling: kind.isIndoor ? stationaryBike : "Outdoor ride"
        default: (kind.isIndoor ? "Indoor " : "Outdoor ") + (kind.activity == .walking ? walk : run).lowercased()
        }
    }
    public static func locationIsOff(on device: String) -> String { "Location is off for Ironroad, so this \(device) can't measure how far you go." }
    public static let healthIsOff = "Apple Health is off for Ironroad, so this won't be in Health."

    // On the wrist.
    public static let runGold = "RUN", walkGold = "WALK", outdoors = "Outdoors", indoors = "Indoors"
    /// Of a run that nobody kept the steps of.
    public static let evenPace = "At an even pace"
    public static let ghost = "Ghost", eachKilometre = "/km", towardsFaster = "faster"
    /// The clock with the wrist down, when the screen is drawn once a minute.
    public static func minutes(_ seconds: Double) -> String { "\(Int(max(0, seconds) / 60)) min" }

    // On the way.
    public static let kilometresHead = "km", metresHead = "m", rowPace = "Pace /500 m", time = "Time", pausedHead = "Paused", pace = "Pace /km", average = "Average"
    public static let speed = "km/h", rpm = "Rpm"
    public static func head(_ unit: PaceUnit) -> String {
        switch unit {
        case .perKilometre: pace
        case .per500Metres: rowPace
        case .kilometresPerHour: speed
        }
    }
    public static let pause = "Pause", resume = "RESUME", finishGold = "FINISH", finish = "Finish"
    public static let lookingForYou = "Looking for you", noPace = "–"
    public static func paused(_ clock: String) -> String { "Paused \(clock)" }
    public static func xp(_ figure: String) -> String { "\(figure) XP" }
    /// "62 in 820 m": the next level, and how much further it is. In metres however far, so that it counts down. A ride is told "62 in 0.7 km".
    public static func next(level: Int, metres: Double, _ activity: ActivityType = .running) -> String {
        if activity == .cycling {
            let tenths = Int(max(1, (metres / 100 - 1e-6).rounded(.up)))
            return "\(level) in \(tenths / 10).\(tenths % 10) km"
        }
        // Clocks and places are a hair out, and 820 m is not 830.
        "\(level) in \(XPFormat.whole(max(1, (metres / 10 - 1e-6).rounded(.up)) * 10)) m"
    }
    /// A level this run has reached. It is given once the run is saved.
    public static func waiting(level: Int) -> String { "\(level) waiting" }

    // The finish.
    public static let xpWaiting = WorkoutLogCopy.xpWaiting, lastTime = "Last time", howFarDidYouGo = "How far did you go?"
    /// What a bike's own screen shows at the end, if it shows it.
    public static let averageWatts = "Average watts, if shown", wattsHead = "W"
    public static func ahead(_ metres: Int) -> String { metres == 0 ? "0 m" : (metres > 0 ? "+" : "−") + "\(XPFormat.whole(metres)) m" }
    /// Both times of a run that was paused.
    public static func bothTimes(_ activity: ActivityType, active: String, all: String) -> String {
        let doing = switch activity {
        case .walking: "walking"
        case .rowing: "rowing"
        case .cycling: "riding"
        default: "running"
        }
        return "\(active) \(doing), \(all) in all"
    }
    public static func discard(_ activity: ActivityType) -> String {
        switch activity {
        case .walking: "Discard this walk?"
        case .rowing: "Discard this row?"
        case .cycling: "Discard this ride?"
        default: "Discard this run?"
        }
    }
    public static let keepIt = "Keep it"
    public static let later = "Later"

    // Kinetics.
    public static let nextKinetic = "Next Kinetic", forge = "FORGE YOUR EFFORT", forgeTitle = "The Kinetic Forge", skip = "Skip"
    public static func kinetics(_ count: Int64) -> String { count == 1 ? "1 Kinetic" : "\(CountFormat.whole(count)) Kinetics" }
    public static func towards(_ xp: String) -> String { "\(xp) / \(XPFormat.whole(Kinetics.xpPerCoin)) XP" }

    /// Seconds for a kilometre, "5:35".
    static func pace(_ seconds: Double) -> String { WorkoutLogCopy.clock(seconds.rounded()) }

    /// "4.18", or "13.9" of a ride. Cut and not rounded, so that 5.00 is never shown before it is run.
    static func distance(_ metres: Double, _ activity: ActivityType = .running) -> String {
        if activity == .cycling {
            let tenths = Int((max(0, metres) / 100 + 1e-6).rounded(.down))
            return "\(tenths / 10).\(tenths % 10)"
        }
        let hundredths = Int((max(0, metres) / 10 + 1e-6).rounded(.down)), rest = hundredths % 100
        return "\(hundredths / 100).\(rest < 10 ? "0" : "")\(rest)"
    }

    /// The finish of one that nobody could run in that time.
    public static let checkDistance = "Check the distance"

    static var all: [String] {
        RunAim.kinds.map(name) + [run, walk, rowingMachine, howFar, noDistance, kilometres(6), metres(5_000), metresHead, rowPace, locationIsOff(on: "iPhone"), healthIsOff,
            kilometresHead, time, pausedHead, pace, average, pause, resume, finishGold, finish, lookingForYou, noPace, paused("0:48"), xp("25,377"),
            next(level: 62, metres: 820), next(level: 62, metres: 1_240), waiting(level: 62), xpWaiting, lastTime, howFarDidYouGo, ahead(58), ahead(-1_200), ahead(0),
            bothTimes(.running, active: "33:48", all: "35:48"), bothTimes(.walking, active: "33:48", all: "35:48"), discard(.running), discard(.walking), discard(.rowing), bothTimes(.rowing, active: "33:48", all: "35:48"),
            discard(.cycling), bothTimes(.cycling, active: "39:32", all: "41:02"), speed, rpm, next(level: 62, metres: 700, .cycling), distance(13_900, .cycling),
            averageWatts, wattsHead,
            runGold, walkGold, outdoors, indoors, evenPace, ghost, eachKilometre, towardsFaster, minutes(1_408), checkDistance, keepIt, later, nextKinetic, forge, forgeTitle, skip, kinetics(1), kinetics(9), towards("1,500"), pace(335), distance(4_180)] + RunPanelCopy.all + RaceWords.all
    }

    public static func registerDisplayStrings() { DisplayCopyRegistry.register(context: "trainRun") { all } }
}
