import Foundation
import Testing

/// App audit PC3 (findings F25 and F41): titles set in capitals in the game
/// face, with no line limit, wrapped to three lines (a Hevy routine name on
/// the Log receipt) or stretched ledger rows to about 130pt. The rule is now:
/// a player's or Hevy's own names (routines, exercises) keep their own case,
/// and any `Text` that is both uppercased and in `IronroadStyle.gameFont` says
/// how many lines it may take. The game face includes the named house
/// styles (`IronroadStyle.font(.label)`, `.ironroadText(.title)`, app audit
/// PC1), which are `gameFont` underneath.
///
/// This scan reads the app sources straight off disk, as `ReleaseLogFileTests`
/// reads `releases.json`. For each `Text(` it takes the whole view expression,
/// the balanced argument list and the chain of `.modifier(…)` lines that
/// follow, and fails when `.uppercased()` appears before the first `.font(`
/// (that is, in the text itself), the house face is the font, and there is no
/// `.lineLimit(` anywhere in the expression. A font or limit set on a parent
/// container is out of its sight.
///
/// Sites outside the audited screens are listed in
/// `uppercased-title-allowlist.txt` (`path: first line of the Text`, one per
/// occurrence). The list may only shrink: an entry that no longer matches a
/// site fails the test too, so a fixed site is struck off.
@Suite("Uppercased game-font titles have a line limit")
struct UppercasedTitleScanTests {
    @Test("Every uppercased game-font Text in Apps/ has a line limit, or is allowlisted")
    func uppercasedTitlesAreLimited() throws {
        let root = Self.repositoryRoot
        var found: [String] = []
        for file in Self.swiftFiles(under: root.appendingPathComponent("Apps")) {
            let source = try String(contentsOf: file, encoding: .utf8)
            let relative = String(file.path.dropFirst(root.path.count + 1))
            found += Self.unlimitedTitles(in: source).map { "\(relative): \($0)" }
        }

        let allowlist = try Self.allowlist()
        var unlisted = found
        var stale: [String] = []
        for entry in allowlist {
            if let index = unlisted.firstIndex(of: entry) {
                unlisted.remove(at: index)
            } else {
                stale.append(entry)
            }
        }

        #expect(
            unlisted.isEmpty,
            """
            An uppercased gameFont Text needs a .lineLimit(…) (and a player's or Hevy's own \
            name keeps its own case):
            \(unlisted.joined(separator: "\n"))
            """
        )
        #expect(
            stale.isEmpty,
            """
            These allowlist entries no longer match a site; remove them from \
            uppercased-title-allowlist.txt:
            \(stale.joined(separator: "\n"))
            """
        )
    }

    @Test("The heuristic flags the audited faults and passes their fixes")
    func heuristicCatchesTheAuditedFaults() {
        // F41: the Log receipt's routine title, before.
        let routine = """
            Text(workout.title.uppercased())
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
                .multilineTextAlignment(.leading)
            """
        #expect(Self.unlimitedTitles(in: routine) == ["Text(workout.title.uppercased())"])

        // Interpolated, one line, and with a multi-line modifier argument.
        let interpolated = """
            Text("\\(skill.displayName.uppercased()) XP LEDGER").font(IronroadStyle.gameFont(size: 22))
            """
        #expect(Self.unlimitedTitles(in: interpolated).count == 1)
        let multiLine = """
            Text(name.uppercased())
                .font(IronroadStyle.gameFont(size: 18))
                .foregroundStyle(
                    isActive
                        ? IronroadStyle.figure
                        : IronroadStyle.muted
                )
            Text(other)
            """
        #expect(Self.unlimitedTitles(in: multiLine).count == 1)

        // The named house styles are the game face too (PC1).
        let named = """
            Text(eyebrow.uppercased())
                .font(IronroadStyle.font(.label, size: 12))
            Text(kind.uppercased()).ironroadText(.label)
            """
        #expect(Self.unlimitedTitles(in: named).count == 2)

        let fixed = [
            routine + "\n    .lineLimit(2)",
            // Mixed case: not uppercased.
            "Text(workout.title)\n    .font(IronroadStyle.gameFont(size: 20))",
            // Not the game face.
            "Text(name.uppercased())\n    .font(.system(size: 9, weight: .heavy))",
            // A limit after a comment inside the chain still counts.
            "Text(name.uppercased())\n    .font(IronroadStyle.gameFont(size: 19))\n    // why\n    .lineLimit(1)",
        ]
        for source in fixed {
            #expect(Self.unlimitedTitles(in: source).isEmpty, "wrongly flagged:\n\(source)")
        }
    }

    // MARK: - The scan

    /// How a `Text` is put in the house face: `gameFont` itself or a named
    /// style built on it.
    private static let houseFaceMarkers = ["gameFont", "IronroadStyle.font(", ".ironroadText("]

    /// The first line (trimmed) of each `Text` view expression in `source`
    /// that is uppercased, set in the house face and has no `.lineLimit(`.
    private static func unlimitedTitles(in source: String) -> [String] {
        let lines = source.components(separatedBy: "\n")
        var found: [String] = []
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.hasPrefix("//"), let textStart = line.range(of: "Text(") else { continue }
            // `Text(` itself, not the tail of another name (`RichText(`).
            if textStart.lowerBound > line.startIndex {
                let before = line[line.index(before: textStart.lowerBound)]
                if before.isLetter || before.isNumber || before == "_" { continue }
            }
            let expression = viewExpression(startingAt: index, from: textStart.lowerBound, in: lines)
            let beforeFont = [".font(", ".ironroadText("].reduce(expression) {
                $0.components(separatedBy: $1).first ?? $0
            }
            if beforeFont.contains(".uppercased()"),
               houseFaceMarkers.contains(where: { expression.contains($0) }),
               !expression.contains(".lineLimit(") {
                found.append(trimmed)
            }
        }
        return found
    }

    /// The `Text(` expression from `start` on line `index`: its balanced
    /// argument list, then every following line that continues it with a
    /// leading `.modifier`, or sits inside a modifier's open parentheses.
    /// Comment lines inside the chain are skipped.
    private static func viewExpression(startingAt index: Int, from start: String.Index, in lines: [String]) -> String {
        let first = String(lines[index][start...])
        var parts = [first]
        var depth = parenthesisBalance(first)
        var next = index + 1
        while next < lines.count {
            let trimmed = lines[next].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") {
                next += 1
                continue
            }
            guard depth > 0 || trimmed.hasPrefix(".") else { break }
            parts.append(trimmed)
            depth += parenthesisBalance(trimmed)
            next += 1
        }
        return parts.joined(separator: "\n")
    }

    private static func parenthesisBalance(_ text: String) -> Int {
        var balance = 0
        for character in text {
            if character == "(" { balance += 1 }
            if character == ")" { balance -= 1 }
        }
        return balance
    }

    // MARK: - Files

    private static func allowlist() throws -> [String] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("uppercased-title-allowlist.txt")
        return try String(contentsOf: url, encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    /// `Tests/IronroadCoreTests/UppercasedTitleScanTests.swift` -> up three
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
