import Foundation

/// The words of joining a gym machine. They register as `trainMachines`, at the
/// strict level: nothing here names an exercise.
public enum MachineCopy {
    // On the page before START.
    public static let join = "Join a machine", joinDetail = "Its own distance moves the boat"
    public static let joining = "Joining", joined = "Joined", reconnecting = "Reconnecting"
    /// Over the two choices, when the machine was going before START.
    public static func already(_ metres: Double) -> String { "\(DiaryFormat.count(metres.rounded(.down))) m on it already. Yours?" }
    public static let fromNothing = "Start from 0 m", countThem = "Count them"

    // The list.
    public static let title = "Machines near you"
    public static let hint = "On a Concept2: press Menu, then Connect. Close ErgData first."
    public static let looking = "Looking"
    public static let nothingYet = "Nothing yet. Press Menu, then Connect on the machine, and stand next to it."
    public static let noAnswer = "That machine did not answer. Close any other app joined to it, and try again."
    public static let otherKind = "That machine is for something else."
    public static let usedBefore = "Used before"
    public static let carryOn = "Carry on without a machine"
    public static let openSettings = "OPEN SETTINGS"

    public static func words(_ block: MachineBlock) -> String {
        switch block {
        case .bluetoothOff: "Bluetooth is off. Turn it on in Control Centre."
        case .notAllowed: "Ironroad may not use Bluetooth."
        case .notSupported: "There is no Bluetooth on this device."
        }
    }

    public static let all = [join, joinDetail, joining, joined, reconnecting, already(1_000), fromNothing, countThem, title, hint, looking, nothingYet,
                             noAnswer, otherKind, usedBefore, carryOn, openSettings, words(.bluetoothOff), words(.notAllowed), words(.notSupported)]
}
