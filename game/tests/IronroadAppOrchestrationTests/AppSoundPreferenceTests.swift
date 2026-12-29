import Foundation
import Testing
@testable import IronroadAppOrchestration

@MainActor
@Suite("App Sound preference")
struct AppSoundPreferenceTests {
    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "AppSoundPreferenceTests." + UUID().uuidString))
    }

    @Test("Fresh installs are silent and the existing choice survives relaunch", arguments: [false, true])
    func migration(enabled: Bool) throws {
        let defaults = try defaults()
        #expect(!AppSoundPreferenceStore(defaults: defaults, role: .watch).isEnabled)
        defaults.set(enabled, forKey: "diaryCelebrationSoundsEnabled")
        let phone = AppSoundPreferenceStore(defaults: defaults, role: .phone)
        #expect(phone.isEnabled == enabled)
        let initial = try #require(phone.transfer)
        #expect(initial.revision == 0)
        #expect(initial.enabled == enabled)
        #expect(AppSoundPreferenceStore(defaults: defaults, role: .phone).transfer == initial)
        #expect(!phone.setEnabled(enabled))
        #expect(phone.setEnabled(!enabled))
        let reopened = AppSoundPreferenceStore(defaults: defaults, role: .phone)
        #expect(reopened.isEnabled == !enabled)
        #expect(reopened.transfer?.sourceID == initial.sourceID)
        #expect(reopened.transfer?.revision == 1)
        #expect(defaults.bool(forKey: "diaryCelebrationSoundsEnabled") == !enabled)
    }

    @Test("An existing owner choice written by an older app remains authoritative on the phone")
    func legacyWriterAfterUpgrade() throws {
        let defaults = try defaults()
        let initial = try #require(AppSoundPreferenceStore(defaults: defaults, role: .phone).transfer)
        defaults.set(true, forKey: "diaryCelebrationSoundsEnabled")
        let reopened = AppSoundPreferenceStore(defaults: defaults, role: .phone)
        #expect(reopened.isEnabled)
        #expect(reopened.transfer?.sourceID == initial.sourceID)
        #expect(reopened.transfer?.revision == initial.revision + 1)
        #expect(reopened.transfer?.enabled == true)
    }

    @Test("Only a current phone reply can establish or replace preference authority")
    func sourceHandoff() throws {
        let defaults = try defaults()
        defaults.set(true, forKey: "diaryCelebrationSoundsEnabled")
        let watch = AppSoundPreferenceStore(defaults: defaults, role: .watch)
        let first = AppSoundPreferenceTransfer(sourceID: UUID(), revision: 9, enabled: false)
        #expect(!watch.receive(first, confirmedCurrentPhone: false))
        #expect(watch.isEnabled)
        #expect(watch.receive(first, confirmedCurrentPhone: true))
        #expect(!watch.isEnabled)
        let newer = AppSoundPreferenceTransfer(sourceID: first.sourceID, revision: 10, enabled: true)
        #expect(watch.receive(newer, confirmedCurrentPhone: false))
        #expect(watch.isEnabled)
        #expect(!watch.receive(first, confirmedCurrentPhone: true))
        #expect(!watch.receive(newer, confirmedCurrentPhone: true))
        let replacement = AppSoundPreferenceTransfer(sourceID: UUID(), revision: 0, enabled: false)
        #expect(!watch.receive(replacement, confirmedCurrentPhone: false))
        #expect(watch.receive(replacement, confirmedCurrentPhone: true))
        #expect(!watch.receive(newer, confirmedCurrentPhone: false))
        #expect(!watch.isEnabled)
        let reopened = AppSoundPreferenceStore(defaults: defaults, role: .watch)
        #expect(!reopened.receive(newer, confirmedCurrentPhone: false))
        #expect(!reopened.isEnabled)
        #expect(reopened.transfer == nil, "A Watch must never become the publisher.")
        #expect(!reopened.setEnabled(true))
    }

    @Test("Revision exhaustion keeps the old setting and malformed envelopes cannot become authority")
    func invalidAndExhausted() throws {
        for json in [
            "{\"sourceID\":\"bad\",\"revision\":0,\"enabled\":true}",
            "{\"sourceID\":\"\(UUID())\",\"revision\":-1,\"enabled\":true}",
            "{\"sourceID\":\"\(UUID())\",\"revision\":0,\"enabled\":1}",
            "{\"sourceID\":\"\(UUID())\",\"revision\":0,\"enabled\":\"false\"}"
        ] {
            #expect(throws: (any Error).self) {
                try JSONDecoder().decode(AppSoundPreferenceTransfer.self, from: Data(json.utf8))
            }
        }
        let defaults = try defaults()
        let watch = AppSoundPreferenceStore(defaults: defaults, role: .watch)
        #expect(!watch.receive(.init(sourceID: UUID(), revision: -1, enabled: true), confirmedCurrentPhone: true))
        let exhausted = AppSoundPreferenceTransfer(sourceID: UUID(), revision: .max, enabled: false)
        defaults.set(try JSONEncoder().encode(exhausted), forKey: AppSoundPreferenceStore.phoneStateKey)
        let phone = AppSoundPreferenceStore(defaults: defaults, role: .phone)
        #expect(!phone.setEnabled(true))
        #expect(!phone.isEnabled)
        #expect(phone.transfer == exhausted)
    }
}
