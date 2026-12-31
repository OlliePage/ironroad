import Foundation
import GRDB
import IronroadCore
import IronroadServer
import Testing
@testable import IronroadPersistence

@Suite("Permanent rival keepsakes")
struct RookKeepsakeTests {
    @Test("The cloak drop and lamp bump are independent. Neither can reroll a frozen reward.")
    func odds() {
        let rolls = 0..<100
        for win in [3, 4] {
            #expect(rolls.filter { RookKeepsake.reward(win: win, roll: $0) == .lastLaugh }.count == 15)
        }
        #expect(rolls.allSatisfy { RookKeepsake.reward(win: 5, roll: $0) == .lastLaugh })
        for grade in RandomEventLampGrade.allCases {
            #expect(rolls.allSatisfy { RookKeepsake.lamp(grade, ownsCloak: false, roll: $0) == grade })
            let lamps = rolls.map { RookKeepsake.lamp(grade, ownsCloak: true, roll: $0) }
            #expect(lamps.filter { $0 > grade }.count == (grade == .radiant ? 0 : 5))
            #expect(lamps.allSatisfy { $0 == grade || $0 == grade.next })
        }
    }

    @Test("Only proved historical wins unlock the book. Previous lamps and workout XP stay intact.")
    func migration() throws {
        let queue = try DatabaseQueue()
        let migrator = IronroadDatabase.migrator
        try migrator.migrate(queue, upTo: "v128-rook-positive-ev")
        let now = Date(timeIntervalSince1970: 1_788_270_000)
        try queue.write { db in
            for n in 1...3 {
                var visit = RookVisit(name: "Pam", race: .init(kind: .running, metres: 3000, seconds: 900))
                visit.record(.init(kind: .running, metres: 3000, seconds: 900 - n))
                let event = visit.payload(id: 0, grade: .greater, arrival: now, deadline: nil)
                let proof = "record-\(n)"
                try db.execute(sql: """
                    INSERT INTO random_event (user_id, source_ref, arrived_at, payload_json, completed_at, completed_ref)
                    VALUES (?, ?, 1, ?, ?, ?)
                    """, arguments: [UserID.owner.rawValue, "start-\(n)", String(decoding: try APIJSONCoding.encode(event), as: UTF8.self),
                                       now.timeIntervalSince1970 + Double(n), proof])
                let id = db.lastInsertedRowID
                if n < 3 {
                    try db.execute(sql: """
                        INSERT INTO random_event_reward VALUES (?, ?, ?, 'lamp_greater', 1, ?)
                        """, arguments: [id, UserID.owner.rawValue, proof, now.timeIntervalSince1970 + Double(n)])
                }
            }
        }
        try migrator.migrate(queue)
        try queue.read { db in
            let book = try readRookCollection(in: db, for: .owner)
            #expect(book.owned == [.plumKnot, .missingPage])
            #expect(book.scores?.map(\.player) == [898, 899])
            #expect(book.visitorWins == 2)
            #expect(try !plumEligible(workoutID: "record-2", in: db, for: .owner))
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM random_event_reward WHERE item_id = 'lamp_greater'") == 2)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM xp_award") == 0)
        }
    }

    @Test("The book keeps comparable scores, ties, targets and personal records separate")
    func stats() {
        let now = Date(timeIntervalSince1970: 1_788_270_000)
        let scores: [RookScorebookEntry] = [
            .init(mode: .gear, playedAt: now, player: 92, rival: 94, outcome: .lost),
            .init(mode: .inn, playedAt: now, player: 99, rival: 92, outcome: .lost, target: 109),
            .init(mode: .practice, playedAt: now, player: 124, rival: 124, outcome: .draw),
            .init(mode: .walk, playedAt: now, player: 810, rival: 809, outcome: .lost, metres: 1100),
            .init(mode: .yard, playedAt: now, player: 2, rival: 1, outcome: .won)
        ]
        let hidden = RookCollection(owned: [.plumKnot], visitorWins: 1, scores: scores)
        #expect(hidden.scores == nil && hidden.record == nil)
        let open = RookCollection(owned: [.plumKnot, .missingPage], visitorWins: 2, scores: scores)
        #expect(open.bestXP == 124)
        #expect(open.record == "20% wins · 1 won, 3 lost, 1 drawn")
        #expect(open.closestDefeat(timed: true)?.mode == .walk)
        #expect(open.closestDefeat(timed: false)?.mode == .gear)
        #expect(scores[1].targetLine == "109 match XP")
    }
}
