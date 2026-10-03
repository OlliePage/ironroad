import Foundation
import Testing

/// App audit PC2 (findings F17, F23, F40): the iPhone once had four XP
/// formatters and the Watch three more, two of them showing XP to two decimal
/// places. Every XP figure now goes through the one shared `XPFormat`
/// (`Apps/Shared/Orchestration/SkillLiftsPresentation.swift`, pinned by
/// `IronroadAppOrchestrationTests.XPFormatTests`). This scan reads the app
/// sources straight off disk, as `ReleaseLogFileTests` reads `releases.json`,
/// and fails when a second XP formatter appears anywhere in `Apps/`:
///
/// - a type named `…XPFormat` other than `XPFormat` itself;
/// - a function `xp(_:)` or `xpText(_:)` that turns a number into a string;
/// - a `fractionLength(…)` precision whose statement, or the one-line
///   declaration that opens it, mentions XP (`totalXP.formatted(…)`,
///   `static func xp(…) { value.formatted(…fractionLength(0...2)) }`).
///
/// It is a source heuristic, not a parser: `heuristicCatchesTheOldFormatters`
/// pins it against the formatters it replaced so it cannot quietly go blind.
@Suite("One XP formatter in the apps")
struct XPFormatScanTests {
    @Test("No second XP formatter anywhere under Apps/")
    func appsHaveOneXPFormatter() throws {
        let root = Self.repositoryRoot
        let files = Self.swiftFiles(under: root.appendingPathComponent("Apps"))
        #expect(!files.isEmpty, "found no Swift files under Apps/")
        var findings: [String] = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let relative = String(file.path.dropFirst(root.path.count + 1))
            findings += Self.violations(in: source).map { "\(relative):\($0.line): \($0.text)" }
        }
        #expect(
            findings.isEmpty,
            """
            XP is formatted only by the shared `XPFormat` (whole XP, grouped, half to even). \
            Use `XPFormat.text(_:)` (or the iPhone's `XPAmount` view) instead of:
            \(findings.joined(separator: "\n"))
            """
        )
    }

    @Test("The heuristic flags each formatter the audit removed, and leaves a weight alone")
    func heuristicCatchesTheOldFormatters() {
        let removed = [
            // PhoneSkillDetailScreen's, one and two decimal places (F23).
            """
            private enum PhoneSkillXPFormat {
                static func text(_ value: Double) -> String { "" }
            }
            """,
            // PhoneLogFormat's, two decimal places on every receipt tile (F40).
            """
            enum PhoneLogFormat {
                static func xp(_ value: Double) -> String {
                    value.formatted(
                        .number
                            .grouping(.automatic)
                            .precision(.fractionLength(0...2))
                    )
                }
            }
            """,
            // Inline, in a view.
            """
            Text("\\(workout.totalXP.formatted(.number.precision(.fractionLength(0...1)))) workout XP")
            """,
            // A NumberFormatter behind a private helper.
            """
            private static func xp(_ value: Double) -> String {
                let formatter = NumberFormatter()
                return formatter.string(from: NSNumber(value: value)) ?? ""
            }
            """,
            "struct WatchXPFormat {}",
        ]
        for source in removed {
            #expect(!Self.violations(in: source).isEmpty, "not flagged:\n\(source)")
        }

        let allowed = [
            // A set's weight is not XP.
            """
            static func number(_ value: Double) -> String {
                value.formatted(
                    .number
                        .grouping(.automatic)
                        .precision(.fractionLength(0...2))
                )
            }
            """,
            "Text(\"+\\(XPFormat.text(entry.xp)) XP\")",
            "public enum XPFormat {",
            "// enum OldXPFormat { } is only a comment",
        ]
        for source in allowed {
            #expect(Self.violations(in: source).isEmpty, "wrongly flagged:\n\(source)")
        }
    }

    // MARK: - The scan

    private struct Violation {
        let line: Int
        let text: String
    }

    private static let typePattern = try! NSRegularExpression(
        pattern: #"\b(?:enum|struct|class|actor|typealias|extension)\s+(\w*XPFormat)\b"#
    )
    private static let helperPattern = try! NSRegularExpression(
        pattern: #"\bfunc\s+(?:xp|xpText)\s*\(\s*_\s+\w+\s*:\s*(?:Double|Int|Int64|Float|CGFloat)\s*\)\s*->\s*String"#
    )
    private static let xpPattern = try! NSRegularExpression(pattern: "xp", options: [.caseInsensitive])
    private static let openingDeclaration = try! NSRegularExpression(
        pattern: #"\b(?:func|var)\b.*\{\s*$"#
    )

    private static func violations(in source: String) -> [Violation] {
        let lines = source.components(separatedBy: "\n")
        var found: [Violation] = []
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") { continue }
            if let name = firstCapture(typePattern, in: line), name != "XPFormat" {
                found.append(Violation(line: index + 1, text: trimmed))
                continue
            }
            if matches(helperPattern, line) {
                found.append(Violation(line: index + 1, text: trimmed))
                continue
            }
            if line.contains("fractionLength(") {
                let context = statement(endingAt: index, in: lines).joined(separator: "\n")
                if matches(xpPattern, context) {
                    found.append(Violation(line: index + 1, text: trimmed))
                }
            }
        }
        return found
    }

    /// The lines of the statement that `index` ends: walks back over modifier
    /// chains (`.precision(…)`) and open argument lists, then adds the
    /// declaration line that opens the statement's body, if there is one.
    private static func statement(endingAt index: Int, in lines: [String]) -> [String] {
        var start = index
        while start > 0 {
            let current = lines[start].trimmingCharacters(in: .whitespaces)
            let previous = lines[start - 1].trimmingCharacters(in: .whitespaces)
            let continues = current.hasPrefix(".") || current.hasPrefix(")")
                || previous.hasSuffix("(") || previous.hasSuffix(",")
            guard continues else { break }
            start -= 1
        }
        var window = Array(lines[start...index])
        if start > 0, matches(openingDeclaration, lines[start - 1]) {
            window.insert(lines[start - 1], at: 0)
        }
        return window
    }

    private static func matches(_ pattern: NSRegularExpression, _ text: String) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func firstCapture(_ pattern: NSRegularExpression, in text: String) -> String? {
        guard let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[range])
    }

    // MARK: - Files

    /// `Tests/IronroadCoreTests/XPFormatScanTests.swift` -> up three
    /// components (file, `IronroadCoreTests`, `Tests`) reaches the repo root.
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .standardizedFileURL
    }

    private static func swiftFiles(under directory: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: nil
        ) else { return [] }
        return enumerator
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
            .map(\.standardizedFileURL)
            .sorted { $0.path < $1.path }
    }
}
