import Foundation

/// When a player's Hevy was switched on and off, and so which of its workouts
/// count (`docs/superpowers/plans/2026-12-27-train-05-any-exercise.md`). A
/// workout that finished while it was off is never brought in; one that finished
/// before still counts, however late it arrives.
public struct HevySwitch: Sendable, Equatable {
    public struct Change: Sendable, Equatable {
        public let at: Date
        public let isOn: Bool
        public init(at: Date, isOn: Bool) { self.at = at; self.isOn = isOn }
    }

    private let changes: [Change]
    /// Nothing that finished before this counts: it is the day the player joined.
    /// Nil for the owner, who trained here before there were accounts.
    public let countsFrom: Date?

    /// With no changes it has always been on.
    public init(_ changes: [Change] = [], countsFrom: Date? = nil) {
        self.changes = changes.sorted { $0.at < $1.at }
        self.countsFrom = countsFrom
    }

    public var isOn: Bool { changes.last?.isOn ?? true }
    public var changedAt: Date? { changes.last?.at }

    /// A change counts from its own instant.
    public func wasOn(at date: Date) -> Bool { !isBeforeJoining(date) && changes.last { $0.at <= date }?.isOn ?? true }
    public func isBeforeJoining(_ date: Date) -> Bool { countsFrom.map { date < $0 } ?? false }
}

/// `GET /workout-sources`, and the answer to a change.
public struct WorkoutSourcesPayload: Codable, Sendable, Equatable {
    public struct Hevy: Codable, Sendable, Equatable {
        public let isOn: Bool
        /// When it was last switched. Nil when it never has been.
        public let changedAt: Date?
        public init(isOn: Bool, changedAt: Date?) { self.isOn = isOn; self.changedAt = changedAt }
    }

    public let schemaVersion: Int
    /// Nil for a player whose Hevy this server does not read.
    public let hevy: Hevy?
    /// True for one whose Hevy it used to read and who still has something from
    /// there, which they can delete with no switch to turn off first.
    public let keepsHevys: Bool?

    public init(hevy: Hevy?, keepsHevys: Bool? = nil) { schemaVersion = 1; self.hevy = hevy; self.keepsHevys = keepsHevys }
}

/// `PUT /workout-sources`.
public struct WorkoutSourcesRequest: Codable, Sendable, Equatable {
    public struct Hevy: Codable, Sendable, Equatable {
        public let isOn: Bool
        public init(isOn: Bool) { self.isOn = isOn }
    }

    public static let maximumBodyBytes = 1_024
    public static let keys: Set<String> = ["schemaVersion", "hevy"]

    public let schemaVersion: Int
    public let hevy: Hevy

    public init(hevyIsOn: Bool) { schemaVersion = 1; hevy = Hevy(isOn: hevyIsOn) }
}
