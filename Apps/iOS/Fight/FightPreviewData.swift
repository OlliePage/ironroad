import IronroadCore

// `FightSession` is compiled into the app target directly from
// `Apps/Shared/Orchestration`, so no orchestration module import is needed.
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
        let input = FightInput(
            character: character, weapon: nil, armourDefence: 0,
            prayersUnlocked: PrayerRegistry.unlocked(atLevel: character.prayer, rules: .default).map(\.id),
            bag: [ItemStack(itemID: "stew", quantity: 3), ItemStack(itemID: "strength_draught", quantity: 1)],
            speciesID: species, seed: 4, rulesVersion: CombatRules.default.schemaVersion
        )
        let ticket = FightTicketPayload(
            fightID: 0, seed: SeedHex.encode(4), input: input,
            species: SpeciesRegistry.species(species)!
        )
        // The registry guarantees the species and the rules version is the default's.
        return try! FightSession(ticket: ticket, revealState: revealState)
    }
}
