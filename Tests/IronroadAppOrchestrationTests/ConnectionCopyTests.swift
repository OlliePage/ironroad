import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Connection copy")
struct ConnectionCopyTests {
    @Test("Every fixed line passes the display copy policy")
    func policy() {
        for text in ConnectionCopy.staticCopy {
            #expect(DisplayCopyPolicy.violations(in: text).isEmpty, "\(text)")
        }
    }

    @Test("The hint names what a setup code looks like")
    func hint() {
        #expect(ConnectionCopy.setupCodeHint.contains("IRONROAD1"))
    }
}
