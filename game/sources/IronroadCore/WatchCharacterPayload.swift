import Foundation

/// A read of the last known character state. An open fight keeps current HP
/// unknown because its unsubmitted turns exist only on the playing device.
public struct WatchCharacterPayload: Codable, Sendable, Equatable {
    public let currentHitPoints: Int?
    public let maximumHitPoints: Int
    public let combatLevel: Int
    public let sampledAt: Date

    public init(currentHitPoints: Int?, maximumHitPoints: Int, combatLevel: Int, sampledAt: Date) {
        self.currentHitPoints = currentHitPoints
        self.maximumHitPoints = maximumHitPoints
        self.combatLevel = combatLevel
        self.sampledAt = sampledAt
    }
}
