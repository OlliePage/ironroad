import Foundation
import Testing
@testable import IronroadAppOrchestration

/// `BackupListTests` says which files these are for.
@Suite("What no backup of a device has")
struct OutOfBackupsTests {
    private static let scope = "https://one.example#credential-" + String(repeating: "ab", count: 32)
    private static let energy = "ironroad.recoveryEnergySnapshot", heart = "ironroad.heartReference."

    private final class Device {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("OutOfBackups-" + UUID().uuidString, isDirectory: true)
        let suite = "OutOfBackupsTests." + UUID().uuidString
        let defaults: UserDefaults
        /// As the app has it since it was last opened.
        var figures: BodyFigures { BodyFigures(folder: folder) }

        init() { defaults = UserDefaults(suiteName: suite)! }
        deinit {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: suite)
        }

        func takeOver(into figures: BodyFigures) {
            figures.takeOver(from: defaults, names: [OutOfBackupsTests.energy: BodyFigures.energy], heartOf: OutOfBackupsTests.heart)
        }
    }

    #if canImport(Darwin)
        private static func isLeftOut(_ folder: URL) throws -> Bool {
            // A URL keeps what it was once told.
            try URL(fileURLWithPath: folder.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
        }

        @Test("A folder is left out, and stays so when what is in it is written again")
        func folder() throws {
            let device = Device(), folder = device.folder.appendingPathComponent("a/b", isDirectory: true)
            try OutOfBackups.makeFolder(folder)
            for text in ["one", "two"] { try Data(text.utf8).write(to: folder.appendingPathComponent("c.json"), options: .atomic) }
            #expect(try Self.isLeftOut(folder))
            #expect(try !Self.isLeftOut(device.folder), "only the folder that was asked for")
        }

        @Test("What an older build left is left out from the next launch, and nothing is made that is not there")
        func olderFolders() throws {
            let device = Device(), left = device.folder.appendingPathComponent("NotificationHistory", isDirectory: true)
            try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
            OutOfBackups.leaveOutOlderFolders(in: device.folder)
            #expect(try Self.isLeftOut(left))
            #expect(try FileManager.default.contentsOfDirectory(atPath: device.folder.path) == ["NotificationHistory"])
        }

        @Test("The figures of the body are in such a folder")
        func bodyFigures() throws {
            let device = Device()
            #expect(device.figures.set(Data("1".utf8), BodyFigures.energy))
            #expect(try Self.isLeftOut(device.folder.appendingPathComponent("BodyFigures", isDirectory: true)))
        }
    #endif

    @Test("A figure is there when the app is opened again, until it is taken away")
    func kept() {
        let device = Device(), one = Data("1".utf8)
        #expect(device.figures.data(BodyFigures.energy) == nil)
        #expect(device.figures.set(one, BodyFigures.energy))
        #expect(device.figures.data(BodyFigures.energy) == one && device.figures.data(BodyFigures.machines) == nil)
        device.figures.remove(BodyFigures.energy)
        #expect(device.figures.data(BodyFigures.energy) == nil)
    }

    @Test("What an older build had among the settings is moved, and nothing else is")
    func takesOver() {
        let device = Device(), figures = device.figures
        device.defaults.set(Data("energy".utf8), forKey: Self.energy)
        device.defaults.set(Data("heart".utf8), forKey: Self.heart + Self.scope)
        device.defaults.set("not data", forKey: Self.heart + "other")
        device.defaults.set("coin", forKey: "ironroad.sound.phone.v1")
        device.takeOver(into: figures)
        #expect(device.figures.data(BodyFigures.energy) == Data("energy".utf8))
        #expect(device.figures.data(BodyFigures.heart(of: Self.scope)) == Data("heart".utf8))
        #expect(device.figures.data(BodyFigures.heart(of: "other")) == nil)
        let settings = device.defaults.dictionaryRepresentation().keys
        #expect(!settings.contains { $0 == Self.energy || $0.hasPrefix(Self.heart) })
        #expect(device.defaults.string(forKey: "ironroad.sound.phone.v1") == "coin")
        // The next launch finds nothing to move, and takes nothing away.
        device.takeOver(into: figures)
        #expect(device.figures.data(BodyFigures.energy) == Data("energy".utf8))
    }

    @Test("A setting stays while its file cannot be written")
    func nothingIsLost() throws {
        let device = Device(), figures = device.figures, energy = Data("energy".utf8)
        // Where the folder should be there is a file.
        try Data().write(to: device.folder)
        device.defaults.set(energy, forKey: Self.energy)
        device.takeOver(into: figures)
        #expect(device.defaults.data(forKey: Self.energy) == energy)
        #expect(figures.data(BodyFigures.energy) == energy, "and until the app closes it is read all the same")
    }

    @Test("A player who leaves takes their heart rates with them")
    func leaver() {
        let device = Device(), figures = device.figures, name = BodyFigures.heart(of: Self.scope)
        figures.set(Data("heart".utf8), name)
        #expect(PlayerTraces(folder: device.folder, defaults: device.defaults).clear(Self.scope))
        figures.readAgain()
        #expect(figures.data(name) == nil)
    }
}
