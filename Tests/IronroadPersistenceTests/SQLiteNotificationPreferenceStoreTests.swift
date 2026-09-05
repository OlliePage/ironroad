import Foundation
import IronroadCore
import IronroadServer
import Testing

@testable import IronroadPersistence

@Suite("SQLite notification preference store")
struct SQLiteNotificationPreferenceStoreTests {
    @Test("Defaults and full-document CAS replacement persist across reopen")
    func defaultsCASAndReopen() async throws {
        let path = NSTemporaryDirectory() + "notification-preferences-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = SQLiteNotificationPreferenceStore(
            database: try IronroadDatabase(path: path)
        )
        #expect(try await store.current(for: .owner) == .init(
            revision: 1,
            preferences: .defaults
        ))
        let replacement = NotificationPreferenceSet(
            workoutSummaries: false,
            levelUps: true,
            lootReady: false,
            zeroXPDiagnostics: true,
            decayWarnings: false,
            bonusEvents: true
        )
        guard case .updated(let updated) = try await store.replace(
            replacement,
            expectedRevision: 1,
            at: Date(timeIntervalSince1970: 100),
            for: .owner
        ) else {
            Issue.record("Preference replacement did not apply")
            return
        }
        #expect(updated == .init(revision: 2, preferences: replacement))

        let staleDraft = NotificationPreferenceSet(
            workoutSummaries: true,
            levelUps: false,
            lootReady: true,
            zeroXPDiagnostics: false,
            decayWarnings: true,
            bonusEvents: false
        )
        guard case .conflict(let current) = try await store.replace(
            staleDraft,
            expectedRevision: 1,
            at: Date(timeIntervalSince1970: 101),
            for: .owner
        ) else {
            Issue.record("Stale preference write did not conflict")
            return
        }
        #expect(current == updated)
        #expect(try await store.current(for: .owner) == updated)

        let reopened = SQLiteNotificationPreferenceStore(
            database: try IronroadDatabase(path: path)
        )
        #expect(try await reopened.current(for: .owner) == updated)
        await #expect(throws: WorkoutOutcomeStoreError.validation) {
            try await reopened.replace(
                replacement,
                expectedRevision: 0,
                at: Date(timeIntervalSince1970: 102),
                for: .owner
            )
        }
    }

    @Test("Preference JSON requires the exact six-key set")
    func exactWireKeys() throws {
        let missing = Data(#"{"workoutSummaries":true,"levelUps":true,"lootReady":true,"zeroXPDiagnostics":true,"decayWarnings":true}"#.utf8)
        let unknown = Data(#"{"workoutSummaries":true,"levelUps":true,"lootReady":true,"zeroXPDiagnostics":true,"decayWarnings":true,"bonusEvents":true,"surprise":true}"#.utf8)
        #expect(throws: (any Error).self) {
            try APIJSONCoding.decode(NotificationPreferenceSet.self, from: missing)
        }
        #expect(throws: (any Error).self) {
            try APIJSONCoding.decode(NotificationPreferenceSet.self, from: unknown)
        }
    }
}
