import Foundation
import Testing

/// Audit 3 Oct 2026, R6: feature screens presented their own system sheets
/// and covers, dropping out of the stone-and-bronze panel. A detail opened
/// from a panel now stays inside it (`InFrameDetail`, in
/// `Apps/iOS/WorldMap/PhoneShellNavigationDepth.swift`).
///
/// This reads the player iOS sources straight off disk, as
/// `ReleaseLogFileTests` reads `releases.json`, and fails on any
/// `.sheet(` or `.fullScreenCover(` call that is not listed in
/// `presentation-allowlist.txt` beside this file. The list may only shrink:
/// an entry whose call has gone (moved in-frame, or rewritten) fails too, so
/// it is removed rather than left to excuse a new one.
@Suite("Player presentation scan")
struct PresentationScanTests {
    /// `Tests/IronroadCoreTests/PresentationScanTests.swift` -> up three
    /// components (file, `IronroadCoreTests`, `Tests`) reaches the repo root.
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var allowlistURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("presentation-allowlist.txt")
    }

    /// Player code on the phone: the iOS app and the shared code compiled
    /// into it.
    private static let scannedDirectories = ["Apps/iOS", "Apps/Shared"]

    private static let callPattern = try! NSRegularExpression(pattern: #"\.(sheet|fullScreenCover)\s*\("#)

    /// One entry per call: `<repo-relative path>: <the call's line, trimmed>`.
    static func presentationCalls() throws -> [String] {
        var calls: [String] = []
        let root = repositoryRoot
        for directory in scannedDirectories {
            let base = root.appendingPathComponent(directory)
            guard let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else {
                Issue.record("Could not read \(directory)")
                continue
            }
            for case let file as URL in files where file.pathExtension == "swift" {
                let relative = String(file.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
                let source = try String(contentsOf: file, encoding: .utf8)
                for line in source.components(separatedBy: .newlines) {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    // Documentation may name the banned calls.
                    if trimmed.hasPrefix("//") { continue }
                    let range = NSRange(trimmed.startIndex..., in: trimmed)
                    if callPattern.firstMatch(in: trimmed, range: range) != nil {
                        calls.append("\(relative): \(trimmed)")
                    }
                }
            }
        }
        return calls.sorted()
    }

    static func allowlist() throws -> [String] {
        try String(contentsOf: allowlistURL, encoding: .utf8)
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .sorted()
    }

    private static func counts(_ entries: [String]) -> [String: Int] {
        entries.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    @Test("The scan finds the calls it is meant to find")
    func scanIsLive() throws {
        let calls = try Self.presentationCalls()
        // A broken root or pattern would find nothing and pass vacuously.
        #expect(!calls.isEmpty, "The scan found no .sheet( or .fullScreenCover( at all; check its root")
        #expect(calls.allSatisfy { $0.hasPrefix("Apps/") })
    }

    @Test("No new system sheet or full-screen cover in player iOS code")
    func noNewPresentations() throws {
        let allowed = Self.counts(try Self.allowlist())
        for (call, count) in Self.counts(try Self.presentationCalls()) where count > allowed[call, default: 0] {
            Issue.record("""
                New system presentation: \(call)
                Open details inside the panel with `.inFrameDetail(...)` instead \
                (Apps/iOS/WorldMap/PhoneShellNavigationDepth.swift).
                """)
        }
    }

    @Test("The allowlist only shrinks: every entry still names a real call")
    func allowlistHasNoStaleEntries() throws {
        let found = Self.counts(try Self.presentationCalls())
        for (entry, count) in Self.counts(try Self.allowlist()) where count > found[entry, default: 0] {
            Issue.record("Stale allowlist entry, remove it from presentation-allowlist.txt: \(entry)")
        }
    }
}
