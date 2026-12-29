import Foundation
import Testing

@testable import IronroadCore

@Suite("Seeded random")
struct SeededRandomTests {

    @Test("SplitMix64 from state 0 yields the contract's reference values")
    func splitMixReferenceValues() {
        var generator = SplitMix64(state: 0)
        #expect(generator.next() == 0xE220_A839_7B1D_CDAF)
        #expect(generator.next() == 0x6E78_9E6A_A1B9_65F4)
    }

    @Test("FNV-1a 64 of the empty string is the offset basis")
    func fnvEmpty() {
        #expect(FNV1a64.hash([]) == 0xCBF2_9CE4_8422_2325)
    }

    @Test("FNV-1a 64 of \"a\" matches the published vector")
    func fnvSingleByte() {
        #expect(FNV1a64.hash(Array("a".utf8)) == 0xAF63_DC4C_8601_EC8C)
    }

    @Test("A stream is a function of seed, name and ordinals")
    func streamIsDeterministic() {
        var a = SeededStream(seed: 42, name: "fight")
        var b = SeededStream(seed: 42, name: "fight")
        var c = SeededStream(seed: 43, name: "fight")
        var d = SeededStream(seed: 42, name: "fight", ordinals: [1])
        let first = a.next()
        #expect(first == b.next())
        #expect(first != c.next())
        #expect(first != d.next())
    }

    @Test("draw stays inside its bounds and covers them")
    func drawBounds() {
        var stream = SeededStream(seed: 7, name: "bounds")
        var seen = Set<Int>()
        for _ in 0..<2_000 {
            let value = stream.draw(3, 6)
            #expect((3...6).contains(value))
            seen.insert(value)
        }
        #expect(seen == [3, 4, 5, 6])
    }

    @Test("passes(percent:) is exact at the extremes")
    func passesExtremes() {
        var stream = SeededStream(seed: 9, name: "percent")
        for _ in 0..<200 {
            // `#expect` cannot wrap a bare call to a mutating method as its
            // top-level expression (the macro captures the receiver
            // immutably); comparing against a literal Bool sidesteps that
            // without changing what is asserted.
            #expect(stream.passes(percent: 100) == true)
            #expect(stream.passes(percent: 0) == false)
        }
    }

    @Test("A stream reproduces the Python reference implementation")
    func matchesThePythonReference() {
        var withOrdinals = SeededStream(seed: 42, name: "fight", ordinals: [-1, 2])
        #expect(withOrdinals.next() == 0x2D78_E7E5_3912_AD5A)
        #expect(withOrdinals.next() == 0xCF5D_6C4E_9D31_4B91)

        var draws = SeededStream(seed: 42, name: "fight", ordinals: [-1, 2])
        #expect(draws.draw(0, 999) == 218)
        #expect(draws.draw(0, 999) == 177)

        var empty = SeededStream(seed: 0, name: "", ordinals: [])
        #expect(empty.next() == 0x5BA3_14B8_CFDA_3B6B)
    }

    @Test("A unit roll is the top 53 bits of the next value, exactly as every stored roll was drawn")
    func nextUnitMatchesTheStoredRollFormula() {
        var unit = SeededStream(seed: 7, name: "drops:w")
        var raw = SeededStream(seed: 7, name: "drops:w")
        for _ in 0..<64 {
            #expect(unit.nextUnit() == Double(raw.next() >> 11) / 9_007_199_254_740_992)
        }
        // The legacy rebuild's first roll for a fixed user and workout,
        // pinned so the helper can never drift from rolls already saved.
        var legacy = SeededStream(seed: FNV1a64.hash(Array("drop-owner".utf8)), name: "drops:legacy")
        #expect(legacy.nextUnit() == 0.4758811661716499)
    }
}
