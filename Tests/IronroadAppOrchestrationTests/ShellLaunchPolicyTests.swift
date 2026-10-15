import Testing
@testable import IronroadAppOrchestration

@Suite("Shell launch policy")
struct ShellLaunchPolicyTests {
    @Test("A player's launch opens Home")
    func playerLaunch() {
        #expect(ShellLaunchPolicy.opensHome(arguments: ["/private/var/containers/Bundle/Application/X/Ironroad.app/Ironroad"]))
    }

    @Test("Development and UI-test launches keep the gate",
          arguments: ["--ironroad-ui-smoke", "--ironroad-demo-skills", "--roadwarden-beat", "--pause-curtain-open", "--loot-casket-animate"])
    func developmentLaunch(argument: String) {
        #expect(!ShellLaunchPolicy.opensHome(arguments: ["Ironroad", argument]))
    }

    @Test("Xcode's own single-dash launch defaults are not development arguments")
    func xcodeDefaults() {
        #expect(ShellLaunchPolicy.opensHome(arguments: ["Ironroad", "-NSDocumentRevisionsDebugMode", "YES"]))
    }

    @Test("A test can force the player's path beside other arguments")
    func forced() {
        #expect(ShellLaunchPolicy.opensHome(arguments: ["Ironroad", "--ironroad-ui-smoke", "--ironroad-home-first"]))
    }
}
