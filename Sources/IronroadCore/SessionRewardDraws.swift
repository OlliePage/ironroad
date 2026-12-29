import Foundation

/// The reward luck one recorded session draws, in the one order every source
/// shares (decision A, 22 September 2026: the same rolls on the same odds,
/// whatever app recorded the activity): the equipment rolls, one per
/// `EquipmentDropTable.default` entry; one pet roll per skill with base XP,
/// in `Skill.allCases` order; then one unit roll per `SessionDropTable.default`
/// entry, the fragment-set pick and the clue-scroll roll. Gear rolls are not in
/// that sequence: each `GearDropTable.builtIn` entry takes its own roll from
/// `gearRoll`, keyed by item, so adding, removing or reordering a `gear_drop`
/// row can never move any other draw. The mixing ingredients roll the same
/// way, but only while mixing is switched on, and the Prayer and Endurance gear
/// only in a session of its own kind (`SkillGearRules.isFound`). Every chance reads
/// the unmodified base, so equipment never improves odds. Pure: the caller
/// supplies the randomness.
public struct SessionRewardDraws: Sendable, Equatable {
    public let baseWorkoutXP: Double
    public let equipmentDrops: [WorkoutEquipmentDrop]
    public let petRolls: [Skill: Double]
    /// Persisted as `session_drop_roll`; replay rebuilds unopened drops from these.
    public let unitRolls: [Double]
    public let sessionDrops: [SessionDropRoll]
    public let clueScrollChance: Double
    /// The clue-scroll roll only when it won; nil on a loss.
    public let clueScrollRoll: Double?
    /// One per gear entry in item-id order, kept apart from `unitRolls`, which is
    /// persisted as exactly nine `session_drop_roll` rows.
    public let gearRolls: [GearDropRoll]

    /// `activity` is nil for a workout and a mindful sitting. `share` is the
    /// part of the chest's and the scroll's draw that is still to be had: 1 for
    /// everything but a later sitting of a day (`PrayerCredit.undrawnShare`).
    public static func draw(
        baseXPBySkill: [Skill: Double],
        activity: ActivityType? = nil,
        share: Double = 1,
        occurredAt: Date,
        clueScrollRules: ClueScrollRules,
        mixingEnabled: Bool = false,
        dropRoll: () -> Double,
        gearRoll: (ItemID) -> Double
    ) -> SessionRewardDraws {
        let everyWorkout: GearDropTable = mixingEnabled ? .builtInWithIngredients : .builtIn
        let itsOwn = GearDropTable.builtInSkillGear.found(inSessionEarning: baseXPBySkill, activity: activity)
        return draw(baseXPBySkill: baseXPBySkill, share: share, occurredAt: occurredAt, clueScrollRules: clueScrollRules, dropRoll: dropRoll,
                    gearTable: GearDropTable(entries: everyWorkout.entries + itsOwn.entries), gearRoll: gearRoll)
    }

    /// The table is a parameter only so a test can show that changing it moves nothing else.
    static func draw(
        baseXPBySkill: [Skill: Double],
        share: Double = 1,
        occurredAt: Date,
        clueScrollRules: ClueScrollRules,
        dropRoll: () -> Double,
        gearTable: GearDropTable,
        gearRoll: (ItemID) -> Double
    ) -> SessionRewardDraws {
        let baseWorkoutXP = baseXPBySkill.values.reduce(0, +)
        let equipmentUnitRolls = (0..<EquipmentDropTable.default.entries.count).map { _ in dropRoll() }
        let equipmentDrops = EquipmentDropTable.default.roll(
            baseWorkoutXP: baseWorkoutXP, unitRolls: equipmentUnitRolls, acquiredAt: occurredAt
        )
        // The `> 0` gate below reads unmodified base XP -- the same figure
        // the Barbell's own loot quality reads -- so equipment can never
        // create a pet-rolling opportunity for itself or another item that a
        // bare workout would not already have. The curve itself (`a` and `b`
        // in `SQLiteSkillPetStore`) reads something different: the XP as
        // written to `xp_event`, after the equipment modifier. See
        // `writeSkillPetDrops` for why that is correct, not an inconsistency.
        var petRolls: [Skill: Double] = [:]
        for skill in Skill.allCases where (baseXPBySkill[skill] ?? 0) > 0 {
            petRolls[skill] = dropRoll()
        }
        let entryCount = SessionDropTable.default.entries.count
        // The roll is raised, not the chance lowered: a replay judges the saved
        // roll against the session's own XP, and must find the same.
        func shared(_ roll: Double) -> Double {
            guard share < 1 else { return roll }
            return share > 0 ? min(roll / share, 1.0.nextDown) : 1.0.nextDown
        }
        var unitRolls: [Double] = []
        for index in 0..<(entryCount + 2) {
            let roll = dropRoll()
            // The one that picks which fragment decides no chance.
            unitRolls.append(index == entryCount ? roll : shared(roll))
        }
        let sessionDrops = SessionDropTable.default.roll(
            baseWorkoutXP: baseWorkoutXP, unitRolls: Array(unitRolls[0..<(entryCount + 1)])
        )
        let clueScrollChance = clueScrollRules.chance(baseWorkoutXP: baseWorkoutXP)
        let clueScrollUnitRoll = unitRolls[entryCount + 1]
        let gearRolls = gearTable.roll(
            baseWorkoutXP: baseWorkoutXP, unitRolls: gearTable.entries.map { shared(gearRoll($0.itemID)) }
        )
        return SessionRewardDraws(
            baseWorkoutXP: baseWorkoutXP, equipmentDrops: equipmentDrops, petRolls: petRolls,
            unitRolls: unitRolls, sessionDrops: sessionDrops, clueScrollChance: clueScrollChance,
            clueScrollRoll: clueScrollUnitRoll < clueScrollChance ? clueScrollUnitRoll : nil,
            gearRolls: gearRolls
        )
    }
}
