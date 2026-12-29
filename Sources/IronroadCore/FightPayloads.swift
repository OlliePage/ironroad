import Foundation

/// Seeds travel as sixteen lowercase hex digits, the world contract's form.
public enum SeedHex {
    public static func encode(_ seed: UInt64) -> String {
        let hex = String(seed, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }

    public static func decode(_ text: String) -> UInt64? {
        guard text.count == 16,
              text.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else { return nil }
        return UInt64(text, radix: 16)
    }
}

public struct FightOpenRequest: Codable, Sendable, Equatable {
    public let speciesID: String
    /// The leg the card opened on. A walk may stop for a wild encounter well
    /// short of where it was paid to, and only the phone knows it has. It is
    /// where a lost fight leaves the pile. Optional on the wire: an older
    /// phone sends none, and the fight is then where the traveller stands.
    public let leg: Int?

    public init(speciesID: String, leg: Int? = nil) {
        self.speciesID = speciesID
        self.leg = leg
    }
}

public struct FightTicketPayload: Codable, Sendable, Equatable {
    public let fightID: Int64
    public let seed: String
    public let input: FightInput
    public let species: Species
    /// Every play of it the server holds, which is where any device takes it
    /// up. Optional on the wire: an older server keeps none.
    public let plays: [FightPlay]?
    /// When it is lost if it is still open. Optional for the same reason; nil
    /// also for a fight opened before there was such a time.
    public let lostAt: Date?

    public init(
        fightID: Int64, seed: String, input: FightInput, species: Species,
        plays: [FightPlay]? = nil, lostAt: Date? = nil
    ) {
        self.fightID = fightID
        self.seed = seed
        self.input = input
        self.species = species
        self.plays = plays
        self.lostAt = lostAt
    }

    public func holding(_ plays: [FightPlay]) -> Self {
        Self(fightID: fightID, seed: seed, input: input, species: species, plays: plays, lostAt: lostAt)
    }
}

/// A fight nobody comes back to is not put off for ever.
public enum OpenFight {
    /// Counted from when it was opened, whatever has been played since.
    public static let daysUntilLost = 7

    public static func lostAt(openedAt: Date) -> Date {
        openedAt.addingTimeInterval(Double(daysUntilLost) * 86_400)
    }
}

/// `PUT /fights/{id}/turns`, both ways. The phone sends every play of the
/// fight so far, and hears every play the server now holds. A play's place in
/// the list is its number, so nothing is kept twice or out of order. Where the
/// two lists part, the server's stands and nothing is written.
public struct FightTurnsPayload: Codable, Sendable, Equatable {
    public let plays: [FightPlay]

    public init(plays: [FightPlay]) { self.plays = plays }
}

/// The encounter card before the player commits (invariant 9): the species
/// beside the character's numbers and weapon as a fight would snapshot them
/// now. It carries no seed, because issuing a seed opens an encounter
/// (decision 10) and pressing Fight is the commitment.
public struct FightPreviewPayload: Codable, Sendable, Equatable {
    public let species: Species
    public let character: CombatStatistics
    public let weapon: ItemID?
    /// What `open` would snapshot into `FightInput.rulesVersion` right now, so
    /// the card's Flee lock line reads the same rules a real fight would
    /// (`Flee.locked`/`Flee.unlockLevel`) without opening one to find out.
    public let rulesVersion: Int
    /// Present when the card is the player's former self.
    public let formerSelf: FormerSelf?

    public init(
        species: Species, character: CombatStatistics, weapon: ItemID?, rulesVersion: Int, formerSelf: FormerSelf? = nil
    ) {
        self.species = species
        self.character = character
        self.weapon = weapon
        self.rulesVersion = rulesVersion
        self.formerSelf = formerSelf
    }

    private enum CodingKeys: String, CodingKey {
        case species, character, weapon, rulesVersion, formerSelf
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        species = try container.decode(Species.self, forKey: .species)
        character = try container.decode(CombatStatistics.self, forKey: .character)
        weapon = try container.decodeIfPresent(ItemID.self, forKey: .weapon)
        // Servers predating v4 omit the version from their seedless preview.
        // v2 and v3 share the same Flee lock and odds, so v3 displays either
        // legacy preview correctly. Actual play always uses the ticket's
        // explicit version; this fallback never chooses a replay's rules.
        rulesVersion = try container.decodeIfPresent(Int.self, forKey: .rulesVersion)
            ?? CombatRules.v3.schemaVersion
        formerSelf = try container.decodeIfPresent(FormerSelf.self, forKey: .formerSelf)
    }
}

public struct FightSubmitRequest: Codable, Sendable, Equatable {
    public let plays: [FightPlay]
    public let fingerprint: String

    public init(plays: [FightPlay], fingerprint: String) {
        self.plays = plays
        self.fingerprint = fingerprint
    }
}

public struct WornItemPayload: Codable, Sendable, Equatable {
    public let slot: String
    public let itemID: String

    public init(slot: String, itemID: String) {
        self.slot = slot
        self.itemID = itemID
    }
}

public struct BagPayload: Codable, Sendable, Equatable {
    public let stacks: [ItemStack]
    public let worn: [WornItemPayload]
    public let coins: Int
    /// False for older servers and while workout ingredients are unavailable.
    public let mixingAvailable: Bool
    /// What the worn outfit multiplies lifting XP by right now: 1 with none on,
    /// nil from a server that does not count outfits.
    public let liftingXPMultiplier: Double?
    /// What the worn Prayer and Endurance gear raises right now: empty with
    /// none on, nil from a server that does not count it.
    public let skillGear: [SkillGearBoost]?
    /// Drinks taken but not used by a workout yet. Sent only beside
    /// `mixingAvailable`, because one switch holds both.
    public let waitingDrinks: [ItemID]
    /// The held pieces that have worn below 100. Nil when none has, and from a
    /// server that predates wear.
    public let gear: GearPayload?
    /// Whether the merchant takes trades. False for older servers and while the
    /// shop is shut, and the phone then shows no way into it.
    public let shopOpen: Bool

    public init(stacks: [ItemStack], worn: [WornItemPayload], coins: Int, mixingAvailable: Bool = false,
                liftingXPMultiplier: Double? = nil, skillGear: [SkillGearBoost]? = nil, waitingDrinks: [ItemID] = [],
                gear: GearPayload? = nil, shopOpen: Bool = false) {
        self.stacks = stacks
        self.worn = worn
        self.coins = coins
        self.mixingAvailable = mixingAvailable
        self.liftingXPMultiplier = liftingXPMultiplier
        self.skillGear = skillGear
        self.waitingDrinks = waitingDrinks
        self.gear = gear
        self.shopOpen = shopOpen
    }

    private enum CodingKeys: String, CodingKey {
        case stacks, worn, coins, mixingAvailable, liftingXPMultiplier, skillGear, waitingDrinks, gear, shopOpen
    }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stacks = try c.decode([ItemStack].self, forKey: .stacks)
        worn = try c.decode([WornItemPayload].self, forKey: .worn)
        coins = try c.decode(Int.self, forKey: .coins)
        mixingAvailable = try c.decodeIfPresent(Bool.self, forKey: .mixingAvailable) ?? false
        liftingXPMultiplier = try c.decodeIfPresent(Double.self, forKey: .liftingXPMultiplier)
        skillGear = try c.decodeIfPresent([SkillGearBoost].self, forKey: .skillGear)
        waitingDrinks = try c.decodeIfPresent([ItemID].self, forKey: .waitingDrinks) ?? []
        gear = try c.decodeIfPresent(GearPayload.self, forKey: .gear)
        shopOpen = try c.decodeIfPresent(Bool.self, forKey: .shopOpen) ?? false
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(stacks, forKey: .stacks)
        try c.encode(worn, forKey: .worn)
        try c.encode(coins, forKey: .coins)
        // A disabled deployment keeps the exact legacy bag field set.
        if mixingAvailable {
            try c.encode(true, forKey: .mixingAvailable)
            if !waitingDrinks.isEmpty { try c.encode(waitingDrinks, forKey: .waitingDrinks) }
        }
        try c.encodeIfPresent(liftingXPMultiplier, forKey: .liftingXPMultiplier)
        try c.encodeIfPresent(skillGear, forKey: .skillGear)
        try c.encodeIfPresent(gear, forKey: .gear)
        if shopOpen { try c.encode(true, forKey: .shopOpen) }
    }
    public func withMixingAvailable(_ available: Bool) -> Self {
        Self(stacks: stacks, worn: worn, coins: coins, mixingAvailable: available, liftingXPMultiplier: liftingXPMultiplier,
             skillGear: skillGear, waitingDrinks: waitingDrinks, gear: gear, shopOpen: shopOpen)
    }
    public func withLiftingXPMultiplier(_ multiplier: Double?) -> Self {
        Self(stacks: stacks, worn: worn, coins: coins, mixingAvailable: mixingAvailable, liftingXPMultiplier: multiplier,
             skillGear: skillGear, waitingDrinks: waitingDrinks, gear: gear, shopOpen: shopOpen)
    }
    public func withSkillGear(_ boosts: [SkillGearBoost]?) -> Self {
        Self(stacks: stacks, worn: worn, coins: coins, mixingAvailable: mixingAvailable, liftingXPMultiplier: liftingXPMultiplier,
             skillGear: boosts, waitingDrinks: waitingDrinks, gear: gear, shopOpen: shopOpen)
    }
    public func withShopOpen(_ open: Bool) -> Self {
        Self(stacks: stacks, worn: worn, coins: coins, mixingAvailable: mixingAvailable, liftingXPMultiplier: liftingXPMultiplier,
             skillGear: skillGear, waitingDrinks: waitingDrinks, gear: gear, shopOpen: open)
    }

    /// What is worn, slot by slot. An entry naming a slot this build does not
    /// know is skipped.
    public var wornBySlot: [WornSlot: ItemID] {
        worn.reduce(into: [:]) { slots, entry in
            if let slot = WornSlot(rawValue: entry.slot) { slots[slot] = ItemID(rawValue: entry.itemID) }
        }
    }

    public static let empty = BagPayload(stacks: [], worn: [], coins: 0)
}

/// `itemID` must be present; null unequips. Same contract as
/// `EquipmentSlotUpdateRequest`.
public struct WornSlotUpdateRequest: Codable, Sendable, Equatable {
    public let itemID: String?

    public init(itemID: String?) { self.itemID = itemID }

    private enum CodingKeys: String, CodingKey { case itemID }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.contains(.itemID) else {
            throw DecodingError.keyNotFound(
                CodingKeys.itemID,
                .init(codingPath: decoder.codingPath, debugDescription: "itemID must be present, null to unequip.")
            )
        }
        itemID = try container.decodeIfPresent(String.self, forKey: .itemID)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(itemID, forKey: .itemID)
    }
}

public struct FightResultPayload: Codable, Sendable, Equatable {
    public let fightID: Int64
    public let outcome: FightOutcome
    public let turns: Int
    public let fingerprint: String
    /// On a knock-out, what stayed in the bag and what fell. Empty otherwise.
    public let kept: [ItemStack]
    public let dropped: [ItemStack]
    /// What still lay on the road from the knock-out before, which this one
    /// took for good. Nil when nothing did.
    public let lostForGood: [ItemStack]?
    public let bag: BagPayload
    /// Where a former self that has just won stands next, on the way back from
    /// the campfire the player wakes at. Absent for every other fight.
    public let formerSelfLeg: Int?
    /// The gear this fight wore to 0, now off the body. Nil when none broke.
    public let broken: [ItemID]?
    /// True for a fight lost by leaving it open (`OpenFight`). Absent for
    /// every other.
    public let leftOpen: Bool?

    public init(
        fightID: Int64, outcome: FightOutcome, turns: Int, fingerprint: String,
        kept: [ItemStack], dropped: [ItemStack], lostForGood: [ItemStack]? = nil, bag: BagPayload,
        formerSelfLeg: Int? = nil, broken: [ItemID]? = nil, leftOpen: Bool? = nil
    ) {
        self.fightID = fightID
        self.outcome = outcome
        self.turns = turns
        self.fingerprint = fingerprint
        self.kept = kept
        self.dropped = dropped
        self.lostForGood = lostForGood
        self.bag = bag
        self.formerSelfLeg = formerSelfLeg
        self.broken = broken
        self.leftOpen = leftOpen
    }
}

/// What lies on the road from the last lost fight (`GET /pile`), or what was
/// just picked up from it (`POST /pile/recover`).
public struct PilePayload: Codable, Sendable, Equatable {
    /// The fight lost, what it was against and when.
    public let fightID: Int64?
    public let speciesID: String?
    public let droppedAt: Date?
    public let remaining: [ItemStack]
    /// The pile where it lies. There is only ever one, because a knock-out
    /// takes whatever was left of the one before. Optional on the wire: an
    /// older server sends none.
    public let piles: [FallenPilePayload]?

    public init(
        fightID: Int64?, speciesID: String?, droppedAt: Date?, remaining: [ItemStack],
        piles: [FallenPilePayload]? = nil
    ) {
        self.fightID = fightID
        self.speciesID = speciesID
        self.droppedAt = droppedAt
        self.remaining = remaining
        self.piles = piles
    }

    public static let empty = PilePayload(fightID: nil, speciesID: nil, droppedAt: nil, remaining: [])

    public init(_ pile: FallenPilePayload) {
        self.init(fightID: pile.fightID, speciesID: pile.speciesID, droppedAt: pile.droppedAt,
                  remaining: pile.items, piles: [pile])
    }
}

/// What one lost fight left on the road.
public struct FallenPilePayload: Codable, Sendable, Equatable, Identifiable {
    public let fightID: Int64
    public let speciesID: String
    public let regionID: String
    /// The leg the fight was on.
    public let leg: Int
    /// Whether the traveller has come this far again, which is when it can be
    /// picked up. The road only runs forward, so a pile that ends up behind
    /// them (they woke at a campfire past it, or walked by) stays in reach.
    public let isReached: Bool
    public let droppedAt: Date
    /// When the road takes the next thing from it. While `isHeld`, that is how
    /// long is left once the pause ends, counted from now.
    public let nextLossAt: Date
    /// True while the decay pause holds the pile as it lies. Nil otherwise.
    public let isHeld: Bool?
    public let items: [ItemStack]

    public var id: Int64 { fightID }

    public init(
        fightID: Int64, speciesID: String, regionID: String, leg: Int, isReached: Bool,
        droppedAt: Date, nextLossAt: Date, isHeld: Bool? = nil, items: [ItemStack]
    ) {
        self.fightID = fightID
        self.speciesID = speciesID
        self.regionID = regionID
        self.leg = leg
        self.isReached = isReached
        self.droppedAt = droppedAt
        self.nextLossAt = nextLossAt
        self.isHeld = isHeld
        self.items = items
    }
}

/// Declared in reveal order: each state shows everything the one before it did.
/// A boss goes from `encountered` straight to `killedRepeatedly`, the state in
/// which nothing is held back: see `Compendium.build`.
public enum RevealState: String, Codable, Sendable, Equatable, CaseIterable, Comparable {
    case undiscovered
    case encountered
    case killed
    case killedRepeatedly

    public static func < (lhs: RevealState, rhs: RevealState) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// Per-species counts, the compendium's only input. The server derives
/// them from the fight log; nothing else is stored.
public struct SpeciesRecordCounts: Codable, Sendable, Equatable {
    public let speciesID: SpeciesID
    public let fought: Int
    public let killed: Int
    public let killedYou: Int
    public let dropsSeen: [ItemID]
    /// Met on the road and not fought. No part of `fought`.
    public let walkedPast: Int

    public init(
        speciesID: SpeciesID, fought: Int, killed: Int, killedYou: Int, dropsSeen: [ItemID], walkedPast: Int = 0
    ) {
        self.speciesID = speciesID
        self.fought = fought
        self.killed = killed
        self.killedYou = killedYou
        self.dropsSeen = dropsSeen
        self.walkedPast = walkedPast
    }
}

/// A move as the compendium shows it: never its raw power, which is a
/// scaling input and not damage.
public struct BestiaryMovePayload: Codable, Sendable, Equatable {
    public let name: String
    /// Present only at `killedRepeatedly`.
    public let tell: String?
    /// The move's Max Hit, from `CombatRules.moveMaxHitRevealState` on.
    public let ceiling: MaxHitCeiling?
    /// The registry's raw power under the old `power` key; see
    /// `SpeciesCardPayload.retiredMaxHit`.
    let retiredPower: Int?

    private enum CodingKeys: String, CodingKey {
        case name, tell, ceiling
        case retiredPower = "power"
    }

    public init(name: String, tell: String?, ceiling: MaxHitCeiling?) {
        self.init(name: name, tell: tell, ceiling: ceiling, retiredPower: nil)
    }

    init(name: String, tell: String?, ceiling: MaxHitCeiling?, retiredPower: Int?) {
        self.name = name
        self.tell = tell
        self.ceiling = ceiling
        self.retiredPower = retiredPower
    }
}

public struct SpeciesCardPayload: Codable, Sendable, Equatable {
    public let name: String
    public let kind: String
    public let tier: Int
    public let lean: Lean
    public let weakness: DamageType
    public let resistances: [DamageType]
    public let accuracy: Int
    public let defence: Int
    public let hitPoints: Int
    public let escapeThreshold: Int
    /// The creature's Max Hit, from `CombatRules.creatureMaxHitRevealState` on.
    public let ceiling: MaxHitCeiling?
    public let moves: [BestiaryMovePayload]
    public let dropsSeen: [ItemID]
    /// Present only at `killedRepeatedly`.
    public let dropTable: DropTable?
    /// The armour it may leave besides (`FightGearOdds`), beside `dropTable`.
    /// Nil from an older server and where armour does not count for XP.
    public let gear: [GearChancePayload]?
    /// Everything else a win may leave (`WildFinds`), known when `gear` is.
    /// Nil from an older server.
    public let finds: [WildFind]?
    /// The registry's offensive scaling stat under the old `maxHit` key. It is
    /// not a damage figure and nothing reads it: the server writes it, and
    /// each move's `power`, only because phone builds from before 2026-09-23
    /// cannot decode a card without them. Delete both once `make
    /// update-check` shows the iPhone and Watch on a build that has `ceiling`.
    let retiredMaxHit: Int?

    private enum CodingKeys: String, CodingKey {
        case name, kind, tier, lean, weakness, resistances, accuracy, defence, hitPoints
        case escapeThreshold, ceiling, moves, dropsSeen, dropTable, gear, finds
        case retiredMaxHit = "maxHit"
    }

    public init(
        name: String, kind: String, tier: Int, lean: Lean, weakness: DamageType,
        resistances: [DamageType], accuracy: Int, defence: Int, hitPoints: Int,
        escapeThreshold: Int, ceiling: MaxHitCeiling?, moves: [BestiaryMovePayload],
        dropsSeen: [ItemID], dropTable: DropTable?, gear: [GearChancePayload]? = nil, finds: [WildFind]? = nil
    ) {
        self.init(
            name: name, kind: kind, tier: tier, lean: lean, weakness: weakness,
            resistances: resistances, accuracy: accuracy, defence: defence, hitPoints: hitPoints,
            escapeThreshold: escapeThreshold, ceiling: ceiling, moves: moves,
            dropsSeen: dropsSeen, dropTable: dropTable, gear: gear, finds: finds, retiredMaxHit: nil
        )
    }

    init(
        name: String, kind: String, tier: Int, lean: Lean, weakness: DamageType,
        resistances: [DamageType], accuracy: Int, defence: Int, hitPoints: Int,
        escapeThreshold: Int, ceiling: MaxHitCeiling?, moves: [BestiaryMovePayload],
        dropsSeen: [ItemID], dropTable: DropTable?, gear: [GearChancePayload]?, finds: [WildFind]?, retiredMaxHit: Int?
    ) {
        self.name = name
        self.kind = kind
        self.tier = tier
        self.lean = lean
        self.weakness = weakness
        self.resistances = resistances
        self.accuracy = accuracy
        self.defence = defence
        self.hitPoints = hitPoints
        self.escapeThreshold = escapeThreshold
        self.ceiling = ceiling
        self.moves = moves
        self.dropsSeen = dropsSeen
        self.dropTable = dropTable
        self.gear = gear
        self.finds = finds
        self.retiredMaxHit = retiredMaxHit
    }
}

public struct SpeciesRecordPayload: Codable, Sendable, Equatable {
    public let speciesID: String
    public let art: String
    public let isBoss: Bool
    public let revealState: RevealState
    public let fought: Int
    public let killed: Int
    public let killedYou: Int
    /// Fights got away from: every fight ends in one of the three.
    public var fled: Int { max(0, fought - killed - killedYou) }
    /// How often it was met on the road and not fought. It teaches nothing, so
    /// it moves no reveal state. Optional on the wire: an older server does not
    /// count it.
    public let walkedPast: Int?
    public let card: SpeciesCardPayload?

    public init(
        speciesID: String, art: String, isBoss: Bool, revealState: RevealState,
        fought: Int, killed: Int, killedYou: Int, walkedPast: Int? = nil, card: SpeciesCardPayload?
    ) {
        self.speciesID = speciesID
        self.art = art
        self.isBoss = isBoss
        self.revealState = revealState
        self.fought = fought
        self.killed = killed
        self.killedYou = killedYou
        self.walkedPast = walkedPast
        self.card = card
    }
}

public struct CompendiumPayload: Codable, Sendable, Equatable {
    public let records: [SpeciesRecordPayload]
    public let speciesCount: Int
    public let encounteredCount: Int
    public let killedCount: Int
    public let killedRepeatedlyThreshold: Int
    /// The kinds of land the player has walked, and what each follows
    /// (decision 34). One still to appear is not named, or even counted.
    /// Optional on the wire: an older server sends none.
    public let biomes: [BiomeNotePayload]?
    /// Every meeting with a former self that is over, oldest first. Nil before
    /// the first, so the book says nothing of them until there is one.
    public let formerSelves: [FormerSelfRecordPayload]?

    public init(
        records: [SpeciesRecordPayload], speciesCount: Int, encounteredCount: Int,
        killedCount: Int, killedRepeatedlyThreshold: Int, biomes: [BiomeNotePayload]? = nil,
        formerSelves: [FormerSelfRecordPayload]? = nil
    ) {
        self.biomes = biomes
        self.records = records
        self.speciesCount = speciesCount
        self.encounteredCount = encounteredCount
        self.killedCount = killedCount
        self.killedRepeatedlyThreshold = killedRepeatedlyThreshold
        self.formerSelves = formerSelves
    }
}

/// One kind of land, once it has appeared to the player.
public struct BiomeNotePayload: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    /// What makes it appear, in words ready to show.
    public let line: String

    public init(id: String, name: String, line: String) {
        self.id = id
        self.name = name
        self.line = line
    }

    /// "Follows Quads, Calves and Hamstrings."
    public init(_ biome: WorldBiome) {
        let words = biome.id.replacingOccurrences(of: "_", with: " ")
        let skills = biome.affinity.compactMap { Skill(rawValue: $0)?.displayName }
        let list = skills.count < 2 ? skills.joined()
            : skills.dropLast().joined(separator: ", ") + " and " + skills[skills.count - 1]
        self.init(
            id: biome.id, name: words.prefix(1).uppercased() + words.dropFirst(),
            line: skills.isEmpty ? "Follows no skill. It is there for everyone." : "Follows \(list)."
        )
    }
}

/// The spec's four reveal states over the registry and the counts, and what
/// may be said about the land once it has been walked.
public enum Compendium {
    /// `walkedBiomes` are the kinds of country the player has walked a leg of. The
    /// world may explain itself afterwards and never before (decision 34), so
    /// nothing else is ever sent. With `outfits`, a card's drops are what a win
    /// really leaves: `FightGearOdds` in place of the outfit pieces its table names.
    /// `fightingLevel` is the player's own, for rules under which a creature rises
    /// to meet it: the card then shows the creature they would meet now, and its
    /// Max Hit says so.
    public static func build(
        records: [SpeciesRecordCounts],
        walkedBiomes: Set<String> = [],
        outfits: OutfitLadder? = nil,
        formerSelves: [FormerSelfRecordPayload] = [],
        fightingLevel: Int = LevelCurve.minimumLevel,
        rules: CombatRules = .default
    ) -> CompendiumPayload {
        let countsByID = Dictionary(records.map { ($0.speciesID, $0) }, uniquingKeysWith: { first, second in
            // Two records for one species are two partial counts; merging keeps the
            // read-model total rather than trapping a route on a data anomaly.
            SpeciesRecordCounts(
                speciesID: first.speciesID,
                fought: first.fought + second.fought,
                killed: first.killed + second.killed,
                killedYou: first.killedYou + second.killedYou,
                dropsSeen: first.dropsSeen + second.dropsSeen.filter { !first.dropsSeen.contains($0) },
                walkedPast: first.walkedPast + second.walkedPast
            )
        })
        var payloads: [SpeciesRecordPayload] = []
        var encountered = 0
        var killed = 0
        let condition = rules.creatureLevelsBelowTraveller == nil ? nil : "at your level now"
        for registered in SpeciesRegistry.all {
            let species = CreatureStrength.species(registered, against: fightingLevel, rules: rules)
            // Every creature in the registry has one, and `SpeciesRegistryTests` holds it.
            guard let weakness = species.weakness else { continue }
            let counts = countsByID[species.id]
                ?? SpeciesRecordCounts(speciesID: species.id, fought: 0, killed: 0, killedYou: 0, dropsSeen: [])
            // A beaten boss stays dead, so its one kill has to teach
            // everything (Ollie, 22 December 2026).
            let killsToKnowItAll = species.isBoss ? 1 : rules.killedRepeatedlyThreshold
            let state: RevealState
            if counts.fought == 0 {
                state = .undiscovered
            } else if counts.killed == 0 {
                state = .encountered
            } else if counts.killed < killsToKnowItAll {
                state = .killed
            } else {
                state = .killedRepeatedly
            }
            if state != .undiscovered { encountered += 1 }
            if counts.killed > 0 { killed += 1 }

            let isKnown = state == .killedRepeatedly
            let dropTable = isKnown ? species.drops.leavingOut(outfits?.itemIDs ?? []) : nil
            let gear = isKnown ? outfits.map { Self.gear(from: species, in: $0) } : nil
            let card: SpeciesCardPayload? = state == .undiscovered ? nil : SpeciesCardPayload(
                name: species.name, kind: species.kind, tier: species.tier, lean: species.lean,
                weakness: weakness, resistances: species.resistances,
                accuracy: species.accuracy, defence: species.defence,
                hitPoints: species.hitPoints, escapeThreshold: species.escapeThreshold,
                ceiling: state >= rules.creatureMaxHitRevealState
                    ? MaxHit.ceiling(of: species, rules: rules).conditional(condition) : nil,
                moves: species.moves.map { move in
                    BestiaryMovePayload(
                        name: move.name,
                        tell: isKnown ? move.tell : nil,
                        ceiling: state >= rules.moveMaxHitRevealState
                            ? MaxHit.ceiling(of: move, species: species, rules: rules).conditional(condition) : nil,
                        retiredPower: move.power
                    )
                },
                dropsSeen: state == .encountered ? [] : counts.dropsSeen,
                dropTable: dropTable, gear: gear,
                finds: isKnown && outfits != nil ? WildFinds.finds(from: species) : nil,
                retiredMaxHit: species.maxHit
            )
            payloads.append(SpeciesRecordPayload(
                speciesID: species.id.rawValue, art: species.art, isBoss: species.isBoss,
                revealState: state, fought: counts.fought, killed: counts.killed,
                killedYou: counts.killedYou, walkedPast: counts.walkedPast, card: card
            ))
        }
        return CompendiumPayload(
            records: payloads, speciesCount: SpeciesRegistry.all.count,
            encounteredCount: encountered, killedCount: killed,
            killedRepeatedlyThreshold: rules.killedRepeatedlyThreshold,
            biomes: WorldRegistry.biomes.filter { walkedBiomes.contains($0.id) }.map { BiomeNotePayload($0) },
            formerSelves: formerSelves.isEmpty ? nil : formerSelves
        )
    }

    private static func gear(from species: Species, in outfits: OutfitLadder) -> [GearChancePayload] {
        FightGearOdds.proposed.grades(for: species).map { grade, perMille in
            GearChancePayload(grade: grade.displayName, itemIDs: outfits.pieces(in: grade).map(\.id), perMille: perMille)
        }
    }
}

private extension DropTable {
    func leavingOut(_ itemIDs: Set<ItemID>) -> DropTable {
        DropTable(coinsMinimum: coinsMinimum, coinsMaximum: coinsMaximum, entries: entries.filter { !itemIDs.contains($0.itemID) })
    }
}
