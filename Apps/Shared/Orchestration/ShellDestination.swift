import Foundation

/// Every place the phone shell can show.
///
/// Every tab opens a panel. `map` opens the parchment chart; the journey
/// beneath the panels has no selected destination.
public enum ShellDestination: String, CaseIterable, Identifiable, Sendable {
    case map
    case home
    case skills
    case adventureLog
    case quests
    case inventory
    case wornEquipment
    case bag
    case settings
    case wiki

    public var id: Self { self }

    public var title: String {
        switch self {
        case .map: "Map"
        case .home: "Home"
        case .skills: "Skills"
        case .adventureLog: "Adventure Log"
        case .quests: "Quests"
        case .inventory: "Inventory"
        case .wornEquipment: "Worn Equipment"
        case .bag: "Bag"
        case .settings: "Settings"
        case .wiki: "Wiki"
        }
    }

    public var compactTitle: String {
        switch self {
        case .adventureLog: "LOG"
        case .wornEquipment: "EQUIPMENT"
        default: title.uppercased()
        }
    }

    public var navigationAssetName: String {
        switch self {
        case .map: "NavMap"
        case .home: "NavHome"
        case .skills: "NavSkills"
        case .adventureLog: "NavLog"
        case .quests: "NavQuests"
        case .inventory: "NavInventory"
        case .wornEquipment: "NavEquipment"
        // The pack glyph; the Inventory tile is folded away whenever Bag
        // shows, so the icon never appears twice.
        case .bag: "NavInventory"
        case .settings: "NavSettings"
        case .wiki: "NavWiki"
        }
    }

    public var accessibilityIDComponent: String {
        switch self {
        case .map: "map"
        case .home: "home"
        case .skills: "skills"
        case .adventureLog: "adventure-log"
        case .quests: "quests"
        case .inventory: "inventory"
        case .wornEquipment: "worn-equipment"
        case .bag: "bag"
        case .settings: "settings"
        case .wiki: "wiki"
        }
    }

    /// Deterministic seed for the stone texture on this destination's button.
    public var seed: UInt64 {
        UInt64(Self.allCases.firstIndex(of: self) ?? 0) + 2_000
    }

    public var opensFromTop: Bool { Self.topRow.contains(self) }

    public static let topRow: [ShellDestination] = [
        .skills, .quests, .inventory, .wornEquipment, .wiki
    ]

    public static let bottomRow: [ShellDestination] = [
        .map, .home, .adventureLog, .settings
    ]

    /// Wiki is currently phone-only. Keep the Watch's established destinations
    /// unchanged; map movement and the fight-only bag also belong to iPhone.
    public static var watchDestinations: [ShellDestination] {
        allCases.filter { $0 != .map && $0 != .bag && $0 != .wiki }
    }

    /// During a fight there is nowhere to go, and the bag is the one thing
    /// the player reaches for, so the Map tile becomes the Bag tile.
    public static func bottomRow(inFight: Bool) -> [ShellDestination] {
        inFight ? [.bag, .home, .adventureLog, .settings] : bottomRow
    }
}
