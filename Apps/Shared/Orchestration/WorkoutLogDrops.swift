import IronroadCore

/// The workout log's view of `GET /drops`: which rows still carry a drop
/// waiting to be opened. A `pending` bundle is withheld because the server
/// keeps a roll out of the app until that workout's Energy result is final,
/// and an `opened` one already lives in the bag, so only `unopened` bundles
/// ever put a drop on a row. The server's listing has a limit
/// (`SessionDropConstants.maximumBundlesListed`); a row it leaves out simply
/// finds nothing here.
///
/// An activity kept inside a workout has no row of its own, so its drop waits on
/// that workout's. Everywhere else a drop goes by the id its bundle carries,
/// which is the id the server opens it by.
public struct WorkoutLogDrops: Sendable, Equatable {
    public struct InvalidPayload: Error, Sendable, Equatable {}

    public static let none = WorkoutLogDrops(unopened: [], opened: [])

    private var unopened: [SessionDropBundlePayload]
    /// Kept only so a chest still on screen when its drop is opened somewhere
    /// else can show what it held.
    private var opened: [SessionDropBundlePayload]

    private init(unopened: [SessionDropBundlePayload], opened: [SessionDropBundlePayload]) {
        self.unopened = unopened
        self.opened = opened
    }

    /// A listing that names one workout twice, or offers a drop with nothing
    /// in it, cannot be put on a row without guessing which half is true.
    public init(_ payload: SessionDropsPayload) throws {
        guard Set(payload.bundles.map(\.workoutID)).count == payload.bundles.count else {
            throw InvalidPayload()
        }
        self.init(unopened: [], opened: [])
        for bundle in payload.bundles {
            guard !bundle.workoutID.isEmpty, Self.isValid(bundle.items) else { throw InvalidPayload() }
            switch bundle.state {
            case .pending: continue
            case .opened: opened.append(bundle)
            case .unopened:
                guard !bundle.items.isEmpty else { throw InvalidPayload() }
                unopened.append(bundle)
            }
        }
    }

    /// The drop waiting on a workout's row: its own first, then those of the
    /// activities kept inside it, one at a time.
    public func unopened(for workoutID: String) -> SessionDropBundlePayload? {
        unopened.first { $0.workoutID == workoutID } ?? unopened.first { $0.parentWorkoutID == workoutID }
    }

    public func isUnopened(_ dropID: String) -> Bool {
        unopened.contains { $0.workoutID == dropID }
    }

    public mutating func markOpened(_ dropID: String) {
        guard let index = unopened.firstIndex(where: { $0.workoutID == dropID }) else { return }
        opened.append(unopened.remove(at: index))
    }

    /// The workout whose row a drop is offered on.
    public func row(of dropID: String) -> String {
        (unopened + opened).first { $0.workoutID == dropID }?.parentWorkoutID ?? dropID
    }

    /// The chest a drop is shown in: sealed until it is opened, and from then
    /// on already open, with nothing left to celebrate.
    public func reveal(for dropID: String) -> SealedRewardReveal? {
        if isUnopened(dropID) { return SealedRewardReveal(reward: .sealed(dropID: dropID)) }
        return opened.first { $0.workoutID == dropID }.map {
            SealedRewardReveal(opened: OpenedWorkoutDrop(
                workoutID: dropID, items: Self.stacks($0.items), alreadyOpened: true
            ))
        }
    }

    /// The server credits the bag before it answers, so a response that
    /// names another workout, or says nothing was opened, is not something
    /// the log can show as this row's contents.
    public static func opened(_ response: OpenDropsResponse, requestedWorkoutID: String) throws -> OpenedWorkoutDrop {
        guard response.workoutID == requestedWorkoutID, response.opened, isValid(response.items) else {
            throw InvalidPayload()
        }
        return OpenedWorkoutDrop(
            workoutID: response.workoutID,
            items: stacks(response.items),
            alreadyOpened: response.duplicate
        )
    }

    /// The items of an answer that the player had never held before. Only the server's
    /// transaction can prove a first find: an older server names none, and a repeat,
    /// another workout's answer or one that does not add up never makes one up.
    public static func firstFinds(in response: OpenDropsResponse, requestedWorkoutID: String) -> Set<String> {
        guard let opened = try? opened(response, requestedWorkoutID: requestedWorkoutID),
              !opened.alreadyOpened, let newItemIDs = response.newItemIDs else { return [] }
        let fresh = Set(newItemIDs)
        guard fresh.count == newItemIDs.count, fresh.isSubset(of: opened.items.map(\.itemID.rawValue)) else { return [] }
        return fresh
    }

    private static func stacks(_ items: [SessionDropItemPayload]) -> [ItemStack] {
        items.map { ItemStack(itemID: ItemID(rawValue: $0.itemID), quantity: $0.quantity) }
    }

    private static func isValid(_ items: [SessionDropItemPayload]) -> Bool {
        items.allSatisfy { !$0.itemID.isEmpty && $0.quantity > 0 }
    }
}

/// What one tap on a row's drop credited, in the server's item order.
/// `alreadyOpened` is the server's `duplicate`: the bag gained nothing new
/// this time because an earlier open already credited these items.
public struct OpenedWorkoutDrop: Sendable, Equatable, Identifiable {
    public let workoutID: String
    public let items: [ItemStack]
    public let alreadyOpened: Bool
    public var id: String { workoutID }

    public init(workoutID: String, items: [ItemStack], alreadyOpened: Bool) {
        self.workoutID = workoutID
        self.items = items
        self.alreadyOpened = alreadyOpened
    }
}
