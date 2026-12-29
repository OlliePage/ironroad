import Foundation
import IronroadCore

public enum EquipmentDiscoveryActionResult: Sendable, Equatable {
    case applied(EquipmentDiscoveryPayload)
    case notFound
    case notOwned
    case requirementNotMet(EquipRequirement)
    /// The player's piece has worn to 0, and another copy of it is no way round that.
    case broken
    case staleSlot(EquipmentDiscoveryPayload)
    case operationConflict
}

public protocol EquipmentDiscoveryStore: Sendable {
    func list(workoutID: String?, unseenOnly: Bool, limit: Int, for user: UserID) async throws -> EquipmentDiscoveryPage
    func discovery(id: String, for user: UserID) async throws -> EquipmentDiscoveryPayload?
    func act(id: String, request: EquipmentDiscoveryActionRequest, levelsBySkill: [Skill: Int],
             at date: Date, for user: UserID) async throws -> EquipmentDiscoveryActionResult
}
