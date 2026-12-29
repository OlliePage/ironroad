import Foundation
import Testing

@testable import IronroadCore

@Suite("Whetstone rules")
struct WhetstoneTests {
    @Test("A stone holds half the next level, rounded up, and nothing at level 99")
    func charge() {
        #expect(Whetstone.charge(atTotalXP: Double(LevelCurve.xp(forLevel: 94))) == 413_472)
        #expect(Whetstone.charge(atTotalXP: Double(LevelCurve.xp(forLevel: 95)) - 1) == 413_472)
        // Level 2 costs 83.
        #expect(Whetstone.charge(atTotalXP: 0) == 42)
        #expect(Whetstone.charge(atTotalXP: Double(LevelCurve.xp(forLevel: 99))) == nil)
    }

    @Test("The odds are the session's share of level 99, and never more than certain")
    func odds() {
        #expect((1 / Whetstone.chance(earnedXP: 5_000)).rounded() == 2_607)
        #expect((1 / Whetstone.chance(earnedXP: 20_000)).rounded() == 652)
        #expect(Whetstone.chance(earnedXP: 20_000_000) == 1)
        for nothing in [0, -5, Double.nan] { #expect(Whetstone.chance(earnedXP: nothing) == 0) }
        #expect(Whetstone.chance(0.4, storedBaseXP: 100, correctedBaseXP: 50) == 0.2)
        #expect(Whetstone.chance(0.4, storedBaseXP: 100, correctedBaseXP: 0) == 0)
    }

    @Test("A session is matched without its boosts, up to what the stone has left")
    func bonus() {
        #expect(Whetstone.bonus(earnedXP: 330, boosts: 3, left: 1_000) == 110)
        #expect(Whetstone.bonus(earnedXP: 330, boosts: 1, left: 100) == 100)
        #expect(Whetstone.bonus(earnedXP: 0, boosts: 1, left: 100) == 0)
        #expect(Whetstone.bonus(earnedXP: 330, boosts: 1, left: 0) == 0)
    }

    @Test("An award id names its use and its session, and no other award's id reads as one")
    func awardID() throws {
        let parsed = try #require(Whetstone.parse(awardID: Whetstone.awardID(use: 7, sessionID: "a:b:c")))
        #expect(parsed.use == 7 && parsed.sessionID == "a:b:c")
        for id in ["lamp_lesser:1:1", "whetstone:x:w1", "whetstone:7:", "whetstone:7", "w1"] {
            #expect(Whetstone.parse(awardID: id) == nil, "\(id)")
        }
        #expect(LampSpend.grade(fromAwardID: Whetstone.awardID(use: 7, sessionID: "1")) == nil)
    }

    @Test("Only a lowercase UUID after the prefix is a request id")
    func requestID() {
        let id = "8f2b41c0-7e9d-4a65-83ba-1e7c9d05f3a2"
        #expect(Whetstone.isValidRequestID("whetstone-\(id)"))
        for wrong in [id, "lamp-\(id)", "whetstone-\(id)\n", "whetstone-\(id.uppercased())"] {
            #expect(!Whetstone.isValidRequestID(wrong), "\(wrong)")
        }
    }
}
