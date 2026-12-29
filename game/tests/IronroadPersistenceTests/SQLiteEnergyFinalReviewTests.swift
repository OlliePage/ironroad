import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Energy final review regressions")
struct SQLiteEnergyFinalReviewTests {
    // Uses the same destination resolver as the phone with actual persisted
    // activity earned AND bonus rows; choosing the activity first loses context.
    @Test func protectedActivityOpensParentAndRetainsDeletedEvidence() async throws {
        let database = try IronroadDatabase.inMemory()
        let fixture = SQLiteEnergyCheckReplayTests()
        try await fixture.process(database, id: "old", at: fixture.at.addingTimeInterval(-60 * 86400), sets: 20, cardio: true)
        try await fixture.process(database, id: "parent", at: fixture.at, sets: 3, cardio: true, cached: true)
        let history = SQLiteWorkoutHistoryStore(database: database)
        let rows = try await SQLiteSkillLedgerStore(database: database).entries(for: .conditioning, awardLimit: 100, user: .owner).entries
            .filter { $0.parentWorkoutID == "parent" }
        #expect(Set(rows.map(\.kind)) == ["earned", SkillLedgerEntryKind.muscleMemory])
        for row in rows {
            #expect(row.frozenOriginal == true && row.exerciseIndex == nil)
            let destination = try #require(SkillLedgerWorkoutDestination(entry: row))
            #expect(destination.workoutID == "parent")
            let detail = try #require(try await destination.load { id, original in
                try await history.workout(id: id, frozenOriginal: original, for: .owner)
            })
            #expect(detail.id == "parent")
            #expect(detail.activities?.contains { $0.activityID == row.workoutID } == true)
            let liveParent = try #require(try await destination.load { id, original in
                if id == "parent" && original { return nil }
                return try await history.workout(id: id, frozenOriginal: original, for: .owner)
            })
            #expect(liveParent.id == "parent")
            #expect(liveParent.activities?.contains { $0.activityID == row.workoutID } == true)
        }
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at=? WHERE workout_id='parent'", arguments: [fixture.at.timeIntervalSince1970])
        }
        for row in rows {
            let destination = try #require(SkillLedgerWorkoutDestination(entry: row))
            let deleted = try #require(try await destination.load { id, original in
                try await history.workout(id: id, frozenOriginal: original, for: .owner)
            })
            #expect(deleted.id == "parent" && deleted.sourceRemoved == true)
            #expect(deleted.activities?.contains { $0.activityID == row.workoutID } == true)
            // A protected child can outlive a parent without a frozen origin.
            // Preserve its receipt only after both parent representations miss.
            let fallback = try #require(try await destination.load { id, original in
                if id == "parent" { return nil }
                return try await history.workout(id: id, frozenOriginal: original, for: .owner)
            })
            #expect(fallback.id == row.workoutID && fallback.frozenOriginal == true)
            #expect(fallback.activity?.activityID == row.workoutID)
        }
    }

    @Test(arguments: [(44, 7, false), (44, 7, true), (22, 48, true)])
    func cachedAppliedComparisonKeepsPriorEstimateForBothSources(from: Int, to: Int, seeded: Bool) async throws {
        let fixture = SQLiteEnergyCheckTests()
        for phone in [false, true] {
            let database = try await fixture.fixture(balance: from, seed: seeded ? [.chest: 1000, .triceps: 300] : [:],
                xp: seeded ? [.chest: 340.09717950828417, .triceps: 112.23206923773378] : [.chest: 20, .triceps: 10])
            let store = SQLiteRecoveryEnergyXPStore(database: database, now: { fixture.now })
            if phone { _ = try await store.apply(fixture.attestation(balance: to), for: .owner) }
            else {
                try await SQLiteEnergyReestimateTests().upload(database, balance: to)
                #expect(try await store.reestimateOpen(at: fixture.now, limit: 100).changedCount == 1)
            }
            let original = try #require(try await SQLiteWorkoutHistoryStore(database: database).workout(id: "checked", for: .owner)?.recoveryEnergyXP)
            #expect(original.status == .applied && original.preWorkoutBalance == from)
            let check = try #require(original.energyChecks?.first)
            #expect(check.fromProvisional == false)
            #expect(check.levelKept == (seeded && to == 7))
            #expect(check.historyComparison == "started at \(phone ? "" : "about ")\(to), not about \(from)")
        }
    }

    @Test func successiveDownUpDownAndPhoneKeepAccumulatedFloorsAndImmutableHistory() async throws {
        let fixture = SQLiteEnergyCheckTests()
        let database = try await fixture.fixture(balance: 44, seed: [.chest: 1000, .triceps: 300])
        let confirmedAt = fixture.end.addingTimeInterval(3)
        let store = SQLiteRecoveryEnergyXPStore(database: database, now: { confirmedAt })
        var prior = try await fixture.snapshot(database)
        var previousTotals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
        var previousFloorCredit = 0.0
        for (index, balance) in [7, 100, 7, 48].enumerated() {
            let at = fixture.end.addingTimeInterval(Double(index))
            if index < 3 {
                let snapshot = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
                    storeInstanceID: "phone", ledgerRevision: Int64(index + 2), balance: balance,
                    asOf: fixture.start.addingTimeInterval(-0.9 + Double(index) * 0.1), workoutCursor: 0,
                    passiveAnchor: fixture.start.addingTimeInterval(-100))
                let accepted = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(snapshot,
                    body: APIJSONCoding.encode(snapshot), receivedAt: at, for: .owner)
                guard case .stored = accepted else { Issue.record("Snapshot must be accepted"); return }
                #expect(try await store.reestimateOpen(at: at, limit: 100).changedCount == 1)
                #expect(try await store.pendingChallenges(limit: 10, for: .owner).challenges.count == 1)
            } else {
                guard case .applied = try await store.apply(fixture.attestation(balance: balance), for: .owner)
                else { Issue.record("Expected authoritative phone correction"); return }
            }
            let after = try await fixture.snapshot(database)
            for table in ["energy_history_source", "energy_history_origin_amount", "energy_history_adjustment", "recovery_energy_check", "game_event", "game_event_skill_award", "game_event_presentation"] {
                for old in prior[table] ?? [] { #expect(after[table]?.contains(old) == true, "Mutated prior \(table) at step \(index)") }
            }
            let totals = try await SQLiteSkillXPStore(database: database).totals(for: .owner)
            for total in totals { #expect(total.level >= previousTotals.first { $0.skill == total.skill }!.level) }
            try await SQLiteEnergyCheckHistoryTests().assertCompleteHistory(database)
            let credit = try await database.writer.read { db throws -> Double in
                let headers = try Row.fetchAll(db, sql: "SELECT * FROM recovery_energy_check ORDER BY id")
                #expect(headers.count == index + 1)
                #expect(headers.last?["to_balance"] as Int? == balance)
                let floors = try Row.fetchAll(db, sql: "SELECT workout_id,skill,xp FROM xp_event WHERE kind='granted' AND workout_id LIKE 'energy-floor:%' ORDER BY workout_id,skill")
                // Compare persisted grants to EACH immutable check's recorded credit.
                var accumulated = 0.0
                for header in headers {
                    let metadata = try JSONDecoder().decode(EnergyCheckTotals.self, from: Data((header["final_totals_json"] as String).utf8))
                    let floorID: String? = header["floor_award_id"]
                    for skill in metadata.skills where skill.floorCredit > 0 {
                        let floor = try #require(floors.first { ($0["workout_id"] as String) == floorID && ($0["skill"] as String) == skill.skill.rawValue })
                        #expect(floor["xp"] as Double == skill.floorCredit)
                        accumulated += skill.floorCredit
                    }
                }
                #expect(!floors.isEmpty)
                #expect(abs(floors.reduce(0.0) { $0 + ($1["xp"] as Double) } - accumulated) < 1e-10)
                return accumulated
            }
            if index == 0 || index == 2 { #expect(credit > previousFloorCredit, "Both downward sweeps must add genuine floors") }
            else { #expect(credit == previousFloorCredit, "Upward checks retain accumulated credits") }
            previousFloorCredit = credit; previousTotals = totals; prior = after
            let settled = try await fixture.snapshot(database)
            #expect(try await store.reestimateOpen(at: at, limit: 100).changedCount == 0)
            #expect(try await fixture.snapshot(database) == settled)
        }
        guard case .duplicate = try await store.apply(fixture.attestation(balance: 48), for: .owner)
        else { Issue.record("Exact phone retry must be terminal"); return }
        #expect(try await fixture.snapshot(database) == prior)
        #expect(try await store.pendingChallenges(limit: 10, for: .owner).challenges.isEmpty)
        let laterInput = RecoveryEnergySnapshotUploadPayload(snapshotID: UUID().uuidString.lowercased(),
            storeInstanceID: "phone", ledgerRevision: 5, balance: 7,
            asOf: fixture.start.addingTimeInterval(-0.1), workoutCursor: 0,
            passiveAnchor: fixture.start.addingTimeInterval(-100))
        guard case .stored = try await SQLiteRecoveryEnergySnapshotStore(database: database).store(laterInput,
            body: APIJSONCoding.encode(laterInput), receivedAt: confirmedAt, for: .owner)
        else { Issue.record("Terminal test snapshot must be accepted"); return }
        let terminal = try await fixture.snapshot(database)
        #expect(try await store.reestimateOpen(at: confirmedAt, limit: 100).attemptedCount == 0)
        #expect(try await fixture.snapshot(database) == terminal)
        // Rebuilding canonical projection cannot consume earlier floor grants.
        _ = try await SQLiteProjectionStore(database: database).replay(fromDate: nil, reason: .energyFinalized,
            now: confirmedAt, causeKey: "final-no-op", for: .owner)
        #expect(try await SQLiteSkillXPStore(database: database).totals(for: .owner) == previousTotals)
        let replayed = try await fixture.snapshot(database)
        for table in ["energy_history_source", "energy_history_origin_amount", "energy_history_adjustment", "recovery_energy_check"] {
            #expect(replayed[table] == prior[table])
        }
        try await SQLiteEnergyCheckHistoryTests().assertCompleteHistory(database)
    }
}
