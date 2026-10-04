import IronroadCore

/// The fourth beat of a workout result (`nt-reward-reveal`): the workout's
/// drop, sealed, which the player opens with a tap. Opening goes through the
/// same idempotent `POST /drops/{workoutID}/open` as the log row, so the
/// result's casket and the row's casket are two doors onto one bundle. The
/// outcome itself only ever says "sealed"; what was inside comes from the
/// open response, never from the outcome.
public struct SealedRewardReveal: Sendable, Equatable {
    public enum Casket: Sendable, Equatable {
        case loot
        case clue
    }

    public enum State: Sendable, Equatable {
        case sealed
        case opening
        case opened(OpenedWorkoutDrop)
        /// Still sealed as far as this screen knows; a tap tries again.
        case failed(String)
    }

    public let dropID: String
    public let casket: Casket
    public private(set) var state: State = .sealed

    public init?(reward: WorkoutOutcomeReward?) {
        guard case .sealed(let dropID, let clueCasket)? = reward else { return nil }
        self.dropID = dropID
        casket = clueCasket ? .clue : .loot
    }

    /// True when the caller should send the open request now: one request
    /// at a time, and none once the items are showing.
    public mutating func beginOpening() -> Bool {
        switch state {
        case .sealed, .failed:
            state = .opening
            return true
        case .opening, .opened:
            return false
        }
    }

    /// The server credits the bag before it answers, so an answer that names
    /// another workout, or says nothing was opened, cannot be shown as this
    /// drop's contents.
    public mutating func finish(_ response: OpenDropsResponse) {
        guard state == .opening else { return }
        do {
            state = .opened(try WorkoutLogDrops.opened(response, requestedWorkoutID: dropID))
        } catch {
            state = .failed(SealedRewardRevealCopy.unreadable)
        }
    }

    public mutating func fail(message: String) {
        guard state == .opening else { return }
        state = .failed(message)
    }
}

/// Where a workout's sealed drop is shown: on its own screen after the result,
/// never as a row among the skill rows (TestFlight, 4 Oct 2026: a tester could
/// not find the loot box at the bottom of a long result). The result's main
/// button leads there until the drop is open; once it is open the result
/// returns to its stored action.
public enum RewardScreenFlow {
    public enum ResultAction: Sendable, Equatable {
        case continueToReward
        case storedAction
    }

    public static func resultAction(for reveal: SealedRewardReveal?) -> ResultAction {
        guard let reveal else { return .storedAction }
        if case .opened = reveal.state { return .storedAction }
        return .continueToReward
    }

    /// The reward screen's single exit appears once the drop is open.
    public static func offersDone(_ reveal: SealedRewardReveal) -> Bool {
        if case .opened = reveal.state { return true }
        return false
    }
}

/// Every string the sealed beat shows, on the phone and the Watch, in one
/// table so `DisplayCopyRegistry` can judge it.
public enum SealedRewardRevealCopy {
    public static let sealed = "Sealed. Tap to open."
    public static let sealedElsewhere = "Sealed. Open it from the Adventure Log."
    public static let opening = "Opening…"
    public static let opened = "Opened"
    public static let stillSealed = "Still sealed"
    public static let openAction = "OPEN"
    public static let continueToReward = "Continue"
    public static let done = "Done"
    public static let takeAll = "TAKE ALL"
    public static let addedToBag = "Added to your inventory."
    public static let alreadyOpened = "Already opened. These items are in your inventory."
    public static let empty = "Nothing inside."
    public static let unreadable = "Couldn't show what was inside. Check your inventory."
    /// The Watch never holds the app write key, so it cannot open a drop.
    public static let openOnPhone = "Sealed. Open it on your iPhone."
    public static let accessibilityHint = "Opens this drop and adds it to your inventory"

    public static func heading(_ casket: SealedRewardReveal.Casket) -> String {
        switch casket {
        case .loot: "LOOT BOX"
        case .clue: "CLUE CASKET"
        }
    }

    public static func name(_ casket: SealedRewardReveal.Casket) -> String {
        switch casket {
        case .loot: "loot box"
        case .clue: "clue casket"
        }
    }

    public static func accessibilityLabel(_ reveal: SealedRewardReveal) -> String {
        switch reveal.state {
        case .sealed, .failed: "Sealed \(name(reveal.casket))"
        case .opening: "Opening \(name(reveal.casket))"
        case .opened: "Opened \(name(reveal.casket))"
        }
    }

    public static func result(for opened: OpenedWorkoutDrop) -> String {
        if opened.items.isEmpty { return empty }
        return opened.alreadyOpened ? alreadyOpened : addedToBag
    }

    static var all: [String] {
        let fixed = [sealed, sealedElsewhere, opening, opened, stillSealed, openAction, addedToBag, alreadyOpened,
                     empty, unreadable, openOnPhone, accessibilityHint, continueToReward, done, takeAll]
        return fixed + [false, true].flatMap { clueCasket -> [String] in
            guard var reveal = SealedRewardReveal(reward: .sealed(dropID: "sample", clueCasket: clueCasket)) else {
                return []
            }
            var labels = [heading(reveal.casket), accessibilityLabel(reveal)]
            _ = reveal.beginOpening()
            labels.append(accessibilityLabel(reveal))
            reveal.finish(OpenDropsResponse(workoutID: "sample", items: [], opened: true, duplicate: false))
            labels.append(accessibilityLabel(reveal))
            return labels
        }
    }

    /// Registers this table under `sealedRewardReveal`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "sealedRewardReveal") { all }
    }
}
