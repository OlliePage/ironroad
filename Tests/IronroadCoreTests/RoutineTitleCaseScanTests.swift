import Foundation
import Testing

/// Source scan over the apps: a routine title is the player's own words and is
/// shown in its own case, and any title set in the game font carries a line
/// limit so it cannot run to three lines (audit finding F41).
@Suite("Routine title case scan")
struct RoutineTitleCaseScanTests {
    /// File -> (allowed count of `.title.uppercased()`, why). May only shrink.
    /// Anything that can carry the player's routine title is not allowed here.
    private static let allowedUppercasedTitles: [String: (count: Int, reason: String)] = [
        "PhoneActivityReceiptView.swift": (1, "receipt.title is a fixed activity name (ActivityDisplayCopy.title), never a routine title"),
        "WatchActivityReceiptView.swift": (1, "receipt.title is a fixed activity name (ActivityDisplayCopy.title), never a routine title"),
        "PhoneAdventureLogScreen.swift": (1, "exercise.title is an exercise name from the Hevy template, not a routine"),
        "PhoneSkillDetailScreen.swift": (2, "effect.title is fixed effect copy; exercise.title is an exercise name, not a routine"),
        "WatchSkillGridScreen.swift": (1, "exercise.title is an exercise name, not a routine"),
        "PhoneRootScreen.swift": (1, "destination.title is a fixed screen name"),
        "PhoneShellOverlay.swift": (1, "world destination title is fixed copy"),
    ]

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

    @Test("no title is uppercased unless allowlisted with a reason")
    func routineTitlesKeepTheirCase() throws {
        let pattern = try NSRegularExpression(pattern: #"\.title\??\.uppercased\(\)|\b(workoutTitle|routineTitle)\.uppercased\(\)"#)
        var offenders: [String] = []
        for file in Self.swiftFiles() {
            let text = try String(contentsOf: file, encoding: .utf8)
            let found = pattern.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
            if found > (Self.allowedUppercasedTitles[file.lastPathComponent]?.count ?? 0) {
                offenders.append("\(file.lastPathComponent) x\(found)")
            }
        }
        #expect(offenders.isEmpty, "show routine titles in their own case, or allowlist with a reason: \(offenders)")
    }

    /// A `Text` whose argument names a routine title, set in the game font, must
    /// carry `lineLimit` whether or not it is uppercased. Limits: it reads the
    /// modifier chain (consecutive `.modifier` lines, max 12), so a limit applied
    /// further out on a container is not seen and needs a line on the Text itself.
    @Test("a game-font routine title Text has a line limit")
    func routineTitleTextsHaveLineLimit() throws {
        let argument = try NSRegularExpression(pattern: #"Text\([^\n]*\b(workout\.title|workoutTitle|routine\.title)\b"#)
        var offenders: [String] = []
        var seen = 0
        for file in Self.swiftFiles() {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (index, line) in lines.enumerated()
            where argument.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                let chain = Self.chain(startingAt: index, in: lines).joined(separator: "\n")
                guard chain.contains("gameFont") else { continue }
                seen += 1
                if !chain.contains("lineLimit") { offenders.append("\(file.lastPathComponent):\(index + 1)") }
            }
        }
        #expect(seen >= 3, "scan found too few routine title Texts; did they move?")
        #expect(offenders.isEmpty, "add .lineLimit(2) to the routine title: \(offenders)")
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
