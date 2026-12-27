import IronroadCore

/// Why an outing found on the Watch has not reached the server yet.
public enum WatchOutingWait: String, Codable, Sendable, CaseIterable {
    /// No connection; nothing was sent.
    case noSignal
    /// Connected, but the server is down, busy or did not know the address.
    case serverBusy
    /// This Watch has no key, or the server no longer knows the one it has.
    case needsKey
    /// The iPhone can get no key for this Watch either.
    case notPossible
    /// The server knows the key and will not take outings from it.
    case notAllowed
}

/// Every word the Watch shows about outings, in one table so
/// `DisplayCopyRegistry` can judge it. The switch on the iPhone is called
/// "Recorded workouts"; the speech rule bans that word, so these lines say
/// "outings" and where to look.
public enum WatchOutingCopy {
    public static let title = "Outings"
    public static let ask = "This Watch can send the outings you record on it, with or without your iPhone."
    public static let askAction = "Look for outings"
    public static let asking = "Asking…"
    public static let looking = "This Watch looks for outings while Ironroad is open."
    public static let offOnPhone =
        "Outings are off on your iPhone, so this Watch sends none. Turn them on in Ironroad Settings there."
    public static let changesOff =
        "Changes from this Watch are off. Turn them on in Ironroad Settings on your iPhone."
    public static let notKnown = "Open Ironroad on your iPhone once to connect this Watch."
    public static let notPossible = "This Watch can't send outings yet. Ironroad Settings on your iPhone says why."
    public static let footLine = "Lifts from Hevy, and outings with no distance, arrive through your iPhone."

    /// Health never says it was refused, so this is all the panel can promise.
    public static func lastFound(_ time: String?) -> String {
        "Last found: \(time ?? "nothing yet")."
    }

    public static func reason(for wait: WatchOutingWait?) -> String {
        switch wait {
        case .noSignal: "Kept on this Watch until there is signal."
        case .serverBusy: "Kept on this Watch. Ironroad isn't answering; it will try again."
        case .needsKey, .notAllowed: "Kept on this Watch. Open Ironroad on your iPhone once to send it."
        case .notPossible: "Kept on this Watch. Ironroad Settings on your iPhone says why it can't go yet."
        case nil: "Waiting to be sent."
        }
    }

    static var all: [String] {
        [title, ask, askAction, asking, looking, offOnPhone, changesOff, notKnown, notPossible, footLine,
         lastFound(nil), reason(for: nil)] + [.noSignal, .serverBusy, .needsKey, .notPossible].map(reason(for:))
    }

    /// Registers this table under `watchOutings`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "watchOutings") { all }
    }
}
