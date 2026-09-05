import Foundation

public struct PrayerID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
}

/// What a prayer does while it is lit.
public enum PrayerEffect: Codable, Sendable, Equatable {
    /// Ward, Strength and Eagle Eye: a buff for as long as the prayer is lit.
    case buff(PotionEffect, percent: Int)
    /// Steady: more Stamina back at each turn's start.
    case staminaRegen(bonus: Int)
    /// Restore hit points once when they fall below the rules' threshold, and
    /// the pool empties.
    case redemption
}

/// RuneScape's toggle: lit, it stays lit and drains Chi every turn until it
/// is put out or the pool runs dry.
public struct Prayer: Codable, Sendable, Equatable, Identifiable {
    public let id: PrayerID
    public let name: String
    public let unlockLevel: Int
    /// Chi taken at every End Turn while lit.
    public let drain: Int
    public let effect: PrayerEffect

    public init(id: PrayerID, name: String, unlockLevel: Int, drain: Int, effect: PrayerEffect) {
        self.id = id
        self.name = name
        self.unlockLevel = unlockLevel
        self.drain = drain
        self.effect = effect
    }
}

/// Fight prayers are buffs. Protect Item is not here: it is a perk of the
/// prayer level (`CombatRules.protectItemPrayerLevel`), never lit.
public enum PrayerRegistry {
    public static let redemption: PrayerID = "redemption"

    public static let all: [Prayer] = [
        Prayer(id: "ward", name: "Ward", unlockLevel: 20, drain: 2, effect: .buff(.defence, percent: 30)),
        Prayer(id: "strength", name: "Strength", unlockLevel: 35, drain: 3, effect: .buff(.strength, percent: 25)),
        Prayer(id: "eagle_eye", name: "Eagle Eye", unlockLevel: 50, drain: 2, effect: .buff(.accuracy, percent: 15)),
        Prayer(id: "steady", name: "Steady", unlockLevel: 60, drain: 2, effect: .staminaRegen(bonus: 2)),
        Prayer(id: redemption, name: "Redemption", unlockLevel: 70, drain: 4, effect: .redemption)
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
