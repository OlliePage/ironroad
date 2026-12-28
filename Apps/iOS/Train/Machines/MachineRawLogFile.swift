import Foundation
import IronroadCore

/// What a machine sent during the last few workouts, a file for each, beside the
/// trial record and sent with it. Losing one costs nothing, so nothing here is
/// worth an error. It holds no name and no heart rate (`MachineRawLog`).
@MainActor
final class MachineRawLogFile {
    private static let kept = 3
    private static let start = "machine-"

    let folder: URL
    private var log = MachineRawLog()
    private var url: URL?

    init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ironroad/Train/Machines", isDirectory: true)
    }

    /// The newest first.
    var files: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix(Self.start) }.map { ($0, Self.changed($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    private static func changed(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }

    /// Named after the workout, as its route's file is. One taken up again goes on in the file it had.
    func begin(besideRoute file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(file.lastPathComponent.replacingOccurrences(of: "route-", with: Self.start))
        let written = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if written == 0 {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        self.url = url
        log = MachineRawLog(bytes: written)
        for old in files.dropFirst(Self.kept) { try? FileManager.default.removeItem(at: old) }
    }

    func add(_ packet: MachinePacket, at seconds: Double) {
        guard let url, let line = log.line(packet, at: seconds), let file = try? FileHandle(forWritingTo: url) else { return }
        defer { try? file.close() }
        guard (try? file.seekToEnd()) != nil else { return }
        try? file.write(contentsOf: line)
    }

    func end() { url = nil }
}
