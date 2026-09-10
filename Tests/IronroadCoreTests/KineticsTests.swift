import Foundation
import Testing
@testable import IronroadCore

@Suite("Kinetics fixed-rate forging")
struct KineticsTests {
    @Test func fixedRateAndCarry() throws {
        let first = try Kinetics.forge(xp: 26_000, bankedUnits: 0)
        #expect(first.forged == 6)
        #expect(first.walletAfter.progressXP == 2_000)
        let second = try Kinetics.forge(xp: 26_000, bankedUnits: 26_000_000)
        #expect(second.forged == 7)
        #expect(second.balanceAfter == 13)
        #expect(second.remainderAfter == 0)
        try first.validate(); try second.validate()
    }
    @Test func fractionalThresholdAndZero() throws {
        #expect(try Kinetics.forge(xp: 3_999.999, bankedUnits: 0).forged == 0)
        #expect(try Kinetics.forge(xp: 0.001, bankedUnits: 3_999_999).forged == 1)
        #expect(try Kinetics.forge(xp: 0, bankedUnits: 5_000_000).forged == 0)
    }
    @Test func rejectsNonFiniteNegativeAndOverflow() {
        for xp in [Double.nan, .infinity, -1, Double.greatestFiniteMagnitude] {
            #expect(throws: (any Error).self) { try Kinetics.units(forXP: xp) }
        }
        #expect(throws: (any Error).self) { try Kinetics.forge(xp: 10, bankedUnits: Int64.max) }
    }
    @Test func oldSkillsPayloadDecodesWithoutWallet() throws {
        let payload = try JSONDecoder().decode(SkillsPayload.self, from: Data(#"{"skills":[],"totalLevel":15}"#.utf8))
        #expect(payload.kinetics == nil)
    }
}
