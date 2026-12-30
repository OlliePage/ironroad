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

    public init(sealed dropID: String, casket: Casket = .loot) {
        self.dropID = dropID
        self.casket = casket
    }

    public init?(reward: WorkoutOutcomeReward?) {
        guard case .sealed(let dropID, let clueCasket)? = reward else { return nil }
        self.init(sealed: dropID, casket: clueCasket ? .clue : .loot)
    }

    /// Reuses a validated, already credited result from the Adventure Log or
    /// bag. This does not send another open or manufacture a fresh award.
    public init(opened: OpenedWorkoutDrop, casket: Casket = .loot) {
        dropID = opened.workoutID
        self.casket = casket
        state = .opened(opened)
    }

    /// The same reveal, open if the Log's listing says that the drop has been
    /// opened: on another page, or before the app last started.
    public func asListed(in drops: WorkoutLogDrops) -> SealedRewardReveal {
        guard isShut, case .opened(let drop)? = drops.reveal(for: dropID)?.state else { return self }
        return SealedRewardReveal(opened: drop, casket: casket)
    }

    /// Still shut as far as this screen knows: a tap may open it.
    public var isShut: Bool {
        switch state {
        case .sealed, .failed: true
        case .opening, .opened: false
        }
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
    public static let youFound = "You found"
    public static let itemsFound = "ITEMS FOUND"
    public static let commonAdded = "Loot added to your inventory."
    public static let alreadyOpened = "Already opened. These went to your inventory."
    public static let empty = "Nothing inside."
    public static let unreadable = "Couldn't show what was inside. Check your inventory."
    /// Beside a chest that may have been opened since: the list of them could not be read.
    public static let tapToOpen = "Tap to open."
    /// On an item the player had never held before.
    public static let newFind = "NEW"
    /// Leads to another chest that waits on the same entry.
    public static let openNext = "Open the next one"
    public static let viewInventory = "View inventory"

    public static func heading(_ casket: SealedRewardReveal.Casket) -> String {
        switch casket {
        case .loot: "LOOT BOX"
        case .clue: "CLUE CASKET"
        }
    }

    /// The chest as a page's title.
    public static func name(_ casket: SealedRewardReveal.Casket) -> String {
        switch casket {
        case .loot: "Loot box"
        case .clue: "Clue casket"
        }
    }

    /// The button that leads to the sealed drop, in the words of its notification.
    public static func openTitle(_ casket: SealedRewardReveal.Casket) -> String {
        switch casket {
        case .loot: "Open loot"
        case .clue: "Open casket"
        }
    }

    public static func result(for opened: OpenedWorkoutDrop) -> String {
        if opened.items.isEmpty { return empty }
        return ([opened.alreadyOpened ? alreadyOpened : addedToBag]
            + opened.items.compactMap { EquipmentBoostSummary.chestLine($0.itemID) }).joined(separator: "\n")
    }

    static var all: [String] {
        let fixed = [sealed, sealedElsewhere, opening, opened, stillSealed, openAction, addedToBag, itemsFound, youFound, commonAdded, alreadyOpened,
                     empty, unreadable, tapToOpen, newFind, openNext, viewInventory, continueToReward, done, takeAll]
        let pieces = OutfitLadder.live.itemIDs.union(SkillGearRules.live.itemIDs).union(Barbells.itemIDs).compactMap(EquipmentBoostSummary.chestLine)
        return fixed + pieces + [SealedRewardReveal.Casket.loot, .clue].flatMap { [heading($0), name($0), openTitle($0)] }
    }

    /// Registers this table under `sealedRewardReveal`, the same way
    /// `FightCopy.registerDisplayStrings()` registers the fight's lines.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "sealedRewardReveal") { all }
    }
}
