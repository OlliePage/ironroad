import Testing

@testable import IronroadCore

@Suite("Damage skills")
struct DamageSkillsTests {
    static let weapons = ItemCatalog.all.filter { $0.kind == .weapon }

    @Test("Every weapon in the catalogue has a row, and every row is a catalogue weapon")
    func coversTheCatalogue() {
        #expect(Set(DamageSkills.byWeapon.keys) == Set(Self.weapons.map(\.id)))
    }

    @Test("Every attack reads one or more distinct lifting skills")
    func liftingOnly() {
        let rows = Array(DamageSkills.byWeapon.values) + DamageSkills.unarmed
        for skills in rows {
            #expect(!skills.isEmpty)
            #expect(Set(skills).count == skills.count, "\(skills)")
            #expect(skills.allSatisfy { Skill.lifting.contains($0) }, "\(skills)")
        }
    }

    @Test("Decision 18's maul and blade read exactly what it names")
    func decisionEighteen() {
        #expect(DamageSkills.byWeapon["iron_maul"] == [.back, .shoulders])
        #expect(DamageSkills.byWeapon["quarry_blade"] == [.forearms, .triceps])
        #expect(DamageSkills.byWeapon["abbot_blade"] == [.forearms, .triceps])
    }

    @Test("Bare hands: Punch reads chest and triceps, Kick quads and glutes (A6)")
    func nakedHand() {
        #expect(ItemCatalog.unarmedMoves(rules: .default).map(\.name) == ["Punch", "Kick"])
        #expect(DamageSkills.forAttacks(weapon: nil) == [[.chest, .triceps], [.quads, .glutes]])
    }

    @Test("A weapon's every attack reads the weapon's skills, one list per card")
    func perAttack() throws {
        for weapon in Self.weapons {
            let attacks = try #require(DamageSkills.forAttacks(weapon: weapon.id))
            #expect(attacks.count == weapon.moves.count, "\(weapon.id.rawValue)")
            #expect(attacks.allSatisfy { $0 == DamageSkills.byWeapon[weapon.id] }, "\(weapon.id.rawValue)")
        }
        #expect(DamageSkills.forAttacks(weapon: "no_such_weapon") == nil)
    }
}
