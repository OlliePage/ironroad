import Testing
@testable import IronroadCore

@Suite("First-run copy")
struct FirstRunCopyTests {
    @Test("Every welcome string passes the strict vocabulary policy")
    func vocabulary() {
        for text in FirstRunCopy.all {
            #expect(DisplayCopyPolicy.violations(in: text, context: "firstRun").isEmpty, "\(text)")
        }
    }

    @Test("The welcome is registered so the scan cannot miss it")
    func registered() {
        DisplayCopyRegistry.registerCoreTables()
        #expect(DisplayCopyRegistry.registeredContexts().contains("firstRun"))
    }

    @Test("The alerts step promises quiet hours, which are live")
    func alertsBodyPromisesQuietHours() {
        #expect(FirstRunCopy.alertsBody.contains("never between 10pm and 6am"))
    }
}
