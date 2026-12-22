import Foundation

/// One figure an activity's recording measured: "Distance", "15.32 km".
public struct ActivityReceiptFact: Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case time, totalTime, distance, averageSpeed, averagePace, averagePower
    }

    public let kind: Kind
    public let label: String
    public let value: String

    public var id: Kind { kind }
}

/// One skill's row on a receipt: the XP its tile shows, and how much of that
/// was muscle memory.
public struct ActivityReceiptCredit: Equatable, Identifiable, Sendable {
    public let skill: String
    public let displayName: String
    public let xp: Double
    /// Whole XP, rounded with the earned part so the two add up to the row.
    public let muscleMemoryXP: Int

    public var id: String { skill }
}

/// The sum behind an activity's XP as a receipt prints it, line by line.
public struct ActivityXPWorking: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public let text: String
        /// The whole XP the sum has reached, or that a skill took from it. Nil
        /// for a line with no XP of its own.
        public let xp: Int?
    }

    /// From what was measured to the XP every skill shares in.
    public let steps: [Line]
    /// What each skill took from that. These add up to exactly `total`.
    public let credits: [Line]
    public let total: Int
    public let notes: [String]
}

extension ActivityReceiptPayload {
    /// What the recording measured, in the order a receipt lists it.
    public var facts: [ActivityReceiptFact] { [] }

    /// The facts on one line, for the Watch.
    public var factsLine: String? { nil }

    /// The skill rows. `bonus` is the muscle memory of the tiles above the
    /// receipt; nil under a Hevy exercise, whose tiles leave it out.
    public func credits(bonus: [WorkoutXPAttributionPayload]?) -> [ActivityReceiptCredit] {
        credited.map { .init(skill: $0.skill, displayName: $0.displayName, xp: $0.xp, muscleMemoryXP: 0) }
    }

    /// The sum behind those rows.
    public func working(bonus: [WorkoutXPAttributionPayload]?) -> ActivityXPWorking? { nil }
}
