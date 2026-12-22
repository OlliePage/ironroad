import Foundation

/// One item and how many, as a session drop bundle or an open response
/// reports it.
public struct SessionDropItemPayload: Codable, Sendable, Equatable {
    public let itemID: String
    public let quantity: Int

    public init(itemID: String, quantity: Int) {
        self.itemID = itemID
        self.quantity = quantity
    }
}

/// Where a session drop bundle sits relative to its workout's Energy XP
/// outcome and whether it has been opened. `pending` bundles carry no
/// `items` — the roll exists but is not app-visible, so nothing leaks ahead
/// of the outcome going terminal.
public enum SessionDropBundleState: String, Codable, Sendable, Equatable {
    case pending
    case unopened
    case opened
}

/// One workout's session drop roll, as `GET /drops` lists it.
public struct SessionDropBundlePayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { workoutID }
    /// The id `POST /drops/{workoutID}/open` takes: a workout's, or an
    /// activity's.
    public let workoutID: String
    /// The workout whose Log entry this is opened from, for an activity kept
    /// inside that workout. Nil when the bundle has an entry of its own, and
    /// from a server that does not send it yet.
    public let parentWorkoutID: String?
    public let occurredAt: Date
    public let state: SessionDropBundleState
    /// Empty while `state == .pending`.
    public let items: [SessionDropItemPayload]

    public init(
        workoutID: String,
        parentWorkoutID: String? = nil,
        occurredAt: Date,
        state: SessionDropBundleState,
        items: [SessionDropItemPayload]
    ) {
        self.workoutID = workoutID
        self.parentWorkoutID = parentWorkoutID
        self.occurredAt = occurredAt
        self.state = state
        self.items = items
    }
}

/// One cosmetic set's fragment count, projected over opened fragments in the
/// bag — never over pending or unopened rolls.
public struct FragmentSetProgressPayload: Codable, Sendable, Equatable, Identifiable {
    public var id: String { setID }
    public let setID: String
    public let name: String
    public let collected: Int
    public let needed: Int
    public let unlocked: Bool

    public init(setID: String, name: String, collected: Int, needed: Int, unlocked: Bool) {
        self.setID = setID
        self.name = name
        self.collected = collected
        self.needed = needed
        self.unlocked = unlocked
    }
}

/// `GET /drops`: every workout that rolled at least one session drop, newest
/// first, bounded by `SessionDropConstants.maximumBundlesListed`, which leaves
/// opened bundles out before any that is still shut.
public struct SessionDropsPayload: Codable, Sendable, Equatable {
    public let bundles: [SessionDropBundlePayload]
    public let fragmentSets: [FragmentSetProgressPayload]

    public init(bundles: [SessionDropBundlePayload], fragmentSets: [FragmentSetProgressPayload]) {
        self.bundles = bundles
        self.fragmentSets = fragmentSets
    }
}

/// `POST /drops/{workoutID}/open`'s response. `duplicate` is true when the
/// bundle was already open and this call credited nothing new.
public struct OpenDropsResponse: Codable, Sendable, Equatable {
    public let workoutID: String
    public let items: [SessionDropItemPayload]
    public let opened: Bool
    public let duplicate: Bool
    /// First finds proven by the same transaction that credited this bundle.
    /// Nil means an older server or unavailable lifetime evidence; clients
    /// must not guess from their cache. Duplicate opens always return [].
    public let newItemIDs: [String]?

    public init(workoutID: String, items: [SessionDropItemPayload], opened: Bool, duplicate: Bool,
                newItemIDs: [String]? = nil) {
        self.workoutID = workoutID
        self.items = items
        self.opened = opened
        self.duplicate = duplicate
        self.newItemIDs = newItemIDs
    }
}
