import Foundation
import Testing
@testable import Ironroad

@Suite("Phone experience preference")
@MainActor
struct PhoneExperienceTests {
    @Test("An absent or invalid saved mode opens Workouts")
    func defaultsToWorkouts() throws {
        let name = "w3-experience-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(PhoneExperiencePreference(defaults: defaults).selection == .workouts)
        defaults.set("unknown", forKey: PhoneExperiencePreference.defaultsKey)
        #expect(PhoneExperiencePreference(defaults: defaults).selection == .workouts)
    }

    @Test("Selecting an experience persists independently of credentials and launch overrides")
    func selectionPersistsWithoutConnection() throws {
        let name = "w3-experience-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let preference = PhoneExperiencePreference(defaults: defaults)
        preference.select(.journey)
        #expect(PhoneExperiencePreference(defaults: defaults).selection == .journey)
        #expect(PhoneExperiencePreference(defaults: defaults, initialOverride: .workouts).selection == .workouts)
        #expect(PhoneExperiencePreference(defaults: defaults).selection == .journey)
        preference.select(.workouts)
        #expect(PhoneExperiencePreference(defaults: defaults).selection == .workouts)
    }

    @Test("Explicit Journey and existing demos remain available without changing normal default")
    func explicitLaunchAndDemoModes() {
        #expect(PhoneExperience.launchOverride(arguments: []) == nil)
        #expect(PhoneExperience.launchOverride(arguments: ["--ironroad-ui-smoke"]) == nil)
        #expect(PhoneExperience.launchOverride(arguments: ["--ironroad-journey"]) == .journey)
        #expect(PhoneExperience.launchOverride(arguments: ["--ironroad-demo-skills"]) == .journey)
        #expect(PhoneExperience.launchOverride(arguments: ["--ironroad-demo-fight"]) == .journey)
        #expect(PhoneExperience.launchOverride(arguments: ["--ironroad-workouts", "--ironroad-demo-skills"]) == .workouts)
    }
}
