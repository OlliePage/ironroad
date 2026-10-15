import Foundation
import Testing

/// Ironroad carries no accessibility code (owner decision, 4 October 2026: a
/// separate VoiceOver-native app will serve that audience). This scan fails on
/// any accessibility API under `Apps/`, `AppsTests/`, `Tests/iOSUITests/` and the
/// `Sources/IronroadCore` copy helpers, except `.accessibilityIdentifier` / `accessibilityIDComponent`, which the UI
/// tests need.
///
/// It reads comments and string literals through `SwiftLiteralMask`, so a comment
/// that says "VoiceOver" is not a finding. Anything with "accessibility" in its
/// name is a finding (a modifier, an environment value, a helper such as
/// `accessibilityText`), as are `dynamicTypeSize`, reduce motion/transparency,
/// VoiceOver names, the content size category (`sizeCategory`, `UITraitPreferred
/// ContentSizeCategory`, `UIContentSizeCategory`), text scaling (`@ScaledMetric`,
/// `UIFontMetrics`), Bold Text (`legibilityWeight`, `isBoldTextEnabled`), Increase
/// Contrast (`colorSchemeContrast`, `isDarkerSystemColorsEnabled`), the large content
/// viewer, the VoiceOver-only speech modifiers (`.speechSpellsOutCharacters()` and the
/// rest of the `.speech…` family) and spoken-text helpers (`spoken`, `spokenLabel`).
/// A second pass over the unmasked strings catches the `*-reduce-motion` /
/// `*-largest-text` launch flags.
///
/// Limits: line-based. A spoken-text helper under a name that avoids all of those
/// words is not seen; the removal tasks delete those by hand.
///
/// The allowlist (`NoAccessibilityAllowlist.swift`) holds the hits that stay, each
/// with its reason. A stale entry fails too, so whoever removes one of those lines
/// must delete its row. Every row is permanent, and there are six: the iOS root
/// text-size cap (with the VoiceOver note's own cap, counted on the same row), the
/// Watch root cap, the Watch level-up long look's cap, the Skills widget's pinned
/// size, the notification extension's cap, and the single VoiceOver-running read
/// behind the one-time pointer.
@Suite("No accessibility scan")
struct NoAccessibilityScanTests {
    struct Key: Hashable, Comparable {
        let path: String
        let line: String
        static func < (a: Key, b: Key) -> Bool { (a.path, a.line) < (b.path, b.line) }
    }

    static let scannedDirectories = ["Apps", "AppsTests", "Tests/iOSUITests", "Sources/IronroadCore"]

    private static let codePattern = try! NSRegularExpression(
        pattern: #"(?i)accessibility(?!identifier|idcomponent)|dynamicTypeSize|reduce(motion|transparency)|voiceover|sizeCategory|\bspoken|ScaledMetric|UIFontMetrics|legibilityWeight|isBoldTextEnabled|colorSchemeContrast|isDarkerSystemColorsEnabled|LargeContentViewer|(?-i:\.speech[A-Z])"#)
    private static let stringPattern = try! NSRegularExpression(
        pattern: #"(?i)reduce-motion|largest-text|large-text|UIPreferredContentSizeCategoryName"#)

    /// (trimmed original line, 1-based line number) for each offending line.
    static func offendingLines(inSource source: String) -> [(text: String, number: Int)] {
        let original = source.components(separatedBy: "\n")
        let masks = SwiftLiteralMask.masks(source)
        let code = SwiftLiteralMask.lines(masks.code)
        let withStrings = SwiftLiteralMask.lines(masks.withStrings)
        var found: [(String, Int)] = []
        for index in original.indices where index < code.count && index < withStrings.count {
            let c = code[index], s = withStrings[index]
            let hit = codePattern.firstMatch(in: c, range: NSRange(c.startIndex..., in: c)) != nil
                || stringPattern.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
            if hit { found.append((original[index].trimmingCharacters(in: .whitespaces), index + 1)) }
        }
        return found
    }

    static func counts(_ files: [(path: String, source: String)]) -> [Key: Int] {
        var result: [Key: Int] = [:]
        for file in files {
            for hit in offendingLines(inSource: file.source) {
                result[Key(path: file.path, line: hit.text), default: 0] += 1
            }
        }
        return result
    }

    /// Hits beyond what the allowlist permits, and allowlist rows that no longer match a hit.
    static func compare(hits: [Key: Int], allowed: [Key: Int]) -> (unlisted: [String], stale: [String]) {
        var unlisted: [String] = [], stale: [String] = []
        for key in Set(hits.keys).union(allowed.keys).sorted() {
            let found = hits[key] ?? 0, permitted = allowed[key] ?? 0
            if found > permitted { unlisted.append("\(key.path): \(key.line) (x\(found - permitted))") }
            if permitted > found { stale.append("\(key.path): \(key.line) (x\(permitted - found))") }
        }
        return (unlisted, stale)
    }

    static func allowedCounts() -> [Key: Int] {
        var result: [Key: Int] = [:]
        for entry in NoAccessibilityAllowlist.entries { result[Key(path: entry.path, line: entry.line), default: 0] += entry.count }
        return result
    }

    static func scanRepository() throws -> [Key: Int] {
        counts(try scannedDirectories.flatMap { try SwiftLiteralMask.swiftFiles(under: $0) })
    }

    @Test("no accessibility code outside the allowlist, and no stale allowlist row")
    func repositoryMatchesAllowlist() throws {
        let result = Self.compare(hits: try Self.scanRepository(), allowed: Self.allowedCounts())
        #expect(result.unlisted.isEmpty, "new accessibility code (Ironroad carries none): \(result.unlisted)")
        #expect(result.stale.isEmpty, "allowlist rows with no matching code; delete them: \(result.stale)")
    }

    @Test("every allowlist row names a reason")
    func rowsHaveReasons() {
        #expect(NoAccessibilityAllowlist.entries.allSatisfy { !$0.reason.isEmpty && $0.count > 0 })
    }

    @Test("the scan catches a newly added modifier and honours an allowlist row")
    func newModifierIsCaught() {
        let files = [(path: "Apps/iOS/Fixture.swift", source: """
            Text("Hello")
                .accessibilityLabel("Hello")
            """)]
        let hits = Self.counts(files)
        let key = NoAccessibilityScanTests.Key(path: "Apps/iOS/Fixture.swift", line: #".accessibilityLabel("Hello")"#)
        #expect(hits == [key: 1])
        #expect(Self.compare(hits: hits, allowed: [:]).unlisted.count == 1)
        #expect(Self.compare(hits: hits, allowed: [key: 1]).unlisted.isEmpty)
        #expect(Self.compare(hits: hits, allowed: [key: 1]).stale.isEmpty)
    }

    @Test("a stale allowlist row fails, so removals must delete their rows")
    func staleRowIsCaught() {
        let key = NoAccessibilityScanTests.Key(path: "Apps/iOS/Gone.swift", line: ".accessibilityHidden(true)")
        #expect(Self.compare(hits: [:], allowed: [key: 1]).stale.count == 1)
        let twice = [(path: "Apps/iOS/Gone.swift", source: ".accessibilityHidden(true)\n.accessibilityHidden(true)")]
        #expect(Self.compare(hits: Self.counts(twice), allowed: [key: 1]).unlisted.count == 1)
        #expect(Self.compare(hits: Self.counts(twice), allowed: [key: 3]).stale.count == 1)
    }

    @Test("every listed accessibility API is matched; identifiers and comments are not")
    func matcherShapes() {
        let hit = [
            ".accessibilityLabel(\"x\")", ".accessibilityValue(v)", ".accessibilityHint(h)",
            ".accessibilityElement(children: .combine)", ".accessibilityHidden(true)",
            ".accessibilityAction { }", ".accessibilityAddTraits(.isButton)",
            "@AccessibilityFocusState private var focus: Bool", ".accessibilityFocused($focus)",
            "@Environment(\\.dynamicTypeSize) private var size", "size.isAccessibilitySize",
            ".dynamicTypeSize(...DynamicTypeSize.large)", "@Environment(\\.accessibilityReduceMotion) var rm",
            "@Environment(\\.accessibilityReduceTransparency) var rt",
            "UIAccessibility.isReduceMotionEnabled", "reduceMotionOverride: Bool?",
            "UIAccessibility.isVoiceOverRunning", "var accessibilityText: String",
            "registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { }",
            "traitOverrides.preferredContentSizeCategory = .large", "var spokenLabel: String", "copy.spoken",
            "static func AccessibilityLabel(for x: X) -> String { \"\" }",
            #"app.launchArguments += ["--roadwarden-reduce-motion"]"#,
            #"app.launchArguments += ["--pause-curtain-largest-text"]"#,
            #"["-UIPreferredContentSizeCategoryName", "x"]"#,
            "@ScaledMetric(relativeTo: .caption) private var labelSize = 16.0",
            "@Environment(\\.sizeCategory) private var size", ".environment(\\.sizeCategory, .extraLarge)",
            "NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)",
            "@Environment(\\.legibilityWeight) private var weight",
            "@Environment(\\.colorSchemeContrast) private var contrast",
            ".speechSpellsOutCharacters()", ".speechAlwaysIncludesPunctuation()",
            ".speechAnnouncementsQueued(false)", ".speechAdjustedPitch(0.2)",
            "UIFontMetrics(forTextStyle: .body).scaledValue(for: 16)",
            ".accessibilityShowsLargeContentViewer()", "view.showsLargeContentViewer = true",
            "if UIAccessibility.isBoldTextEnabled { }", "let bold = isBoldTextEnabled",
            "let dark = isDarkerSystemColorsEnabled",
        ]
        for line in hit { #expect(Self.offendingLines(inSource: line).count == 1, "should match: \(line)") }
        let clear = [
            ".accessibilityIdentifier(\"phone.forge.advance\")", "accessibilityIDComponent(skill)",
            "// the old .accessibilityLabel spoke the level", "/* .accessibilityHidden(true) */",
            "Text(\"Use VoiceOver to hear it\")", "Text(\"Nothing was spoken\")", "let unspoken = 1",
            "let speeches = talk.speeches", "Text(\"@ScaledMetric\")",
        ]
        for line in clear { #expect(Self.offendingLines(inSource: line).isEmpty, "should not match: \(line)") }
    }
}
