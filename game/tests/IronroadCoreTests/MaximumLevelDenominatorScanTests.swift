import Foundation
import Testing

/// Source scan over the apps: the level cap is never shown as a denominator.
/// "69 / 99" says nothing because every skill's cap is 99, and a total over
/// 15 x 99 is a sum, not a score out of a maximum (audit finding F20). The skill
/// page and grid show `StackedLevel` (current over base) instead.
///
/// Limits: it is a line scan of the code with comments blanked and string
/// contents kept (`SwiftLiteralMask`), so a comment that mentions "69 / 99" is
/// not a finding. It catches `maximumLevel` inside a string literal
/// after "/" (with or without a space) or "of ", and a `Text(...maximumLevel...)` within three lines after a
/// `Text("/")` line. A denominator built through a helper function, or split
/// over three lines, is not seen.
@Suite("Maximum level denominator scan",
       .notBeforeARelease("how a level is written is a matter of looks"))
struct MaximumLevelDenominatorScanTests {
    /// File -> reason. May only shrink; every entry is a use that is not a
    /// rendered denominator. Currently empty: range checks, the grid's
    /// "maximum level" branch and the widget's accessibility value never put the
    /// cap after a "/" or "of".
    private static let allowlist: [String: String] = [:]

    private static var appsURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("app/sources")
    }

    private static let interpolatedDenominator = try! NSRegularExpression(
        pattern: #""[^"\n]*(/ ?|\bof )\\\([^\n]*maximumLevel"#)
    /// A literal cap in a string: "base level 61 of 99".
    private static let literalCap = try! NSRegularExpression(pattern: #""[^"\n]*\bof 99\b"#)
    /// A literal slash-99 at either end of a string: "\(level)/99", "/ 99".
    private static let literalSlashEnd = try! NSRegularExpression(pattern: #"/\s*99\s*""#)
    private static let literalSlashStart = try! NSRegularExpression(pattern: #""\s*/\s*99\b"#)
    private static let textUsingCap = try! NSRegularExpression(pattern: #"Text\([^\n]*maximumLevel"#)

    static func offendingLines(in lines: [String]) -> [Int] {
        var found: [Int] = []
        for (index, line) in lines.enumerated() {
            let range = NSRange(line.startIndex..., in: line)
            if [literalCap, literalSlashEnd, literalSlashStart].contains(where: { $0.firstMatch(in: line, range: range) != nil }) {
                found.append(index + 1); continue
            }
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

    static func offendingLines(inSource source: String) -> [Int] {
        offendingLines(in: SwiftLiteralMask.maskedLines(source, keepingStrings: true))
    }

    @Test("no app file renders the level cap as a denominator")
    func capIsNeverADenominator() throws {
        let walker = FileManager.default.enumerator(at: Self.appsURL, includingPropertiesForKeys: nil)
        var offenders: [String] = []
        for file in (walker?.allObjects as? [URL] ?? []) where file.pathExtension == "swift" {
            guard Self.allowlist[file.lastPathComponent] == nil else { continue }
            let source = try String(contentsOf: file, encoding: .utf8)
            for number in Self.offendingLines(inSource: source) { offenders.append("\(file.lastPathComponent):\(number)") }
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
        // Literal slash-99 at either end of a string (the Watch drew "/ 99").
        #expect(Self.offendingLines(in: [#"Text("/ 99").foregroundStyle(muted)"#]) == [1])
        #expect(Self.offendingLines(in: [#"Text("\(level)/99")"#]) == [1])
        #expect(Self.offendingLines(in: [#"Text("Top 99 of the best")"#]).isEmpty)
        #expect(Self.offendingLines(in: ["guard (1...LevelCurve.maximumLevel).contains(row.level)"]).isEmpty)
        #expect(Self.offendingLines(in: ["level >= LevelCurve.maximumLevel ? \"maximum level\""]).isEmpty)
    }

    @Test("a comment that mentions the old denominator is not a finding")
    func commentsAreMasked() {
        let source = """
            // The old hero read "69 / 99" against LevelCurve.maximumLevel.
            /* Text("/ 99") and "Level 5 of 99" were removed. */
            let level = 5
            """
        #expect(Self.offendingLines(inSource: source).isEmpty)
        #expect(Self.offendingLines(inSource: "// why\nText(\"/ 99\")") == [2])
    }
}
