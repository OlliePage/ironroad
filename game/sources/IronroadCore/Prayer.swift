import Foundation

public struct PrayerID: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
}

/// What a prayer does: the switches while they are lit, the cards when played.
public enum PrayerEffect: Codable, Sendable, Equatable {
    /// Ward, Strength and Eagle Eye: a buff for as long as the prayer is lit.
    case buff(PotionEffect, percent: Int)
    /// Steady: more Stamina back at each turn's start.
    case staminaRegen(bonus: Int)
    /// Restore hit points once when they fall below the rules' threshold, and
    /// the pool empties.
    case redemption
    /// Stone Skin: the heavy move now wound up does nothing.
    case negatesHeavyMove
    /// Iron Grip: the next attack reads the highest lifting level.
    case readsHighestLifting
    /// Second Wind: Chi into hit points, one for one.
    case restoresHitPoints
    /// Quickening: another turn before the wound-up move lands.
    case grantsTurn
    /// Temper: Stamina into Chi or Chi into Stamina, one for one.
    case trades
}

/// Under rules v2 to v5, RuneScape's toggle: lit, it stays lit and drains Chi
/// every turn until it is put out or the pool runs dry. From v6, a card paid
/// for once, when it is played.
public struct Prayer: Codable, Sendable, Equatable, Identifiable {
    public let id: PrayerID
    public let name: String
    public let unlockLevel: Int
    /// A switch's Chi at every End Turn while lit. Nought for a card.
    public let drain: Int
    /// A card's Chi when it is played, or the most it can move where it takes
    /// what there is. Nil for a switch.
    public let cost: Int?
    public let effect: PrayerEffect

    public init(id: PrayerID, name: String, unlockLevel: Int, drain: Int = 0, cost: Int? = nil, effect: PrayerEffect) {
        self.id = id
        self.name = name
        self.unlockLevel = unlockLevel
        self.drain = drain
        self.cost = cost
        self.effect = effect
    }
}

/// The five prayers each version of the rules has. Protect Item is not here:
/// it is a perk of the prayer level (`CombatRules.protectItemPrayerLevel`),
/// never lit or played.
public enum PrayerRegistry {
    public static let redemption: PrayerID = "redemption"
    public static let stoneSkin: PrayerID = "stone_skin"
    public static let ironGrip: PrayerID = "iron_grip"
    public static let secondWind: PrayerID = "second_wind"
    public static let quickening: PrayerID = "quickening"
    public static let temper: PrayerID = "temper"

    /// Rules v2 to v5. Frozen: installed phones play these.
    private static let switches: [Prayer] = [
        Prayer(id: "ward", name: "Ward", unlockLevel: 20, drain: 2, effect: .buff(.defence, percent: 30)),
        Prayer(id: "strength", name: "Strength", unlockLevel: 35, drain: 3, effect: .buff(.strength, percent: 25)),
        Prayer(id: "eagle_eye", name: "Eagle Eye", unlockLevel: 50, drain: 2, effect: .buff(.accuracy, percent: 15)),
        Prayer(id: "steady", name: "Steady", unlockLevel: 60, drain: 2, effect: .staminaRegen(bonus: 2)),
        Prayer(id: redemption, name: "Redemption", unlockLevel: 70, drain: 4, effect: .redemption)
    ]

    /// Rules v6. Decision 31 settles what each one does and that none changes a
    /// number. The levels, the Chi and the limits are Claude's choices for
    /// Ollie (22 December 2026) and all of them are here. Frozen with v6: a
    /// fight already open replays under these figures, so different ones need
    /// a new version of the rules.
    private static let cards: [Prayer] = [
        // Only against the heavy move now wound up.
        Prayer(id: stoneSkin, name: "Stone Skin", unlockLevel: 20, cost: 6, effect: .negatesHeavyMove),
        // Spent by the next attack, hit or miss.
        Prayer(id: ironGrip, name: "Iron Grip", unlockLevel: 35, cost: 2, effect: .readsHighestLifting),
        // Up to this much, one for one.
        Prayer(id: secondWind, name: "Second Wind", unlockLevel: 50, cost: 10, effect: .restoresHitPoints),
        // Once per enemy move.
        Prayer(id: quickening, name: "Quickening", unlockLevel: 60, cost: 8, effect: .grantsTurn),
        // Up to this much, one for one, either way, once a turn between the two cards.
        Prayer(id: temper, name: "Temper", unlockLevel: 70, cost: 2, effect: .trades)
    ]

    /// Every prayer any version has had, for the names and the wording scans.
    public static let everyVersion: [Prayer] = switches + cards

    public static func all(rules: CombatRules) -> [Prayer] {
        rules.prayersAreCards ? cards : switches
    }

    public static func prayer(_ id: PrayerID, rules: CombatRules) -> Prayer? {
        all(rules: rules).first { $0.id == id }
    }

    public static func unlocked(atLevel level: Int, rules: CombatRules) -> [Prayer] {
        all(rules: rules).filter { $0.unlockLevel <= level }
    }
}
