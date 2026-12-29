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
/// It reads every Swift file under `app/sources/iOS`, `app/sources/watchOS` and
/// `app/sources/Shared` through `SwiftLiteralMask` (comments and string literals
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
@Suite("House-face numbers draw the pixel comma",
       .notBeforeARelease("the comma in a number is a matter of looks"))
struct HouseNumberCommaScanTests {
    static let scannedDirectories = ["app/sources/iOS", "app/sources/watchOS", "app/sources/Shared"]

    private static let houseFace = try! NSRegularExpression(
        pattern: #"\bgameFont\(|\bhouseFont\(|IronroadStyle\.font\(|\.ironroadText\("#)
    private static let textCall = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_])Text\("#)

    /// The trimmed original first line of each offending `Text` in one
    /// file. `flow` says which names carry a grouped figure; by default it
    /// is built from this source alone.
    static func sites(in source: String, path: String = "snippet.swift", flow: GroupedFigureFlow? = nil) -> [String] {
        let flow = flow ?? GroupedFigureFlow(sources: [(path: path, source: source)])
        let original = source.components(separatedBy: "\n")
        let code = SwiftLiteralMask.maskedLines(source)
        var found: [String] = []
        for (index, line) in code.enumerated() {
            for match in textCall.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                guard let open = Range(match.range, in: line)?.upperBound else { continue }
                let (argument, chain) = expression(from: open, line: index, in: code)
                if matches(houseFace, argument + " " + chain), flow.taints(argument, in: path) {
                    found.append(original[index].trimmingCharacters(in: .whitespaces))
                }
            }
        }
        return found
    }

    /// Every app source the flow follows names through: the scanned folders
    /// and the core library, where many formatting helpers live.
    static func appSources() throws -> [(path: String, source: String)] {
        try (scannedDirectories + ["game/sources/IronroadCore"]).flatMap { try SwiftLiteralMask.swiftFiles(under: $0) }
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// A house-face `Text` in Train that shows a routine's or an exercise's
    /// name, or the line of sets under it: a player may have named it
    /// "Shoulders, Arms", and the line always has a comma.
    static func trainWordSites(in source: String) -> [String] {
        let words = try! NSRegularExpression(pattern: #"\b(title|plan|distance)\b|WorkoutLogCopy\.(size|metres|load|target|next)\("#)
        let original = source.components(separatedBy: "\n"), code = SwiftLiteralMask.maskedLines(source)
        return code.enumerated().flatMap { index, line in
            textCall.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match in
                guard let open = Range(match.range, in: line)?.upperBound else { return nil }
                let (argument, chain) = expression(from: open, line: index, in: code)
                return matches(houseFace, chain) && matches(words, argument) ? original[index].trimmingCharacters(in: .whitespaces) : nil
            }
        }
    }

    @Test("A name and a line of sets in Train draw every comma, not only those in a figure")
    func trainWordsDrawTheirCommas() throws {
        #expect(Self.trainWordSites(in: "Text(card.title)\n    .font(IronroadStyle.gameFont(size: 26))") == ["Text(card.title)"])
        #expect(Self.trainWordSites(in: "Text(distance).font(IronroadStyle.gameFont(size: 30))").count == 1)
        let files = try SwiftLiteralMask.swiftFiles(under: "app/sources/iOS/Train")
            + ["app/sources/iOS/Pad/PadTrainPage.swift", "app/sources/iOS/WorldMap/PhoneShellOverlay.swift"].map { ($0, try SwiftLiteralMask.source($0)) }
        #expect(files.count > 6)
        let sites = files.flatMap { file in Self.trainWordSites(in: file.1).map { "\(file.0): \($0)" } }
        #expect(sites.isEmpty, "Use IronroadStyle.wordsText(words, size:), or its comma reads as a full stop:\n\(sites.joined(separator: "\n"))")
    }

    /// `minimumScaleFactor` shrinks the letters and leaves the drawn comma its
    /// full size: in a narrow title it stood as tall as the letters beside it.
    @Test("Words with drawn commas are never shrunk by a scale factor")
    func drawnCommasAreNotOutgrown() throws {
        let call = try NSRegularExpression(pattern: #"\bwordsText\("#), shrinks = try NSRegularExpression(pattern: "minimumScaleFactor")
        var calls = 0, sites: [String] = []
        for file in try Self.scannedDirectories.flatMap({ try SwiftLiteralMask.swiftFiles(under: $0) }) {
            let code = SwiftLiteralMask.maskedLines(file.source)
            for (index, line) in code.enumerated() {
                for match in call.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                    guard let open = Range(match.range, in: line)?.upperBound else { continue }
                    calls += 1
                    if Self.matches(shrinks, Self.expression(from: open, line: index, in: code).1) { sites.append("\(file.path):\(index + 1)") }
                }
            }
        }
        #expect(calls > 8 && sites == [])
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
        let sources = try appSources()
        let flow = GroupedFigureFlow(sources: sources)
        var result: [Key: Int] = [:]
        for file in sources where scannedDirectories.contains(where: { file.path.hasPrefix($0 + "/") }) {
            for line in sites(in: file.source, path: file.path, flow: flow) {
                result[Key(path: file.path, line: line), default: 0] += 1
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

    /// The four routes the 5 Oct 2026 re-review found, each reduced to its
    /// shape: a computed property, a property with `return`, a struct field
    /// filled by a labelled argument, and a `String` parameter fed by a
    /// qualified helper in another file, plus a field filled in another file.
    @Test("The flow follows figures formatted before they reach Text")
    func flowFollowsFigures() {
        let core = (path: "Core.swift", source: #"""
            enum SkillLiftsPresentation {
                static func count(_ value: Int) -> String { groupingFormatter.string(from: NSNumber(value: value)) ?? "" }
                static let groupingFormatter: NumberFormatter = { NumberFormatter() }()
                static func row(_ n: Int) -> SkillLiftRow { SkillLiftRow(countText: count(n)) }
            }
            struct SkillLiftRow { let countText: String }
            """#)
        let screen = (path: "Screen.swift", source: #"""
            struct Ledger {
                private var signedAmountText: String {
                    "+\(XPFormat.whole(entry.xp))"
                }
                private var xpValueText: String {
                    return set.isScored ? "+\(XPFormat.whole(skillXP))" : "—"
                }
                var body: some View {
                    Text(signedAmountText)
                        .font(IronroadStyle.gameFont(size: 23))
                    Text(xpValueText).font(IronroadStyle.gameFont(size: 22))
                    Text(metric.value)
                        .font(IronroadStyle.gameFont(size: 19))
                    countColumn(SkillLiftsPresentation.count(record.totalRepetitions), "REPS")
                    Text(row.countText).font(IronroadStyle.gameFont(size: 20))
                    Text(entry.title).font(IronroadStyle.gameFont(size: 18))
                }
                func metrics() -> [Metric] { [Metric(label: "KG", value: PhoneLogFormat.number(weight))] }
                private func countColumn(_ value: String, _ label: String) -> some View {
                    Text(value)
                        .font(IronroadStyle.gameFont(size: 24))
                }
            }
            enum PhoneLogFormat {
                static func number(_ value: Double) -> String { value.formatted(.number.grouping(.automatic)) }
            }
            """#)
        let flow = GroupedFigureFlow(sources: [core, screen])
        #expect(Self.sites(in: screen.source, path: screen.path, flow: flow) == [
            "Text(signedAmountText)",
            "Text(xpValueText).font(IronroadStyle.gameFont(size: 22))",
            "Text(metric.value)",
            "Text(row.countText).font(IronroadStyle.gameFont(size: 20))",
            "Text(value)",
        ])
    }

    /// 29 December 2026: a text called `xp`, for "−36,600 XP", made a figure of
    /// everybody's `.xp`, and in nine rounds of every skill's name.
    @Test("A common name carries a figure within its own file, and into no other")
    func aCommonNameStaysAtHome() {
        let words = (path: "Words.swift", source: #"""
            struct Question { let xp: String }
            enum Words { static func question(_ n: Int) -> Question { Question(xp: XPFormat.whole(n)) } }
            struct Its { var body: some View { Text(question.xp).font(IronroadStyle.gameFont(size: 20)) } }
            """#)
        let skills = (path: "Skills.swift", source: #"""
            struct SkillRow { let displayName: String }
            enum Rows { static let row = SkillRow(displayName: names[award.xp]) }
            struct Row { var body: some View { Text(row.displayName).font(IronroadStyle.gameFont(size: 20)) } }
            """#)
        // The signature names `label`, which here is a figure. That is no call.
        let page = (path: "Page.swift", source: #"""
            struct Page {
                let label = XPFormat.whole(total)
                func control(_ title: String, label: Int) -> some View { Text(title).font(IronroadStyle.gameFont(size: 20)) }
            }
            """#)
        let flow = GroupedFigureFlow(sources: [words, skills, page])
        #expect(Self.sites(in: words.source, path: words.path, flow: flow).count == 1)
        #expect(Self.sites(in: skills.source, path: skills.path, flow: flow) == [])
        #expect(Self.sites(in: page.source, path: page.path, flow: flow) == [])
    }

    /// The helper sets the house face, so neither its `Text` nor the caller's
    /// shows both halves of the fault: "Plan vs rest" drew "≈ 429,003" as
    /// "≈ 429.003" that way.
    @Test("No function takes a ready-made Text, whose figure this scan could not follow")
    func noFunctionTakesAReadyMadeText() throws {
        let parameter = try NSRegularExpression(pattern: #":\s*Text\s*[,)]"#)
        let sites = try Self.scannedDirectories.flatMap { try SwiftLiteralMask.swiftFiles(under: $0) }.flatMap { file in
            SwiftLiteralMask.maskedLines(file.source).enumerated()
                .filter { Self.matches(parameter, $0.element) }
                .map { "\(file.path):\($0.offset + 1)" }
        }
        #expect(sites == [])
    }

    @Test("The scan reads the app's sources")
    func scanIsLive() throws {
        let files = try Self.scannedDirectories.flatMap { try SwiftLiteralMask.swiftFiles(under: $0) }
        #expect(files.count > 80, "found only \(files.count) Swift files")
        // The pill's figure must be reached through numberText; if the scan
        // could not see the app it would pass vacuously.
        let pill = try SwiftLiteralMask.source("app/sources/iOS/PhoneRootScreen.swift")
        #expect(pill.contains("IronroadStyle.numberText(value,"))
    }

    @Test("No grouped figure the flow can follow reaches house-face text without the pixel comma; the allowlist only shrinks")
    func noPlainGroupedFigures() throws {
        let entries = try Self.allowlist()
        var allowed: [Key: Int] = [:]
        for entry in entries {
            #expect(entry.key.path.hasPrefix("app/sources/") && !entry.key.line.isEmpty && entry.reason != nil,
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
