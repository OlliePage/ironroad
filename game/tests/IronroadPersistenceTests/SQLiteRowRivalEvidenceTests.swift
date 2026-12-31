import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("The recorded rows behind a possible Rook encounter")
struct SQLiteRowRivalEvidenceTests {
    private typealias Fixture = SQLiteActivityTrackStoreTests
    private typealias World = Fixture.World

    private func runID(_ number: Int) -> UUID { UUID(uuidString: Fixture.uuid(number))! }

    private func row(_ number: Int, hoursAgo: Double, in world: World, for user: UserID = .owner) async throws -> String {
        let receipt = try #require(try await world.run(number, hoursAgo: hoursAgo, .rowing, recordedHere: true, for: user))
        #expect(try await world.save(number, hoursAgo: hoursAgo, machine: true, activity: .rowing, target: .metres(5_000), for: user) == .recorded)
        return receipt.activityID
    }

    @Test("A repeated Health copy resolves to the original row, even after retries, and checking changes nothing")
    func healthCopy() async throws {
        let world = try World(), ghostID = try await row(1, hoursAgo: 4, in: world)
        let first = try #require(try await world.run(2, hoursAgo: 1, .rowing))
        #expect(try await world.run(3, hoursAgo: 1, later: 1, .rowing, recordedHere: true)?.duplicate == true)
        #expect(try await world.store.rowRivalEvidence(runID: runID(3), ghostID: ghostID, for: .owner) == nil)
        #expect(try await world.save(3, hoursAgo: 1, later: 1, machine: true, activity: .rowing, target: .metres(5_000), wonBy: .ghost) == .recorded)
        // The target and personal ghost's winner are headers, outside the upload's duplicate check.
        #expect(try await world.save(3, hoursAgo: 1, later: 1, machine: true, activity: .rowing, target: .seconds(600), wonBy: .you) == .duplicate)
        #expect(try await world.save(3, hoursAgo: 1, later: 1, metres: 5_001, machine: true, activity: .rowing) == .conflict)
        let before = try await world.everything()
        let pair = try #require(try await world.store.rowRivalEvidence(runID: runID(3), ghostID: ghostID, for: .owner))
        #expect(pair.row.activityID == first.activityID && pair.row.track.recordID == "health-" + Fixture.uuid(2))
        #expect(pair.row.track.runID == Fixture.uuid(3) && pair.row.track.target.metres == 5_000)
        #expect(pair.ghost.activityID == ghostID && pair.ghost.track.raceSeconds == 1_800 && pair.ghost.track.metres.count == 180)
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: ghostID, for: .owner) == nil)
        #expect(try await world.everything() == before)
    }

    @Test("The same recorder UUID on another account cannot supply either boat, and the ghost must precede the row")
    func ownership() async throws {
        let world = try World(), first = try await row(1, hoursAgo: 4, in: world)
        let second = try await row(2, hoursAgo: 1, in: world)
        let theirs = try await row(3, hoursAgo: 4, in: world, for: Fixture.friend)
        let other = try await row(4, hoursAgo: 1, in: world, for: Fixture.friend)
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE activity_track SET run_id = ? WHERE run_id = ?", arguments: [Fixture.uuid(2), Fixture.uuid(4)])
        }
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: first, for: .owner)?.row.activityID == second)
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: theirs, for: Fixture.friend)?.row.activityID == other)
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: theirs, for: .owner) == nil)
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: first, for: Fixture.friend) == nil)
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: second, for: .owner) == nil)
        #expect(try await world.store.rowRivalEvidence(runID: runID(1), ghostID: second, for: .owner) == nil)
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE workout_log SET deleted_at = 1 WHERE workout_id = ?", arguments: [first])
        }
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: first, for: .owner) == nil)
    }

    @Test("A pending copy needs an answer, and two tracks for one activity leave no unique recording")
    func multipleTracks() async throws {
        let world = try World(), ghostID = try await row(1, hoursAgo: 4, in: world)
        let first = try #require(try await world.run(2, hoursAgo: 1, .rowing, recordedHere: true))
        #expect(try await world.run(3, hoursAgo: 1, later: 20, .rowing, recordedHere: true)?.linkState == .pending)
        #expect(try await world.save(3, hoursAgo: 1, later: 20, machine: true, activity: .rowing, target: .metres(5_000)) == .recorded)
        #expect(try await world.store.rowRivalEvidence(runID: runID(3), ghostID: ghostID, for: .owner) == nil)
        try await world.answer(3, .same)
        #expect(try await world.store.rowRivalEvidence(runID: runID(3), ghostID: ghostID, for: .owner)?.row.activityID == first.activityID)
        #expect(try await world.save(2, hoursAgo: 1, machine: true, activity: .rowing, target: .metres(5_000)) == .recorded)
        for number in [2, 3] {
            #expect(try await world.store.rowRivalEvidence(runID: runID(number), ghostID: ghostID, for: .owner) == nil)
        }
    }

    @Test("A saved track alone cannot stand in for an app-recorded machine row with matching times and a completed distance target")
    func incompleteEvidence() async throws {
        let world = try World(), ghostID = try await row(1, hoursAgo: 24, in: world)
        func reject(_ number: Int, recordedHere: Bool = true, target: WorkoutTarget = .metres(5_000), later: Double = 0,
                    metres: Double = 5_000, typed: Bool = false, machine: Bool = true, outdoors: Bool = false) async throws {
            let hours = Double(number)
            try await world.run(number, hoursAgo: hours, .rowing, recordedHere: recordedHere)
            #expect(try await world.save(number, hoursAgo: hours, later: later, metres: metres, typed: typed, machine: machine,
                                         outdoors: outdoors, activity: .rowing, target: target) == .recorded)
            #expect(try await world.store.rowRivalEvidence(runID: runID(number), ghostID: ghostID, for: .owner) == nil)
        }
        try await reject(2, recordedHere: false)
        try await reject(3, target: .seconds(1_800))
        try await reject(4, target: .metres(5_001))
        try await reject(5, later: 3)
        try await reject(6, metres: 5_100)
        try await reject(7, typed: true)
        try await reject(8, machine: false)
        try await reject(9, outdoors: true)
        try await reject(10, target: .metres(4_000))
    }

    @Test("An empty or backwards track and a reused recorder UUID are not evidence")
    func damagedTracks() async throws {
        let world = try World(), ghostID = try await row(1, hoursAgo: 4, in: world)
        _ = try await row(2, hoursAgo: 1, in: world)
        _ = try await row(3, hoursAgo: 2, in: world)
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE activity_track SET run_id = ? WHERE run_id = ?", arguments: [Fixture.uuid(2).uppercased(), Fixture.uuid(3)])
        }
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: ghostID, for: .owner) == nil)
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE activity_track SET run_id = ? WHERE record_id = ?", arguments: [Fixture.uuid(3), "health-" + Fixture.uuid(3)])
        }
        #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: ghostID, for: .owner) != nil)
        var points = (1...180).map { (Double($0) * 5_000 / 180).rounded() }
        points.swapAt(10, 11)
        for samples in [[], points] {
            let text = String(decoding: try JSONEncoder().encode(samples), as: UTF8.self)
            try await world.database.writer.write { db in
                try db.execute(sql: "UPDATE activity_track SET metres_json = ? WHERE run_id = ?", arguments: [text, Fixture.uuid(2)])
            }
            #expect(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: ghostID, for: .owner) == nil)
        }
    }
}

extension SQLiteRowRivalEvidenceTests {
    /// The ghost reached the server before today’s start. The new machine covers
    /// the same distance in 30 minutes, with a faster or slower second half.
    private func prepared(_ world: World) async throws -> String {
        let id = try await row(1, hoursAgo: 4, in: world)
        try await world.database.writer.write { db in
            try db.execute(sql: "UPDATE activity_track SET received_at = ?", arguments: [Fixture.now.timeIntervalSince1970 - 7_200])
        }
        return id
    }

    private func bind(_ world: World, _ ghost: String, run: Int = 2, factor: Double = 1.05,
                      delay: Double = 2, user: UserID = .owner) async throws -> Bool {
        let id = runID(run)
        return try await world.database.writer.write { db in
            try SQLiteRowRivalLedger.bind(in: db, for: user, runID: id, ghostID: ghost,
                                          line: 5_000, factor: factor, at: Fixture.now.addingTimeInterval(-3_600 + delay))
        }
    }

    private func record(_ world: World, half: Double, number: Int = 2, line: Double = 5_000) async throws -> ActivityTrackSubmission {
        _ = try await world.run(number, hoursAgo: 1, .rowing, recordedHere: true)
        let start = Fixture.now.addingTimeInterval(-3_600)
        var points = [Double]()
        for index in 1...180 {
            let t = Double(index * 10)
            points.append(t <= half ? 2_500 * t / half : 2_500 + 2_500 * (t - half) / (1_800 - half))
        }
        var track = ActivityTrackSubmission(recordID: "health-" + Fixture.uuid(number), runID: Fixture.uuid(number),
                                            activity: .rowing, startedAt: start, endedAt: start.addingTimeInterval(1_800),
                                            activeSeconds: 1_800, distanceMetres: 5_000, isIndoor: true, distanceSource: .machine, metres: points)
        track.target = .metres(line)
        // The ordinary ghost result is never proof of a Rook win.
        track.wonBy = half > 950 ? .ghost : .you
        let saved = try await world.store.save(track, body: APIJSONCoding.encode(track), receivedAt: Fixture.now, for: .owner)
        #expect(saved == .recorded)
        return track
    }

    @Test("The meeting fixes the ghost and pace before save. Retried uploads have one result for the canonical outing")
    func oneResult() async throws {
        let world = try World(), ghost = try await prepared(world)
        #expect(try await bind(world, ghost, user: Fixture.friend) == false)
        #expect(try await bind(world, ghost))
        #expect(try await bind(world, ghost, delay: 5))
        #expect(try await bind(world, ghost, factor: 0.97) == false)
        #expect(try await bind(world, "another") == false)
        let sent = try await record(world, half: 1_000)
        let first = try #require(try await world.store.rowRivalOutcome(runID: runID(2), for: .owner))
        #expect(first == .won)
        #expect(try await world.store.rowRivalOutcome(runID: runID(2), for: Fixture.friend) == nil)
        let before = try await world.everything()
        #expect(try await world.store.save(sent, body: APIJSONCoding.encode(sent), receivedAt: Fixture.now, for: .owner) == .duplicate)
        #expect(try await world.store.rowRivalOutcome(runID: runID(2), for: .owner) == first)
        #expect(try await world.everything() == before)
    }

    @Test("A loss, a close crossing, and a wrong target cannot become wins")
    func conservativeDecisions() async throws {
        for half in [900.0, 922, 1_000] {
            let world = try World(), ghost = try await prepared(world)
            #expect(try await bind(world, ghost))
            _ = try await record(world, half: half, line: half == 1_000 ? 4_900 : 5_000)
            let outcome = try await world.store.rowRivalOutcome(runID: runID(2), for: .owner)
            if half == 900 { #expect(outcome == .notWon) }
            if half == 922 { #expect(outcome == .uncertain) }
            if half == 1_000 { #expect(outcome == nil) }
        }
    }

    @Test("A pause before halfway changes the speed cap, and rounded samples can hide when Rook joined")
    func pauseAndRounding() async throws {
        let world = try World(), ghost = try await prepared(world)
        let sent = try await record(world, half: 940)
        let pair = try #require(try await world.store.rowRivalEvidence(runID: runID(2), ghostID: ghost, for: .owner))
        let met = sent.startedAt.timeIntervalSince1970 + 2
        #expect(pair.outcome(line: 5_000, factor: 1.05, metAt: met) == .won)

        func decision(paused: Double, points: [Double]) -> RowRivalOutcome? {
            var track = ActivityTrackSubmission(recordID: sent.recordID, runID: sent.runID, activity: .rowing,
                                                startedAt: sent.startedAt, endedAt: sent.endedAt,
                                                activeSeconds: sent.raceSeconds - paused, distanceMetres: 5_000,
                                                isIndoor: true, distanceSource: .machine, metres: points)
            track.target = sent.target
            let row = SQLiteRowRivalEvidence.Effort(activityID: pair.row.activityID, track: track)
            return SQLiteRowRivalEvidence(row: row, ghost: pair.ghost).outcome(line: 5_000, factor: 1.05, metAt: met)
        }

        // Same 940 s crossing, 60 s at rest before it. Rook could now be faster.
        var early = sent.metres
        for index in 0..<94 {
            let t = Double(index + 1) * 10
            let active = min(t, 300) + max(0, t - 360)
            early[index] = 2_500 * active / 880
        }
        #expect(decision(paused: 60, points: early) == .uncertain)

        // The ten-second trace cannot distinguish 2,499.98 from 2,500.02.
        // Rook can have arrived at either end of a 50 s pause.
        var near = sent.metres
        for index in near.indices {
            let t = Double(index + 1) * 10
            if t < 900 { near[index] = 2_500 * t / 900 }
            else if t > 950 { near[index] = 2_500 + 2_500 * (t - 950) / 850 }
            else { near[index] = t < 940 ? 2_499.98 : 2_500.02 }
        }
        #expect(decision(paused: 50, points: near) == .uncertain)
    }

    @Test("An unbound, late or retrospective visit cannot authorise an existing win")
    func noRetroactiveClaim() async throws {
        let world = try World(), ghost = try await prepared(world)
        _ = try await record(world, half: 1_000)
        #expect(try await bind(world, ghost) == false)
        #expect(try await world.store.rowRivalOutcome(runID: runID(2), for: .owner) == nil)
        let late = try World(), old = try await prepared(late)
        #expect(try await bind(late, old, delay: 1_200))
        _ = try await record(late, half: 1_000)
        #expect(try await late.store.rowRivalOutcome(runID: runID(2), for: .owner) == nil)
    }
}
