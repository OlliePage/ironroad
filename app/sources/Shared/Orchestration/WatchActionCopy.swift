import IronroadCore

/// Why an action from the Watch changed nothing: it was not sent, or the server
/// turned the key away before looking at it.
///
/// It speaks for this attempt alone. When an earlier one got no answer, that
/// one may still have arrived.
public enum WatchNotSent: Sendable, Equatable, CaseIterable {
    /// This Watch holds no key for the account it is connected to.
    case noKey
    /// The player turned "Watch can make changes" off.
    case changesOff
    /// The iPhone can get no key for this Watch: it has no full key itself, or
    /// the server gives none. Nothing done on the Watch would bring one.
    case notPossible
    /// The server does not know this Watch's key any more (401). The iPhone brings another.
    case keyRefused
    /// The key is good, but not for this (403). Another key would not help.
    case notAllowed
    case noSignal
    /// There is a connection, but none to the server.
    case unreachable
}

/// Why a box did not open. Neither reply from the server has words for a player.
public enum BoxRefusal: Sendable, Equatable, CaseIterable {
    /// What is inside is not settled yet (409).
    case notReady
    /// The server no longer has it (404).
    case gone
}

/// What the Watch says when an action does not go through, in one table so that
/// it says the same everywhere. Where the server refuses with a sentence of its
/// own, as for wearing and drinking, that sentence is shown instead.
public enum WatchActionCopy {
    /// Sent, and nothing came back that says what happened.
    public static let unanswered = "No answer yet. Tap to check."
    public static let barbellGone = "You no longer have this one."
    public static let wrongSlot = "That doesn't go in that slot."

    /// `isRetry`: an earlier try at the same thing got no answer. "Nothing was
    /// sent" would then be a claim about that one too, which nobody can make.
    public static func message(for reason: WatchNotSent, isRetry: Bool) -> String {
        switch reason {
        case .noKey, .keyRefused: "Open Ironroad on your iPhone once, then try again."
        case .changesOff: "Changes from this Watch are off. Turn them on in Ironroad Settings on your iPhone."
        case .notPossible, .notAllowed: "This Watch can't do that. Use Ironroad on your iPhone."
        case .noSignal: "No signal. Try again when this Watch is online."
        case .unreachable: isRetry ? "Can't reach Ironroad. Try again." : "Can't reach Ironroad. Nothing was sent; try again."
        }
    }

    public static func message(for refusal: BoxRefusal) -> String {
        switch refusal {
        case .notReady: "This loot isn't ready yet. Try again in a moment."
        case .gone: "This loot is no longer on the server, so it can't be opened."
        }
    }

    static var all: [String] {
        [unanswered, barbellGone, wrongSlot] + BoxRefusal.allCases.map(message)
            + WatchNotSent.allCases.flatMap { [message(for: $0, isRetry: false), message(for: $0, isRetry: true)] }
    }

    /// Registers this table under `watchActions`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "watchActions") { all }
    }
}
