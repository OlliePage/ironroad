import Foundation

public struct PrayerID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
}

public enum PrayerEffect: Codable, Sendable, Equatable {
    /// Keep a fourth item on death. Lasts the fight.
    case protectItem
    /// Ward, Strength and Eagle Eye: a buff for `CombatRules.buffDurationRounds`.
    case buff(PotionEffect, percent: Int)
    /// Restore hit points once when they fall below the rules' threshold.
    case redemption
}

public struct Prayer: Codable, Sendable, Equatable, Identifiable {
    public let id: PrayerID
    public let name: String
    public let unlockLevel: Int
    public let cost: Int
    public let effect: PrayerEffect

    public init(id: PrayerID, name: String, unlockLevel: Int, cost: Int, effect: PrayerEffect) {
        self.id = id
        self.name = name
        self.unlockLevel = unlockLevel
        self.cost = cost
        self.effect = effect
    }
}

/// RuneScape's drain and Pokémon's PP in one pool: each cast costs points
/// from a pool sized by the prayer level and full at every fight's start.
public enum PrayerRegistry {
    public static let all: [Prayer] = [
        Prayer(id: "protect_item", name: "Protect Item", unlockLevel: 10, cost: 5, effect: .protectItem),
        Prayer(id: "ward", name: "Ward", unlockLevel: 20, cost: 6, effect: .buff(.defence, percent: 30)),
        Prayer(id: "strength", name: "Strength", unlockLevel: 35, cost: 8, effect: .buff(.strength, percent: 25)),
        Prayer(id: "eagle_eye", name: "Eagle Eye", unlockLevel: 50, cost: 8, effect: .buff(.accuracy, percent: 15)),
        Prayer(id: "redemption", name: "Redemption", unlockLevel: 70, cost: 12, effect: .redemption)
    ]

    private static let byID: [PrayerID: Prayer] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func prayer(_ id: PrayerID) -> Prayer? {
        byID[id]
    }

    public static func unlocked(atLevel level: Int) -> [Prayer] {
        all.filter { $0.unlockLevel <= level }
    }
}
