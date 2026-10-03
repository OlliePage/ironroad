import Foundation
import Testing

/// Source scan over the apps: the level cap is never shown as a denominator.
/// "69 / 99" says nothing because every skill's cap is 99, and a total over
/// 15 x 99 is a sum, not a score out of a maximum (audit finding F20). The skill
/// page and grid show `StackedLevel` (current over base) instead.
///
/// Limits: it is a line scan. It catches `maximumLevel` inside a string literal
/// after "/" (with or without a space) or "of ", and a `Text(...maximumLevel...)` within three lines after a
/// `Text("/")` line. A denominator built through a helper function, or split
/// over three lines, is not seen.
@Suite("Maximum level denominator scan")
struct MaximumLevelDenominatorScanTests {
    /// File -> reason. May only shrink; every entry is a use that is not a
    /// rendered denominator. Currently empty: range checks, the grid's
    /// "maximum level" branch and the widget's accessibility value never put the
    /// cap after a "/" or "of".
    private static let allowlist: [String: String] = [:]

    private static var appsURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Apps")
    }

    private static let interpolatedDenominator = try! NSRegularExpression(
        pattern: #""[^"\n]*(/ ?|\bof )\\\([^\n]*maximumLevel"#)
    /// A literal cap in a string: "base level 61 of 99".
    private static let literalCap = try! NSRegularExpression(pattern: #""[^"\n]*\bof 99\b"#)
    private static let textUsingCap = try! NSRegularExpression(pattern: #"Text\([^\n]*maximumLevel"#)

    static func offendingLines(in lines: [String]) -> [Int] {
        var found: [Int] = []
        for (index, line) in lines.enumerated() {
            let range = NSRange(line.startIndex..., in: line)
            if literalCap.firstMatch(in: line, range: range) != nil { found.append(index + 1); continue }
            guard line.contains("maximumLevel") else { continue }
            if interpolatedDenominator.firstMatch(in: line, range: range) != nil {
                found.append(index + 1)
            } else if textUsingCap.firstMatch(in: line, range: range) != nil, index > 0,
                      lines[max(0, index - 3)..<index].contains(where: {
                          $0.trimmingCharacters(in: .whitespaces) == #"Text("/")"#
                      }) {
                found.append(index + 1)
            }
        }
        return found
    }

    @Test("no app file renders the level cap as a denominator")
    func capIsNeverADenominator() throws {
        let walker = FileManager.default.enumerator(at: Self.appsURL, includingPropertiesForKeys: nil)
        var offenders: [String] = []
        for file in (walker?.allObjects as? [URL] ?? []) where file.pathExtension == "swift" {
            guard Self.allowlist[file.lastPathComponent] == nil else { continue }
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for number in Self.offendingLines(in: lines) { offenders.append("\(file.lastPathComponent):\(number)") }
        }
        #expect(offenders.isEmpty, "show StackedLevel or the level alone, never a denominator of the cap: \(offenders)")
    }

    @Test("the matcher catches the shapes that shipped")
    func matcherFixtures() {
        let slashed = [
            #"Text("/")"#,
            "Text(LevelCurve.maximumLevel, format: .number)",
        ]
        #expect(Self.offendingLines(in: slashed) == [2])
        #expect(Self.offendingLines(in: [#"Text("/ \(Skill.allCases.count * LevelCurve.maximumLevel)")"#]) == [1])
        #expect(Self.offendingLines(in: [#""\(level)/\(LevelCurve.maximumLevel)""#]) == [1])
        #expect(Self.offendingLines(in: [#""Level \(level) of \(LevelCurve.maximumLevel)""#]) == [1])
        #expect(Self.offendingLines(in: [#".accessibilityLabel("base level \(level) of 99")"#]) == [1])
        #expect(Self.offendingLines(in: [#"Text("Top 99 of the best")"#]).isEmpty)
        #expect(Self.offendingLines(in: ["guard (1...LevelCurve.maximumLevel).contains(row.level)"]).isEmpty)
        #expect(Self.offendingLines(in: ["level >= LevelCurve.maximumLevel ? \"maximum level\""]).isEmpty)
    }
}
