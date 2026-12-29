import Foundation
import Testing

/// App audit PC2 (findings F17, F23, F40): the iPhone once had four XP
/// formatters and the Watch three more, two of them showing XP to two decimal
/// places. Every XP figure now goes through the one shared `XPFormat.whole`
/// (`game/sources/IronroadCore/XPFormat.swift`, pinned by `XPFormatTests`). This
/// scan reads the app sources straight off disk, as `ReleaseLogFileTests`
/// reads `releases.json`, and fails when a second XP formatter appears
/// anywhere in `app/sources/`:
///
/// - a type named `…XPFormat` (the shared one lives in Core, not `app/sources/`);
/// - a function `xp(_:)` or `xpText(_:)` that turns a number into a string;
/// - a `fractionLength(…)` precision or a `%.Nf` format whose statement, or
///   the one-line declaration that opens it, mentions XP
///   (`totalXP.formatted(…)`, `String(format: "%.1f", xp)`).
///
/// It is a source heuristic, not a parser: `heuristicCatchesTheOldFormatters`
/// pins it against the formatters it replaced so it cannot quietly go blind.
/// A deliberate exception goes in `allowedLines`, keyed by the line's own
/// text with a reason, never by a per-file count.
@Suite("One XP formatter in the apps")
struct XPFormatScanTests {
    @Test("No second XP formatter anywhere under app/sources/")
    func appsHaveOneXPFormatter() throws {
        let root = Self.repositoryRoot
        let files = Self.swiftFiles(under: root.appendingPathComponent("app/sources"))
        #expect(!files.isEmpty, "found no Swift files under app/sources/")
        var findings: [String] = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let relative = String(file.path.dropFirst(root.path.count + 1))
            findings += Self.violations(in: source, allowing: Self.allowedLines).map { "\(relative):\($0.line): \($0.text)" }
        }
        #expect(
            findings.isEmpty,
            """
            XP is formatted only by the shared `XPFormat` (whole XP, grouped, half to even). \
            Use `XPFormat.whole(_:)` (or the `XPAmount` view) instead of:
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
            // The shared formatter is declared in Core; a copy under Apps is a second one.
            "public enum XPFormat {",
            "extension XPFormat {",
            // A printf-style format in an XP statement.
            """
            static func energyText(_ xp: Double) -> String {
                String(format: "%.1f", xp)
            }
            """,
            """
            Text(String(
                format: "%.2f XP",
                workout.totalXP
            ))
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
            #expect(!Self.violations(in: source, allowing: []).isEmpty, "not flagged:\n\(source)")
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
            "Text(\"+\\(XPFormat.whole(entry.xp)) XP\")",
            "// enum OldXPFormat { } is only a comment",
            // "xp" inside another word is not XP.
            "Text(String(format: \"%.1f\", experienceYears))",
            "let spread = value.formatted(.number.precision(.fractionLength(0...2)))",
        ]
        for source in allowed {
            #expect(Self.violations(in: source, allowing: []).isEmpty, "wrongly flagged:\n\(source)")
        }
    }

    @Test("An allowlist entry exempts its own line and nothing else")
    func allowlistIsByLineContent() {
        let line = #"Text(String(format: "%.1f", xp)) // seconds remainder"#
        let allowing = [AllowedLine(text: line, reason: "fixture")]
        #expect(Self.violations(in: line, allowing: []).count == 1)
        #expect(Self.violations(in: line, allowing: allowing).isEmpty)
        // The same exemption does not cover a second, different XP format in the file.
        let other = #"Text(String(format: "%.2f", xp))"#
        #expect(Self.violations(in: line + "\n" + other, allowing: allowing).count == 1)
    }

    @Test("Every allowlist entry still matches a line under app/sources/, and has a reason")
    func allowlistHasNoStaleEntries() throws {
        let root = Self.repositoryRoot
        var sources = ""
        for file in Self.swiftFiles(under: root.appendingPathComponent("app/sources")) {
            sources += try String(contentsOf: file, encoding: .utf8) + "\n"
        }
        for entry in Self.allowedLines {
            #expect(!entry.reason.trimmingCharacters(in: .whitespaces).isEmpty, "no reason: \(entry.text)")
            #expect(sources.contains(entry.text), "stale allowlist entry: \(entry.text)")
        }
    }

    // MARK: - The scan

    private struct Violation {
        let line: Int
        let text: String
    }

    struct AllowedLine {
        /// The trimmed text of the line, not the file it is in or how many times it occurs.
        let text: String
        let reason: String
    }

    /// Lines that mention XP and a decimal format but are not an XP figure.
    private static let allowedLines: [AllowedLine] = []

    private static let typePattern = try! NSRegularExpression(
        pattern: #"\b(?:enum|struct|class|actor|typealias|extension)\s+(\w*XPFormat)\b"#
    )
    private static let helperPattern = try! NSRegularExpression(
        pattern: #"\bfunc\s+(?:xp|xpText)\s*\(\s*_\s+\w+\s*:\s*(?:Double|Int|Int64|Float|CGFloat)\s*\)\s*->\s*String"#
    )
    // `XP`, `totalXP`, `xp`, `xpText`; not the "xp" inside "experience" or "expand".
    private static let xpPattern = try! NSRegularExpression(pattern: #"XP|\bxp(?![a-z])|[a-z]Xp(?![a-z])"#)
    private static let printfDecimalPattern = try! NSRegularExpression(pattern: #"%\.\d+f"#)
    private static let openingDeclaration = try! NSRegularExpression(
        pattern: #"\b(?:func|var)\b.*\{\s*$"#
    )

    private static func violations(in source: String, allowing: [AllowedLine]) -> [Violation] {
        let lines = source.components(separatedBy: "\n")
        var found: [Violation] = []
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") { continue }
            if allowing.contains(where: { $0.text == trimmed }) { continue }
            if firstCapture(typePattern, in: line) != nil {
                found.append(Violation(line: index + 1, text: trimmed))
                continue
            }
            if matches(helperPattern, line) {
                found.append(Violation(line: index + 1, text: trimmed))
                continue
            }
            if line.contains("fractionLength(") || matches(printfDecimalPattern, line) {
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

    /// `game/tests/IronroadCoreTests/XPFormatScanTests.swift` -> up three
    /// components (file, `IronroadCoreTests`, `Tests`) reaches the repo root.
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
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
