import Foundation
import IronroadCore

/// The trial record on this device's disk. Losing it costs nothing, so nothing
/// here is worth an error.
@MainActor
final class TrialRecordFile {
    nonisolated static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Ironroad/Train", isDirectory: true)

    /// The app's one. A second would write over what the first has written.
    static let shared = TrialRecordFile()

    let url: URL
    private var record: TrialRecord
    private var isOnDisk: Bool

    init(directory: URL = TrialRecordFile.folder) {
        url = directory.appendingPathComponent("Ironroad trial record.txt")
        record = TrialRecord((try? String(contentsOf: url, encoding: .utf8)) ?? "")
        isOnDisk = FileManager.default.fileExists(atPath: url.path)
    }

    /// Nil until something has been written.
    var toShare: URL? {
        followFile()
        return record.lines.isEmpty ? nil : url
    }

    /// What the file holds.
    var text: String {
        followFile()
        return record.text
    }

    /// The file is taken away with a deleted account (`PlayerTraces`), and what
    /// was in it must not be written again.
    private func followFile() {
        guard isOnDisk, !FileManager.default.fileExists(atPath: url.path) else { return }
        (record, isOnDisk) = (TrialRecord(), false)
    }

    func begin(kind: String, startedAt: Date) {
        followFile()
        record.begin(TrialRecordHeader(
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "", device: Self.model,
            system: ProcessInfo.processInfo.operatingSystemVersionString, kind: kind, startedAt: startedAt))
        write()
    }

    /// Under the workout that began at `start`.
    func add(_ event: TrialEvent, at now: Date, of start: Date) {
        followFile()
        record.add(event, at: now, of: start)
        write()
    }

    /// The same for something that writes beside a run, or where nothing else
    /// does: a workout with no header yet has one first.
    func add(_ event: TrialEvent, kind: String, at now: Date, of start: Date) { add([(at: now, event: event)], kind: kind, of: start) }

    /// What came of one change is one writing.
    func add(_ events: [(at: Date, event: TrialEvent)], kind: String, of start: Date) {
        guard !events.isEmpty else { return }
        followFile()
        if !record.has(workoutFrom: start) { begin(kind: kind, startedAt: start) }
        for made in events { record.add(made.event, at: made.at, of: start) }
        write()
    }

    private func write() {
        guard !record.lines.isEmpty else { return }
        try? Self.write(Data(record.text.utf8), to: url)
        isOnDisk = FileManager.default.fileExists(atPath: url.path)
    }

    nonisolated static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // It leaves this device when the player sends it, and not in a backup. Each writing makes a new file.
        var url = url, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    // MARK: - The Watch's own, on its iPhone

    nonisolated static func fromTheWatch(in directory: URL = TrialRecordFile.folder) -> URL {
        directory.appendingPathComponent("Ironroad trial record from the Watch.txt")
    }

    /// Keeps what the Watch sent in place of what it sent before. It is done
    /// when this returns, because the system then takes `file` away.
    nonisolated static func keep(fromTheWatch file: URL, in directory: URL = TrialRecordFile.folder) {
        guard let data = try? Data(contentsOf: file), data.count <= TrialRecord.mostBytes,
              !TrialRecord(String(decoding: data, as: UTF8.self)).lines.isEmpty else { return }
        try? write(data, to: fromTheWatch(in: directory))
    }

    /// What "Send trial record" sends: this device's own, and the Watch's where it has sent one.
    nonisolated static func toShare(own: URL?, in directory: URL = TrialRecordFile.folder) -> [URL] {
        let watch = fromTheWatch(in: directory)
        return (own.map { [$0] } ?? []) + (FileManager.default.fileExists(atPath: watch.path) ? [watch] : [])
    }

    /// "iPhone18,1". Not the device's own name, which can be its owner's.
    private static var model: String {
        var size = 0
        guard sysctlbyname("hw.machine", nil, &size, nil, 0) == 0, size > 1 else { return "unknown" }
        var name = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("hw.machine", &name, &size, nil, 0) == 0 else { return "unknown" }
        return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
    }
}
