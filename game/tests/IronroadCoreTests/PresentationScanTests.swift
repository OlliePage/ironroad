import Foundation
import Testing

/// Casket openings and the item and pet details used to be stock system
/// sheets, which dropped the player out of the stone panel (app audit,
/// 3 October 2026: F30, F33, F45). They now open inside it, through
/// `inFrameDetail` in `app/sources/iOS/WorldMap/PhoneShellNavigationDepth.swift`.
///
/// This reads every Swift file under `app/sources/iOS` and `app/sources/Shared` through
/// `SwiftLiteralMask` (comments and strings do not count, debug-only screens
/// do) and finds each `.sheet(` and `.fullScreenCover(` call. The ones that
/// stay are listed in `presentation-allowlist.txt`, in the same format as
/// `typography-allowlist.txt` and read by the same code. The list may only
/// shrink: a new call fails, and so does an entry whose call has gone.
@Suite("Player presentation scan",
       .notBeforeARelease("which panel a page opens in is a matter of looks"))
struct PresentationScanTests {
    typealias Key = PlayerTypographyScanTests.Key

    static let scannedDirectories = ["app/sources/iOS", "app/sources/Shared"]
    private static let call = try! NSRegularExpression(pattern: #"\.(?:sheet|fullScreenCover)\s*\("#)

    /// The trimmed original line of each presenting call, once per call.
    static func calls(in source: String) -> [String] {
        let original = source.components(separatedBy: "\n")
        return zip(original, SwiftLiteralMask.maskedLines(source)).flatMap { line, code -> [String] in
            let count = call.numberOfMatches(in: code, range: NSRange(code.startIndex..., in: code))
            return Array(repeating: line.trimmingCharacters(in: .whitespaces), count: count)
        }
    }

    static func found() throws -> [Key: Int] {
        var result: [Key: Int] = [:]
        for directory in scannedDirectories {
            for file in try SwiftLiteralMask.swiftFiles(under: directory) {
                for line in calls(in: file.source) { result[Key(path: file.path, line: line), default: 0] += 1 }
            }
        }
        return result
    }

    static func allowlist() throws -> [PlayerTypographyScanTests.Entry] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("presentation-allowlist.txt")
        return PlayerTypographyScanTests.parse(try String(contentsOf: url, encoding: .utf8))
    }

    private static func counts(_ entries: [PlayerTypographyScanTests.Entry]) -> [Key: Int] {
        entries.reduce(into: [:]) { $0[Key(path: $1.path, line: $1.line), default: 0] += 1 }
    }

    // MARK: - Tests

    @Test("The scan finds presenting calls, and nothing else")
    func scanShape() {
        let source = #"""
            Panel().sheet(item: $pet) { pet in Text(pet.name) }
                .fullScreenCover(isPresented: Binding(
                    get: { shows }, set: { shows = $0 })) { Text("cover") }
            // .sheet(item: $old) in a comment
            Text("Call .sheet(item:) here")
            let sheet = sheet(for: pet)
            Panel().inFrameDetail(item: $pet) { pet in Text(pet.name) }
            """#
        #expect(Self.calls(in: source) == [
            "Panel().sheet(item: $pet) { pet in Text(pet.name) }",
            ".fullScreenCover(isPresented: Binding(",
        ])
    }

    @Test("The scan reads the app's sources")
    func scanIsLive() throws {
        // A wrong root would find nothing and pass vacuously.
        #expect(try !Self.found().isEmpty, "The scan found no presenting call at all; is it reading the files?")
    }

    @Test("No screen gains a system sheet or cover, and the list only shrinks")
    func allowlistIsExact() throws {
        let result = PlayerTypographyScanTests.compare(found: try Self.found(), allowed: Self.counts(try Self.allowlist()))
        #expect(result.unlisted.isEmpty, """
            New system sheets or covers. Open the detail inside the panel with .inFrameDetail(...) \
            (app/sources/iOS/WorldMap/PhoneShellNavigationDepth.swift) instead:
            \(result.unlisted.joined(separator: "\n"))
            """)
        #expect(result.stale.isEmpty, """
            These presentation-allowlist.txt entries no longer match a call; strike them off:
            \(result.stale.joined(separator: "\n"))
            """)
    }

    @Test("Every entry is well formed and says why it stays")
    func entriesHaveReasons() throws {
        let entries = try Self.allowlist()
        #expect(!entries.isEmpty)
        for entry in entries {
            #expect(entry.path.hasPrefix("app/sources/") && entry.path.hasSuffix(".swift") && !entry.line.isEmpty,
                    "Malformed presentation-allowlist.txt entry: \(entry.path): \(entry.line)")
            #expect(entry.reason != nil, "\(entry.path): \(entry.line) has no reason")
        }
    }

    /// The strength standards are ordinary achievements now (F47 of the same
    /// audit), so nothing a player reads may send them to a page of that name.
    @Test("No screen names the strength standards page that has gone")
    func noScreenNamesTheStandardsPage() throws {
        var files = 0
        for directory in ["app/sources/iOS", "app/sources/watchOS", "app/sources/Shared", "game/sources/IronroadCore"] {
            for file in try SwiftLiteralMask.swiftFiles(under: directory) {
                files += 1
                let withoutComments = String(decoding: SwiftLiteralMask.mask(file.source, keepingStrings: true), as: UTF8.self)
                #expect(withoutComments.range(of: "strength standards", options: .caseInsensitive) == nil, "\(file.path)")
            }
        }
        #expect(files > 100, "The scan read \(files) files; is it looking in the right place?")
    }

    @Test("A new call fails, a second copy of an allowed one fails, and so does an entry whose call has gone")
    func aNewCallOrAStaleEntryFails() {
        let allowed = Self.counts(PlayerTypographyScanTests.parse("""
            ## kept
            app/sources/iOS/A.swift: .sheet(item: $kept) { kept in
            app/sources/iOS/A.swift: .fullScreenCover(item: $gone) { gone in
            """))
        let kept = ".sheet(item: $kept) { kept in"
        let source = [kept, "Text(kept.name) }", kept, ".sheet(item: $new) { new in"].joined(separator: "\n")
        let found = Self.calls(in: source).reduce(into: [Key: Int]()) {
            $0[Key(path: "app/sources/iOS/A.swift", line: $1), default: 0] += 1
        }
        let result = PlayerTypographyScanTests.compare(found: found, allowed: allowed)
        #expect(result.unlisted == [
            "app/sources/iOS/A.swift: .sheet(item: $kept) { kept in (x1)",
            "app/sources/iOS/A.swift: .sheet(item: $new) { new in (x1)",
        ])
        #expect(result.stale == ["app/sources/iOS/A.swift: .fullScreenCover(item: $gone) { gone in (x1)"])
    }
}
