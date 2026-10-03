import Foundation
import Testing
@testable import Ironroad

@Suite("First-run presentation")
struct PhoneFirstRunPresentationTests {
    private func defaults() throws -> (UserDefaults, String) {
        let suite = "PhoneFirstRunPresentationTests." + UUID().uuidString
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    @Test("A fresh install presents from the first plate")
    func fresh() throws {
        let (defaults, suite) = try defaults(); defer { defaults.removePersistentDomain(forName: suite) }
        let p = PhoneFirstRunPresentation.launch(defaults: defaults, isConnected: false, arguments: ["Ironroad"])
        #expect(p.isPresented && p.startingStep == .welcome)
    }

    @Test("An upgrading, connected install is marked done and not shown")
    func upgrade() throws {
        let (defaults, suite) = try defaults(); defer { defaults.removePersistentDomain(forName: suite) }
        let p = PhoneFirstRunPresentation.launch(defaults: defaults, isConnected: true, arguments: ["Ironroad"])
        #expect(!p.isPresented)
        #expect(defaults.integer(forKey: FirstRunLaunchPolicy.completedKey) == FirstRunLaunchPolicy.currentVersion)
    }

    @Test("Finishing records the version so the next launch skips it")
    func finishing() throws {
        let (defaults, suite) = try defaults(); defer { defaults.removePersistentDomain(forName: suite) }
        PhoneFirstRunPresentation.finish(defaults: defaults)
        #expect(!PhoneFirstRunPresentation.launch(defaults: defaults, isConnected: false, arguments: ["Ironroad"]).isPresented)
    }
}
