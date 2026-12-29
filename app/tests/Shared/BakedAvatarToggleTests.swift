import Testing

@testable import Ironroad

@Suite("Baked avatar toggle")
struct BakedAvatarToggleTests {
    @Test("Off by default: no launch argument, no environment variable")
    func offByDefault() {
        #expect(BakedAvatarToggle.isEnabled(arguments: ["Ironroad"], environment: [:]) == false)
    }

    @Test("On with the --ironroad-baked-avatar launch argument")
    func onWithLaunchArgument() {
        #expect(
            BakedAvatarToggle.isEnabled(
                arguments: ["Ironroad", "--ironroad-baked-avatar"], environment: [:]
            ) == true
        )
    }

    @Test("On with IRONROAD_BAKED_AVATAR=1")
    func onWithEnvironmentVariable() {
        #expect(
            BakedAvatarToggle.isEnabled(
                arguments: ["Ironroad"], environment: ["IRONROAD_BAKED_AVATAR": "1"]
            ) == true
        )
    }

    @Test("Any other value of IRONROAD_BAKED_AVATAR stays off")
    func offForOtherEnvironmentValues() {
        #expect(
            BakedAvatarToggle.isEnabled(
                arguments: ["Ironroad"], environment: ["IRONROAD_BAKED_AVATAR": "0"]
            ) == false
        )
        #expect(
            BakedAvatarToggle.isEnabled(
                arguments: ["Ironroad"], environment: ["IRONROAD_BAKED_AVATAR": "true"]
            ) == false
        )
    }
}
