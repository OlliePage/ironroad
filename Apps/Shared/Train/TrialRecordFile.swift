import Foundation
import IronroadCore

/// The trial record on this device's disk. Losing it costs nothing, so nothing
/// here is worth an error.
@MainActor
final class TrialRecordFile {
    /// The app's one. A second would write over what the first has written.
    static let shared = TrialRecordFile()

    let url: URL
    private var record: TrialRecord
    private var startedAt: Date

    init(directory: URL? = nil) {
        let directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ironroad/Train", isDirectory: true)
        url = directory.appendingPathComponent("Ironroad trial record.txt")
        record = TrialRecord((try? String(contentsOf: url, encoding: .utf8)) ?? "")
        // The app was closed during a run: its times still count from START.
        startedAt = record.startedAt ?? Date()
    }

    /// Nil until something has been written.
    var toShare: URL? { record.lines.isEmpty ? nil : url }

    func begin(kind: String, startedAt: Date) {
        self.startedAt = startedAt
        record.begin(TrialRecordHeader(
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "", device: Self.model,
            system: ProcessInfo.processInfo.operatingSystemVersionString, kind: kind, startedAt: startedAt))
        write()
    }

    func add(_ event: TrialEvent, at now: Date) {
        record.add(event, seconds: now.timeIntervalSince(startedAt))
        write()
    }

    /// The same for something that writes beside a run, or where nothing else
    /// does: a workout with no header yet has one first.
    func add(_ event: TrialEvent, kind: String, startedAt: Date, at now: Date) {
        if abs(self.startedAt.timeIntervalSince(startedAt)) > 1 || record.lines.isEmpty { begin(kind: kind, startedAt: startedAt) }
        add(event, at: now)
    }

    private func write() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(record.text.utf8).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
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
