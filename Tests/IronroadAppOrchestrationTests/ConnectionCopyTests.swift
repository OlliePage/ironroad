import Testing
@testable import IronroadAppOrchestration

@Suite("Connection copy")
struct ConnectionCopyTests {
    @Test("No action message names a key")
    func noKeys() {
        let text = ConnectionCopy.needsFullAccess(to: "rub lamps")
        #expect(text == "To rub lamps, reconnect with a full setup code in Settings → Connection.")
        #expect(!text.lowercased().contains("key"))
    }
}
