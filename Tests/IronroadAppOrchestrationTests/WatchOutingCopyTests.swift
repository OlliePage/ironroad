import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Watch outing words")
struct WatchOutingCopyTests {
    @Test("A kept outing gives one of four reasons, word for word")
    func reasons() {
        #expect(WatchOutingCopy.reason(for: .noSignal) == "Kept on this Watch until there is signal.")
        #expect(WatchOutingCopy.reason(for: .serverBusy)
            == "Kept on this Watch. Ironroad isn't answering; it will try again.")
        for wait in [WatchOutingWait.needsKey, .notAllowed] {
            #expect(WatchOutingCopy.reason(for: wait)
                == "Kept on this Watch. Open Ironroad on your iPhone once to send it.")
        }
        // Opening the iPhone app would not send it, so it must not say so.
        #expect(WatchOutingCopy.reason(for: .notPossible)
            == "Kept on this Watch. Ironroad Settings on your iPhone says why it can't go yet.")
        #expect(WatchOutingCopy.reason(for: nil) == "Waiting to be sent.")
    }

    @Test("The panel never says Health refused, only what it does and what it last found")
    func panel() {
        #expect(WatchOutingCopy.looking == "This Watch looks for outings while Ironroad is open.")
        #expect(WatchOutingCopy.lastFound(nil) == "Last found: nothing yet.")
        #expect(WatchOutingCopy.lastFound("6 Oct, 07:55") == "Last found: 6 Oct, 07:55.")
        #expect(WatchOutingCopy.changesOff
            == "Changes from this Watch are off. Turn them on in Ironroad Settings on your iPhone.")
        #expect(WatchOutingCopy.offOnPhone
            == "Outings are off on your iPhone, so this Watch sends none. Turn them on in Ironroad Settings there.")
        #expect(WatchOutingCopy.notPossible
            == "This Watch can't send outings yet. Ironroad Settings on your iPhone says why.")
        #expect(WatchOutingCopy.footLine
            == "Lifts from Hevy, and outings with no distance, arrive through your iPhone.")
    }

    @Test("Every line is registered and passes the app's speech rule")
    func registered() {
        WatchOutingCopy.registerDisplayStrings()
        let lines = DisplayCopyRegistry.allDisplayStrings().filter { $0.context == "watchOutings" }.map(\.text)
        #expect(lines.count == 16)
        for line in lines {
            #expect(DisplayCopyPolicy.violations(in: line, context: "watchOutings").isEmpty, "\(line)")
            #expect(DeveloperWords.found(in: line).isEmpty, "\(line)")
        }
    }
}
