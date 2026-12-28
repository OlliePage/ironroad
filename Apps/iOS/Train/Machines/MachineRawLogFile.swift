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
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix(Self.start) }.sorted { Self.begun($0) > Self.begun($1) }
    }

    /// The seconds since 1970 in its name, always ten digits. A name with none in it is an older build's, and counts as the oldest.
    private static func begun(_ url: URL) -> Int {
        let first = url.lastPathComponent.dropFirst(start.count).prefix { $0 != "-" }
        return first.count == 10 ? Int(first) ?? 0 : 0
    }

    /// Named after the time and the workout, as its route's file is after the workout. One taken up again goes on in the file it had.
    func begin(besideRoute file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let workout = file.lastPathComponent.replacingOccurrences(of: "route-", with: "")
        let time = String(format: "%010ld", max(0, Int(Date().timeIntervalSince1970)))
        let url = files.first { $0.lastPathComponent.hasSuffix("-" + workout) } ?? folder.appendingPathComponent("\(Self.start)\(time)-\(workout)")
        let written = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if written == 0 {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        self.url = url
        log = MachineRawLog(bytes: written)
        // Never this one, whatever the phone's clock said when the others were begun.
        for old in files.filter({ $0.lastPathComponent != url.lastPathComponent }).dropFirst(Self.kept - 1) { try? FileManager.default.removeItem(at: old) }
    }

    func add(_ packet: MachinePacket, at seconds: Double) {
        guard let url, let line = log.line(packet, at: seconds), let file = try? FileHandle(forWritingTo: url) else { return }
        defer { try? file.close() }
        guard (try? file.seekToEnd()) != nil else { return }
        try? file.write(contentsOf: line)
    }

    func end() { url = nil }
}
