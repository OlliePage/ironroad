import Foundation

/// The words of joining a gym machine. They register as `trainMachines`, at the
/// strict level: nothing here names an exercise.
public enum MachineCopy {
    // On the page before START.
    public static let join = "Join a machine"
    public static func joinDetail(_ kind: MachineKind) -> String {
        switch kind {
        case .rowing, .skiing: "Its own distance moves the boat"
        case .cycling: "Its own distance moves the bicycle"
        case .running: "Its own distance moves the runner"
        }
    }
    // On the page, before one is picked.
    public static let lookingNear = "Looking for one near you"
    public static func near(_ name: String) -> String { "\(name) is near. Yours?" }
    public static func near(_ count: Int) -> String { "\(count) are near. Which is yours?" }
    public static func nearAgain(_ name: String) -> String { "\(name) is near. Used before." }
    // START, with one near and none joined.
    public static let joinAndStart = "Join and start", startWithoutIt = "Start without it", startWithoutOne = "Start without one"
    public static let joining = "Joining", joined = "Joined", reconnecting = "Reconnecting"
    /// Over the two choices, when the machine was going before START.
    public static func already(_ metres: Double) -> String { "\(DiaryFormat.count(metres.rounded(.down))) m on it already. Yours?" }
    public static let fromNothing = "Start from 0 m", countThem = "Count them"

    // On the way, when it could be somebody else by now (`MachineTurn`).
    /// Over the two answers. A machine that tells no distance has only gone on.
    public static func more(_ metres: Double) -> String {
        metres >= 1 ? "\(DiaryFormat.count(metres.rounded(.down))) m more on it since. Yours?" : "The machine is going again.\nIs it you?"
    }
    public static let leaveOut = "Leave them out", somebodyElse = "No", itIsMe = "Yes"

    // The list.
    public static let title = "Machines near you"
    public static func hint(_ kind: MachineKind) -> String {
        switch kind {
        case .rowing, .skiing: "On a Concept2: press Menu, then Connect. Close ErgData first."
        case .cycling, .running: "Start the machine first, and stand next to it. Not every machine shares its distance."
        }
    }
    public static let looking = "Looking"
    /// `byHeart` where this device hears a heart, which then moves the player with no machine joined (Ollie, 2 January 2027).
    public static func nothingYet(_ kind: MachineKind, byHeart: Bool = false) -> String {
        switch kind {
        case .rowing where byHeart:
            "Nothing yet. Press Menu, then Connect on the machine, and stand next to it. Or carry on without one: wear your Watch, and your heart rate moves you."
        case .rowing, .skiing: "Nothing yet. Press Menu, then Connect on the machine, and stand next to it."
        case .cycling where byHeart:
            "Nothing yet. Many machines, Precor's among them, share nothing with an app. Carry on without one: wear your Watch, and your heart rate moves you."
        case .running where byHeart:
            "Nothing yet. Many machines, Precor's among them, share nothing with an app. Carry on without one: your iPhone counts your steps, or your heart rate moves you."
        case .cycling: "Nothing yet. Many machines, Precor's among them, share nothing with an app. Carry on without one, and type the distance at the end."
        case .running: "Nothing yet. Many machines, Precor's among them, share nothing with an app. Carry on without one: an iPhone in your pocket counts your steps, or type the distance at the end."
        }
    }
    public static let noAnswer = "That machine did not answer. Close any other app joined to it, and try again."
    public static let noAnswerFromAfar = "That machine did not answer. It is not right beside you, so it may be somebody else's."
    public static let otherKind = "That machine is for something else."
    public static let noFigures = "That machine does not share its distance. Carry on without one and type it at the end."
    public static let noFiguresByHeart = "That machine does not share its distance. Carry on without one, and your heart rate moves you."
    public static let usedBefore = "Used before"
    public static func words(_ doubt: NearbyMachines.Doubt) -> String {
        switch doubt {
        case .isFar: "Further away"
        case .isOtherSort: "For something else"
        }
    }
    public static let carryOn = "Carry on without a machine"
    public static let openSettings = "OPEN SETTINGS"

    public static func words(_ block: MachineBlock) -> String {
        switch block {
        case .bluetoothOff: "Bluetooth is off. Turn it on in Control Centre."
        case .notAllowed: "Ironroad may not use Bluetooth."
        case .notSupported: "There is no Bluetooth on this device."
        }
    }

    public static func words(_ miss: MachineMiss, byHeart: Bool = false) -> String {
        switch miss {
        case .noAnswer: noAnswer
        case .noAnswerFromAfar: noAnswerFromAfar
        case .otherKind: otherKind
        case .noFigures: byHeart ? noFiguresByHeart : noFigures
        }
    }

    public static let all: [String] = {
        let byKind = MachineKind.allCases.flatMap { [joinDetail($0), hint($0), nothingYet($0), nothingYet($0, byHeart: true)] }
        let onThePage = [join, lookingNear, near("Concept2 1610"), near(3), nearAgain("Concept2 1610"), joinAndStart, startWithoutIt, startWithoutOne, joining, joined, reconnecting, already(1_000), fromNothing, countThem, more(640), more(0), leaveOut, somebodyElse, itIsMe]
        let inTheList = [title, looking, noAnswer, noAnswerFromAfar, otherKind, noFigures, noFiguresByHeart, usedBefore, words(.isFar), words(.isOtherSort), carryOn, openSettings]
        return byKind + onThePage + inTheList + [MachineBlock.bluetoothOff, .notAllowed, .notSupported].map(words)
    }()
}
