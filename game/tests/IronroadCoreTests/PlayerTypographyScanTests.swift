import Foundation
import Testing

/// App audit 3 Oct 2026, root R1 (F07, F37, F38, F44): the app had one pixel
/// face but no shared text styles, so screens mixed it with hand-set system
/// fonts, a second pixel family (`celebrationFont`, Pixelify Sans, whose 5
/// read as S) and outline SF Symbols as content icons. Player text now goes
/// through the named house styles (`IronroadStyle.font(.title)`,
/// `.ironroadText(.label)`, `SectionLabel`, `IronroadStyle.numberText`) and
/// content icons through the app's pixel art (`IconAsset`, `SkillIcon`).
///
/// This reads every Swift file under `app/sources/iOS` and `app/sources/watchOS` straight
/// off disk, through `SwiftLiteralMask` (comments blanked; string contents
/// blanked for the font checks, kept for the symbol check) with `#if DEBUG`
/// branches removed, and finds:
/// - `.font(` whose argument, followed across lines to its balanced closing
///   parenthesis, is a system font (`.system(` / `Font.system(`) or a
///   semantic text style (`.headline`, `.caption.bold()`, …), including
///   either branch of a conditional;
/// - `celebrationFont`, the retired second pixel family;
/// - `systemName:` or `systemImage:` whose value is not a `"chevron.`
///   literal (the card chevron is the one system glyph the house keeps).
///
/// Each site is keyed by its file and the trimmed text of the line it starts
/// on. Sites that remain are listed in `typography-allowlist.txt`, once per
/// occurrence, each with a reason. The list may only shrink: a site not on
/// it fails, and so does an entry that no longer matches a site, so whoever
/// fixes a line strikes its entry off. The audited screens carry no entry
/// except a written, line-specific reason.
@Suite("Player typography scan",
       .notBeforeARelease("the letters a page uses are a matter of looks"))
struct PlayerTypographyScanTests {
    static let scannedDirectories = ["app/sources/iOS", "app/sources/watchOS"]

    /// The screens the 3 October 2026 audit captured and this card cleared:
    /// Home (and its Energy card), Inventory, the diary visit, Log and
    /// Collections, and the strength standards. Any entry left on one of
    /// them needs a reason of its own after ` # `.
    static let auditedFiles: Set<String> = [
        "app/sources/iOS/PhoneHomeScreen.swift",
        "app/sources/iOS/PhoneEnergyCard.swift",
        "app/sources/iOS/PhoneInventoryScreen.swift",
        "app/sources/iOS/PhoneDiaryCelebrationView.swift",
        "app/sources/iOS/DiaryCelebrationPixelArt.swift",
        "app/sources/iOS/PhoneAdventureLogScreen.swift",
        "app/sources/iOS/PhoneItemLogScreen.swift",
        "app/sources/iOS/PhonePetsScreen.swift",
        "app/sources/watchOS/WatchResourceIsland.swift",
    ]

    struct Key: Hashable, Comparable {
        let path: String
        let line: String
        static func < (a: Key, b: Key) -> Bool { (a.path, a.line) < (b.path, b.line) }
    }

    struct Entry: Equatable {
        let path: String
        let line: String
        /// The entry's own reason, after ` # `.
        let ownReason: String?
        /// The reason that applies: its own, or the `## ` heading above it.
        let reason: String?
    }

    // MARK: - The scan

    private static let semanticStyles =
        "largeTitle|title|title2|title3|headline|subheadline|body|callout|footnote|caption|caption2"
    /// `.font(` the modifier, not the tail of `IronroadStyle.font(`.
    private static let fontCall = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_])\.font\("#)
    /// A system font or text style at the start of the argument, or after
    /// `?` / `:` in a conditional.
    private static let systemFontArgument = try! NSRegularExpression(
        pattern: #"(?:^|[?:])\s*(?:Font)?\.(?:system\(|(?:\#(semanticStyles))\b)"#)
    private static let retiredFace = try! NSRegularExpression(pattern: #"\bcelebrationFont\b"#)
    private static let systemSymbol = try! NSRegularExpression(
        pattern: #"\bsystem(?:Name|Image):(?!\s*"chevron\.)"#)

    /// The trimmed original text of the line each banned site starts on, once
    /// per site.
    static func sites(in source: String) -> [String] {
        let original = source.components(separatedBy: "\n")
        let masks = SwiftLiteralMask.masks(source)
        let code = removingDebugBranches(SwiftLiteralMask.lines(masks.code))
        let withStrings = removingDebugBranches(SwiftLiteralMask.lines(masks.withStrings))
        var found: [String] = []
        for index in original.indices where index < code.count && index < withStrings.count {
            let line = code[index]
            var hits = 0
            for match in fontCall.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                guard let start = Range(match.range, in: line)?.upperBound else { continue }
                let argument = balancedArgument(from: start, line: index, in: code)
                if systemFontArgument.firstMatch(in: argument, range: NSRange(argument.startIndex..., in: argument)) != nil {
                    hits += 1
                }
            }
            hits += retiredFace.numberOfMatches(in: line, range: NSRange(line.startIndex..., in: line))
            let symbols = withStrings[index]
            hits += systemSymbol.numberOfMatches(in: symbols, range: NSRange(symbols.startIndex..., in: symbols))
            let text = original[index].trimmingCharacters(in: .whitespaces)
            found += Array(repeating: text, count: hits)
        }
        return found
    }

    /// The text after an opening parenthesis up to its balanced close, which
    /// may be lines later.
    private static func balancedArgument(from start: String.Index, line index: Int, in lines: [String]) -> String {
        var depth = 1
        var argument = ""
        var current = index
        var position = start
        while current < lines.count {
            let line = lines[current]
            while position < line.endIndex {
                let character = line[position]
                if character == "(" { depth += 1 }
                if character == ")" {
                    depth -= 1
                    if depth == 0 { return argument }
                }
                argument.append(character)
                position = line.index(after: position)
            }
            argument.append(" ")
            current += 1
            guard current < lines.count else { break }
            position = lines[current].startIndex
        }
        return argument
    }

    /// Blanks the `#if DEBUG` branch of each conditional (a debug-only
    /// screen is not a player screen); `#else` code stays.
    static func removingDebugBranches(_ lines: [String]) -> [String] {
        // One entry per open `#if`: whether its current branch is debug-only.
        var stack: [Bool] = []
        var result: [String] = []
        for line in lines {
            let directive = line.trimmingCharacters(in: .whitespaces)
            if directive.hasPrefix("#if") {
                stack.append(directive == "#if DEBUG")
                result.append("")
            } else if directive.hasPrefix("#elseif") || directive == "#else" {
                if !stack.isEmpty { stack[stack.count - 1] = false }
                result.append("")
            } else if directive.hasPrefix("#endif") {
                _ = stack.popLast()
                result.append("")
            } else {
                result.append(stack.contains(true) ? "" : line)
            }
        }
        return result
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

    // MARK: - The allowlist

    /// `<path>: <trimmed line>`, optionally followed by ` # <reason>`. A line
    /// starting `## ` is a reason heading for the entries under it; other
    /// lines starting `#`, and blank lines, are comments.
    static func parse(_ text: String) -> [Entry] {
        var heading: String?
        var entries: [Entry] = []
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                heading = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                continue
            }
            if line.isEmpty || line.hasPrefix("#") { continue }
            var body = line
            var ownReason: String?
            if let marker = line.range(of: " # ", options: .backwards) {
                body = String(line[..<marker.lowerBound])
                let reason = line[marker.upperBound...].trimmingCharacters(in: .whitespaces)
                ownReason = reason.isEmpty ? nil : reason
            }
            guard let colon = body.range(of: ": ") else {
                entries.append(Entry(path: body, line: "", ownReason: ownReason, reason: ownReason ?? heading))
                continue
            }
            entries.append(Entry(
                path: String(body[..<colon.lowerBound]),
                line: String(body[colon.upperBound...]).trimmingCharacters(in: .whitespaces),
                ownReason: ownReason,
                reason: ownReason ?? heading
            ))
        }
        return entries
    }

    static func allowlist() throws -> [Entry] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("typography-allowlist.txt")
        return parse(try String(contentsOf: url, encoding: .utf8))
    }

    /// Sites beyond what the allowlist permits, and entries no site uses.
    static func compare(found: [Key: Int], allowed: [Key: Int]) -> (unlisted: [String], stale: [String]) {
        var unlisted: [String] = [], stale: [String] = []
        for key in Set(found.keys).union(allowed.keys).sorted() {
            let sites = found[key] ?? 0, permitted = allowed[key] ?? 0
            if sites > permitted { unlisted.append("\(key.path): \(key.line) (x\(sites - permitted))") }
            if permitted > sites { stale.append("\(key.path): \(key.line) (x\(permitted - sites))") }
        }
        return (unlisted, stale)
    }

    // MARK: - Tests

    @Test("The scan finds what it is meant to find, and nothing else")
    func scanShape() {
        let banned = #"""
            Text("a").font(.system(size: 9, weight: .bold))
            Text("b")
                .font(.caption.bold())
            Button("c") {}.font(.headline)
            Text("d").font(Font.system(size: 12))
            Text("e").font(IronroadStyle.celebrationFont(size: 12))
            Image(systemName: "sparkles")
            Label("f", systemImage: "trash")
            Image(systemName: isOpen ? "chevron.up" : "chevron.down")
            Text("g").font(
                .system(size: 11)
            )
            Text("h").font(isLarge ? IronroadStyle.font(.title) : .footnote)
            """#
        #expect(Self.sites(in: banned) == [
            #"Text("a").font(.system(size: 9, weight: .bold))"#,
            ".font(.caption.bold())",
            "Button(\"c\") {}.font(.headline)",
            "Text(\"d\").font(Font.system(size: 12))",
            "Text(\"e\").font(IronroadStyle.celebrationFont(size: 12))",
            "Image(systemName: \"sparkles\")",
            "Label(\"f\", systemImage: \"trash\")",
            "Image(systemName: isOpen ? \"chevron.up\" : \"chevron.down\")",
            "Text(\"g\").font(",
            "Text(\"h\").font(isLarge ? IronroadStyle.font(.title) : .footnote)",
        ])

        let allowed = #"""
            // Text("a").font(.system(size: 9)) in a comment
            /* Image(systemName: "sparkles") */
            Text("b").font(IronroadStyle.font(.body))
            Text("c").font(IronroadStyle.font(.title, size: 20)).ironroadText(.label)
            Text(".font(.system(size: 9)) inside a string")
            Image(systemName: "chevron.right")
            Label("Back", systemImage: "chevron.left")
            SectionLabel("Energy")
            IronroadStyle.numberText("2,547", size: 18)
            Text("d").font(IronroadStyle.houseFont(size: 13))
            #if DEBUG
            Text("debug").font(.system(size: 9))
            #else
            Text("release").font(IronroadStyle.font(.body))
            #endif
            """#
        #expect(Self.sites(in: allowed).isEmpty)
    }

    @Test("The scan reads the app's sources")
    func scanIsLive() throws {
        // A wrong root would find nothing and pass vacuously.
        let files = try Self.scannedDirectories.flatMap { try SwiftLiteralMask.swiftFiles(under: $0) }
        #expect(files.count > 50, "found only \(files.count) Swift files")
        #expect(try !Self.found().isEmpty, "the scan found no site at all; is it reading the files?")
    }

    @Test("No player file gains a system font, a second pixel face or a system symbol, and the list only shrinks")
    func allowlistIsExact() throws {
        let entries = try Self.allowlist()
        var allowed: [Key: Int] = [:]
        for entry in entries { allowed[Key(path: entry.path, line: entry.line), default: 0] += 1 }
        let result = Self.compare(found: try Self.found(), allowed: allowed)
        #expect(result.unlisted.isEmpty, """
            New system-font, text-style, celebrationFont or system-symbol sites. Use the house \
            styles (IronroadStyle.font(.body), .ironroadText(.label), SectionLabel, \
            IronroadStyle.numberText) and the app's pixel art (IconAsset, SkillIcon) instead:
            \(result.unlisted.joined(separator: "\n"))
            """)
        #expect(result.stale.isEmpty, """
            These typography-allowlist.txt entries no longer match a site; strike them off:
            \(result.stale.joined(separator: "\n"))
            """)
    }

    @Test("Every entry is well formed and says why it stays; the audited screens say so line by line")
    func entriesHaveReasons() throws {
        for entry in try Self.allowlist() {
            #expect(entry.path.hasPrefix("app/sources/") && entry.path.hasSuffix(".swift") && !entry.line.isEmpty,
                    "Malformed typography-allowlist.txt entry: \(entry.path): \(entry.line)")
            #expect(entry.reason != nil, "\(entry.path): \(entry.line) has no reason")
            if Self.auditedFiles.contains(entry.path) {
                #expect(entry.ownReason != nil,
                        "\(entry.path) is an audited screen: fix `\(entry.line)` or give its own reason after ' # '")
            }
        }
    }

    @Test("The allowlist reader takes paths, lines, own reasons and heading reasons")
    func parserShape() {
        let text = """
            # a comment
            app/sources/iOS/A.swift: Image(systemName: "trash") # the system delete action
            ## not migrated yet
            app/sources/iOS/B.swift: .font(.system(size: 9))
            app/sources/iOS/C.swift: Label("x", systemImage: "a") # own
            """
        #expect(Self.parse(text) == [
            Entry(path: "app/sources/iOS/A.swift", line: "Image(systemName: \"trash\")",
                  ownReason: "the system delete action", reason: "the system delete action"),
            Entry(path: "app/sources/iOS/B.swift", line: ".font(.system(size: 9))", ownReason: nil, reason: "not migrated yet"),
            Entry(path: "app/sources/iOS/C.swift", line: "Label(\"x\", systemImage: \"a\")", ownReason: "own", reason: "own"),
        ])
    }

    @Test("A site added beside an allowlisted twin still fails, and a fixed one leaves a stale entry")
    func compareCountsOccurrences() {
        let key = Key(path: "app/sources/iOS/A.swift", line: ".font(.system(size: 9))")
        #expect(Self.compare(found: [key: 2], allowed: [key: 1]).unlisted.count == 1)
        #expect(Self.compare(found: [key: 1], allowed: [key: 2]).stale.count == 1)
        #expect(Self.compare(found: [key: 2], allowed: [key: 2]) == ([], []))
    }
}
