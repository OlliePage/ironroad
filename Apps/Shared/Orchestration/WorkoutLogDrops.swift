import IronroadCore

/// The workout log's view of `GET /drops`: which rows still carry a drop
/// waiting to be opened. A `pending` bundle is withheld because the server
/// keeps a roll out of the app until that workout's Energy result is final,
/// and an `opened` one already lives in the bag, so only `unopened` bundles
/// ever put a drop on a row. Rows older than the server's listing limit
/// (`SessionDropConstants.maximumBundlesListed`) simply find nothing here.
public struct WorkoutLogDrops: Sendable, Equatable {
    public struct InvalidPayload: Error, Sendable, Equatable {}

    public static let none = WorkoutLogDrops(unopenedByWorkout: [:], openedByWorkout: [:])

    private var unopenedByWorkout: [String: SessionDropBundlePayload]
    /// Kept only so a chest still on screen when its drop is opened somewhere
    /// else can show what it held.
    private var openedByWorkout: [String: SessionDropBundlePayload]

    private init(unopenedByWorkout: [String: SessionDropBundlePayload],
                 openedByWorkout: [String: SessionDropBundlePayload]) {
        self.unopenedByWorkout = unopenedByWorkout
        self.openedByWorkout = openedByWorkout
    }

    /// A listing that names one workout twice, or offers a drop with nothing
    /// in it, cannot be put on a row without guessing which half is true.
    public init(_ payload: SessionDropsPayload) throws {
        guard Set(payload.bundles.map(\.workoutID)).count == payload.bundles.count else {
            throw InvalidPayload()
        }
        var unopened: [String: SessionDropBundlePayload] = [:]
        var opened: [String: SessionDropBundlePayload] = [:]
        for bundle in payload.bundles {
            guard !bundle.workoutID.isEmpty, Self.isValid(bundle.items) else { throw InvalidPayload() }
            switch bundle.state {
            case .pending: continue
            case .opened: opened[bundle.workoutID] = bundle
            case .unopened:
                guard !bundle.items.isEmpty else { throw InvalidPayload() }
                unopened[bundle.workoutID] = bundle
            }
        }
        unopenedByWorkout = unopened
        openedByWorkout = opened
    }

    public func unopened(for workoutID: String) -> SessionDropBundlePayload? {
        unopenedByWorkout[workoutID]
    }

    public mutating func markOpened(_ workoutID: String) {
        guard let bundle = unopenedByWorkout.removeValue(forKey: workoutID) else { return }
        openedByWorkout[workoutID] = bundle
    }

    /// The chest a workout's drop is shown in: sealed until it is opened, and
    /// from then on already open, with nothing left to celebrate.
    public func reveal(for workoutID: String) -> SealedRewardReveal? {
        if unopenedByWorkout[workoutID] != nil {
            return SealedRewardReveal(reward: .sealed(dropID: workoutID))
        }
        return openedByWorkout[workoutID].map {
            SealedRewardReveal(opened: OpenedWorkoutDrop(
                workoutID: workoutID, items: Self.stacks($0.items), alreadyOpened: true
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
