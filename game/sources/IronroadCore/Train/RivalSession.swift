import Foundation

/// The owner's diary entry. No random state, future work, or copy identifiers.
public struct RivalSession: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let date: Date
    public let title: String
    public let activity: ActivityType?
    public let work: [String]
    public let lifts: [String: [RookLift]]?
    public let skillXP: [String: Double]
    public let beforeLevels, afterLevels: [String: Int]
    public let energyBefore, energyAfter: Int
    public let found: [String]
    public var items: [String: Int]?
    public var pets: [Skill]?
    public var scroll: Bool?
    public var wornDown: [String]?
}

/// Private evidence. A chest is opened once when settled. Non-wearables
/// stay in this athlete's inventory and never reach a human account.
public struct RivalReceipt: Codable, Equatable, Sendable {
    let sessionID: String
    let scoringVersion, energyVersion, dropVersion, petVersion: Int
    let energy, training, comeback: Double
    let worn: [String]
    let bodyMassKilograms: Double
    let minutes, sleepHours: Int
    let plannedSeconds, distanceMetres, averageWatts: Double?
    let before, after: [Skill: Double]
    let previous: [String: RookLift]
    let base: [Skill: Double]
    let rewards: RivalRewards
}

struct RivalRewards: Codable, Equatable, Sendable {
    var rolls: [Double] = []
    var gearRolls: [String: Double] = [:]
    var outfit: OutfitDraw?
    var found: [String] = []
    var items: [String: Int] = [:]
    var pets: [Skill] = []
    var scroll = false
    var stoneRoll: Double?

    init(base: [Skill: Double], activity: ActivityType?, date: Date, outfitBasis: OutfitFindBasis?,
         before: [Skill: Double], after: [Skill: Double], petsOwned: Set<Skill>, rawXP: Double,
         stream: RivalStream) {
        guard base.total > 0 else { return }
        let chance = Whetstone.chance(earnedXP: rawXP)
        if chance > 0 {
            var stone = stream.keyed("whetstone")
            let unit = stone.draw()
            stoneRoll = unit
            if unit < chance { items[Whetstone.itemID.rawValue] = 1 }
        }
        var luck = stream.keyed("chest")
        let draws = SessionRewardDraws.draw(
            baseXPBySkill: base, activity: activity, occurredAt: date, clueScrollRules: .default, mixingEnabled: true,
            dropRoll: {
                let unit = luck.draw()
                rolls.append(unit)
                return unit
            }, gearRoll: { item in
                var gear = stream.keyed("gear-" + item.rawValue)
                let unit = gear.draw()
                gearRolls[item.rawValue] = unit
                return unit
            })
        found = draws.equipmentDrops.map { $0.itemID.rawValue }
        for roll in draws.gearRolls where roll.won {
            if ItemCatalog.item(roll.itemID)?.slot != nil {
                found.append(roll.itemID.rawValue)
            } else {
                items[roll.itemID.rawValue, default: 0] += 1
            }
        }
        if let outfitBasis {
            var luck = stream.keyed("outfit")
            let draw = OutfitLadder.live.draw(findRoll: luck.draw(), gradeRoll: luck.draw(), pickRoll: luck.draw())
            outfit = draw
            if let drop = draw.find(on: outfitBasis) { found.append(drop.itemID.rawValue) }
        }
        for skill in Skill.allCases where !petsOwned.contains(skill) {
            guard let roll = draws.petRolls[skill] else { continue }
            let chance = SkillPets.chance(peakEarnedXPBefore: before[skill] ?? 0, after: after[skill] ?? 0)
            if SkillPets.wins(roll: roll, chance: chance) { pets.append(skill) }
        }
        scroll = draws.clueScrollRoll != nil
        for drop in draws.sessionDrops { items[drop.itemID.rawValue, default: 0] += drop.quantity }
    }
}
