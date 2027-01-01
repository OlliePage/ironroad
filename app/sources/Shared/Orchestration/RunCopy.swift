import Foundation
import IronroadCore

/// The words of a run or a walk recorded in Ironroad. They register as
/// `trainRun`, which may say how far and how fast, as TRAIN's own words may.
public enum RunCopy {
    public static let run = "Run", walk = "Walk", rowingMachine = "Rowing machine"

    // Before START.
    public static let trainNow = "TRAIN NOW", noTarget = "No target"
    public static func title(_ choice: RunAim.Choice) -> String {
        switch choice {
        case .distance: "Distance"
        case .time: time
        case .none: noTarget
        }
    }
    /// "About 29 min at your usual pace", or "About 2.6 km".
    public static func about(_ words: String) -> String { "About \(words) at your usual pace" }
    /// "6 km", or "5.5 km".
    public static func kilometres(_ kilometres: Double) -> String { DiaryFormat.trimmed(kilometres, maximumDecimals: 2) + " km" }
    /// "5,000 m".
    public static func metres(_ metres: Double) -> String { "\(XPFormat.whole(metres)) m" }
    public static func locationIsOff(on device: String) -> String { "Location is off for Ironroad, so this \(device) can't measure how far you go." }
    /// Apple's own name for the switch in Settings.
    public static func motionIsOff(on device: String) -> String { "Motion & Fitness is off for Ironroad, so this \(device) can't count your steps." }
    public static let healthIsOff = "Apple Health is off for Ironroad, so this won't be in Health."

    // On the wrist.
    public static let runGold = "RUN", walkGold = "WALK", outdoors = "Outdoors", indoors = "Indoors"
    public static let noDistance = "No distance"
    /// Of a run that nobody kept the steps of.
    public static let evenPace = "At an even pace"
    public static let ghost = "Ghost", eachKilometre = "/km", each500 = "/500", towardsFaster = "faster"
    /// Beside a pace on the wrist, where there is no room for "/500 m".
    static func mark(_ unit: PaceUnit) -> String {
        switch unit {
        case .per500Metres: each500
        case .perKilometre, .per100Metres, .kilometresPerHour: unit.unit
        }
    }
    /// Of the heart, 1 to 5.
    public static func zone(_ number: Int) -> String { "Zone \(number)" }
    /// The clock with the wrist down, when the screen is drawn once a minute.
    public static func minutes(_ seconds: Double) -> String { "\(Int(max(0, seconds) / 60)) min" }

    // On the way.
    public static let kilometresHead = "km", metresHead = "m", minutesHead = "min", rowPace = "Pace /500 m", swimPace = "Pace /100 m", strokes = "Strokes /min", time = "Time", pausedHead = "Paused", pace = "Pace /km", average = "Average"
    public static let rpm = "Rpm"
    /// Over a pace, or under it.
    public static func head(_ unit: PaceUnit) -> String {
        switch unit {
        case .perKilometre: pace
        case .per500Metres: rowPace
        case .per100Metres: swimPace
        case .kilometresPerHour: unit.unit
        }
    }
    public static let pause = "Pause", resume = "RESUME", finishGold = "FINISH", finish = "Finish"
    public static let lookingForYou = "Looking for you", countingSteps = "Counting steps", noPace = "–"
    public static func paused(_ clock: String) -> String { "Paused \(clock)" }
    /// "of 15 min", beside the clock of a run that was set by time.
    public static func of(_ time: String) -> String { "of \(time)" }
    /// The time that was set has come. The run goes on.
    public static func done(_ time: String) -> String { "\(time) done" }
    public static let keepGoing = "Keep going, or press FINISH."
    public static func xp(_ figure: String) -> String { "\(figure) XP" }
    /// "62 in 820 m": the next level, and how much further it is. In metres however far, so that it counts down.
    /// A ride is told "62 in 0.7 km", to the nearest tenth as its boards are, and never 0.0.
    public static func next(level: Int, metres: Double, _ activity: ActivityType = .running) -> String {
        if activity == .cycling {
            let tenths = Int(max(1, (metres / 100).rounded()))
            return "\(level) in \(tenths / 10).\(tenths % 10) km"
        }
        // Clocks and places are a hair out, and 820 m is not 830.
        return "\(level) in \(XPFormat.whole(max(1, (metres / 10 - 1e-6).rounded(.up)) * 10)) m"
    }
    /// A level this run has reached. It is given once the run is saved.
    public static func waiting(level: Int) -> String { "\(level) waiting" }
    /// All that it has reached so far, in every skill together.
    public static func levelsUp(_ count: Int) -> String? { count < 1 ? nil : count == 1 ? "1 level up" : "\(count) levels up" }

    // The finish.
    public static let xpWaiting = WorkoutLogCopy.xpWaiting, lastTime = "Last time", howFarDidYouGo = "How far did you go?", bySteps = "By your steps. Is it right?"
    /// What a bike's own screen shows at the end, if it shows it.
    public static let averageWatts = "Average watts, if shown", wattsHead = "W"
    public static func ahead(_ metres: Int) -> String { metres == 0 ? "0 m" : (metres > 0 ? "+" : "−") + "\(XPFormat.whole(metres)) m" }
    /// "Stopped at 3.20 of 5 km", or "Stopped at 18:20 of 30:00", for one that ended before its target.
    public static func stopped(_ short: StoppedShort) -> String { "Stopped at \(howFarItGot(short)) \(ofTarget(short))" }
    /// The same, said to the player at the end of it.
    public static func youStopped(_ short: StoppedShort) -> String { "You stopped at \(howFarItGot(short)) \(ofTarget(short))" }
    private static func howFarItGot(_ short: StoppedShort) -> String {
        short.isTime ? WorkoutLogCopy.clock(short.done) : distance(short.done, short.activity)
    }
    /// "of 5 km", under how far it went, where that is all there is room for.
    public static func ofTarget(_ short: StoppedShort) -> String {
        if short.isTime { return "of \(WorkoutLogCopy.clock(short.target))" }
        return "of \(short.activity == .rowing ? metres(short.target) : kilometres(short.target / 1_000))"
    }
    /// Of one that was left going. `last` and `end` are times of the day.
    public static func leftGoing(after last: String, until end: String) -> String { "Nothing was measured after \(last), so it ended at \(end)." }
    public static func leftForADay(_ activity: ActivityType, until end: String) -> String { "No \(outing(activity)) is longer than a day, so it ended at \(end)." }
    public static func neverMeasured(_ activity: ActivityType) -> String { "Nothing measured this \(outing(activity)), so put the time right if you left it going." }
    public static let howLongWasIt = "How long was it?"
    /// On the wrist, where there is room for no more.
    public static func ended(at time: String) -> String { "Ended at \(time)" }
    /// "21:42", as this device tells the time.
    static func timeOfDay(_ instant: Date, calendar: Calendar = .current) -> String {
        var clock = Date.FormatStyle.dateTime.hour().minute()
        clock.timeZone = calendar.timeZone
        return clock.format(instant)
    }
    /// Both times of a run that was paused.
    public static func bothTimes(_ activity: ActivityType, active: String, all: String) -> String {
        "\(active) \(doing(activity)), \(all) in all"
    }
    private static func doing(_ activity: ActivityType) -> String {
        switch activity {
        case .walking: "walking"
        case .cycling: "cycling"
        case .swimming: "swimming"
        case .rowing: "rowing"
        default: "running"
        }
    }
    /// "run", in a sentence.
    public static func outing(_ activity: ActivityType) -> String {
        switch activity {
        case .walking: "walk"
        case .cycling: "ride"
        case .swimming: "swim"
        case .rowing: "row"
        case .stretching: "stretch"
        default: "run"
        }
    }
    public static func discard(_ activity: ActivityType) -> String { "Discard this \(outing(activity))?" }
    public static let keepIt = "Keep it"
    public static let later = "Later"

    // Kinetics.
    public static let nextKinetic = "Next Kinetic", forge = "CASH IN YOUR EFFORT", forgeTitle = "The Kinetic Forge", skip = "Skip"
    public static func kinetics(_ count: Int64) -> String { count == 1 ? "1 Kinetic" : "\(CountFormat.whole(count)) Kinetics" }
    public static func towards(_ xp: String) -> String { "\(xp) / \(XPFormat.whole(Kinetics.xpPerCoin)) XP" }

    /// "4.18", "13.9" of a ride, or "3,483" metres of a row. Cut and not rounded, so that 5.00 is never shown before it is run.
    static func distance(_ metres: Double, _ activity: ActivityType = .running) -> String {
        if activity == .rowing { return wholeMetres(metres) }
        if activity == .cycling {
            let tenths = Int((max(0, metres) / 100 + 1e-6).rounded(.down))
            return "\(tenths / 10).\(tenths % 10)"
        }
        let hundredths = Int((max(0, metres) / 10 + 1e-6).rounded(.down)), rest = hundredths % 100
        return "\(hundredths / 100).\(rest < 10 ? "0" : "")\(rest)"
    }

    /// "3,483". Cut as a machine's own screen cuts it.
    static func wholeMetres(_ metres: Double) -> String { XPFormat.whole((max(0, metres) + 1e-6).rounded(.down)) }

    /// The finish of one that nobody could run in that time.
    public static let checkDistance = "Check the distance"

    static var all: [String] {
        // Apart from the sum below, which is long enough for the compiler to give up on.
        let own: [String] = [run, walk, rowingMachine, trainNow, noTarget, noDistance, about(minutes(1_740)), about("2.6 km"), kilometres(6), kilometres(5.5), metres(5_000),
            metresHead, minutesHead, rowPace, strokes, of(minutes(900)), done(minutes(900)), keepGoing, locationIsOff(on: "iPhone"), motionIsOff(on: "iPhone"), healthIsOff,
            kilometresHead, time, pausedHead, pace, average, pause, resume, finishGold, finish, lookingForYou, countingSteps, noPace, paused("0:48"), xp("25,377"),
            next(level: 62, metres: 820), next(level: 62, metres: 1_240), waiting(level: 62), levelsUp(1) ?? "", levelsUp(6) ?? "", xpWaiting, lastTime, howFarDidYouGo, bySteps, ahead(58), ahead(-1_200), ahead(0),
            bothTimes(.running, active: "33:48", all: "35:48"), bothTimes(.walking, active: "33:48", all: "35:48"), discard(.running), discard(.walking), discard(.rowing), discard(.cycling), discard(.swimming), bothTimes(.rowing, active: "33:48", all: "35:48"),
            StoppedShort(.running, target: .metres(5_000), metres: 3_200, activeSeconds: 1_100).map(stopped) ?? "",
            StoppedShort(.rowing, target: .seconds(1_800), metres: 3_200, activeSeconds: 1_100).map(stopped) ?? "",
            StoppedShort(.rowing, target: .seconds(1_800), metres: 3_200, activeSeconds: 1_100).map(youStopped) ?? "",
            leftGoing(after: "21:12", until: "21:42"), leftForADay(.running, until: "07:00"), neverMeasured(.cycling), howLongWasIt, ended(at: "21:42"),
            bothTimes(.cycling, active: "33:48", all: "35:48"), bothTimes(.swimming, active: "33:48", all: "35:48"), swimPace, PaceUnit.kilometresPerHour.unit,
            rpm, next(level: 62, metres: 700, .cycling), distance(13_900, .cycling), distance(3_483, .rowing), averageWatts, wattsHead,
            runGold, walkGold, outdoors, indoors, evenPace, ghost, eachKilometre, each500, towardsFaster, zone(4), minutes(1_408), checkDistance, keepIt, later, nextKinetic, forge, forgeTitle, skip, kinetics(1), kinetics(9), towards("1,500"), distance(4_180)]
        let raced: [String] = RaceWords.all + HeartWords.all + GhostWords.all + MedalWords.all
        let theirs: [String] = RunPanelCopy.all + raced + ExercisePageCopy.all + StretchCopy.all
        return RunAim.kinds.map(\.name) + RunAim.Choice.allCases.map(title) + own + theirs
    }

    public static func registerDisplayStrings() { DisplayCopyRegistry.register(context: "trainRun") { all } }
}
