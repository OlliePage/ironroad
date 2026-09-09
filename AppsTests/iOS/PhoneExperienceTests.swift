import Foundation
import IronroadCore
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

    @Test("A cancelled outgoing Journey task cannot create an Energy ledger")
    func cancelledJourneyWorkCannotStartEnergy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RecoveryEnergyStore(settings: .preview(),
            persistence: RecoveryEnergyPersistence(rootOverride: directory))
        let gate = ControlledWorkoutRead(())
        await gate.holdNext()
        let work = Task {
            _ = try? await gate.read()
            await store.start()
        }
        try await gate.waitForCalls(1)
        work.cancel()
        await gate.release(1)
        await work.value
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test("A departing Journey stays retired even when Journey is selected again")
    func retiredEnergyInstanceCannotRevive() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var selectedJourney = false
        let store = RecoveryEnergyStore(settings: .preview(),
            persistence: RecoveryEnergyPersistence(rootOverride: directory),
            permitsRefresh: { selectedJourney })
        await store.start()
        await store.refresh()
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        store.suspend()
        selectedJourney = true
        await store.start()
        await store.refresh()
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test("An active Journey still initializes its own Energy ledger")
    func activeJourneyStillInitializesEnergy() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = RecoveryEnergyStore(settings: .preview(),
            persistence: RecoveryEnergyPersistence(rootOverride: directory), permitsRefresh: { true })
        await store.start()
        #expect(FileManager.default.fileExists(atPath: directory.path))
    }
}
