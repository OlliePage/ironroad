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

    /// With no changes it has always been on.
    public init(_ changes: [Change] = []) { self.changes = changes.sorted { $0.at < $1.at } }

    public var isOn: Bool { changes.last?.isOn ?? true }
    public var changedAt: Date? { changes.last?.at }

    /// A change counts from its own instant.
    public func wasOn(at date: Date) -> Bool { changes.last { $0.at <= date }?.isOn ?? true }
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

    public init(hevy: Hevy?) { schemaVersion = 1; self.hevy = hevy }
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
