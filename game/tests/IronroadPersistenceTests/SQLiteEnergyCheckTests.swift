import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Energy checks and level protection")
struct SQLiteEnergyCheckTests {
    let start = Date(timeIntervalSince1970: 10_000)
    let end = Date(timeIntervalSince1970: 10_600)
    let now = Date(timeIntervalSince1970: 20_000)

    @Test func openWorkoutsAppearAsChallenges() async throws {
        let database = try await fixture()
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        let challenge = try #require(try await store.pendingChallenges(limit: 50, for: .owner).challenges.first)
        #expect(challenge.workoutID == "checked")
        #expect(challenge.deadlineAt == start.addingTimeInterval(604800))
        #expect(try await store.pendingChallenges(limit: 50, for: UserID("other")).challenges.isEmpty)
    }

    @Test func sameTierAttestationConfirms() async throws {
        let database = try await fixture(balance: 22)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        let before = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        let response = try await store.apply(attestation(balance: 25), for: .owner)
        guard case .applied = response else { Issue.record("Expected confirmation, got \(response)"); return }
        #expect(try await SQLiteSkillXPStore(database: database).totals(for: .owner) == before)
        try await database.writer.read { db throws -> Void in
            #expect(try Int.fetchOne(db, sql: "SELECT changed FROM recovery_energy_check") == 0)
            #expect(try Double.fetchOne(db, sql: "SELECT check_confirmed_at FROM recovery_energy_xp_outcome") == now.timeIntervalSince1970)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment") == 0)
        }
    }

    @Test func cappedCheckKeepsEveryShownLevel() async throws {
        let database = try await fixture(seed: [.chest: 1000, .triceps: 300])
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        let response = try await store.apply(attestation(balance: 7), for: .owner)
        guard case .applied = response else { Issue.record("Expected correction, got \(response)"); return }
        let measurements = try await SQLiteMonitoringStore(database: database).measure(at: now, for: .owner)
        let report = MonitoringEvaluator.evaluate(measurements: measurements, thresholds: .default, now: now)
        #expect(try #require(report.signals.first { $0.id.rawValue == "energyProvisionalScores" }).value == 1)
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        #expect(totals.first { $0.skill == .chest }?.total == 1154)
        #expect(totals.first { $0.skill == .triceps }?.total == 388)
        try await database.writer.read { db throws -> Void in
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(amount) FROM energy_history_adjustment WHERE skill = 'chest'")!.roundedToCents == -186.10)
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(amount) FROM energy_history_adjustment WHERE skill = 'triceps'")!.roundedToCents == -24.23)
            #expect(try Double.fetchOne(db, sql: "SELECT xp FROM xp_event WHERE kind = 'granted' AND workout_id LIKE 'energy-floor:%' AND skill = 'chest'")!.roundedToCents == 68.98)
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM energy_history_adjustment WHERE operation_kind <> 'energyCheck'") == 0)
            #expect(try String.fetchOne(db, sql: "SELECT scored_status FROM recovery_energy_xp_outcome") == "neutralUnavailable")
            #expect(try Int.fetchOne(db, sql: "SELECT scored_balance FROM recovery_energy_xp_outcome") == nil)
        }
    }

    @Test func upwardCheckAndOrdinaryNoOpAreImmutable() async throws {
        let database = try await fixture(balance: 22)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        let response = try await store.apply(attestation(balance: 48), for: .owner)
        guard case .applied = response else { Issue.record("Expected upward check, got \(response)"); return }
        try await database.writer.write { db throws -> Void in
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(amount) FROM energy_history_adjustment")!.roundedToCents == 113.08)
            #expect(try Int.fetchOne(db, sql: "SELECT scored_balance FROM recovery_energy_xp_outcome") == 22)
            let before = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment ORDER BY source_kind, source_id, skill, component, revision")
            let original = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_origin_amount")
            _ = try performReplay(anchor: nil, reason: .energyFinalized, now: now, in: db, for: .owner)
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment ORDER BY source_kind, source_id, skill, component, revision") == before)
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_origin_amount") == original)
        }
        let repeatResponse = try await store.apply(attestation(balance: 48), for: .owner)
        guard case .duplicate = repeatResponse else { Issue.record("Expected exact duplicate"); return }
        let different = try await store.apply(attestation(balance: 7), for: .owner)
        guard case .duplicate = different else { Issue.record("Confirmed check must be inert"); return }
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.isEmpty)
    }

    @Test func staleCursorAndWrongUserWriteNothing() async throws {
        let database = try await fixture(balance: 22)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        let stale = RecoveryEnergyXPAttestationPayload(formulaVersion: 1, evidenceVersion: 1,
            workoutID: "checked", challenge: "task10-challenge", preWorkoutBalance: 50,
            energyRulesVersion: 1, storeInstanceID: "phone", ledgerRevision: 2, workoutCursor: 0,
            computedAt: now, evidenceStatus: .complete)
        #expect(try await store.apply(stale, for: .owner) == .stale)
        #expect(try await store.apply(attestation(balance: 7), for: UserID("other")) == .notFound)
    }

    @Test func recoveryUnavailableKeepsOpen() async throws {
        let database = try await fixture(balance: 22)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        let unavailable = RecoveryEnergyXPAttestationPayload(formulaVersion: 1, evidenceVersion: 1,
            workoutID: "checked", challenge: "task10-challenge", preWorkoutBalance: nil,
            energyRulesVersion: 1, storeInstanceID: "phone", ledgerRevision: 2, workoutCursor: 1,
            computedAt: now, evidenceStatus: .recoveryUnavailable)
        let response = try await store.apply(unavailable, for: .owner)
        guard case .pending = response else { Issue.record("Unavailable evidence must leave the check open"); return }
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.count == 1)
    }

    /// An iPad on an account whose Energy the iPhone keeps.
    private func tabletAnswer(balance: Int? = 7, cursor: Int64 = 1) -> RecoveryEnergyXPAttestationPayload {
        .init(formulaVersion: 1, evidenceVersion: 1, workoutID: "checked", challenge: "task10-challenge",
              preWorkoutBalance: balance, energyRulesVersion: 1, storeInstanceID: "tablet", ledgerRevision: 2,
              workoutCursor: cursor, computedAt: now, evidenceStatus: balance == nil ? .recoveryUnavailable : .complete)
    }

    /// Whichever way it answers, the question stays open for the keeper, and it
    /// is never told "stale", which would make it refresh and ask again for ever.
    @Test func aFollowersAnswerWaitsAndWritesNothing() async throws {
        let database = try await fixture(balance: 22)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        let before = try await snapshot(database)
        for answer in [tabletAnswer(), tabletAnswer(cursor: 0), tabletAnswer(balance: nil)] {
            guard case .pending(let outcome) = try await store.apply(answer, for: .owner) else {
                Issue.record("A follower's answer must wait"); return
            }
            #expect(outcome.status == .pending && outcome.preWorkoutBalance == nil)
            #expect(throws: Never.self) { try outcome.validated() }
        }
        #expect(try await snapshot(database) == before)
        guard case .applied = try await store.apply(attestation(balance: 7), for: .owner) else { Issue.record("The keeper may answer"); return }
        guard case .duplicate = try await store.apply(tabletAnswer(), for: .owner) else { Issue.record("The question is closed"); return }
    }

    @Test func theLedgerAWorkoutWasScoredFromMayStillAnswer() async throws {
        let database = try await fixture(balance: 22)
        let takenOver = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "tablet", ledgerRevision: 1, balance: 30, asOf: start.addingTimeInterval(40 * 3_600),
            workoutCursor: 0, passiveAnchor: start)
        guard case .stored = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(takenOver,
            body: APIJSONCoding.encode(takenOver), receivedAt: takenOver.asOf, for: .owner) else {
            Issue.record("The iPad should have taken over"); return
        }
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        guard case .applied = try await store.apply(attestation(balance: 7), for: .owner) else {
            Issue.record("The iPhone knows how the night before went"); return
        }
    }

    @Test func withNoReadingAnyDeviceMayAnswer() async throws {
        let database = try await fixture()
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        guard case .applied = try await store.apply(tabletAnswer(), for: .owner) else { Issue.record("Nobody keeps this Energy yet"); return }
    }

    @Test(arguments: [false, true]) func disabledAndClosedAreInert(closed: Bool) async throws {
        let database = try await fixture(balance: 22)
        let clock = closed ? start.addingTimeInterval(604800) : now
        let store = SQLiteRecoveryEnergyXPStore(database: database, checksEnabled: closed, now: { clock })
        let before = try await snapshot(database)
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.isEmpty)
        guard case .duplicate = try await store.apply(attestation(balance: 7), for: .owner) else {
            Issue.record("Closed/disabled check must return current terminal outcome"); return
        }
        #expect(try await snapshot(database) == before)
    }

    @Test func checkFailureRollsBackEverything() async throws {
        let database = try await fixture(seed: [.chest: 1000, .triceps: 300])
        try await database.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER reject_check AFTER INSERT ON recovery_energy_check BEGIN SELECT RAISE(ABORT, 'injected after replay and floor'); END")
        }
        let before = try await snapshot(database)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        await #expect(throws: DatabaseError.self) { try await store.apply(attestation(balance: 7), for: .owner) }
        #expect(try await snapshot(database) == before)
    }

    @Test func negativeRawTotalGetsFullFloorCredit() throws {
        let shown = [SkillTotals(skill: .chest, earned: 388, granted: 0)]
        let replayed = [SkillTotals(skill: .chest, earned: 10, granted: 0, decayed: 30)]
        #expect(try energyCheckFloorCredits(shown: shown, replayed: replayed) == [.chest: 408])
    }

    @Test(arguments: [10_600.0, 86_399.999, 86_400.0])
    func floorTimestampAndNoOpReplayAreStable(checkTime: Double) async throws {
        let database = try await fixture(seed: [.chest: 1000, .triceps: 300])
        let at = Date(timeIntervalSince1970: checkTime)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { at })
        guard case .applied = try await store.apply(attestation(balance: 7), for: .owner) else {
            Issue.record("Expected floor"); return
        }
        let before = try await snapshot(database)
        let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        try await database.writer.write { db throws -> Void in
            #expect(try Double.fetchOne(db, sql: "SELECT occurred_at FROM xp_event WHERE workout_id LIKE 'energy-floor:%' LIMIT 1") == at.timeIntervalSince1970)
            _ = try performReplay(anchor: nil, reason: .energyFinalized, now: at, in: db, for: .owner)
            let entries = try readProjectionStream(from: db, for: .owner, bodyMassResolver: { _, _, _ in nil }).0
            #expect(entries.contains { if case .grant(let grant) = $0 { return grant.isEnergyFloor }; return false })
        }
        #expect(try await SQLiteSkillXPStore(database: database).totals(for: .owner) == totals)
        let after = try await snapshot(database)
        for table in ["skill_decay_event", "energy_history_source", "energy_history_origin_amount", "energy_history_adjustment", "recovery_energy_check"] {
            #expect(before[table] == after[table])
        }
    }

    @Test func floorOwnershipIsUserScopedAndPrefixIsNotProof() async throws {
        let database = try await fixture(seed: [.chest: 1000, .triceps: 300])
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, now: { now }).apply(attestation(balance: 7), for: .owner)
        try await database.writer.write { db throws -> Void in
            let floor = try #require(try String.fetchOne(db, sql: "SELECT floor_award_id FROM recovery_energy_check"))
            let other = try UserID("other")
            // xp_event permits scoped rows with the same award ID. The foreign
            // account's check must never authenticate this grant's tie rank.
            try db.execute(sql: "INSERT INTO xp_event(user_id,workout_id,skill,xp,kind,occurred_at) VALUES (?,?,'chest',1,'granted',20000)", arguments: [other.rawValue, floor])
            try claimAward(workoutID: "energy-floor:unowned", kind: .granted, occurredAt: now, in: db, for: .owner)
            try db.execute(sql: "INSERT INTO xp_event(user_id,workout_id,skill,xp,kind,occurred_at) VALUES ('owner','energy-floor:unowned','back',1,'granted',20000)")
            let foreign = try readProjectionStream(from: db, for: other, bodyMassResolver: { _, _, _ in nil }).0
            #expect(foreign.allSatisfy { if case .grant(let grant) = $0 { return !grant.isEnergyFloor }; return false })
            let own = try readProjectionStream(from: db, for: .owner, bodyMassResolver: { _, _, _ in nil }).0
            #expect(own.contains { if case .grant(let grant) = $0 { return grant.id == "energy-floor:unowned" && !grant.isEnergyFloor }; return false })
            #expect(throws: Projection.Error.self) {
                try readProjectionStream(from: db, for: other, bodyMassResolver: { _, _, _ in nil },
                    energyHistoryOwner: .energyCheck(user: .owner, operationID: UUID()))
            }
        }
    }

    @Test func floorRankPreservesEveryLegacyComparatorPair() {
        let at = now
        let legacy: [ProjectionEntry] = ["a", "z"].flatMap { id in [
            .grant(.init(id: id, occurredAt: at, xpBySkill: [.chest: 1])),
            .derivedAward(.init(id: id, occurredAt: at, scoringVersion: 1, xpBySkill: [.chest: 1], source: "test")),
            .workout(.init(id: id, occurredAt: at, scoringVersion: 1, exercises: [], energyMultiplier: 1, bodyMassKilograms: nil, deleted: false))
        ] }
        for (leftIndex, left) in legacy.enumerated() {
            for (rightIndex, right) in legacy.enumerated() { #expect(left.precedes(right) == (leftIndex < rightIndex)) }
        }
        let floor = ProjectionEntry.grant(.init(id: "0", occurredAt: at, xpBySkill: [.chest: 1], isEnergyFloor: true))
        for entry in legacy { #expect(entry.precedes(floor)); #expect(!floor.precedes(entry)) }
        let later = ProjectionEntry.grant(.init(id: "0", occurredAt: at.addingTimeInterval(1), xpBySkill: [.chest: 1]))
        #expect(floor.precedes(later))
    }

    @Test func legacyAttestationBodyAppliesAsCheck() async throws {
        let database = try await fixture(balance: 22)
        let body = Data("""
            {"schemaVersion":1,"workoutID":"checked","challenge":"task10-challenge","preWorkoutBalance":48,
             "energyRulesVersion":1,"storeInstanceID":"phone","ledgerRevision":2,"workoutCursor":1,
             "computedAt":-978287200,"evidenceStatus":"complete"}
            """.utf8)
        let decoded = try JSONDecoder().decode(RecoveryEnergyXPAttestationPayload.self, from: body)
        guard case .applied(let outcome) = try await SQLiteRecoveryEnergyXPStore(database: database, now: { now }).apply(decoded, for: .owner) else {
            Issue.record("Old body must apply"); return
        }
        #expect(outcome.tier == .normal)
    }

    @Test func genuineChangedCheckWithZeroNetRetainsAffectedMetadata() async throws {
        let database = try await fixture(xp: [.chest: 83])
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, now: { now }).apply(attestation(balance: 7), for: .owner)
        try await database.writer.read { db throws -> Void in
            #expect(try Double.fetchOne(db, sql: "SELECT SUM(amount) FROM energy_history_adjustment") == 0)
            let header = try #require(try Row.fetchOne(db, sql: "SELECT changed,final_totals_json FROM recovery_energy_check"))
            #expect(header["changed"] as Int == 1)
            let json: String = header["final_totals_json"]
            let totals = try JSONDecoder().decode(EnergyCheckTotals.self, from: Data(json.utf8))
            let chest = try #require(totals.skills.first { $0.skill == .chest })
            #expect(chest.affected && chest.beforeTotal == 83 && chest.afterTotal == 83 && chest.floorCredit == 62.25)
            #expect(totals.skills.filter(\.affected).map(\.skill) == [.chest])
        }
    }

    @Test func floorRetryUsesAccumulatedPrecisionAndCommitsOneGrant() async throws {
        let database = try IronroadDatabase.inMemory()
        try await SQLiteSkillXPStore(database: database).append(workoutID: "large", xpBySkill: [.chest: 1e16], kind: .granted, occurredAt: start, for: .owner)
        try await database.writer.write { db throws -> Void in
            try db.execute(sql: "INSERT INTO skill_decay_event(user_id,skill,evaluated_day,xp_removed,occurred_at) VALUES ('owner','chest','1970-01-01',9999999999999918,10000)")
            let shown = [SkillTotals(skill: .chest, earned: 83, granted: 0)]
            var credits = try energyCheckFloorCredits(shown: shown, replayed: readTotals(in: db, for: .owner))
            #expect(credits[.chest] == 1)
            let operation = UUID()
            let id = "energy-floor:" + operation.uuidString.lowercased()
            // Isolate the floor construction phase; no incomplete check or
            // unowned floor escapes this test savepoint.
            try db.inSavepoint {
                try writeEnergyCheckFloor(id: id, credits: &credits, shown: shown, at: now, in: db, for: .owner,
                    owner: .energyCheck(user: .owner, operationID: operation))
                #expect(credits[.chest] == 3)
                #expect(try readTotals(in: db, for: .owner).first { $0.skill == .chest }!.total == 86)
                #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_event WHERE workout_id=?", arguments: [id]) == 1)
                #expect(try Double.fetchOne(db, sql: "SELECT xp FROM xp_event WHERE workout_id=?", arguments: [id]) == 3)
                return .rollback
            }
        }
    }

    @Test func futureFactDefersWithoutConfirming() async throws {
        let database = try await fixture(balance: 22)
        try await SQLiteSkillXPStore(database: database).append(workoutID: "future-grant", xpBySkill: [.back: 100],
            kind: .granted, occurredAt: now.addingTimeInterval(60), for: .owner)
        let before = try await snapshot(database)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { now })
        guard case .pending = try await store.apply(attestation(balance: 7), for: .owner) else { Issue.record("Future fact must defer"); return }
        #expect(try await snapshot(database) == before)
        #expect(try await store.pendingChallenges(limit: 50, for: .owner).challenges.count == 1)
    }

    @Test func checkChildrenRequireExactScopedHeaderAndFloorRequiresOwner() async throws {
        let database = try await fixture(balance: 22)
        _ = try await SQLiteRecoveryEnergyXPStore(database: database, now: { now }).apply(attestation(balance: 48), for: .owner)
        try await database.writer.write { db throws -> Void in
            let check = try #require(try Row.fetchOne(db, sql: "SELECT operation_key,projection_run_id FROM recovery_energy_check"))
            let operation: String = check["operation_key"], run: Int64 = check["projection_run_id"]
            let otherRun = try recordProjectionRun(reason: .energyFinalized, now: now, workoutsReplayed: 0, levelsChanged: [:], in: db, for: .owner)
            for (owner, key, runID) in [("other",operation,run),("owner","energy-check:wrong",run),("owner",operation,otherRun.runID)] {
                #expect(throws: DatabaseError.self) {
                    try db.execute(sql: """
                        INSERT INTO energy_history_adjustment(user_id,operation_key,operation_kind,occurred_at,projection_run_id,
                            source_kind,source_id,skill,component,amount,after_amount,revision)
                        VALUES (?,?,'energyCheck',20000,?,'award','checked','chest','earned',1,1,99)
                        """, arguments: [owner,key,runID])
                }
            }
            var credits: [Skill: Double] = [.chest: 1]
            #expect(throws: Projection.Error.self) {
                try writeEnergyCheckFloor(id: "energy-floor:unowned", credits: &credits,
                    shown: readTotals(in: db, for: .owner), at: now, in: db, for: .owner, owner: .ordinary)
            }
            #expect(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM xp_award WHERE workout_id='energy-floor:unowned'") == 0)
        }
    }

    @Test func exactGraceEndAndTiedWorkoutReplayAreStable() async throws {
        let database = try await fixture()
        let old = end.addingTimeInterval(-21 * 86400)
        let debit = RecoveryEnergyWorkoutDebit(workoutID: "old", startedAt: old.addingTimeInterval(-600), occurredAt: old,
            title: "Old bench", cost: 10, formulaVersion: 1)
        let shares = [WorkoutXPAttributionPayload(skill: .chest, xp: 1000)]
        let workout = WorkoutDetailPayload(id: "old", title: "Old bench", startedAt: debit.startedAt, endedAt: old,
            attributions: shares, exercises: [.init(index: 0, title: "Bench", templateID: "bench", sets: [
                .init(index: 0, type: "normal", weightKilograms: 100, repetitions: 5, distanceMetres: nil,
                      durationSeconds: nil, rpe: nil, attributions: shares, isScored: true, message: nil)
            ])], detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit)
        _ = try await SQLiteWorkoutScoreStore(database: database, workoutXPFinalizationPolicy: .immediateNeutral,
            now: { old }, user: .owner, pilotDropRoll: { 0.999 }).commit(workoutID: "old", xpBySkill: [.chest: 1000],
                kind: .earned, occurredAt: old, rollingBests: [:], workout: workout, recoveryEnergyDebit: debit)
        try await database.writer.write { db throws -> Void in
            let input = WorkoutScoringInput(bodyMassAtIngestKilograms: 80, exercises: [
                .init(sourceExerciseIndex: 0, exerciseType: "weight_reps", sets: [.init(sourceSetIndex: 0, effectiveLoadAtIngest: 100)], modifiersBySkill: [:])
            ])
            try db.execute(sql: "INSERT INTO workout_scoring_input(user_id,workout_id,input_json) VALUES ('owner','old',?)",
                arguments: [String(decoding: try JSONEncoder().encode(input), as: UTF8.self)])
            _ = try performReplay(anchor: nil, reason: .energyFinalized, now: end, in: db, for: .owner)
            let phone = RecoveryEnergyXPAttestationPayload(formulaVersion: 1, evidenceVersion: 1, workoutID: "checked",
                challenge: "task10-challenge", preWorkoutBalance: 7, energyRulesVersion: 1, storeInstanceID: "phone",
                ledgerRevision: 2, workoutCursor: 2, computedAt: end, evidenceStatus: .complete)
            let evidence = EnergyCheckEvidence(balance: 7, source: .phoneAttestation, attestation: phone)
            let first = try applyEnergyCheck(workoutID: "checked", evidence: evidence, at: end, for: .owner, in: db, bodyMassResolver: { _, _, _ in nil })
            guard case .changed = first else { Issue.record("Expected grace-boundary floor"); return }
            let totals = try readTotals(in: db, for: .owner)
            #expect(totals.first { $0.skill == .chest }!.level == 10)
            let history = try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment ORDER BY operation_key,source_id,skill,component")
            let decay = try Row.fetchAll(db, sql: "SELECT * FROM skill_decay_event ORDER BY skill,evaluated_day")
            #expect(try applyEnergyCheck(workoutID: "checked", evidence: evidence, at: end, for: .owner, in: db, bodyMassResolver: { _, _, _ in nil }) == first)
            _ = try performReplay(anchor: nil, reason: .energyFinalized, now: end, in: db, for: .owner)
            #expect(try readTotals(in: db, for: .owner) == totals)
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM energy_history_adjustment ORDER BY operation_key,source_id,skill,component") == history)
            #expect(try Row.fetchAll(db, sql: "SELECT * FROM skill_decay_event ORDER BY skill,evaluated_day") == decay)
        }
    }

    func snapshot(_ database: IronroadDatabase) async throws -> [String: [SQLiteTestRowSnapshot]] {
        try await database.writer.read { db in
            let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name")
            return try Dictionary(uniqueKeysWithValues: tables.map { ($0, try SQLiteTestRowSnapshot.fetchAll(db, sql: "SELECT * FROM \($0) ORDER BY rowid")) })
        }
    }

    func fixture(balance: Int? = nil, seed: [Skill: Double] = [:], xp: [Skill: Double] = [.chest: 340.09717950828417, .triceps: 112.23206923773378]) async throws -> IronroadDatabase {
        let database = try IronroadDatabase.inMemory()
        if !seed.isEmpty {
            try await SQLiteSkillXPStore(database: database).append(workoutID: "seed", xpBySkill: seed,
                kind: .granted, occurredAt: start.addingTimeInterval(-1), for: .owner)
        }
        if let balance {
            let snapshot = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
                storeInstanceID: "phone", ledgerRevision: 1, balance: balance,
                asOf: start.addingTimeInterval(-1), workoutCursor: 0, passiveAnchor: start.addingTimeInterval(-100))
            _ = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(snapshot,
                body: APIJSONCoding.encode(snapshot), receivedAt: start, for: .owner)
        }
        let shares = Skill.allCases.compactMap { skill in xp[skill].map { WorkoutXPAttributionPayload(skill: skill, xp: $0) } }
        let debit = RecoveryEnergyWorkoutDebit(workoutID: "checked", startedAt: start, occurredAt: end,
            title: "Bench", cost: 10, formulaVersion: 1)
        let workout = WorkoutDetailPayload(id: "checked", title: "Bench", startedAt: start, endedAt: end,
            attributions: shares, exercises: [.init(index: 0, title: "Bench", templateID: "bench", sets: [
                .init(index: 0, type: "normal", weightKilograms: 100, repetitions: 5, distanceMetres: nil,
                    durationSeconds: nil, rpe: nil, attributions: shares, isScored: true, message: nil)
            ])], detailsAvailable: true, detailMessage: nil, recoveryEnergyDebit: debit)
        let store = SQLiteWorkoutScoreStore(database: database, now: { end }, user: .owner, pilotDropRoll: { 0.999 })
        _ = try await store.commit(workoutID: "checked", xpBySkill: xp,
            kind: .earned, occurredAt: end, rollingBests: [:], workout: workout, recoveryEnergyDebit: debit)
        try await database.writer.write { db in
            // The numeric oracle uses a frozen historical award with verified
            // source coordinates; checks must not bypass replay's provenance guard.
            let input = WorkoutScoringInput(bodyMassAtIngestKilograms: 80, exercises: [
                .init(sourceExerciseIndex: 0, exerciseType: "weight_reps",
                      sets: [.init(sourceSetIndex: 0, effectiveLoadAtIngest: 100)], modifiersBySkill: [:])
            ])
            try db.execute(sql: "INSERT INTO workout_scoring_input(user_id,workout_id,input_json) VALUES ('owner','checked',?)",
                arguments: [String(decoding: try JSONEncoder().encode(input), as: UTF8.self)])
            try db.execute(sql: "UPDATE recovery_energy_xp_outcome SET challenge = 'task10-challenge' WHERE user_id = 'owner'")
        }
        return database
    }

    func attestation(balance: Int) -> RecoveryEnergyXPAttestationPayload {
        .init(formulaVersion: 1, evidenceVersion: 1, workoutID: "checked", challenge: "task10-challenge",
            preWorkoutBalance: balance, energyRulesVersion: 1, storeInstanceID: "phone", ledgerRevision: 2,
            workoutCursor: 1, computedAt: now, evidenceStatus: .complete)
    }
}

private extension Double {
    var roundedToCents: Double { (self * 100).rounded() / 100 }
}
