import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Lamp hold gate")
struct LampHoldGateTests {
    @Test("Releasing early never submits and resets the fill")
    func early() {
        var gate = LampHoldGate()
        gate.begin(at: 10)
        #expect(abs(gate.progress(at: 10.4) - 0.4) < 1e-9)
        let submit1 = gate.shouldSubmit(at: 10.4)
        #expect(!submit1)
        gate.cancel()
        #expect(gate.progress(at: 12) == 0)
        let submit2 = gate.shouldSubmit(at: 12)
        #expect(!submit2)
    }

    @Test("Reaching the threshold submits exactly once")
    func once() {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        let submit3 = gate.shouldSubmit(at: 1.0)
        #expect(submit3)
        let submit4 = gate.shouldSubmit(at: 1.0)
        #expect(!submit4)
        let submit5 = gate.shouldSubmit(at: 5)
        #expect(!submit5)
        gate.begin(at: 6)
        let submit6 = gate.shouldSubmit(at: 8)
        #expect(!submit6)
        #expect(gate.progress(at: 8) == 1)
    }

    @Test("Cancelling after submission cannot undo it; reset allows the next rub")
    func cancelAfterSubmit() {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        let submit7 = gate.shouldSubmit(at: 1.2)
        #expect(submit7)
        gate.cancel()
        #expect(gate.hasSubmitted)
        gate.reset()
        #expect(!gate.hasSubmitted)
        gate.begin(at: 20)
        let submit8 = gate.shouldSubmit(at: 21)
        #expect(submit8)
    }
}
