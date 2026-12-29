import Foundation
import IronroadCore
import Security
import Testing
@testable import Ironroad

/// What is in a backup and what is not is listed in `BackupListTests`. This
/// writes as the app does, and looks at what a new iPhone would be given.
@Suite("What a backup of an iPhone has")
@MainActor
struct PhoneBackupTests {
    private static func files(in folder: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { path in
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path, isDirectory: &isFolder) && !isFolder.boolValue
        }.sorted()
    }

    @Test("Neither copies of the server's answers, old notices, a typed weight, what a machine sent nor the widget's picture")
    func files() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID().uuidString)", isDirectory: true)
        let other = folder.appendingPathExtension("other")
        defer { for each in [folder, other] { try? FileManager.default.removeItem(at: each) } }
        func place(_ name: String) -> URL { folder.appendingPathComponent(name, isDirectory: true) }

        try ReadSnapshotCache<SkillsPayload>.skills(rootURL: place("ReadSnapshots"))
            .save(.init(skills: [], totalLevel: 15), at: Date(timeIntervalSince1970: 1_800_000_000), scope: "one")
        try PhoneNotificationArchive(directory: place("NotificationHistory")).save(.init(entries: [.outcome(phoneOutcomeFixture())]), scope: "one")
        try PhoneBodyMassIntentPersistence(directory: place("BodyMassIntents")).save(massPreparedFixture(), scope: "one")
        MachineRawLogFile(folder: place("Machines")).begin(besideRoute: URL(fileURLWithPath: "/route-1.jsonl"))
        try SkillsWidgetStore(directory: place("SkillsWidget")).activate(UUID())
        KnownMachines(in: BodyFigures(folder: folder)).joined(UUID(), as: .rowing)
        #expect(try Self.files(in: folder).count == 6)

        try FileManager.default.restoreBackup(of: folder, to: other)
        #expect(try Self.files(in: other) == [])
    }

    @Test("Energy and the heart's figures are no settings any more, and an older build's are taken over")
    func settings() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID().uuidString)", isDirectory: true)
        let suite = "PhoneBackupTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        var profile: Data?
        func open() -> ConnectionSettings {
            ConnectionSettings(defaults: defaults, activatesConnectivity: false, loadsStoredValues: true, bundledCredentials: { _ in nil },
                               phoneProfileLoader: { profile.map { .found($0) } ?? .missing }, phoneProfileWriter: { profile = $0; return errSecSuccess },
                               keychainItems: .init(load: { _ in nil }, store: { _, _ in errSecSuccess }), playersFolder: folder)
        }
        let energy = RecoveryEnergyDeviceSnapshot(storeInstanceID: "ledger", revision: 7, balance: 65, band: RecoveryEnergyCalculator.band(for: 65),
                                                  entries: [], sleepState: .notEnabled, refreshedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let first = open()
        #expect(first.save(serverURLString: "https://a.invalid/api", readKey: "read"))
        first.publishRecoveryEnergySnapshot(energy)
        first.publishHeartReference(WatchHeartReference(maximum: 190, resting: 50))
        let heart = try #require(first.heartReference), older = ["ironroad.recoveryEnergySnapshot", "ironroad.heartReference." + first.accountScope]
        #expect(older.allSatisfy { defaults.object(forKey: $0) == nil })

        // As an older build left them, or its backup brings them to a new iPhone.
        let kept = BodyFigures(folder: folder)
        for (key, name) in zip(older, [BodyFigures.energy, BodyFigures.heart(of: first.accountScope)]) {
            defaults.set(try #require(kept.data(name)), forKey: key)
            kept.remove(name)
        }
        let next = open()
        #expect(next.recoveryEnergySnapshot == energy && next.heartReference == heart)
        #expect(older.allSatisfy { defaults.object(forKey: $0) == nil })
        #expect(open().recoveryEnergySnapshot == energy, "and from its file the time after")
    }
}
