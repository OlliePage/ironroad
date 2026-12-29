import Foundation
import Testing
@testable import IronroadCore

@Suite("The forge's blows")
struct ForgeBlowsTests {
    private let nine = [3965.11, 22856.5, 3884.28, 1214.24, 1832.19, 1214.24, 1946.66, 2059.88, 7235.53]

    @Test("Coins and what is left in the channel are the receipt's, whatever was trained",
          arguments: [(46_208.02, 78_875_000), (600, 76_100_000), (4_000, 0), (3_999.999, 1), (0.01, 3_999_999),
                      (2_140, 77_100_000), (1_250_000.7, 12_345)] as [(Double, Int64)])
    func matchesReceipt(xp: Double, banked: Int64) throws {
        let receipt = try Kinetics.forge(xp: xp, bankedUnits: banked)
        for shares in [nine, [1], [1, 1, 1], [0.001, 9_000], [], [0, 0]] {
            let blows = ForgeBlow.blows(xp: shares, receipt: receipt)
            #expect(blows.reduce(0) { $0 + $1.coins } == receipt.forged)
            var channel = receipt.remainderBefore
            for fill in blows.flatMap(\.fills) {
                #expect(fill.from == channel && fill.to > fill.from)
                // The one rule Ollie set: a coin only when the channel is full.
                #expect((fill.coins > 0) == (fill.to == Kinetics.unitsPerCoin))
                channel = fill.to % Kinetics.unitsPerCoin
            }
            #expect(channel == receipt.remainderAfter)
        }
    }

    @Test("Every trained skill lands one blow, smallest first, and more XP hits harder")
    func order() throws {
        let blows = ForgeBlow.blows(xp: nine + [0], receipt: try Kinetics.forge(xp: 46_208.02, bankedUnits: 78_875_000))
        #expect(blows.compactMap(\.award) == [3, 5, 4, 6, 7, 2, 0, 8, 1])
        #expect(blows.map(\.strength) == blows.map(\.strength).sorted())
        // From 2,875 already in the channel: biceps bring it to 4,089 and make one,
        // forearms (1,303) and triceps (3,135) do not, quads (5,082) do, and so on.
        #expect(blows.map(\.coins) == [1, 0, 0, 1, 0, 1, 1, 2, 6])
        let huge = ForgeBlow.blows(xp: [78_240, 36_115, 21_246], receipt: try Kinetics.forge(xp: 135_601, bankedUnits: 0))
        #expect(huge.last?.strength == 1 && huge[0].strength < huge[1].strength && huge[1].strength < 1)
    }
}
