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
    func skillsSnapshot(at: Date, for user: UserID) async throws -> DecaySkillSnapshot?
}

/// A coherent current projection and forecast from the same account/read transaction.
public struct DecaySkillSnapshot: Sendable {
    public let totals: [SkillTotals]
    public let forecast: SkillDecayForecastPayload
    public init(totals: [SkillTotals], forecast: SkillDecayForecastPayload) {
        self.totals = totals
        self.forecast = forecast
    }
}

public extension DecayDigestStore {
    func skillsSnapshot(at: Date, for user: UserID) async throws -> DecaySkillSnapshot? { nil }
}
