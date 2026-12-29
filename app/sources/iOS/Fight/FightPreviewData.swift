import IronroadCore

// `FightSession` is compiled into the app target directly from
// `app/sources/Shared/Orchestration`, so no orchestration module import is needed.
extension FightSession {
    /// A local fight for previews and the demo launch argument: no server, no
    /// seed issued, nothing recorded.
    static func preview(
        species: SpeciesID = "anvil",
        level: Int = 40,
        prayerLevel: Int = 40,
        revealState: RevealState = .encountered
    ) -> FightSession {
        var levels = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, level) })
        levels[.prayer] = prayerLevel
        let character = CombatStatistics.project(levelsBySkill: levels, weapon: nil)
        return preview(of: species, character: character, revealState: revealState)
    }

    /// The same against the player's own former self: heavy above, with legs
    /// that were left out, in leather and carrying a spear.
    static func previewFormerSelf() -> FightSession {
        var then = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 38) })
        for skill in [Skill.chest, .back, .shoulders, .biceps, .triceps] { then[skill] = 70 }
        for skill in [Skill.quads, .hamstrings, .glutes, .calves] { then[skill] = 14 }
        let former = FormerSelf(
            character: CombatStatistics.project(levelsBySkill: then, weapon: "ash_spear"), weapon: "ash_spear", armourDefence: 12,
            totalLevel: then.values.reduce(0, +), totalLevelNow: 40 * Skill.allCases.count,
            armour: ["body": "leather_jerkin", "legs": "leather_leggings", "feet": "wayfarer_boots"],
            levels: Dictionary(uniqueKeysWithValues: then.map { ($0.key.rawValue, $0.value) })
        )
        let now = Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, 40) })
        return preview(
            of: FormerSelf.speciesID, character: CombatStatistics.project(levelsBySkill: now, weapon: nil),
            revealState: .killedRepeatedly, formerSelf: former)
    }

    private static func preview(
        of species: SpeciesID, character: CombatStatistics, revealState: RevealState, formerSelf: FormerSelf? = nil
    ) -> FightSession {
        let input = FightInput(
            character: character, weapon: nil, armourDefence: 0,
            prayersUnlocked: PrayerRegistry.unlocked(atLevel: character.prayer, rules: .default).map(\.id),
            bag: [ItemStack(itemID: "stew", quantity: 3), ItemStack(itemID: "strength_draught", quantity: 1)],
            speciesID: species, seed: 4, rulesVersion: CombatRules.default.schemaVersion, formerSelf: formerSelf
        )
        let ticket = FightTicketPayload(
            fightID: 0, seed: SeedHex.encode(4), input: input,
            species: formerSelf?.species(rules: .default) ?? SpeciesRegistry.species(species)!
        )
        // The registry guarantees the species and the rules version is the default's.
        return try! FightSession(ticket: ticket, revealState: revealState)
    }
}
