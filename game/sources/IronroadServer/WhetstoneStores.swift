import Foundation
import IronroadCore

/// Why a Whetstone was not used. Nothing was written.
public enum WhetstoneUseRefusal: Sendable, Equatable {
    /// `IRONROAD_WHETSTONE` is off.
    case switchedOff
    case notHeld
    /// The skill has a stone at work already. This one stays in the bag.
    case alreadyAtWork
    case skillAtMaximumLevel
}

public enum WhetstoneUseResult: Sendable, Equatable {
    /// Used now, or by an identical earlier request (`duplicate`).
    case used(WhetstoneUseResponse)
    /// The same request id, naming another skill.
    case conflict
    case refused(WhetstoneUseRefusal)
}

/// Using a Whetstone, and what the ones in use have done (`it-charged-items`).
/// What a stone pays is written with the session it pays for, not here.
public protocol WhetstoneStore: Sendable {
    func use(_ request: WhetstoneUseRequest, at date: Date, for user: UserID) async throws -> WhetstoneUseResult
    func whetstones(for user: UserID) async throws -> WhetstonesPayload
}
