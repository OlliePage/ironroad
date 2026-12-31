import Foundation
import GRDB
import IronroadCore
import IronroadServer

enum SQLiteTerminalOutcomeFailpoint: CaseIterable, Sendable {
    case none
    case afterEnergyUpdate
    case afterEventHeader
    case afterSkillRows
    case afterPresentation
    case afterReceipt
    case afterDeliveries
}

enum SQLiteTerminalOutcomeInjectedFailure: Error, Sendable, Equatable {
    case afterEnergyUpdate
    case afterEventHeader
    case afterSkillRows
    case afterPresentation
    case afterReceipt
    case afterDeliveries
}

enum SQLiteWorkoutOutcomeFinalizerError: Error, Sendable, Equatable {
    case corruptEligibility(workoutID: String)
    case invalidEvent(workoutID: String)
    case invalidEnergy(workoutID: String)
    case invalidProgression(workoutID: String)
    case invalidPresentation(workoutID: String)
    case invalidDeliveryIdentity
}

struct SQLiteWorkoutOutcomeFinalizer: Sendable {
    let content: any WorkoutOutcomeContentProviding
    var deliveryCreationEnabled: Bool
    let deliveryIDGenerator: @Sendable () -> String
    let apnsIDGenerator: @Sendable () -> UUID
    let failpoint: SQLiteTerminalOutcomeFailpoint

    init(
        content: any WorkoutOutcomeContentProviding = EnglishWorkoutOutcomeContentV1(),
        deliveryCreationEnabled: Bool = false,
        deliveryIDGenerator: @escaping @Sendable () -> String = {
            "delivery_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        },
        apnsIDGenerator: @escaping @Sendable () -> UUID = UUID.init,
        failpoint: SQLiteTerminalOutcomeFailpoint = .none
    ) {
        self.content = content
        self.deliveryCreationEnabled = deliveryCreationEnabled
        self.deliveryIDGenerator = deliveryIDGenerator
        self.apnsIDGenerator = apnsIDGenerator
        self.failpoint = failpoint
    }

    func finalizeWorkoutOutcome(
        workoutID: String,
        terminalEnergy: RecoveryEnergyXPOutcomePayload,
        finalizedAt: Date,
        for user: UserID,
        in db: Database,
        beforeTotals transactionBeforeTotals: [SkillTotals]? = nil
    ) throws -> WorkoutOutcomePayload? {
        try finalizeOutcome(
            source: .hevy, workoutID: workoutID, terminalEnergy: terminalEnergy,
            finalizedAt: finalizedAt, for: user, in: db, beforeTotals: transactionBeforeTotals
        )
    }

    func finalizeOutcome(
        source: WorkoutOutcomeSource,
        workoutID: String,
        terminalEnergy: RecoveryEnergyXPOutcomePayload,
        finalizedAt: Date,
        for user: UserID,
        in db: Database,
        beforeTotals transactionBeforeTotals: [SkillTotals]? = nil
    ) throws -> WorkoutOutcomePayload? {
        if failpoint == .afterEnergyUpdate {
            throw SQLiteTerminalOutcomeInjectedFailure.afterEnergyUpdate
        }

        // A single fetch answers both "does an Energy row exist" and "what
        // schema version has it been promoted to": `Int.fetchOne` alone
        // cannot tell a missing row apart from a present one with a NULL
        // `event_schema_version` (Hevy's own transient state between its
        // debit write and its shell write), and a Health session must be
        // able to tell those two apart from a corrupt one (a Health shell
        // beside an Energy row that should never exist for it).
        let energyRow = try Row.fetchOne(
            db,
            sql: """
                SELECT event_schema_version
                FROM recovery_energy_xp_outcome
                WHERE workout_id = ? AND user_id = ?
                """,
            arguments: [workoutID, user.rawValue]
        )
        let marker: Int? = energyRow?["event_schema_version"]
        let energyRowExists = energyRow != nil
        let shellRow = try Row.fetchOne(
            db,
            sql: """
                SELECT event_id, schema_version, source, source_workout_id,
                       workout_id, workout_title, occurred_at, created_at, state
                FROM game_event
                WHERE source = ? AND source_workout_id = ?
                  AND user_id = ?
                """,
            arguments: [source.rawValue, workoutID, user.rawValue]
        )

        // Hevy is eligible through its Energy row's event marker, promoted to
        // the shell's schema version in lockstep by `writePendingWorkoutEventShell`
        // (marker and shell always appear together, so neither alone without
        // the other is ever legitimate). A Health session has no Energy row
        // by design and is eligible through its own pending schema-1 shell
        // alone; an Energy row beside it is corruption, whether or not that
        // row has been promoted to a marker (`energyRowExists` catches a
        // NULL-valued marker `Int.fetchOne` alone would read the same as "no
        // row at all").
        switch (source, marker, shellRow) {
        case (_, nil, nil):
            return nil
        case (.hevy, let version?, let row?)
            where (1...2).contains(version) && version == (row["schema_version"] as Int):
            break
        case (.healthKit, nil, let row?)
            where !energyRowExists && (row["schema_version"] as Int) == 1:
            break
        default:
            throw SQLiteWorkoutOutcomeFinalizerError.corruptEligibility(workoutID: workoutID)
        }

        guard let shellRow,
              shellRow["state"] as String == "pending",
              shellRow["workout_id"] as String == workoutID,
              terminalEnergy.status != .pending,
              terminalEnergy.multiplier.numerator > 0,
              terminalEnergy.multiplier.denominator > 0,
              finalizedAt.timeIntervalSince1970.isFinite else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidEnergy(
                workoutID: workoutID
            )
        }

        let schemaVersion: Int = transactionBeforeTotals == nil ? 1 : 2
        guard (shellRow["schema_version"] as Int) <= schemaVersion else {
            throw SQLiteWorkoutOutcomeFinalizerError.corruptEligibility(workoutID: workoutID)
        }
        // Only unpublished pending shells are promoted. Their original ID,
        // Energy decision/policy, challenge and deadline remain unchanged.
        if schemaVersion == 2 {
            try db.execute(sql: "UPDATE game_event SET schema_version = 2 WHERE event_id = ? AND user_id = ? AND state = 'pending'",
                           arguments: [shellRow["event_id"] as String, user.rawValue])
            if source == .hevy {
                try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET event_schema_version = 2 WHERE workout_id = ? AND user_id = ?",
                               arguments: [workoutID, user.rawValue])
            }
        }
        let shell = WorkoutEventShell(
            eventID: shellRow["event_id"],
            schemaVersion: schemaVersion,
            source: try storedSource(shellRow["source"], workoutID: workoutID),
            sourceWorkoutID: shellRow["source_workout_id"],
            workoutID: shellRow["workout_id"],
            workoutTitle: shellRow["workout_title"],
            occurredAt: Date(timeIntervalSince1970: shellRow["occurred_at"]),
            createdAt: Date(timeIntervalSince1970: shellRow["created_at"])
        )
        guard WorkoutOutcomeIdentifiers.isValidEventID(shell.eventID),
              (1...2).contains(shell.schemaVersion),
              finalizedAt >= shell.occurredAt else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidEvent(
                workoutID: workoutID
            )
        }

        let beforeTotals = try transactionBeforeTotals ?? readTotals(
            in: db, for: user, excludingEarnedWorkoutID: workoutID
        )
        let afterTotals = try readTotals(in: db, for: user)
        guard beforeTotals.map(\.skill) == Skill.allCases, afterTotals.map(\.skill) == Skill.allCases else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidProgression(workoutID: workoutID)
        }
        // Cached history explains canonical zero clamping explicitly. A later
        // neutral score must still work after an ordinary correction made raw
        // totals negative; legacy-only accounts retain their original guard.
        let permitsNegativeRawTotals = try schemaVersion == 2 && (Bool.fetchOne(db, sql: """
            SELECT EXISTS(SELECT 1 FROM energy_history_source WHERE user_id = ?)
                OR EXISTS(SELECT 1 FROM recovery_energy_xp_outcome WHERE user_id = ?
                          AND evidence_source IN ('cachedSnapshot', 'none'))
            """, arguments: [user.rawValue, user.rawValue]) == true)
        let baseAwards = try readBaseEarnedXP(workoutID: workoutID, for: user, from: db)
        let bonusAwards = try readStoredMuscleMemoryXP(workoutID: workoutID, for: user, from: db)
        let changes = WorkoutOutcomeProgressionSnapshot(asOf: finalizedAt, skills: zip(beforeTotals, afterTotals).map { before, after in
            .init(skill: before.skill, totalXPBefore: before.total, totalXPAfter: after.total,
                  levelBefore: before.level, levelAfter: after.level)
        })
        // Only of what rose: a level climbed back to is not a new one. A rise in Power reads every row, and without
        // one only a skill that has ever faded is read.
        let risen = zip(beforeTotals, afterTotals).filter { $1.level > $0.level }.map(\.0)
        let power = schemaVersion == 2 ? changes.fitnessLevelIncrease : nil
        let returning = risen.filter(\.hasFaded).map(\.skill)
        var held: HeadlineNumbers.BestsHeld?
        if power != nil || !returning.isEmpty {
            held = try readBestsHeld(of: power == nil ? returning : nil, beforeWorkout: workoutID, for: user, from: db)
        }
        var bests = Dictionary(uniqueKeysWithValues: risen.map { (LevelUpSubject.skill($0.skill), held?.level(of: $0) ?? $0.level) })
        if let power, let held { bests[.fitness] = max(power.before, held.power) }
        var awards: [WorkoutOutcomeSkillAward] = []
        var totalXP = 0.0
        var traceTotalXP = 0.0
        var bonusTotalXP = 0.0
        for (before, after) in zip(beforeTotals, afterTotals) {
            let skill = before.skill
            let baseXP = baseAwards[skill] ?? 0
            let bonusXP = bonusAwards[skill] ?? 0
            let awardedXP = terminalEnergy.multiplier.applying(to: baseXP + bonusXP)
            let components = [before.earned, before.granted, before.decayed, before.muscleMemory,
                              after.earned, after.granted, after.decayed, after.muscleMemory]
            guard components.allSatisfy({ $0.isFinite && $0 >= 0 }),
                  (permitsNegativeRawTotals ||
                    (before.decayed <= before.earned + before.granted + before.muscleMemory + 1e-8 &&
                     after.decayed <= after.earned + after.granted + after.muscleMemory + 1e-8)),
                  baseXP.isFinite, baseXP >= 0, bonusXP.isFinite, bonusXP >= 0,
                  (baseXP + bonusXP).isFinite,
                  awardedXP.isFinite, awardedXP >= 0,
                  before.total.isFinite, before.total < Double(Int.max),
                  after.total.isFinite, after.total < Double(Int.max),
                  (schemaVersion == 2 || (after.total >= before.total &&
                    WorkoutHistoryConstants.default.reconciles(after.total, before.total + awardedXP))) else {
                throw SQLiteWorkoutOutcomeFinalizerError.invalidProgression(workoutID: workoutID)
            }
            traceTotalXP += terminalEnergy.multiplier.applying(to: baseXP)
            bonusTotalXP += terminalEnergy.multiplier.applying(to: bonusXP)
            totalXP += awardedXP
            if awardedXP > 0 {
                awards.append(WorkoutOutcomeSkillAward(
                    skill: skill, xpAwarded: awardedXP,
                    totalXPBefore: before.total, totalXPAfter: after.total,
                    levelBefore: before.level, levelAfter: after.level,
                    muscleMemoryBonusXP: terminalEnergy.multiplier.applying(to: bonusXP), bestLevelBefore: bests[.skill(skill)]
                ))
            }
        }
        // Energy's public payload retains its immutable set-trace contract.
        // The progression receipt also includes the already-priced bonus;
        // never reprice muscle memory against terminalisation-time levels.
        guard totalXP.isFinite, traceTotalXP.isFinite, bonusTotalXP.isFinite,
              WorkoutHistoryConstants.default.reconciles(traceTotalXP, terminalEnergy.awardedXP),
              WorkoutHistoryConstants.default.reconciles(totalXP, terminalEnergy.awardedXP + bonusTotalXP) else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidProgression(workoutID: workoutID)
        }
        let forged = try forgeKinetics(workoutID: workoutID, xp: totalXP, occurredAt: shell.occurredAt, in: db, for: user)
        try settleRookWager(workoutID, forged: forged, at: finalizedAt, in: db, for: user)
        let totalLevelBefore = beforeTotals.reduce(0) { $0 + $1.level }
        let totalLevelAfter = afterTotals.reduce(0) { $0 + $1.level }
        let progression: WorkoutOutcomeProgressionSnapshot? = schemaVersion == 2
            ? .init(asOf: finalizedAt, skills: changes.skills, bests: bests) : nil
        let energy = WorkoutOutcomeEnergyXP(
            status: terminalEnergy.status,
            tier: terminalEnergy.tier,
            multiplierNumerator: terminalEnergy.multiplier.numerator,
            multiplierDenominator: terminalEnergy.multiplier.denominator
        )
        let facts = TerminalWorkoutOutcomeFacts(
            shell: shell,
            finalizedAt: finalizedAt,
            energyXP: energy,
            totalXP: totalXP,
            totalLevelBefore: totalLevelBefore,
            totalLevelAfter: totalLevelAfter,
            skillAwards: awards,
            reward: try readSealedDropReward(workoutID: workoutID, for: user, in: db)
        )
        let preferences = try readNotificationPreferences(for: user, from: db)
        // Only the sentence counts them: the stored award is the workout's own, and must agree
        // with its sets (`readEnergyHistorySnapshot`).
        let activities = try readActivitiesForNotice(ofHevyWorkout: workoutID, in: db, for: user)
        let presented = try WorkoutOutcomePresenter.make(
            facts: WorkoutOutcomePresentationFacts(
                workoutTitle: facts.shell.workoutTitle,
                totalXP: facts.totalXP,
                skillAwards: facts.skillAwards,
                reward: facts.reward,
                progression: progression,
                forged: forged?.forged,
                activityXP: activities.xp,
                activityForged: activities.forged,
                activities: activities.brought,
                sentBefore: activities.sentBefore
            ),
            preferences: preferences,
            content: schemaVersion == 2 && content is EnglishWorkoutOutcomeContentV1
                ? EnglishWorkoutOutcomeContentV3() : content
        )
        guard presented.presentation.category == .workoutSummary
                || presented.presentation.category == .levelUp
                || (presented.presentation.category == .rewardReady && facts.reward != nil) else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidPresentation(
                workoutID: workoutID
            )
        }

        try db.execute(
            sql: """
                UPDATE game_event
                SET state = 'terminal', finalized_at = ?, energy_status = ?,
                    energy_tier = ?, multiplier_numerator = ?,
                    multiplier_denominator = ?, total_xp = ?,
                    total_level_before = ?, total_level_after = ?
                WHERE event_id = ? AND user_id = ? AND state = 'pending'
                """,
            arguments: [
                finalizedAt.timeIntervalSince1970,
                energy.status.rawValue,
                energy.tier?.rawValue,
                energy.multiplierNumerator,
                energy.multiplierDenominator,
                totalXP,
                totalLevelBefore,
                totalLevelAfter,
                shell.eventID,
                user.rawValue
            ]
        )
        guard db.changesCount == 1 else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidEvent(
                workoutID: workoutID
            )
        }
        if case .sealed(let dropID, let clueCasket)? = facts.reward {
            try db.execute(sql: """
                INSERT INTO game_event_reward (user_id, event_id, drop_id, clue_casket)
                VALUES (?, ?, ?, ?)
                """, arguments: [user.rawValue, shell.eventID, dropID, clueCasket ? 1 : 0])
        }
        let newlyFinalizedDiscoveries = try finalizeEquipmentDiscoveries(
            workoutID: workoutID, finalizedAt: finalizedAt, in: db, for: user
        )
        try queueEquipmentDiscoveryPush(newlyFinalizedDiscoveries,
            deliveryCreationEnabled: deliveryCreationEnabled, in: db, for: user)
        try trigger(.afterEventHeader)

        for award in awards {
            guard let ordinal = Skill.allCases.firstIndex(of: award.skill) else {
                throw SQLiteWorkoutOutcomeFinalizerError.invalidProgression(
                    workoutID: workoutID
                )
            }
            try db.execute(
                sql: """
                    INSERT INTO game_event_skill_award (
                        user_id, event_id, ordinal, skill, xp_awarded,
                        total_xp_before, total_xp_after,
                        level_before, level_after, schema_version,
                        muscle_memory_bonus_xp
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    user.rawValue,
                    shell.eventID,
                    ordinal,
                    award.skill.rawValue,
                    award.xpAwarded,
                    award.totalXPBefore,
                    award.totalXPAfter,
                    award.levelBefore,
                    award.levelAfter,
                    schemaVersion,
                    award.muscleMemoryBonusXP
                ]
            )
        }
        if let progression {
            for (ordinal, row) in progression.skills.enumerated() {
                try db.execute(sql: """
                    INSERT INTO game_event_progression
                        (user_id, event_id, ordinal, skill, as_of, total_xp_before, total_xp_after, level_before, level_after)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [user.rawValue, shell.eventID, ordinal, row.skill.rawValue,
                        progression.asOf.timeIntervalSince1970, row.totalXPBefore, row.totalXPAfter, row.levelBefore, row.levelAfter])
            }
        }
        try trigger(.afterSkillRows)

        let presentation = presented.presentation
        try db.execute(
            sql: """
                INSERT INTO game_event_presentation (
                    user_id, event_id, content_version, category,
                    category_identifier, title, body, icon_token,
                    action_identifier, action_title, route
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
            arguments: [
                user.rawValue,
                shell.eventID,
                presentation.contentVersion,
                presentation.category.rawValue,
                presentation.categoryIdentifier.rawValue,
                presentation.title,
                presentation.body,
                presentation.iconToken.rawValue,
                presentation.actionIdentifier.rawValue,
                presentation.actionTitle,
                presentation.route.rawValue
            ]
        )
        try trigger(.afterPresentation)

        try db.execute(
            sql: """
                INSERT INTO event_receipt (user_id, event_id, created_at, seen_at)
                VALUES (?, ?, ?, NULL)
                """,
            arguments: [user.rawValue, shell.eventID, finalizedAt.timeIntervalSince1970]
        )
        try trigger(.afterReceipt)

        guard let stored = try readStoredWorkoutOutcome(eventID: shell.eventID, for: user, from: db, bests: bests) else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidEvent(workoutID: workoutID)
        }
        let levelNotices = try LevelUpNotificationContent.notices(for: stored)
        try insertWorkoutLevelUpNotices(levelNotices, bests: bests, finalizedAt: finalizedAt,
            deliveryCreationEnabled: deliveryCreationEnabled && preferences.levelUps,
            deliveryIDGenerator: deliveryIDGenerator, apnsIDGenerator: apnsIDGenerator, in: db, for: user)

        // Per-subject notices replace the aggregate whenever level-ups are
        // selected. The aggregate counts levels ("46 levels gained!"), which
        // Ollie rejected as noise on 14 September, so a forged Kinetics
        // balance no longer reinstates it beside the congratulations; the
        // forge is still celebrated when the result opens. Otherwise preserve
        // the existing summary/reward preferences.
        if levelNotices.isEmpty || !preferences.levelUps, deliveryCreationEnabled, presented.isPushEligible {
            // Only this user's own registered devices: a push about one
            // account's workout must never reach another account's phone.
            let registrations = try Row.fetchAll(
                db,
                sql: """
                    SELECT installation_id, platform, revision
                    FROM device_push_registration
                    WHERE user_id = ? AND enabled = 1
                    ORDER BY installation_id ASC, platform ASC
                    """,
                arguments: [user.rawValue]
            )
            for registration in registrations {
                let deliveryID = deliveryIDGenerator()
                let apnsID = apnsIDGenerator().uuidString.lowercased()
                guard (1...64).contains(deliveryID.utf8.count) else {
                    throw SQLiteWorkoutOutcomeFinalizerError.invalidDeliveryIdentity
                }
                try db.execute(
                    sql: """
                        INSERT INTO push_delivery (
                            user_id, delivery_id, event_id, installation_id, platform,
                            registration_revision, apns_id, collapse_id,
                            state, attempts, created_at, due_at, expires_at
                        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'pending', 0, ?, ?, ?)
                        """,
                    arguments: [
                        user.rawValue,
                        deliveryID,
                        shell.eventID,
                        registration["installation_id"] as String,
                        registration["platform"] as String,
                        registration["revision"] as Int,
                        apnsID,
                        shell.eventID,
                        finalizedAt.timeIntervalSince1970,
                        finalizedAt.timeIntervalSince1970,
                        finalizedAt.addingTimeInterval(86_400).timeIntervalSince1970
                    ]
                )
            }
        }
        try recordRookPractice(workoutID: workoutID, at: finalizedAt, in: db, for: user)
        try grantPlumKnot(workoutID: workoutID, at: finalizedAt, in: db, for: user)
        try trigger(.afterDeliveries)

        return stored
    }

    private func trigger(_ point: SQLiteTerminalOutcomeFailpoint) throws {
        guard failpoint == point else { return }
        switch point {
        case .none:
            return
        case .afterEnergyUpdate:
            throw SQLiteTerminalOutcomeInjectedFailure.afterEnergyUpdate
        case .afterEventHeader:
            throw SQLiteTerminalOutcomeInjectedFailure.afterEventHeader
        case .afterSkillRows:
            throw SQLiteTerminalOutcomeInjectedFailure.afterSkillRows
        case .afterPresentation:
            throw SQLiteTerminalOutcomeInjectedFailure.afterPresentation
        case .afterReceipt:
            throw SQLiteTerminalOutcomeInjectedFailure.afterReceipt
        case .afterDeliveries:
            throw SQLiteTerminalOutcomeInjectedFailure.afterDeliveries
        }
    }
}

/// The workout's drop as its outcome may reference it: sealed while its
/// `session_drop` bundle is unopened. The bundle is stamped opened all at
/// once, and the open route refuses a workout whose Energy is still pending,
/// so at finalisation a bundle is always whole and shut. `clueCasket` when a
/// clue scroll this workout completed paid into it (`judgeClueScrolls`).
/// Equipment finds and pets have no open step and are never sealed here.
private func readSealedDropReward(
    workoutID: String,
    for user: UserID,
    in db: Database
) throws -> WorkoutOutcomeReward? {
    let sealed = try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM session_drop
                       WHERE user_id = ? AND workout_id = ? AND opened_at IS NULL)
        """, arguments: [user.rawValue, workoutID]) ?? false
    guard sealed else { return nil }
    let clueCasket = try Bool.fetchOne(db, sql: """
        SELECT EXISTS (SELECT 1 FROM clue_scroll
                       WHERE user_id = ? AND completed_workout_id = ? AND completed_at IS NOT NULL)
        """, arguments: [user.rawValue, workoutID]) ?? false
    return .sealed(dropID: workoutID, clueCasket: clueCasket)
}

private func readStoredMuscleMemoryXP(
    workoutID: String,
    for user: UserID,
    from db: Database
) throws -> [Skill: Double] {
    let rows = try Row.fetchAll(db, sql: """
        SELECT skill, SUM(xp_bonus) AS total
        FROM muscle_memory_event
        WHERE user_id = ? AND workout_id = ?
        GROUP BY skill
        """, arguments: [user.rawValue, workoutID])
    return try rows.reduce(into: [:]) { result, row in
        guard let skill = Skill(rawValue: row["skill"] as String) else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidProgression(workoutID: workoutID)
        }
        result[skill] = row["total"] as Double
    }
}

private func readBaseEarnedXP(
    workoutID: String,
    for user: UserID,
    from db: Database
) throws -> [Skill: Double] {
    let rows = try Row.fetchAll(
        db,
        sql: """
            SELECT skill, SUM(xp) AS total
            FROM xp_event
            WHERE user_id = ? AND workout_id = ? AND kind = 'earned'
            GROUP BY skill
            """,
        arguments: [user.rawValue, workoutID]
    )
    return try rows.reduce(into: [:]) { totals, row in
        guard let skill = Skill(rawValue: row["skill"] as String) else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidProgression(
                workoutID: workoutID
            )
        }
        let total: Double = row["total"]
        guard total.isFinite, total >= 0 else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidProgression(
                workoutID: workoutID
            )
        }
        totals[skill] = total
    }
}

private func readNotificationPreferences(
    for user: UserID,
    from db: Database
) throws -> NotificationPreferenceSet {
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT workout_summaries, level_ups, loot_ready,
                   zero_xp_diagnostics, decay_warnings, bonus_events
            FROM notification_preference WHERE user_id = ? AND singleton_id = 1
            """,
        arguments: [user.rawValue]
    ) else {
        throw SQLiteWorkoutOutcomeFinalizerError.invalidPresentation(
            workoutID: "<preferences>"
        )
    }
    return NotificationPreferenceSet(
        workoutSummaries: row["workout_summaries"] as Int == 1,
        levelUps: row["level_ups"] as Int == 1,
        lootReady: row["loot_ready"] as Int == 1,
        zeroXPDiagnostics: row["zero_xp_diagnostics"] as Int == 1,
        decayWarnings: row["decay_warnings"] as Int == 1,
        bonusEvents: row["bonus_events"] as Int == 1
    )
}

private func storedSource(
    _ raw: String,
    workoutID: String
) throws -> WorkoutOutcomeSource {
    guard let source = WorkoutOutcomeSource(rawValue: raw) else {
        throw SQLiteWorkoutOutcomeFinalizerError.invalidEvent(
            workoutID: workoutID
        )
    }
    return source
}

func readStoredWorkoutOutcome(
    eventID: String,
    for user: UserID,
    from db: Database,
    bests knownBests: [LevelUpSubject: Int]? = nil
) throws -> WorkoutOutcomePayload? {
    guard let row = try Row.fetchOne(
        db,
        sql: """
            SELECT event.schema_version, event.event_id, event.source,
                   event.source_workout_id, event.workout_id,
                   event.workout_title, event.occurred_at,
                   event.finalized_at, event.energy_status,
                   event.energy_tier, event.multiplier_numerator,
                   event.multiplier_denominator, event.total_xp,
                   event.total_level_before, event.total_level_after,
                   reward.drop_id AS reward_drop_id, reward.clue_casket AS reward_clue_casket,
                   presentation.content_version, presentation.category,
                   presentation.category_identifier, presentation.title,
                   presentation.body, presentation.icon_token,
                   presentation.action_identifier,
                   presentation.action_title, presentation.route,
                   receipt.seen_at
            FROM game_event event
            JOIN game_event_presentation presentation
              ON presentation.event_id = event.event_id
            JOIN event_receipt receipt ON receipt.event_id = event.event_id
            LEFT JOIN game_event_reward reward
              ON reward.event_id = event.event_id AND reward.user_id = event.user_id
            WHERE event.event_id = ? AND event.user_id = ? AND event.state = 'terminal'
            """,
        arguments: [eventID, user.rawValue]
    ) else { return nil }

    guard let source = WorkoutOutcomeSource(rawValue: row["source"] as String),
          let status = RecoveryEnergyXPStatus(rawValue: row["energy_status"] as String),
          let category = WorkoutOutcomePresentationCategory(
              rawValue: row["category"] as String
          ),
          let categoryIdentifier = WorkoutOutcomeCategoryIdentifier(
              rawValue: row["category_identifier"] as String
          ),
          let action = WorkoutOutcomeActionIdentifier(
              rawValue: row["action_identifier"] as String
          ),
          let route = WorkoutOutcomePresentationRouteToken(
              rawValue: row["route"] as String
          ) else {
        throw SQLiteWorkoutOutcomeFinalizerError.invalidEvent(
            workoutID: row["source_workout_id"]
        )
    }
    let tierRaw: String? = row["energy_tier"]
    let tier = tierRaw.flatMap(RecoveryEnergyXPTier.init(rawValue:))
    if tierRaw != nil, tier == nil {
        throw SQLiteWorkoutOutcomeFinalizerError.invalidEnergy(
            workoutID: row["source_workout_id"]
        )
    }
    let icon: WorkoutOutcomeIconToken
    do {
        icon = try WorkoutOutcomeIconToken(rawValue: row["icon_token"])
    } catch {
        throw SQLiteWorkoutOutcomeFinalizerError.invalidPresentation(
            workoutID: row["source_workout_id"]
        )
    }

    let energy = WorkoutOutcomeEnergyXP(
        status: status,
        tier: tier,
        multiplierNumerator: row["multiplier_numerator"],
        multiplierDenominator: row["multiplier_denominator"]
    )
    // Read from the award row itself, frozen there (already priced by
    // Energy's multiplier) when the workout was finalized. `muscle_memory_
    // event` is NOT append-only — `SQLiteProjectionStore` deletes and
    // rewrites a non-frozen workout's rows on every replay (a Hevy edit, a
    // backdated weigh-in) — so re-deriving this figure from it on every read
    // would let a later edit change, or invalidate, a receipt that must stay
    // frozen. A row written before this column existed reads as 0 (its
    // `DEFAULT`), i.e. no tag — even though `xp_awarded` has included the
    // bonus since `2340a54b` (8 Sep); it was just never stored separately
    // before this migration. A workout finalized between then and the
    // migration will show no tag despite having genuinely earned one; that
    // is an accepted gap (no backfill), not a correct result.
    let awardRows = try Row.fetchAll(
        db,
        sql: """
            SELECT skill, xp_awarded, total_xp_before, total_xp_after,
                   level_before, level_after, muscle_memory_bonus_xp
            FROM game_event_skill_award
            WHERE event_id = ? AND user_id = ? ORDER BY ordinal ASC
            """,
        arguments: [eventID, user.rawValue]
    )
    // Kept with the notice of each raised skill, which the finalizer has yet to write when it reads its own receipt.
    let bests = try knownBests ?? readLevelBestsBefore(eventID: eventID, for: user, from: db)
    let awards = try awardRows.map { awardRow in
        guard let skill = Skill(rawValue: awardRow["skill"] as String) else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidProgression(
                workoutID: row["source_workout_id"]
            )
        }
        return WorkoutOutcomeSkillAward(
            skill: skill,
            xpAwarded: awardRow["xp_awarded"],
            totalXPBefore: awardRow["total_xp_before"],
            totalXPAfter: awardRow["total_xp_after"],
            levelBefore: awardRow["level_before"],
            levelAfter: awardRow["level_after"],
            muscleMemoryBonusXP: awardRow["muscle_memory_bonus_xp"], bestLevelBefore: bests[.skill(skill)]
        )
    }
    let finalizedAt: Double = row["finalized_at"]
    let seenAt: Double? = row["seen_at"]
    let rewardDropID: String? = row["reward_drop_id"]
    let rewardClueCasket: Int? = row["reward_clue_casket"]
    let snapshotRows = try Row.fetchAll(db, sql: """
        SELECT skill, as_of, total_xp_before, total_xp_after, level_before, level_after
        FROM game_event_progression WHERE event_id = ? AND user_id = ? ORDER BY ordinal
        """, arguments: [eventID, user.rawValue])
    let progression: WorkoutOutcomeProgressionSnapshot?
    if snapshotRows.isEmpty {
        progression = nil
    } else {
        let skills = try snapshotRows.map { snapshot -> WorkoutOutcomeSkillProgression in
            guard let skill = Skill(rawValue: snapshot["skill"] as String),
                  (snapshot["as_of"] as Double) == finalizedAt else {
                throw SQLiteWorkoutOutcomeFinalizerError.invalidProgression(workoutID: row["source_workout_id"])
            }
            return .init(skill: skill, totalXPBefore: snapshot["total_xp_before"], totalXPAfter: snapshot["total_xp_after"],
                         levelBefore: snapshot["level_before"], levelAfter: snapshot["level_after"])
        }
        progression = .init(asOf: Date(timeIntervalSince1970: finalizedAt), skills: skills, bests: bests)
    }
    let outcome = WorkoutOutcomePayload(
        schemaVersion: row["schema_version"],
        id: row["event_id"],
        source: source,
        sourceWorkoutID: row["source_workout_id"],
        workoutID: row["workout_id"],
        workoutTitle: row["workout_title"],
        occurredAt: Date(timeIntervalSince1970: row["occurred_at"]),
        finalizedAt: Date(timeIntervalSince1970: finalizedAt),
        energyXP: energy,
        totalXP: row["total_xp"],
        totalLevelBefore: row["total_level_before"],
        totalLevelAfter: row["total_level_after"],
        skillAwards: awards,
        reward: rewardDropID.map { .sealed(dropID: $0, clueCasket: rewardClueCasket == 1) },
        presentation: WorkoutOutcomePresentationPayload(
            contentVersion: row["content_version"],
            category: category,
            categoryIdentifier: categoryIdentifier,
            title: row["title"],
            body: row["body"],
            iconToken: icon,
            actionIdentifier: action,
            actionTitle: row["action_title"],
            route: route
        ),
        seenAt: seenAt.map(Date.init(timeIntervalSince1970:)),
        progression: progression,
        kinetics: try readKineticsReceipt(workoutID: row["source_workout_id"], in: db, for: user),
        bonusWeekend: try readBonusWeekend(workoutID: row["source_workout_id"], in: db, for: user),
        comeback: try readComeback(sourceID: row["source_workout_id"], in: db, for: user),
        petWins: try readAcceptedWorkoutPetWins(workoutID: row["source_workout_id"], for: user, from: db),
        brokenGear: try readBrokenGear(workoutID: row["source_workout_id"], in: db, for: user)
    )
    do {
        return try outcome.validated()
    } catch {
        throw SQLiteWorkoutOutcomeFinalizerError.invalidEvent(
            workoutID: outcome.sourceWorkoutID
        )
    }
}

/// v16 makes each pet permanent with a restricted source-workout FK. Both
/// Hevy and Health commit accepted wins before finishing this outcome. Reads
/// therefore expose the same causal evidence after retries and soft deletion,
/// without re-rolling or inferring a win from current collection differences.
/// Called only by the terminal outcome reader, never for pending shells.
///
/// A run, ride or row inside the workout is paid under an id of its own and has
/// no result of its own, so a pet it won is named here. One that Apple Health
/// had sent first (`linked`) was announced then, as `readActivitiesForNotice` has it.
private func readAcceptedWorkoutPetWins(workoutID: String, for user: UserID, from db: Database) throws -> [Skill] {
    let values = try String.fetchAll(db, sql: """
        SELECT skill FROM skill_pet WHERE user_id = ? AND (source_workout_id = ? OR source_workout_id IN (
            SELECT activity_id FROM activity_record
            WHERE user_id = ? AND source = 'hevy' AND source_workout_id = ? AND link_state IN ('founding', 'separated')))
        """, arguments: [user.rawValue, workoutID, user.rawValue, workoutID])
    let skills = try values.map { raw -> Skill in
        guard let skill = Skill(rawValue: raw) else {
            throw SQLiteWorkoutOutcomeFinalizerError.invalidEvent(workoutID: workoutID)
        }
        return skill
    }
    let set = Set(skills)
    guard set.count == skills.count else {
        throw SQLiteWorkoutOutcomeFinalizerError.invalidEvent(workoutID: workoutID)
    }
    return Skill.allCases.filter(set.contains)
}
