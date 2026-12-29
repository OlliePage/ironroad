import Foundation
import Testing

@testable import IronroadCore

/// Source scan over the apps: no player-facing literal uses a developer word
/// ("ledger", "payload", "snapshot", "evidence"; `DeveloperWords.list`). "XP
/// LEDGER" shipped on the skill page and the Log tab (audit finding F22) because
/// the copy registry only walked content tables, never the literals in `app/sources/`.
///
/// What counts as player-facing: the first string literal argument of `Text(`,
/// `Label(`, `Button(`, `.navigationTitle(`, `.accessibilityLabel(`,
/// `.accessibilityValue(` and `.accessibilityHint(`, and any `title: "..."` or
/// `message: "..."` labelled argument. String interpolations are removed first, so a
/// variable called `snapshot` is not text. Identifiers, accessibilityIdentifier,
/// launch arguments, log and print strings are never matched.
///
/// Limits: a line scan. A literal that starts on a different line from its
/// opening call, or text built in a `let message = "..."` and shown later, is not
/// seen; those were checked by hand when this scan was added.
@Suite("Player copy developer words")
struct PlayerCopyDeveloperWordScanTests {
    /// File:line content -> reason. May only shrink. Currently empty: the debug
    /// proof screens' text was reworded rather than allowed.
    private static let allowlist: [String: String] = [:]

    private static var appsURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("app/sources")
    }

    private static let interpolation = try! NSRegularExpression(
        pattern: #"\\\((?:[^()\n]|\((?:[^()\n]|\([^()\n]*\))*\))*\)"#)
    private static let callers = try! NSRegularExpression(pattern:
        #"(?:\bText\(|\bLabel\(|\bButton\(|\.navigationTitle\(|\.accessibilityLabel\(|\.accessibilityValue\(|\.accessibilityHint\(|\btitle:\s*|\bmessage:\s*)"((?:[^"\\\n]|\\.)*)""#)

    /// The player-facing literals on one line, interpolations removed.
    static func playerLiterals(in line: String) -> [String] {
        let bare = interpolation.stringByReplacingMatches(
            in: line, range: NSRange(line.startIndex..., in: line), withTemplate: "")
        let range = NSRange(bare.startIndex..., in: bare)
        return callers.matches(in: bare, range: range).compactMap {
            Range($0.range(at: 1), in: bare).map { String(bare[$0]) }
        }
    }

    @Test("no player-facing literal in Apps uses a developer word")
    func noDeveloperWordsOnScreen() throws {
        let walker = FileManager.default.enumerator(at: Self.appsURL, includingPropertiesForKeys: nil)
        var offenders: [String] = []
        for file in (walker?.allObjects as? [URL] ?? []) where file.pathExtension == "swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() {
                let words = Self.playerLiterals(in: line).flatMap(DeveloperWords.found(in:))
                guard !words.isEmpty else { continue }
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard Self.allowlist[trimmed] == nil else { continue }
                offenders.append("\(file.lastPathComponent):\(index + 1) \(words)")
            }
        }
        #expect(offenders.isEmpty, "reword for the player (history, record, details): \(offenders)")
    }

    @Test("the matcher takes player text and leaves identifiers alone")
    func matcherFixtures() {
        #expect(Self.playerLiterals(in: #"Text("XP LEDGER")"#) == ["XP LEDGER"])
        #expect(Self.playerLiterals(in: #"Label("VERIFIED AGAINST LEDGER", systemImage: "x")"#) == ["VERIFIED AGAINST LEDGER"])
        #expect(Self.playerLiterals(in: #".accessibilityHint("Opens XP ledger")"#) == ["Opens XP ledger"])
        #expect(Self.playerLiterals(in: #"title: "SET LEDGER UNAVAILABLE","#) == ["SET LEDGER UNAVAILABLE"])
        #expect(Self.playerLiterals(in: #"Text("\(snapshot.level) up")"#) == [" up"])
        #expect(Self.playerLiterals(in: #".accessibilityIdentifier("phone.ledger")"#).isEmpty)
        #expect(Self.playerLiterals(in: #"print("snapshot saved")"#).isEmpty)
        #expect(Self.playerLiterals(in: #""--ironroad-demo-set-ledger""#).isEmpty)
        #expect(DeveloperWords.found(in: "Snapshot 3 Oct") == ["snapshot"])
    }
}
