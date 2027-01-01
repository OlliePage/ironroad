import Testing
@testable import Ironroad

@Suite("Connect prompt")
struct PhoneConnectPromptTests {
    @Test("The not-configured message is plain words, not an HTTPS instruction")
    func message() {
        let text = SkillsAPIError.notConfigured.errorDescription ?? ""
        #expect(text == "Ironroad isn't connected yet. Sign in with Apple in Settings → Connectors → Apple account.")
        #expect(!text.contains("HTTPS"))
        #expect(SkillsAPIError.notConfigured.isNotConfigured)
        #expect(!SkillsAPIError.transport.isNotConfigured)
    }

    @Test("A stored message is recognised as the not-connected one")
    func storedMessage() {
        #expect(SkillsAPIError.isNotConfiguredMessage(SkillsAPIError.notConfigured.errorDescription))
        #expect(!SkillsAPIError.isNotConfiguredMessage(SkillsAPIError.transport.errorDescription))
        #expect(!SkillsAPIError.isNotConfiguredMessage(nil))
    }
}
