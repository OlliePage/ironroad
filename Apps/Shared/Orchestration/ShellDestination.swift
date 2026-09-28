import Foundation
import IronroadCore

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
        // Renamed from "Quests" to "Notice Board" 27 Sep 2026 (decision
        // record docs/product/2026-09-22-collections-achievements-and-quests.md)
        // so "quest" stays free for a multi-step storyline, then to
        // "Challenges" 28 Sep 2026 (Ollie): the tab holds one-off challenges
        // (visitors, the achievement diaries) and the shorter name fits small
        // screens. The identifiers below (`.quests`, `NavQuests`,
        // `accessibilityIDComponent`) are unchanged.
        case .quests: "Challenges"
        case .inventory: "Inventory"
        case .wornEquipment: "Worn Equipment"
        // Player-facing word is "inventory", never "bag" (Ollie, 28 Sep 2026).
        case .bag: "Inventory"
        case .settings: "Settings"
        case .wiki: "Wiki"
        }
    }

    public var compactTitle: String {
        switch self {
        case .adventureLog: "LOG"
        case .quests: "CHALLENGES"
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

    /// Registers every tab and hint's title under `shellDestinations`, the
    /// same way `FightCopy.registerDisplayStrings()` registers the fight's
    /// lines, so `DisplayCopyRegistryTests`-style coverage can check the
    /// Challenges rename against the app-wide speech rule.
    public static func registerDisplayStrings() {
        DisplayCopyRegistry.register(context: "shellDestinations") {
            allCases.map(\.title) + allCases.map(\.compactTitle)
        }
    }
}
