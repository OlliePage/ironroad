import Foundation
import IronroadCore

public enum DecayDigestEvaluation: Sendable, Equatable {
    case issued(eventID: String, deliveries: Int)
    case silent
    case tooSoon
}

/// Atomic account-scoped forecast, weekly receipt and delivery creation.
public protocol DecayDigestStore: Sendable {
    func evaluate(at: Date, for user: UserID) async throws -> DecayDigestEvaluation
}
