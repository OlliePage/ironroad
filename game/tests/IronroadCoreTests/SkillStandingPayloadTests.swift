import Foundation
import Testing
@testable import IronroadCore

@Suite("Skill standing wire knowledge")
struct SkillStandingPayloadTests {
    private let legacy = #"{"skill":"chest","displayName":"Chest","level":12,"earnedXP":100,"grantedXP":0,"totalXP":100,"xpToNextLevel":5,"progress":0.5}"#

    @Test func olderMissingStandingStaysUnknownThroughCacheRoundTrip() throws {
        let old = try JSONDecoder().decode(SkillPayload.self, from: Data(legacy.utf8))
        let cached = try JSONDecoder().decode(SkillPayload.self, from: JSONEncoder().encode(old))
        for row in [old, cached] {
            #expect(!row.peakLevelIsKnown)
            #expect(!row.decayedIsKnown)
            #expect(!row.decayClockIsKnown)
            #expect(row.decayStartsAt == nil)
            #expect(row.peakLevel == 12)
        }
    }

    @Test func explicitZeroAndNeverFedAreKnownFacts() throws {
        let json = legacy.dropLast() + #", "peakLevel":15, "decayed":0, "decayStartsAt":null}"#
        let row = try JSONDecoder().decode(SkillPayload.self, from: Data(json.utf8))
        let cached = try JSONDecoder().decode(SkillPayload.self, from: JSONEncoder().encode(row))
        #expect(cached.peakLevelIsKnown && cached.decayedIsKnown && cached.decayClockIsKnown)
        #expect(cached.peakLevel == 15)
        #expect(cached.decayed == 0)
        #expect(cached.decayStartsAt == nil)
    }

    @Test("The best to name is the one held, and an answer from before it was sent reads as it did then")
    func bestLevel() throws {
        func best(_ keys: String) throws -> Int? {
            let row = try JSONDecoder().decode(SkillPayload.self, from: Data((legacy.dropLast() + keys + "}").utf8))
            return try JSONDecoder().decode(SkillPayload.self, from: JSONEncoder().encode(row)).bestLevel
        }
        #expect(try best(#", "peakLevel":15, "bestHeldLevel":14"#) == 14)
        #expect(try best(#", "peakLevel":15"#) == 15)
        #expect(try best("") == nil)
    }

    @Test func currentGraceDateRoundTrips() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let row = SkillPayload(skill: "chest", displayName: "Chest", level: 12, earnedXP: 100, grantedXP: 30,
            totalXP: 80, xpToNextLevel: 5, progress: 0.5, decayed: 50, peakLevel: 15, decayStartsAt: date)
        let cached = try JSONDecoder().decode(SkillPayload.self, from: JSONEncoder().encode(row))
        #expect(cached.decayStartsAt == date)
        #expect(cached.peakLevelIsKnown && cached.decayedIsKnown && cached.decayClockIsKnown)
    }
}
