import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Lamp ritual clock")
struct LampRitualClockTests {
    @Test("The light starts once, and a screen drawn afresh waits only for what is left of it")
    func carriesOn() {
        var clock = LampRitualClock()
        #expect(!clock.hasBegun)
        #expect(clock.elapsed(at: 100) == 0)
        #expect(clock.hasBegun)
        #expect(LampRitualClock.remaining(after: 0) == LampRitualStage.lightDuration)
        let elapsed = clock.elapsed(at: 101)
        #expect(elapsed == 1)
        #expect(LampRitualClock.remaining(after: elapsed) == LampRitualStage.lightDuration - 1)
        #expect(LampRitualClock.remaining(after: clock.elapsed(at: 1_000)) == 0)
    }

    @Test("A result settles once for each rub")
    func settles() {
        var clock = LampRitualClock()
        #expect(!clock.hasSettled)
        clock.settle()
        #expect(clock.hasSettled)
        clock = LampRitualClock()
        #expect(!clock.hasSettled && !clock.hasBegun)
    }
}
