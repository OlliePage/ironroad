import IronroadCore
import IronroadServer
import Foundation
import GRDB

public enum SQLiteSkillPetStoreError: Error, Equatable {
    case invalidDrop
}

/// `GET /pets`'s read side. Visibility follows the Ironbound Barbell exactly:
/// a pet whose source workout's Energy outcome is still `pending` is owned
/// (the row exists, and can never be re-rolled) but is not returned here
/// until that outcome is terminal, so the reveal is one moment with the
/// outcome's XP. Nothing here is ever written — the write side lives beside
/// the score commit in `SQLiteStores.swift`, because a pet's row needs the
/// same transaction as the award it is rolled against.
public struct SQLiteSkillPetStore: SkillPetStore {
    private let database: IronroadDatabase

    public init(database: IronroadDatabase) {
        self.database = database
    }

    public func pets(for user: UserID) async throws -> SkillPetsPayload {
        try await database.writer.read { db in
            try readSkillPets(from: db, for: user)
        }
    }
}

/// The one definition of "sum of earned `xp_event` rows for this user": the
/// read side's per-skill peak earned XP (`cumulativeProbability`) and the
/// roll side's peak earned XP before a session (`a` in the pet curve) must
/// mean exactly the same thing, so both hand-written SQL fragments share
/// this constant rather than each spelling out `kind = 'earned'` on its own.
private let earnedXPEventSumFromSQL = "FROM xp_event WHERE user_id = ? AND kind = 'earned'"

/// Reads every skill's pet slot in one transaction, so the owned set and the
/// peak-XP figures behind `cumulativeProbability` describe the same instant.
func readSkillPets(from db: Database, for user: UserID) throws -> SkillPetsPayload {
    // `LEFT JOIN`, not the Barbell's `INNER JOIN`: a pet always has a parent
    // workout with an outcome row written in the same transaction, so this
    // never actually matters in practice, but a legacy-shaped row with no
    // outcome at all must not silently vanish from the count — it is treated
    // as terminal (visible) rather than excluded, which is what
    // `COALESCE(outcome.status, 'terminal')` gives a missing match.
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT pet.skill, pet.source_workout_id, pet.acquired_at
            FROM skill_pet pet
            LEFT JOIN recovery_energy_xp_outcome outcome
              ON outcome.workout_id = pet.source_workout_id
            WHERE pet.user_id = ?
              AND COALESCE(outcome.status, 'terminal') <> 'pending'
            """,
        arguments: [user.rawValue]
    )

    var ownedBySkill: [String: (sourceWorkoutID: String, acquiredAt: Double)] = [:]
    for row in rows {
        let skill: String = row["skill"]
        ownedBySkill[skill] = (
            sourceWorkoutID: row["source_workout_id"],
            acquiredAt: row["acquired_at"]
        )
    }

    let peakEarnedXPBySkill = try readPeakEarnedXP(from: db, for: user)

    let pets = Skill.allCases.map { skill -> SkillPetPayload in
        let peak = peakEarnedXPBySkill[skill.rawValue] ?? 0
        let cumulativeProbability = SkillPets.cumulativeProbability(peakEarnedXP: peak)
        guard let owned = ownedBySkill[skill.rawValue] else {
            return SkillPetPayload(
                skill: skill.rawValue,
                owned: false,
                acquiredAt: nil,
                sourceWorkoutID: nil,
                cumulativeProbability: cumulativeProbability
            )
        }
        return SkillPetPayload(
            skill: skill.rawValue,
            owned: true,
            acquiredAt: Date(timeIntervalSince1970: owned.acquiredAt),
            sourceWorkoutID: owned.sourceWorkoutID,
            cumulativeProbability: cumulativeProbability
        )
    }
    return SkillPetsPayload(pets: pets, owned: pets.filter(\.owned).count)
}

/// Peak earned XP per skill: the sum of `xp_event` rows of kind `earned`,
/// exactly as written at ingest. Excludes granted XP, muscle memory and decay
/// by construction — none of those live in this sum — and reads the raw
/// ledger value rather than the Recovery Energy read-time projection, which
/// never touches `xp_event.xp` itself.
private func readPeakEarnedXP(from db: Database, for user: UserID) throws -> [String: Double] {
    try Row.fetchAll(
        db,
        sql: """
            SELECT skill, COALESCE(SUM(xp), 0) AS total
            \(earnedXPEventSumFromSQL)
            GROUP BY skill
            """,
        arguments: [user.rawValue]
    ).reduce(into: [:]) { result, row in
        let skill: String = row["skill"]
        let total: Double = row["total"]
        result[skill] = total
    }
}

/// Rolls and, on a win, writes each skill's pet, in `Skill.allCases` order.
/// Called inside the score commit's write transaction, after the workout
/// history row the pet's foreign key needs, and after this workout's own
/// `xp_event` rows have been written — `peakEarnedXPBefore` excludes them by
/// `workout_id`, so the roll never counts a session's own XP twice.
///
/// A skill whose pet is already owned is skipped without consuming its roll
/// against anything: "never rolled again" is a fast no-op, not a wasted
/// throw. Returns the skills a pet was newly won for, in the same order, so
/// the caller can log a win without a second read.
///
/// `xpBySkill` is the XP as written to `xp_event` for this workout, after
/// the equipment modifier -- not the unmodified base XP the pet-roll gate in
/// `SessionRewardDraws` reads. That is correct, not an inconsistency: `a`
/// (`peakEarnedXPBefore`) is the sum of already-written ledger rows and
/// `b` (`peakEarnedXPAfter`) is `a` plus this session's written XP, so
/// reading anything other than the ledger's own value would break the
/// telescoping identity `1 - P(a->b) == (1 - P(a->m)) * (1 - P(m->b))`
/// across sessions, since the next session's `a` is that same written sum.
/// So equipment does move `b` by its boost -- widening the pet's chance for
/// the session it applies to -- unlike the gate's own chance, which stays
/// keyed to unmodified XP throughout.
func writeSkillPetDrops(
    _ petRolls: [Skill: Double],
    xpBySkill: [Skill: Double],
    workoutID: String,
    acquiredAt: Date,
    to db: Database,
    for user: UserID
) throws -> [Skill] {
    guard !petRolls.isEmpty else { return [] }

    var won: [Skill] = []
    for skill in Skill.allCases {
        guard let roll = petRolls[skill] else { continue }

        let alreadyOwned = try Bool.fetchOne(
            db,
            sql: "SELECT EXISTS (SELECT 1 FROM skill_pet WHERE user_id = ? AND skill = ?)",
            arguments: [user.rawValue, skill.rawValue]
        ) ?? false
        guard !alreadyOwned else { continue }

        let peakEarnedXPBefore: Double = try Double.fetchOne(
            db,
            sql: """
                SELECT COALESCE(SUM(xp), 0)
                \(earnedXPEventSumFromSQL) AND skill = ? AND workout_id <> ?
                """,
            arguments: [user.rawValue, skill.rawValue, workoutID]
        ) ?? 0
        let peakEarnedXPAfter = peakEarnedXPBefore + (xpBySkill[skill] ?? 0)
        let chance = SkillPets.chance(
            peakEarnedXPBefore: peakEarnedXPBefore,
            after: peakEarnedXPAfter
        )
        guard SkillPets.wins(roll: roll, chance: chance) else { continue }

        try writeSkillPetDrop(
            WorkoutPetDrop(
                skill: skill,
                peakEarnedXPBefore: peakEarnedXPBefore,
                peakEarnedXPAfter: peakEarnedXPAfter,
                roll: roll,
                chance: chance,
                acquiredAt: acquiredAt
            ),
            workoutID: workoutID,
            to: db,
            for: user
        )
        won.append(skill)
    }
    return won
}

private func writeSkillPetDrop(
    _ drop: WorkoutPetDrop,
    workoutID: String,
    to db: Database,
    for user: UserID
) throws {
    guard drop.peakEarnedXPBefore.isFinite, drop.peakEarnedXPBefore >= 0,
          drop.peakEarnedXPAfter.isFinite, drop.peakEarnedXPAfter > drop.peakEarnedXPBefore,
          drop.roll.isFinite, (0..<1).contains(drop.roll),
          drop.chance.isFinite, drop.chance > 0, drop.chance <= 1,
          drop.roll < drop.chance,
          drop.acquiredAt.timeIntervalSince1970.isFinite
    else { throw SQLiteSkillPetStoreError.invalidDrop }

    try db.execute(
        sql: """
            INSERT INTO skill_pet (
                user_id, skill, source_workout_id, peak_earned_xp_before,
                peak_earned_xp_after, roll, chance, acquired_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """,
        arguments: [
            user.rawValue,
            drop.skill.rawValue,
            workoutID,
            drop.peakEarnedXPBefore,
            drop.peakEarnedXPAfter,
            drop.roll,
            drop.chance,
            drop.acquiredAt.timeIntervalSince1970
        ]
    )
}
