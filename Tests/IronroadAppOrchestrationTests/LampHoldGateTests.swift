import Foundation
import Testing
@testable import IronroadAppOrchestration

@Suite("Lamp hold gate")
struct LampHoldGateTests {
    /// Draws frames a sixtieth of a second apart, as a healthy app does while a
    /// finger is down. Returns how many times the gate asked for the spend.
    private func watch(_ gate: inout LampHoldGate, from start: TimeInterval, to end: TimeInterval) -> Int {
        var submissions = 0
        var frame = 1
        while start + Double(frame) / 60 <= end + 1e-9 {
            if gate.shouldSubmit(at: start + Double(frame) / 60) { submissions += 1 }
            frame += 1
        }
        return submissions
    }

    @Test("Releasing early never submits and resets the fill")
    func early() {
        var gate = LampHoldGate()
        gate.begin(at: 10)
        #expect(watch(&gate, from: 10, to: 10.4) == 0)
        #expect(abs(gate.progress(at: 10.4) - 0.4) < 1e-9)
        gate.cancel()
        #expect(gate.progress(at: 12) == 0)
        let afterRelease = gate.shouldSubmit(at: 12)
        #expect(!afterRelease)
    }

    @Test("Reaching the threshold submits exactly once")
    func once() {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        #expect(watch(&gate, from: 0, to: 0.98) == 0)
        #expect(watch(&gate, from: 0.98, to: 1.1) == 1)
        #expect(watch(&gate, from: 1.1, to: 5) == 0)
        gate.begin(at: 6)
        #expect(watch(&gate, from: 6, to: 8) == 0)
        #expect(gate.progress(at: 8) == 1)
    }

    @Test("Cancelling after submission cannot undo it; reset allows the next rub")
    func cancelAfterSubmit() {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        #expect(watch(&gate, from: 0, to: 1.2) == 1)
        gate.cancel()
        #expect(gate.hasSubmitted)
        gate.reset()
        #expect(!gate.hasSubmitted)
        gate.begin(at: 20)
        #expect(watch(&gate, from: 20, to: 21.1) == 1)
    }

    @Test("Confirming latches once and shares the latch with the timed hold")
    func confirm() {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        #expect(watch(&gate, from: 0, to: 0.95) == 0)
        let first = gate.confirm()
        let second = gate.confirm()
        #expect(first)
        #expect(!second)
        #expect(watch(&gate, from: 0.95, to: 2) == 0)
        gate.reset()
        gate.begin(at: 10)
        #expect(watch(&gate, from: 10, to: 11.1) == 1)
        let late = gate.confirm()
        #expect(!late)
    }

    /// The Watch reports the release before the completed long press, so the
    /// gate has already been cancelled when the gesture speaks.
    @Test("A completed long press still counts when the release is reported first")
    func confirmAfterRelease() {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        #expect(watch(&gate, from: 0, to: 0.98) == 0)
        gate.cancel()
        let confirmed = gate.confirm()
        #expect(confirmed)
    }

    @Test("A release check at the threshold submits even when no frame saw it cross the line")
    func releaseJustPastTheLine() {
        var gate = LampHoldGate()
        gate.begin(at: 30)
        #expect(watch(&gate, from: 30, to: 30.9) == 0)
        let atRelease = gate.shouldSubmit(at: 31.05)
        let again = gate.shouldSubmit(at: 31.05)
        let confirmed = gate.confirm()
        #expect(atRelease)
        #expect(!again)
        #expect(!confirmed)
    }

    /// The finger lifts after 0.3 s while the app is frozen. The next frame is
    /// drawn before the release is handled, more than a second after the start.
    @Test("A short tap never spends the lamp because the app froze", arguments: [0.8, 1.2, 3, 60])
    func frozenTap(freeze: TimeInterval) {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        #expect(watch(&gate, from: 0, to: 0.3) == 0)
        let firstFrameAfter = gate.shouldSubmit(at: 0.3 + freeze)
        let gestureSaysComplete = gate.confirm()
        // The Watch asks once more as it handles the release.
        let atRelease = gate.shouldSubmit(at: 0.3 + freeze + 0.02)
        #expect(!firstFrameAfter)
        #expect(!gestureSaysComplete)
        #expect(!atRelease)
        #expect(gate.progress(at: 0.3 + freeze + 0.02) < 0.75)
        gate.cancel()
        let afterRelease = gate.confirm()
        #expect(!afterRelease)
        #expect(!gate.hasSubmitted)
    }

    @Test("A freeze from the first moment counts for nothing either")
    func frozenFromTheStart() {
        var gate = LampHoldGate()
        gate.begin(at: 5)
        let firstFrame = gate.shouldSubmit(at: 9)
        let gestureSaysComplete = gate.confirm()
        #expect(!firstFrame)
        #expect(!gestureSaysComplete)
    }

    @Test("A finger that stays down through a freeze still spends the lamp, a little later")
    func holdThroughAFreeze() {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        #expect(watch(&gate, from: 0, to: 0.5) == 0)
        let afterFreeze = gate.shouldSubmit(at: 1.4)
        #expect(!afterFreeze)
        #expect(watch(&gate, from: 1.4, to: 1.6) == 0)
        #expect(watch(&gate, from: 1.6, to: 2) == 1)
    }

    @Test("Nothing pressed, nothing confirmed")
    func confirmWithoutAPress() {
        var gate = LampHoldGate()
        let confirmed = gate.confirm()
        #expect(!confirmed)
        #expect(!gate.hasSubmitted)
    }

    @Test("One press's time does not count towards the next")
    func pressesDoNotAddUp() {
        var gate = LampHoldGate()
        gate.begin(at: 0)
        #expect(watch(&gate, from: 0, to: 0.9) == 0)
        gate.cancel()
        gate.begin(at: 2)
        #expect(watch(&gate, from: 2, to: 2.5) == 0)
        #expect(abs(gate.progress(at: 2.5) - 0.5) < 1e-9)
        let confirmed = gate.confirm()
        #expect(!confirmed)
    }
}
