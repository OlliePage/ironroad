import Foundation

/// The item content, read from the compiled content file
/// (`game/content/ironroad-content.sqlite`; edit it there, not here). Weapons name
/// a lifting skill because they feed max hit; armour names endurance or
/// flexibility because it feeds defence. That is RuneScape's own mapping, plus
/// Prayer for some armour. `ContentChecker` and `ItemCatalogTests` both hold it;
/// the spread rule is in the tests alone.
public enum ItemCatalog {
    public static let coins: ItemID = "coins"
    public static let maximumWeaponRequirementSharePercent = 25
    /// A weapon's first attack is its cheap one and its second its dear one.
    public static let firstMoveStaminaCost = 1
    public static let secondMoveStaminaCost = 2
    /// What armour may ask for. Prayer is the exception Ollie allowed on
    /// 24 September 2026, for the prayer outfits and the holy books.
    static let armourRequirementSkills: [Skill] = [.endurance, .flexibility, .prayer]

    /// The same for one piece. A cape for a skill asks for that skill, so one
    /// of them asks for Chest (`SkillCapes`).
    static func armourRequirementSkills(for id: ItemID) -> [Skill] {
        guard let skill = SkillCapes.skill(of: id), !armourRequirementSkills.contains(skill) else { return armourRequirementSkills }
        return armourRequirementSkills + [skill]
    }

    // Rationale the old Swift list carried, now that its values are rows:
    // - Lamps and ledger-side potions sell for 0: a lamp is XP, not coins, so
    //   a zero price keeps it out of the bag's sell-price ordering on death.
    //   Lamps are rubbed into granted XP (`LampSpend`); fragments collect
    //   into `FragmentSets`. Lamps, the Bonus XP and Preservation potions and
    //   fragments are the session drop table's content (`it-drop-table`), all
    //   ledger-side: never a fight drop, never a hand card.
    // - A fragment carries no `setID`; the fragment-to-set mapping lives once,
    //   in `FragmentSets`, and `ItemDefinition.setID` is armour's own grouping.
    // - A ledger-side potion has no fight-side effect, so `potion` is nil and
    //   `FightHand.cards` never turns it into a card.
    // - Cosmetics have no requirement or defence and a nominal sell price.
    //   Armour exists only in the head, body and legs slots, so a cosmetic
    //   worn there takes the armour off: it trades the armour's defence for
    //   the look rather than layering over it (it-diaries, 23 Sep 2026).
    // - The visitor and diary cosmetics are paid once each, never rolled by
    //   any drop table: the six random-event visitors' signature pieces on a
    //   completed visit (`RandomEventVisitors`, `it-random-events`), the
    //   seven diaries' Elite pieces on claiming that tier (`it-diaries`, the
    //   content file's `diary_reward` table). Their names are placeholders;
    //   art is owed to `it-cosmetics`, as every catalogue item's is.
    // - The Ironbound Barbell is the first vertical slice's weapon, bridged:
    //   its XP boost lives on `EquipmentCatalog`, and here it is a crush
    //   weapon anyone can wield (level one). It is the one weapon with
    //   `ledger_side` set, because it touches the XP ledger, so the shop
    //   never stocks it and no fight drops it.
    // - The approved equipment pilot fills three unused worn slots (feet,
    //   shield, neck). Its artwork id and game item id coincide except for
    //   the amulet's compact icon revision, which remains the same gameplay
    //   item: `road_amulet`'s `asset_name` is `Item_road_amulet_compact` on
    //   purpose, so do not "correct" it to `Item_road_amulet`.
    // - Bare "plate"/"plates" are ordinary English (coordinator ruling), so
    //   the plate set's names need no rewording.

    public static func definitions(items: [ItemRow], moves: [ItemMoveRow]) -> [ItemDefinition] {
        details(items: items, moves: moves).map(\.item)
    }

    /// The catalogue as the content file's `item` and `item_move` tables
    /// hold it. An unknown kind, slot, skill, potion, damage type, log group
    /// or rarity traps naming the row: `ContentChecker` reports the same
    /// mistakes as a readable list, but it reads `ItemCatalog.all` for its
    /// known item ids, so this initialiser cannot call it without recursing
    /// into a static that is still initialising.
    static func details(items: [ItemRow], moves: [ItemMoveRow]) -> [ItemDetails] {
        let movesByItem = Dictionary(grouping: moves, by: \.itemID)
        return items.sorted { $0.position != $1.position ? $0.position < $1.position : $0.id < $1.id }
            .map { row in
                func decoded<Value: RawRepresentable>(_ cell: String, _ column: String, as _: Value.Type) -> Value
                where Value.RawValue == String {
                    guard let value = Value(rawValue: cell) else {
                        preconditionFailure("ItemCatalog: item '\(row.id)' has an unknown \(column) '\(cell)'")
                    }
                    return value
                }
                guard let kind = ItemKind(rawValue: row.kind) else {
                    preconditionFailure("ItemCatalog: item '\(row.id)' has an unknown kind '\(row.kind)'")
                }
                let requirement: EquipRequirement? = {
                    guard let skill = row.requirementSkill, let level = row.requirementLevel else { return nil }
                    guard let requirement = EquipRequirement(contentSkill: skill, level: level) else {
                        preconditionFailure("ItemCatalog: item '\(row.id)' has an unknown requirement skill '\(skill)'")
                    }
                    return requirement
                }()
                let itemMoves = (movesByItem[row.id] ?? []).sorted { $0.position < $1.position }.map { move in
                    guard let type = DamageType(rawValue: move.damageType) else {
                        preconditionFailure(
                            "ItemCatalog: item '\(row.id)' move '\(move.name)' "
                                + "has an unknown damage type '\(move.damageType)'")
                    }
                    return WeaponMove(name: move.name, power: move.power, type: type,
                                      staminaCost: move.staminaCost, staggerPercent: move.staggerPercent)
                }
                let item = ItemDefinition(
                    id: ItemID(rawValue: row.id), name: row.name, kind: kind,
                    slot: row.slot.map { decoded($0, "slot", as: WornSlot.self) },
                    requirement: requirement, setID: row.setID, moves: itemMoves,
                    defence: row.defence, heals: row.heals,
                    potion: row.potion.map { decoded($0, "potion", as: PotionEffect.self) },
                    potionPercent: row.potionPercent, sellPrice: row.sellPrice, ledgerSide: row.ledgerSide,
                    assetName: row.assetName, twoHanded: row.twoHanded, soldInShop: row.soldInShop
                )
                return ItemDetails(
                    item: item,
                    damageSkills: ContentList.split(row.damageSkills).map { decoded($0, "damage skill", as: Skill.self) },
                    logGroup: row.logGroup.map { decoded($0, "log group", as: ItemLogGroup.self) },
                    logWhenFound: row.logWhenFound, examine: row.examine,
                    rarity: row.rarity.map { decoded($0, "rarity", as: ItemRarity.self) },
                    sellThousandths: row.sellThousandths
                )
            }
    }

    public static let all: [ItemDefinition] = allDetails.map(\.item)

    /// Decoded once from the compiled content, the way `DiaryCatalogue.builtIn`
    /// is, and without `ContentChecker` (see `details(items:moves:)`). The
    /// content is over a megabyte, so whatever reads an item's row takes it
    /// from here, and only the items are kept.
    static let allDetails: [ItemDetails] = {
        guard let data = BuiltInContent.json.data(using: .utf8) else {
            preconditionFailure("ItemCatalog.all: BuiltInContent.json is not valid UTF-8")
        }
        do {
            let document = try JSONDecoder().decode(ContentDocument.self, from: data)
            return details(items: document.items, moves: document.itemMoves)
        } catch {
            preconditionFailure("ItemCatalog.all: BuiltInContent.json failed to decode: \(error)")
        }
    }()

    private static let byID: [ItemID: ItemDefinition] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    private static let detailsByID: [ItemID: ItemDetails] =
        Dictionary(uniqueKeysWithValues: allDetails.map { ($0.item.id, $0) })

    public static func item(_ id: ItemID) -> ItemDefinition? {
        byID[id]
    }

    /// The name to show for any item the server can list. One that is newer
    /// than this app is named by its id, in words.
    public static func name(of id: ItemID) -> String {
        item(id)?.name ?? id.rawValue.replacingOccurrences(of: "_", with: " ").capitalized
    }

    /// "2 × Stew, Bread": several things in one line, in the order given.
    public static func names(of stacks: [ItemStack]) -> String {
        stacks.map { $0.quantity == 1 ? name(of: $0.itemID) : "\($0.quantity) × \(name(of: $0.itemID))" }
            .joined(separator: ", ")
    }

    static func details(of id: ItemID) -> ItemDetails? {
        detailsByID[id]
    }

    /// Nil for an unknown id, and for an item whose `rarity` is blank:
    /// `ItemRarity` says what a blank means.
    public static func rarity(of id: ItemID) -> ItemRarity? {
        details(of: id)?.rarity
    }

    /// False for an unknown id, matching `ItemDefinition.twoHanded`'s own
    /// default. The phone bridges an `EquipmentItemID`'s raw string straight
    /// into an `ItemID` to call this (see `ItemCatalogTests.barbellBridge`).
    public static func isTwoHanded(_ id: ItemID) -> Bool {
        item(id)?.twoHanded ?? false
    }

    /// Punch and Kick, every character's attacks. Kick costs more and can stagger.
    public static func unarmedMoves(rules: CombatRules) -> [WeaponMove] {
        [
            WeaponMove(name: "Punch", power: rules.unarmedPower, type: .crush,
                       staminaCost: rules.punchStaminaCost),
            WeaponMove(name: "Kick", power: rules.unarmedPower, type: .crush,
                       staminaCost: rules.kickStaminaCost, staggerPercent: rules.kickStaggerChancePercent)
        ]
    }

    /// True when the item has no requirement or the named skill (any lifting
    /// skill, for an outfit piece) is at least the named level. A missing
    /// skill counts as level one.
    public static func canEquip(_ item: ItemDefinition, levelsBySkill: [Skill: Int]) -> Bool {
        item.requirement?.isMet(by: levelsBySkill) ?? true
    }
}
