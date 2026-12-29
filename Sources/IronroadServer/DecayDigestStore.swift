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
    /// What the workout of `eventID` did about fading, worked out again from the
    /// history each time. Nil when it is no workout's, or fading is off.
    func saved(eventID: String, for user: UserID) async throws -> WorkoutSavedFacts?
}

public struct WorkoutSavedFacts: Sendable, Equatable {
    public let workoutTitle: String
    public let endedAt: Date
    public let payload: WorkoutSavedPayload

    public init(workoutTitle: String, endedAt: Date, payload: WorkoutSavedPayload) {
        self.workoutTitle = workoutTitle
        self.endedAt = endedAt
        self.payload = payload
    }
}

/// A coherent current projection and forecast from the same account/read transaction.
public struct DecaySkillSnapshot: Sendable {
    public let totals: [SkillTotals]
    public let forecast: SkillDecayForecastPayload
    public let decayStartsAt: [Skill: Date]?
    /// When each skill loses each level still to go, soonest first. Empty while fading is paused.
    public let dropDates: [Skill: [Date]]
    public let levelFalls: [LevelFall]
    /// The highest Power and each skill have been, worked out from the same history.
    public let bestsHeld: HeadlineNumbers.BestsHeld?
    public init(totals: [SkillTotals], forecast: SkillDecayForecastPayload, decayStartsAt: [Skill: Date]? = nil,
                dropDates: [Skill: [Date]] = [:], levelFalls: [LevelFall] = [], bestsHeld: HeadlineNumbers.BestsHeld? = nil) {
        self.levelFalls = levelFalls
        self.bestsHeld = bestsHeld
        self.totals = totals
        self.forecast = forecast
        self.decayStartsAt = decayStartsAt
        self.dropDates = dropDates
    }
}

public extension DecayDigestStore {
    func skillsSnapshot(at: Date, for user: UserID) async throws -> DecaySkillSnapshot? { nil }
    func saved(eventID: String, for user: UserID) async throws -> WorkoutSavedFacts? { nil }
}
