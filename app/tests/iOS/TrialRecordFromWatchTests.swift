import Foundation
import IronroadCore
import Testing

@testable import Ironroad

/// The Watch's trial record on the iPhone, where it waits for "Send trial record".
@Suite("The Watch's trial record on its iPhone")
@MainActor
struct TrialRecordFromWatchTests {
    private static let start = Date(timeIntervalSince1970: 1_798_394_400)
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("record-\(UUID().uuidString)", isDirectory: true)

    private func sent(_ text: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(UUID().uuidString)
        try Data(text.utf8).write(to: file)
        return file
    }

    private static func record(_ kind: String) -> String {
        var record = TrialRecord()
        record.begin(.init(build: "3700", device: "Watch7,5", system: "27.0", kind: kind, startedAt: start))
        record.add(.session(.started), at: start, of: start)
        return record.text
    }

    @Test("It takes the place of the last one, beside the iPhone's own, and both are sent")
    func kept() throws {
        let own = TrialRecordFile(directory: folder)
        own.begin(kind: "running", startedAt: Self.start)
        own.add(.session(.started), at: Self.start, of: Self.start)
        let before = own.text, watch = TrialRecordFile.fromTheWatch(in: folder)
        #expect(TrialRecordFile.toShare(own: own.toShare, in: folder) == [own.url])

        for kind in ["walking", "running indoor"] {
            let file = try sent(Self.record(kind))
            TrialRecordFile.keep(fromTheWatch: file, in: folder)
            // As the system does when it has been told.
            try FileManager.default.removeItem(at: file)
        }
        #expect(try String(contentsOf: watch, encoding: .utf8) == Self.record("running indoor"))
        #expect(try String(contentsOf: own.url, encoding: .utf8) == before)
        #expect(TrialRecordFile.toShare(own: own.toShare, in: folder) == [own.url, watch])
        #expect(TrialRecordFile.toShare(own: nil, in: folder) == [watch], "a player who only runs with the Watch")
        #expect(try watch.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test("With a deleted account both records and the machines' logs go, and what this iPhone still had in mind is not written again")
    func goesWithAccount() throws {
        let train = folder.appendingPathComponent("Train", isDirectory: true), suite = "record-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: folder) }
        let own = TrialRecordFile(directory: train), machines = MachineRawLogFile(folder: train.appendingPathComponent("Machines", isDirectory: true))
        own.begin(kind: "running", startedAt: Self.start)
        own.add(.session(.started), at: Self.start, of: Self.start)
        machines.begin(besideRoute: URL(fileURLWithPath: "/route-a-workout.jsonl"))
        KnownMachines(in: BodyFigures(folder: folder)).joined(UUID(), as: .rowing)
        TrialRecordFile.keep(fromTheWatch: try sent(Self.record("walking")), in: train)
        #expect(TrialRecordFile.toShare(own: own.toShare, in: train).count == 2 && machines.files.count == 1)

        #expect(PlayerTraces(folder: folder, defaults: defaults).clear("a-player", withUnnamed: true))
        #expect(TrialRecordFile.toShare(own: own.toShare, in: train).isEmpty && machines.files.isEmpty)
        #expect(KnownMachines(in: BodyFigures(folder: folder)).ids(for: .rowing).isEmpty)
        // The workout goes on for a moment, and says nothing of what was there before.
        own.add(.session(.finished), at: Self.start + 60, of: Self.start)
        #expect(own.text.isEmpty)
        own.begin(kind: "walking", startedAt: Self.start + 600)
        own.add(.session(.started), at: Self.start + 600, of: Self.start + 600)
        #expect(own.text.split(separator: "\n").count == 2 && !own.text.contains("running"))
    }

    @Test("A record that set out before its player's account was deleted is not taken when it arrives")
    func lateRecord() {
        let sent = [ConnectionSettings.trialRecordKey: BesideState.mark(of: "a-player")]
        #expect(ConnectionSettings.takesTrialRecord(sent, deletedPlayer: nil))
        #expect(ConnectionSettings.takesTrialRecord(sent, deletedPlayer: "another-player"))
        #expect(!ConnectionSettings.takesTrialRecord(sent, deletedPlayer: "a-player"))
        #expect(ConnectionSettings.takesTrialRecord([ConnectionSettings.trialRecordKey: true], deletedPlayer: "a-player"), "an older app on the Watch")
        #expect(!ConnectionSettings.takesTrialRecord(["else": true], deletedPlayer: nil) && !ConnectionSettings.takesTrialRecord(nil, deletedPlayer: nil))
    }

    @Test("Anything that is not a trial record leaves the last one as it was", arguments: ["", "12.0, place 51.45 -2.58\n"])
    func somethingElse(text: String) throws {
        TrialRecordFile.keep(fromTheWatch: try sent(Self.record("running")), in: folder)
        TrialRecordFile.keep(fromTheWatch: try sent(text), in: folder)
        #expect(try String(contentsOf: TrialRecordFile.fromTheWatch(in: folder), encoding: .utf8) == Self.record("running"))
    }
}
