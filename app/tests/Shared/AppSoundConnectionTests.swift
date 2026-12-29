import Foundation
import IronroadCore
import Testing
@testable import Ironroad

@MainActor
@Suite("App Sound companion context")
struct AppSoundConnectionTests {
    @Test("Sound changes preserve the complete committed context and existing owner choice")
    func completeContext() throws {
        let suite = "AppSoundConnectionTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "diaryCelebrationSoundsEnabled")
        var writes = 0
        let settings = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil }, phoneProfileWriter: { _ in writes += 1; return 0 })
        #expect(settings.save(serverURLString: "https://sound-fixture.test", readKey: "saved-read"))
        let beforeContext = try #require(settings.savedWatchApplicationContext)
        let before = try #require(WatchConnectionTransfer.parse(beforeContext))
        let originalSound = try #require(before.sound)
        #expect(settings.soundsEnabled && originalSound.enabled)
        let originalWrites = writes
        let version = settings.configurationVersion
        settings.readKey = "unsaved-draft"
        settings.setSoundsEnabled(false)
        let afterContext = try #require(settings.savedWatchApplicationContext)
        let after = try #require(WatchConnectionTransfer.parse(afterContext))
        #expect(after.configuration == before.configuration)
        #expect(after.snapshot == before.snapshot)
        #expect(after.inventory == before.inventory)
        #expect(after.sound?.enabled == false)
        #expect(after.sound?.sourceID == originalSound.sourceID)
        #expect(after.sound?.revision == originalSound.revision + 1)
        #expect(writes == originalWrites)
        #expect(settings.configurationVersion == version)
        #expect(!defaults.bool(forKey: "diaryCelebrationSoundsEnabled"))
        let reopened = ConnectionSettings(defaults: defaults, activatesConnectivity: false,
            loadsStoredValues: false, bundledCredentials: { _ in nil })
        #expect(!reopened.soundsEnabled)
        let reopenedContext = try #require(reopened.savedWatchApplicationContext)
        #expect(WatchConnectionTransfer.parse(reopenedContext)?.sound == after.sound)
    }

    @Test("A missing or malformed optional Sound record cannot change companion credentials")
    func legacyAndMalformed() throws {
        var context = ConnectionSettings.watchApplicationContext(serverURL: "https://sound-fixture.test",
            readKey: "read", notificationWriteKey: "notifications", connectivityGeneration: 7,
            recoveryEnergySnapshot: .initial())
        let old = try #require(WatchConnectionTransfer.parse(context))
        #expect(old.sound == nil)
        context["appSoundPreference"] = Data(#"{"sourceID":"bad","revision":1,"enabled":true}"#.utf8)
        let malformed = try #require(WatchConnectionTransfer.parse(context))
        #expect(malformed.sound == nil)
        #expect(malformed.configuration == old.configuration && malformed.snapshot == old.snapshot)
        let valid = AppSoundPreferenceTransfer(sourceID: UUID(), revision: 4, enabled: false)
        context["appSoundPreference"] = try JSONEncoder().encode(valid)
        #expect(WatchConnectionTransfer.parse(context)?.sound == valid)
    }
}
