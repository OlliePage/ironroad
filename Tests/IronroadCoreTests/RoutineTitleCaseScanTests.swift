import Foundation
import Testing

/// Source scan over the apps: a routine title is the player's own words and is
/// shown in its own case, and any title set in the game font carries a line
/// limit so it cannot run to three lines (audit finding F41).
@Suite("Routine title case scan")
struct RoutineTitleCaseScanTests {
    /// File -> allowed count of uppercased routine titles. May only shrink.
    private static let allowedUppercasedRoutineTitles: [String: Int] = [:]

    /// File -> allowed count of uppercased, game-font `Text` with no `lineLimit`
    /// in the next lines. May only shrink; every entry needs a reason.
    private static let allowedUnlimitedUppercased: [String: (count: Int, reason: String)] = [:]

    static var appsURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Apps")
    }

    private static func swiftFiles() -> [URL] {
        let walker = FileManager.default.enumerator(at: appsURL, includingPropertiesForKeys: nil)
        return (walker?.allObjects as? [URL] ?? []).filter {
            $0.pathExtension == "swift" && ($0.path.contains("/Apps/iOS/") || $0.path.contains("/Apps/watchOS/"))
        }
    }

    /// Lines of a `Text(` modifier chain: from the opening line until the first
    /// blank line or a line that is not a `.modifier` continuation (max 12).
    static func chain(startingAt index: Int, in lines: [String]) -> [String] {
        var out = [lines[index]]
        var next = index + 1
        while next < lines.count, out.count < 12 {
            let trimmed = lines[next].trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix(".") else { break }
            out.append(lines[next])
            next += 1
        }
        return out
    }

    @Test("routine titles are not uppercased")
    func routineTitlesKeepTheirCase() throws {
        let pattern = try NSRegularExpression(pattern: #"\b(workout\.title|workoutTitle)\.uppercased\(\)"#)
        var offenders: [String] = []
        for file in Self.swiftFiles() {
            let text = try String(contentsOf: file, encoding: .utf8)
            let found = pattern.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
            if found > (Self.allowedUppercasedRoutineTitles[file.lastPathComponent] ?? 0) {
                offenders.append("\(file.lastPathComponent) x\(found)")
            }
        }
        #expect(offenders.isEmpty, "show routine titles in their own case: \(offenders)")
    }

    @Test("an uppercased game-font Text has a line limit in its modifier chain")
    func uppercasedGameFontHasLineLimit() throws {
        var offenders: [String] = []
        for file in Self.swiftFiles() {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            var found = 0
            var where_: [Int] = []
            for (index, line) in lines.enumerated() where line.contains("Text(") && line.contains(".uppercased()") {
                let chain = Self.chain(startingAt: index, in: lines).joined(separator: "\n")
                if chain.contains("gameFont") && !chain.contains("lineLimit") { found += 1; where_.append(index + 1) }
            }
            if found > (Self.allowedUnlimitedUppercased[file.lastPathComponent]?.count ?? 0) {
                offenders.append("\(file.lastPathComponent) x\(found) at \(where_)")
            }
        }
        #expect(offenders.isEmpty, "add .lineLimit(1...2) to the title: \(offenders)")
    }

    @Test("the chain scan stops at the end of the modifiers")
    func chainScanFixture() {
        let lines = ["Text(a)", "    .font(x)", "    .lineLimit(1)", "", "Text(b)", "    .font(x)"]
        #expect(Self.chain(startingAt: 0, in: lines).joined().contains("lineLimit"))
        #expect(!Self.chain(startingAt: 4, in: lines).joined().contains("lineLimit"))
    }
}
