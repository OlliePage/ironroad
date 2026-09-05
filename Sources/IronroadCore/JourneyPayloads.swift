import Foundation

/// The read shape for `GET /journey` and the success shape `POST
/// /journey/spend` returns once a spend is recorded.
public struct JourneyStatePayload: Codable, Sendable, Equatable {
    public let balance: Int
    public let position: Int
    public let regionID: String
    /// `balance / movePointsPerLeg`: the number of legs affordable right now,
    /// at the current region's leg cost.
    public let spendable: Int

    public init(balance: Int, position: Int, regionID: String, spendable: Int) {
        self.balance = balance
        self.position = position
        self.regionID = regionID
        self.spendable = spendable
    }
}

/// `POST /journey/spend`'s request body. `ordinal` makes a retried request
/// idempotent: the server accepts only the next ordinal after the log's
/// last, so a duplicate submission of the same ordinal is rejected rather
/// than spent twice.
public struct JourneySpendRequest: Codable, Sendable, Equatable {
    public let regionID: String
    public let toLeg: Int
    public let ordinal: Int64

    public init(regionID: String, toLeg: Int, ordinal: Int64) {
        self.regionID = regionID
        self.toLeg = toLeg
        self.ordinal = ordinal
    }
}
