import Testing

@testable import IronroadCore

@Suite("Item catalogue")
struct ItemCatalogTests {

    static let weapons = ItemCatalog.all.filter { $0.kind == .weapon }
    static let armour = ItemCatalog.all.filter { $0.kind == .armour }

    @Test("Every id is unique and every lookup round-trips")
    func uniqueIDs() {
        let ids = ItemCatalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        for item in ItemCatalog.all {
            #expect(ItemCatalog.item(item.id) == item)
        }
        #expect(ItemCatalog.item("no_such_item") == nil)
    }

    @Test("Every weapon carries exactly two moves of one type and names a lifting skill")
    func weaponsAreWellFormed() {
        for weapon in Self.weapons {
            #expect(weapon.moves.count == 2, "\(weapon.id.rawValue)")
            #expect(Set(weapon.moves.map(\.type)).count == 1, "\(weapon.id.rawValue)")
            #expect(weapon.slot == .weapon)
            #expect(weapon.requirement?.skill?.isLifting == true, "\(weapon.id.rawValue)")
        }
    }

    @Test("Every armour piece has defence and a worn slot; it asks for endurance, flexibility, prayer, any lifting skill or nothing, and a cape for its own")
    func armourIsWellFormed() {
        for piece in Self.armour {
            // Rope Sandals are worn for the Prayer XP alone.
            #expect(piece.defence > 0 || SkillGearRules.live.piece(piece.id) != nil, "\(piece.id.rawValue)")
            if let requirement = piece.requirement {
                // No single skill means any lifting skill will do.
                let allowed = ItemCatalog.armourRequirementSkills(for: piece.id)
                #expect(requirement.skill.map(allowed.contains) ?? true, "\(piece.id.rawValue)")
            }
            #expect(piece.slot != nil && piece.slot != .weapon)
        }
    }

    @Test("Weapon requirements spread across skills")
    func weaponSpread() {
        var counts: [Skill: Int] = [:]
        for weapon in Self.weapons {
            counts[weapon.requirement!.skill!, default: 0] += 1
        }
        let share = ItemCatalog.maximumWeaponRequirementSharePercent
        for (skill, count) in counts {
            #expect(count * 100 <= Self.weapons.count * share, "\(skill.rawValue) carries \(count) of \(Self.weapons.count)")
        }
    }

    @Test("No armour set asks one skill for every piece, but the Prayer outfits; a lifting outfit asks for any of them")
    func setsSpread() {
        let sets = Dictionary(grouping: Self.armour.filter { $0.setID != nil }, by: { $0.setID! })
        #expect(!sets.isEmpty)
        for (setID, pieces) in sets {
            if pieces.allSatisfy({ $0.requirement != nil && $0.requirement?.skill == nil }) { continue }
            let skills = Set(pieces.compactMap { $0.requirement?.skill })
            // Only Prayer opens the gear that raises it (24 September 2026).
            if skills == [.prayer], SkillGearRules.live.outfits.contains(where: { $0.setID == setID }) { continue }
            #expect(skills.count >= 2, "set \(setID) names only \(skills)")
        }
    }

    @Test("A requirement gates equipping and nothing else")
    func canEquip() {
        let maul = ItemCatalog.item("iron_maul")!
        var levels: [Skill: Int] = [.back: 24]
        #expect(!ItemCatalog.canEquip(maul, levelsBySkill: levels))
        levels[.back] = 25
        #expect(ItemCatalog.canEquip(maul, levelsBySkill: levels))
        let bread = ItemCatalog.item("bread")!
        #expect(ItemCatalog.canEquip(bread, levelsBySkill: [:]))
    }

    @Test("The Barbell is ledger-side and wieldable at level one; the session drop table's content is ledger-side too")
    func barbellBridge() {
        let ledgerSide = ItemCatalog.all.filter(\.ledgerSide)
        let barbell = ledgerSide.first { $0.id == "ironbound_barbell" }
        #expect(barbell?.requirement == EquipRequirement(skill: .chest, level: 1))
        #expect(barbell?.id.rawValue == EquipmentItemID.ironboundBarbell.rawValue)
        #expect(Set(ledgerSide.map(\.id.rawValue)) == Set([
            "ironbound_barbell",
            "preservation_potion", "bonus_xp_potion",
            "lamp_lesser", "lamp_standard", "lamp_greater", "lamp_radiant",
            "fragment_iron_frame", "fragment_ash_icons", "fragment_moor_palette",
            "whey_shake", "creatine_shake", "whey_lump", "creatine_salts",
            "fortified_whey_shake", "fortified_creatine_shake",
            // Found by training and used on a skill. It does nothing in a fight.
            "whetstone"
        ]))
    }

    @Test("Unarmed moves come from the rules")
    func unarmed() {
        let moves = ItemCatalog.unarmedMoves(rules: .default)
        #expect(moves.count == 2)
        #expect(moves.allSatisfy { $0.power == CombatRules.default.unarmedPower && $0.type == .crush })
    }

    @Test("Food heals, potions buff, coins are coins, lamps and fragments are ledger-side")
    func consumables() {
        for item in ItemCatalog.all {
            switch item.kind {
            case .food: #expect(item.heals > 0 && item.potion == nil)
            case .potion:
                // A fight-side potion buffs and is never ledger-side; the
                // session drop table's Bonus XP and Preservation potions are
                // ledger-side and carry no fight effect at all.
                if item.ledgerSide {
                    #expect(item.potion == nil && item.potionPercent == 0 && item.heals == 0)
                } else {
                    #expect(item.potion != nil && item.potionPercent > 0 && item.heals == 0)
                }
            case .coin: #expect(item.id == ItemCatalog.coins && item.sellPrice == 1)
            case .weapon, .armour, .cosmetic, .junk: #expect(item.heals == 0 && item.potion == nil)
            case .lamp, .whetstone, .fragment, .ingredient:
                #expect(item.ledgerSide && item.heals == 0 && item.potion == nil)
            }
        }
    }

    /// The four Armoury weapons that need no new rules (design/items/approved/
    /// armoury-v1/balance-draft/catalogue.json; sell prices from the item
    /// concepts document). They drop from workouts, never from the shop.
    @Test("The four Armoury weapons carry the approved numbers and stay out of the shop")
    func armouryWeapons() throws {
        let expected: [(id: String, name: String, skill: Skill, level: Int, sell: Int, type: DamageType, moves: [WeaponMove])] = [
            ("stack_pin_dirk", "Stack-Pin Dirk", .forearms, 5, 10, .pierce, [
                WeaponMove(name: "Stab", power: 8, type: .pierce, staminaCost: 1),
                WeaponMove(name: "Pin", power: 10, type: .pierce, staminaCost: 2)]),
            ("plate_flail", "Plate Flail", .forearms, 15, 45, .crush, [
                WeaponMove(name: "Whirl", power: 11, type: .crush, staminaCost: 1),
                WeaponMove(name: "Flail", power: 13, type: .crush, staminaCost: 2, staggerPercent: 20)]),
            ("braemar_hammer", "Braemar Hammer", .triceps, 30, 180, .crush, [
                WeaponMove(name: "Spin", power: 15, type: .crush, staminaCost: 1),
                WeaponMove(name: "Release", power: 19, type: .crush, staminaCost: 2, staggerPercent: 20)]),
            ("fellrunners_spear", "Fellrunner's Spear", .calves, 70, 800, .pierce, [
                WeaponMove(name: "Long Stride", power: 29, type: .pierce, staminaCost: 1),
                WeaponMove(name: "Downhill Charge", power: 34, type: .pierce, staminaCost: 2)])
        ]
        for row in expected {
            let item = try #require(ItemCatalog.item(ItemID(rawValue: row.id)))
            #expect(item.name == row.name)
            #expect(item.kind == .weapon && item.slot == .weapon)
            #expect(item.requirement == EquipRequirement(skill: row.skill, level: row.level))
            #expect(item.sellPrice == row.sell)
            #expect(item.moves == row.moves)
            #expect(!item.ledgerSide && !item.twoHanded && !item.soldInShop)
            #expect(item.assetName == "Item_\(row.id)")
        }
    }

    /// The server can give something that a build in use has never heard of.
    @Test("An item newer than the app is named by its id, in words")
    func names() {
        #expect(ItemCatalog.name(of: "bread") == "Bread")
        #expect(ItemCatalog.name(of: "fragment_iron_frame") == "Iron Frame Fragment")
        #expect(ItemCatalog.name(of: "moon_draught") == "Moon Draught")
    }

    /// `ItemCatalogFixtureTests` holds every shipped weapon to its own grip:
    /// of those, only the Barbell fills both hands.
    @Test("The Ironbound Barbell is two-handed, and the lookup answers with each item's own row")
    func twoHandedWeapons() {
        #expect(ItemCatalog.isTwoHanded("ironbound_barbell"))
        #expect(!ItemCatalog.isTwoHanded("iron_maul"))
        for item in ItemCatalog.all {
            #expect(ItemCatalog.isTwoHanded(item.id) == item.twoHanded, "\(item.id.rawValue)")
        }
        #expect(!ItemCatalog.isTwoHanded("no_such_item"))
    }

    @Test("Every weapon's second attack costs at least its first, and the unarmed moves carry the rules' costs")
    func moveCosts() {
        for item in ItemCatalog.all where item.kind == .weapon {
            #expect(item.moves.count == 2, "\(item.id.rawValue)")
            #expect(item.moves[0].staminaCost == ItemCatalog.firstMoveStaminaCost, "\(item.id.rawValue)")
            #expect(item.moves[1].staminaCost == ItemCatalog.secondMoveStaminaCost, "\(item.id.rawValue)")
            #expect(item.moves.allSatisfy { (0...100).contains($0.staggerPercent) }, "\(item.id.rawValue)")
        }
        #expect(ItemCatalog.item("iron_maul")!.moves[1].staggerPercent > 0)
        let rules = CombatRules.default
        let unarmed = ItemCatalog.unarmedMoves(rules: rules)
        #expect(unarmed.map(\.staminaCost) == [rules.punchStaminaCost, rules.kickStaminaCost])
        #expect(unarmed.map(\.staggerPercent) == [0, rules.kickStaggerChancePercent])
    }
}
