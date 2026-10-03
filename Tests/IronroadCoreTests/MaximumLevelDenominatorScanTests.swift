import Foundation
import Testing

/// Audit F20: the Skills grid moved to `StackedLevel` (current over base)
/// because "/99" reads the same on every skill and says nothing, but the
/// skill page still drew `level / LevelCurve.maximumLevel`, and the Watch
/// drew "/ 99" and "/ 1485". No app surface may show or speak the cap as a
/// denominator; comparisons against `maximumLevel` stay fine.
@Suite("Maximum level denominator scan")
struct MaximumLevelDenominatorScanTests {
    /// Each pattern runs on one line of code with comments removed and
    /// string literals kept.
    static let patterns: [(rule: String, regex: NSRegularExpression)] = [
        // "\(level) / \(LevelCurve.maximumLevel)", "of \(Skill.allCases.count * LevelCurve.maximumLevel)"
        ("maximumLevel interpolated into text", #"\\\([^"]*maximumLevel"#),
        // Text(LevelCurve.maximumLevel, format: .number)
        ("maximumLevel rendered by Text", #"\bText\(\s*[^)]*maximumLevel"#),
        // Text("/ 99"), "\(level)/99"
        ("a literal / 99", #"/\s*99\s*""#),
        ("a literal / 99", #""\s*/\s*99\b"#),
        // "Level 69 of 99"
        ("a literal of 99", #""[^"]*\bof 99\b"#)
    ].map { ($0.0, try! NSRegularExpression(pattern: $0.1)) }

    static func violations(in source: String) -> [(line: Int, rule: String)] {
        var found: [(line: Int, rule: String)] = []
        for (index, line) in SwiftLiteralMask.maskedLines(source, keepingStrings: true).enumerated() {
            let range = NSRange(line.startIndex..., in: line)
            for pattern in patterns where pattern.regex.firstMatch(in: line, range: range) != nil {
                found.append((index + 1, pattern.rule))
                break
            }
        }
        return found
    }

    @Test("No app surface shows the level cap as a denominator")
    func noCapDenominatorInApps() throws {
        var offenders: [String] = []
        for file in try SwiftLiteralMask.swiftFiles(under: "Apps") {
            for violation in Self.violations(in: file.source) {
                offenders.append("\(file.path):\(violation.line) (\(violation.rule))")
            }
        }
        #expect(offenders.isEmpty, """
            Show StackedLevel (current over base) or the level alone, never over the cap: \
            \(offenders.joined(separator: ", "))
            """)
    }

    @Test("The scan catches each way the cap was drawn, and spares comparisons")
    func scanCatchesTheOldShapes() {
        let bad = [
            #"Text(LevelCurve.maximumLevel, format: .number.grouping(.never))"#,
            #".accessibilityLabel("Level \(snapshot.level) of \(LevelCurve.maximumLevel)")"#,
            #"Text("/ \(Skill.allCases.count * LevelCurve.maximumLevel)")"#,
            #"Text("/ 99").foregroundStyle(WatchMasterStyle.muted)"#,
            #"Text("\(level)/99")"#,
            #"Text("Level 69 of 99")"#
        ]
        for line in bad {
            #expect(Self.violations(in: line).count == 1, "missed: \(line)")
        }
        let fine = [
            #"var isAtMaximumLevel: Bool { level >= LevelCurve.maximumLevel }"#,
            #".accessibilityValue(row.level == LevelCurve.maximumLevel ? "Maximum level" : "\(x) per cent")"#,
            #"progress: Double(lead) / Double(LevelCurve.maximumLevel), updatedAt: date)"#,
            #"let progress = Double(fitness) / 99"#,
            #"// The old hero read "69 / 99" against LevelCurve.maximumLevel."#
        ]
        for line in fine {
            #expect(Self.violations(in: line).isEmpty, "false alarm: \(line)")
        }
    }
}
