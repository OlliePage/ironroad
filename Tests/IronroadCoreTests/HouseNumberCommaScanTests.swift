import Foundation
import Testing

/// The house face's own thousands comma is a 2 by 4 pixel block that reads as
/// a full stop, so "16,435" looked like "16.435" (owner review of release 1,
/// 4 Oct 2026). Every grouped figure in the house face goes through
/// `IronroadStyle.numberText`, which draws the comma with a tail
/// (`HouseComma`). This scan fails when a plain `Text(` set in the house face
/// shows a value formatted by `XPFormat`, `CountFormat`, `.formatted(` or a
/// `format:` style that groups.
///
/// It reads every Swift file under `Apps/iOS`, `Apps/watchOS` and
/// `Apps/Shared` through `SwiftLiteralMask` (comments and string literals
/// blanked, code inside interpolations kept), takes each `Text(`'s balanced
/// argument and the chain of modifiers after it, and flags it when the
/// argument formats a number and the chain sets the house face
/// (`gameFont(`, `houseFont(`, `IronroadStyle.font(`, `.ironroadText(`).
/// Limits: a font set on a parent container, or a figure formatted into a
/// variable before it reaches `Text`, is out of its sight.
///
/// Sites that stay are listed in `house-number-allowlist.txt` as
/// `<path>: <first line of the Text>  # <reason>`, once per occurrence. The
/// list may only shrink: a new site fails, and so does a stale entry.
@Suite("House-face numbers draw the pixel comma")
struct HouseNumberCommaScanTests {
    static let scannedDirectories = ["Apps/iOS", "Apps/watchOS", "Apps/Shared"]

    private static let formatsANumber = try! NSRegularExpression(
        pattern: #"\bXPFormat\.|\bCountFormat\.|\.formatted\((?!\s*(?:date:|\.dateTime|\.relative))|\bformat:\s*\.(?!.*grouping\(\.never\))"#)
    private static let houseFace = try! NSRegularExpression(
        pattern: #"\bgameFont\(|\bhouseFont\(|IronroadStyle\.font\(|\.ironroadText\("#)
    private static let textCall = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_])Text\("#)

    /// The trimmed original first line of each offending `Text`.
    static func sites(in source: String) -> [String] {
        let original = source.components(separatedBy: "\n")
        let code = SwiftLiteralMask.maskedLines(source)
        var found: [String] = []
        for (index, line) in code.enumerated() {
            for match in textCall.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                guard let open = Range(match.range, in: line)?.upperBound else { continue }
                let (argument, chain) = expression(from: open, line: index, in: code)
                if matches(formatsANumber, argument), matches(houseFace, argument + " " + chain) {
                    found.append(original[index].trimmingCharacters(in: .whitespaces))
                }
            }
        }
        return found
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// The balanced argument after `open`, and the modifier chain that
    /// follows it: the rest of its closing line, then every following line
    /// that starts with `.` or sits inside a modifier's open parentheses.
    private static func expression(from open: String.Index, line index: Int, in lines: [String]) -> (String, String) {
        var depth = 1
        var argument = ""
        var current = index
        var position = open
        var rest = ""
        scan: while current < lines.count {
            let line = lines[current]
            while position < line.endIndex {
                let character = line[position]
                if character == "(" { depth += 1 }
                if character == ")" {
                    depth -= 1
                    if depth == 0 {
                        rest = String(line[line.index(after: position)...])
                        break scan
                    }
                }
                argument.append(character)
                position = line.index(after: position)
            }
            argument.append(" ")
            current += 1
            guard current < lines.count else { break }
            position = lines[current].startIndex
        }
        var chain = [rest]
        var balance = parenthesisBalance(rest)
        var next = current + 1
        while next < lines.count {
            let trimmed = lines[next].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty, balance == 0 { next += 1; continue }
            guard balance > 0 || trimmed.hasPrefix(".") else { break }
            chain.append(trimmed)
            balance += parenthesisBalance(trimmed)
            next += 1
        }
        return (argument, chain.joined(separator: " "))
    }

    private static func parenthesisBalance(_ text: String) -> Int {
        text.reduce(0) { $0 + ($1 == "(" ? 1 : $1 == ")" ? -1 : 0) }
    }

    struct Key: Hashable, Comparable {
        let path: String
        let line: String
        static func < (a: Key, b: Key) -> Bool { (a.path, a.line) < (b.path, b.line) }
    }

    static func found() throws -> [Key: Int] {
        var result: [Key: Int] = [:]
        for directory in scannedDirectories {
            for file in try SwiftLiteralMask.swiftFiles(under: directory) {
                for line in sites(in: file.source) {
                    result[Key(path: file.path, line: line), default: 0] += 1
                }
            }
        }
        return result
    }

    /// `<path>: <line> # <reason>`; blank lines and `#` lines are comments.
    /// Every entry needs its own reason.
    static func parse(_ text: String) -> [(key: Key, reason: String?)] {
        text.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { line in
                var body = line
                var reason: String?
                if let marker = line.range(of: " # ", options: .backwards) {
                    body = String(line[..<marker.lowerBound])
                    let text = line[marker.upperBound...].trimmingCharacters(in: .whitespaces)
                    reason = text.isEmpty ? nil : text
                }
                let parts = body.components(separatedBy: ": ")
                let path = parts.first ?? ""
                let code = parts.dropFirst().joined(separator: ": ").trimmingCharacters(in: .whitespaces)
                return (Key(path: path, line: code), reason)
            }
    }

    static func allowlist() throws -> [(key: Key, reason: String?)] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("house-number-allowlist.txt")
        return parse(try String(contentsOf: url, encoding: .utf8))
    }

    // MARK: - Tests

    @Test("The scan finds grouped figures in the house face, and nothing else")
    func scanShape() {
        let banned = #"""
            Text("+\(XPFormat.whole(xp)) XP").font(IronroadStyle.gameFont(size: 14))
            Text("\(wallet.balance.formatted()) Kinetics")
                .font(IronroadStyle.gameFont(size: 21)).foregroundStyle(.yellow)
            Text(CountFormat.whole(value))
                .foregroundStyle(.yellow)
                .ironroadText(.number)
            Text(
                XPFormat.whole(total)
            )
            .font(IronroadStyle.houseFont(size: 18))
            Text(count, format: .number).font(IronroadStyle.font(.number))
            """#
        #expect(Self.sites(in: banned) == [
            #"Text("+\(XPFormat.whole(xp)) XP").font(IronroadStyle.gameFont(size: 14))"#,
            #"Text("\(wallet.balance.formatted()) Kinetics")"#,
            "Text(CountFormat.whole(value))",
            "Text(",
            "Text(count, format: .number).font(IronroadStyle.font(.number))",
        ])

        let allowed = #"""
            IronroadStyle.numberText("+\(XPFormat.whole(xp)) XP", size: 14)
            Text("+\(XPFormat.whole(xp)) XP").font(.system(size: 11))
            Text(store.balance, format: .number.grouping(.never)).font(IronroadStyle.gameFont(size: 31))
            Text("Level \(level)").font(IronroadStyle.gameFont(size: 14))
            // Text("\(XPFormat.whole(xp))").font(IronroadStyle.gameFont(size: 14))
            Text("XPFormat.whole(xp)").font(IronroadStyle.gameFont(size: 14))
            Text(day.formatted(.dateTime.weekday(.wide))).font(IronroadStyle.gameFont(size: 14))
            Text(name)
                .font(IronroadStyle.gameFont(size: 14))
            Text(XPFormat.whole(xp))
            """#
        #expect(Self.sites(in: allowed).isEmpty)
    }

    @Test("The scan reads the app's sources")
    func scanIsLive() throws {
        let files = try Self.scannedDirectories.flatMap { try SwiftLiteralMask.swiftFiles(under: $0) }
        #expect(files.count > 80, "found only \(files.count) Swift files")
        // The pill's figure must be reached through numberText; if the scan
        // could not see the app it would pass vacuously.
        let pill = try SwiftLiteralMask.source("Apps/iOS/PhoneRootScreen.swift")
        #expect(pill.contains("IronroadStyle.numberText(value, size: 18)"))
    }

    @Test("Every grouped house-face figure draws the pixel comma, and the allowlist only shrinks")
    func noPlainGroupedFigures() throws {
        let entries = try Self.allowlist()
        var allowed: [Key: Int] = [:]
        for entry in entries {
            #expect(entry.key.path.hasPrefix("Apps/") && !entry.key.line.isEmpty && entry.reason != nil,
                    "house-number-allowlist.txt entry needs a path, a line and a reason: \(entry.key.path): \(entry.key.line)")
            allowed[entry.key, default: 0] += 1
        }
        let found = try Self.found()
        var unlisted: [String] = [], stale: [String] = []
        for key in Set(found.keys).union(allowed.keys).sorted() {
            let sites = found[key] ?? 0, permitted = allowed[key] ?? 0
            if sites > permitted { unlisted.append("\(key.path): \(key.line) (x\(sites - permitted))") }
            if permitted > sites { stale.append("\(key.path): \(key.line) (x\(permitted - sites))") }
        }
        #expect(unlisted.isEmpty, """
            A grouped figure is set in the house face without the pixel comma. Use \
            IronroadStyle.numberText(text, size:) so "2,547" never reads as "2.547":
            \(unlisted.joined(separator: "\n"))
            """)
        #expect(stale.isEmpty, """
            These house-number-allowlist.txt entries no longer match a site; strike them off:
            \(stale.joined(separator: "\n"))
            """)
    }
}
