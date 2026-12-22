import IronroadCore

/// The workout log's view of `GET /drops`: which rows still carry a drop
/// waiting to be opened. A `pending` bundle is withheld because the server
/// keeps a roll out of the app until that workout's Energy result is final,
/// and an `opened` one already lives in the bag, so only `unopened` bundles
/// ever reach a row. Rows older than the server's listing limit
/// (`SessionDropConstants.maximumBundlesListed`) simply find nothing here.
public struct WorkoutLogDrops: Sendable, Equatable {
    public struct InvalidPayload: Error, Sendable, Equatable {}

    public static let none = WorkoutLogDrops(unopenedByWorkout: [:])

    private var unopenedByWorkout: [String: SessionDropBundlePayload]

    private init(unopenedByWorkout: [String: SessionDropBundlePayload]) {
        self.unopenedByWorkout = unopenedByWorkout
    }

    /// A listing that names one workout twice, or offers a drop with nothing
    /// in it, cannot be put on a row without guessing which half is true.
    public init(_ payload: SessionDropsPayload) throws {
        guard Set(payload.bundles.map(\.workoutID)).count == payload.bundles.count else {
            throw InvalidPayload()
        }
        var unopened: [String: SessionDropBundlePayload] = [:]
        for bundle in payload.bundles {
            guard !bundle.workoutID.isEmpty, Self.isValid(bundle.items) else { throw InvalidPayload() }
            guard bundle.state == .unopened else { continue }
            guard !bundle.items.isEmpty else { throw InvalidPayload() }
            unopened[bundle.workoutID] = bundle
        }
        unopenedByWorkout = unopened
    }

    public func unopened(for workoutID: String) -> SessionDropBundlePayload? {
        unopenedByWorkout[workoutID]
    }

    public mutating func markOpened(_ workoutID: String) {
        unopenedByWorkout[workoutID] = nil
    }

    /// STUB for the failing tests.
    public func reveal(for workoutID: String) -> SealedRewardReveal? { nil }

    /// The server credits the bag before it answers, so a response that
    /// names another workout, or says nothing was opened, is not something
    /// the log can show as this row's contents.
    public static func opened(_ response: OpenDropsResponse, requestedWorkoutID: String) throws -> OpenedWorkoutDrop {
        guard response.workoutID == requestedWorkoutID, response.opened, isValid(response.items) else {
            throw InvalidPayload()
        }
        return OpenedWorkoutDrop(
            workoutID: response.workoutID,
            items: response.items.map { ItemStack(itemID: ItemID(rawValue: $0.itemID), quantity: $0.quantity) },
            alreadyOpened: response.duplicate
        )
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
