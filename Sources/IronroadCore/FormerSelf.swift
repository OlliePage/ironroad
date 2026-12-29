import Foundation

/// The traveller as they were 90 days ago, met once in each region as a boss
/// (`docs/superpowers/specs/2026-12-28-former-self-design.md`).
///
/// A snapshot, like everything else a fight reads: it is taken when the fight
/// opens and kept in the fight's own input, so a replay never goes back to the
/// history it came from. It carries no date (spec invariant 22), only what the
/// levels and the gear of that day came to.
public struct FormerSelf: Codable, Sendable, Equatable {
    /// The numbers of that day, projected exactly as a character's are now.
    public let character: CombatStatistics
    /// Nil fought with Punch and Kick.
    public let weapon: ItemID?
    /// The sum of the armour worn that day.
    public let armourDefence: Int
    /// The total level then, and the player's when the two met. Neither is read
    /// by the fight: they are the score it is remembered by.
    public let totalLevel: Int
    public let totalLevelNow: Int
    /// The armour of that day by the slot it was worn in, and the level of each
    /// skill by its name: what it is drawn in, and the body it is drawn with.
    /// The fight reads neither. Nil in a fight opened before they were kept.
    ///
    /// The keys are plain words because both ends must write a fight's input
    /// alike for its fingerprint: a dictionary with any other key is written as
    /// a list, in whatever order it happens to be in.
    public let armour: [String: ItemID]?
    public let levels: [String: Int]?

    public init(
        character: CombatStatistics, weapon: ItemID?, armourDefence: Int, totalLevel: Int, totalLevelNow: Int,
        armour: [String: ItemID]? = nil, levels: [String: Int]? = nil
    ) {
        self.character = character
        self.weapon = weapon
        self.armourDefence = armourDefence
        self.totalLevel = totalLevel
        self.totalLevelNow = totalLevelNow
        self.armour = armour
        self.levels = levels
    }

    // MARK: What it looks like

    /// The body those levels had made, and not today's.
    public var body: AvatarChannels? {
        levels.map { levels in
            AvatarChannels(levels: levels.reduce(into: [:]) { known, level in
                if let skill = Skill(rawValue: level.key) { known[skill] = level.value }
            })
        }
    }

    /// Everything it had on, with the weapon in its hand, slot by slot.
    public var kit: [ItemID]? {
        armour.map { armour in armour.sorted { $0.key < $1.key }.map(\.value) + [weapon].compactMap(\.self) }
    }

    /// How wild the winner's party is, from 0 to 1, as `RaceResult.joy` is for a
    /// race. All of it from three levels a skill between them, either way.
    public var joy: Double {
        min(1, 0.25 + 0.75 * Double(abs(totalLevel - totalLevelNow)) / Double(3 * Skill.allCases.count))
    }

    /// How far back it stands.
    public static let daysBack = 90

    /// The first moment what a player wore is known for certain: the day after
    /// migration v83 began the record of it, on 23 December 2026. A former self
    /// from before then would wear a guess, so there is none: the first can be
    /// met on 24 March 2027.
    public static let gearKnownFrom = Date(timeIntervalSince1970: 1_798_070_400)

    /// The day a player met at `date` is measured against, or nil when what
    /// they wore then is not known.
    public static func day(before date: Date) -> Date? {
        let then = date.addingTimeInterval(-Double(daysBack) * 86_400)
        return then >= gearKnownFrom ? then : nil
    }

    // MARK: As an opponent

    /// Not in `SpeciesRegistry`: what it is depends on whose it is.
    public static let speciesID: SpeciesID = "former_self"
    static let name = "Your Former Self"
    static let kind = "Traveller"
    static let tell = "It draws breath the way you do."

    /// The opponent this makes, at the full strength of that day: its hit
    /// points, accuracy, defence and armour, and all its Stamina could do. No
    /// type is worth more or less against it.
    ///
    /// A player attacks as often as Stamina allows and an enemy once a turn, so
    /// each of its blows is every attack its Stamina pays for in that turn,
    /// made as one. It opens with the whole pool, as a player can, and strikes
    /// with what comes back every turn after. Two exact equals are then an even
    /// fight, and whoever has the more levels wins most of them.
    public func species(rules: CombatRules) -> Species {
        let attacks = FightHand.attackMoves(weapon: weapon, rules: rules)
        let figures = attacks.indices.map { index -> Int in
            guard let own = character.maxHitByAttack, own.indices.contains(index) else { return character.maxHit }
            return own[index]
        }
        // What an attack is worth for the Stamina it takes. The first of equals.
        let worth = attacks.indices.map { index -> Int in
            let scaled = attacks[index].power * (100 + figures[index] * rules.maxHitScalePercent)
            return scaled / max(1, attacks[index].staminaCost)
        }
        let best = worth.firstIndex(of: worth.max() ?? 0) ?? 0
        let attack = attacks[best]
        func blow(stamina: Int, tell: String?) -> EnemyMove {
            EnemyMove(name: attack.name, power: attack.power * stamina / max(1, attack.staminaCost),
                      tell: tell, maxHit: figures[best])
        }
        let moves = [
            blow(stamina: character.stamina, tell: Self.tell), blow(stamina: character.staminaRegen, tell: nil)
        ]
        let lean: Lean
        if character.maxHit >= character.accuracy && character.maxHit >= character.defence {
            lean = .maxHit
        } else {
            lean = character.accuracy >= character.defence ? .accuracy : .defence
        }
        let species = Species(
            id: Self.speciesID, name: Self.name, kind: Self.kind, tier: tier, biomes: [],
            lean: lean, weakness: nil, resistances: [],
            maxHit: character.maxHit, accuracy: character.accuracy, defence: character.defence,
            hitPoints: character.hitPoints, moves: moves, pattern: .heaviestFirst,
            escapeThreshold: character.escape, art: "boss_former_self",
            drops: DropTable(coinsMinimum: 0, coinsMaximum: 0, entries: []), isBoss: true,
            armourDefence: armourDefence
        )
        return rules.creatureStrength?.meeting(self, as: species, rules: rules) ?? species
    }

    /// The tier whose `pursuitRating` is nearest its own Endurance, which is
    /// what getting away from it should be measured against. Never shown.
    private var tier: Int {
        switch character.escape {
        case ..<33: 1
        case ..<58: 2
        default: 3
        }
    }
}

/// One meeting with a former self, however it ended: the bestiary keeps the
/// losses and the ones walked past beside the wins.
public struct FormerSelfRecordPayload: Codable, Sendable, Equatable {
    public enum Ending: String, Codable, Sendable, CaseIterable {
        case won, lost, fled, walkedPast
    }

    public let ending: Ending
    public let totalLevel: Int
    public let totalLevelNow: Int
    /// When the fight ended, or when the one walked past was met.
    public let date: Date

    public init(ending: Ending, totalLevel: Int, totalLevelNow: Int, date: Date) {
        self.ending = ending
        self.totalLevel = totalLevel
        self.totalLevelNow = totalLevelNow
        self.date = date
    }
}
