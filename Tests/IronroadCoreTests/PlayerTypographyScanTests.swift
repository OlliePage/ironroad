import Foundation
import Testing

/// Audit 3 Oct 2026, R1 (F07, F37, F38, F44): the app had one pixel face,
/// `IronroadStyle.gameFont`, but no shared text styles, so screens mixed it
/// with hand-set system fonts, a second pixel family (`celebrationFont`,
/// Pixelify Sans, whose 5 read as S) and outline SF Symbols as content icons.
/// Player text now goes through the named house styles
/// (`IronroadStyle.font(.title)`, `.ironroadText(.label)`, `SectionLabel`)
/// and icons through the pixel art the app already has.
///
/// This reads the player sources under `Apps/iOS` and `Apps/watchOS` straight
/// off disk, with comments and `#if DEBUG` branches removed, and counts per
/// file:
/// - `.font(.system(` (or `Font.system(`), a hand-set system font;
/// - `.font(.title)`, `.font(.caption.bold())` and the other semantic text
///   styles, which are system fonts too;
/// - `celebrationFont`, the retired second pixel family;
/// - `systemName:` or `systemImage:` that does not name a `chevron.` literal
///   (chevrons are the one system glyph every card draws).
///
/// Files that still have some are listed in `typography-allowlist.txt` with
/// their count. The list may only shrink: a file whose count rises fails, and
/// so does one whose count falls without its entry being lowered (or struck
/// off at zero). The audited screens are at zero or carry a written reason.
@Suite("Player typography scan")
struct PlayerTypographyScanTests {
    static let scannedDirectories = ["Apps/iOS", "Apps/watchOS"]

    /// The screens the 3 October 2026 audit captured. Each is at zero, or its
    /// allowlist entry says why what is left has to stay.
    static let auditedFiles: Set<String> = [
        "Apps/iOS/PhoneHomeScreen.swift",
        "Apps/iOS/PhoneEnergyCard.swift",
        "Apps/iOS/PhoneInventoryScreen.swift",
        "Apps/iOS/PhoneDiaryCelebrationView.swift",
        "Apps/iOS/DiaryCelebrationPixelArt.swift",
        "Apps/iOS/PhoneAdventureLogScreen.swift",
        "Apps/iOS/PhoneLogLiftsSection.swift",
        "Apps/iOS/PhoneItemLogScreen.swift",
        "Apps/iOS/PhonePetsScreen.swift",
        "Apps/iOS/PhoneStrengthStandardsView.swift",
        "Apps/iOS/PhoneSkillGridScreen.swift",
        "Apps/iOS/PhoneSkillDetailScreen.swift",
        "Apps/iOS/PhoneEquipmentScreen.swift",
        "Apps/iOS/SettingsScreen.swift",
    ]

    /// The banned shapes. `.font(` must be the modifier itself, not the end
    /// of `IronroadStyle.font(`, hence the look-behind.
    static let patterns: [(name: String, regex: NSRegularExpression)] = [
        ("system font", try! NSRegularExpression(
            pattern: #"(?<![A-Za-z0-9_])\.font\(\s*(?:Font)?\.system\("#)),
        ("semantic text style", try! NSRegularExpression(
            pattern: #"(?<![A-Za-z0-9_])\.font\(\s*(?:Font)?\.(?:largeTitle|title|title2|title3|headline|subheadline|body|callout|footnote|caption|caption2)\b"#)),
        ("celebrationFont", try! NSRegularExpression(pattern: #"\bcelebrationFont\b"#)),
        ("system symbol", try! NSRegularExpression(
            pattern: #"\bsystem(?:Name|Image):(?!\s*"chevron\.)"#)),
    ]

    struct Entry: Equatable {
        let path: String
        let count: Int
        let reason: String?
    }

    // MARK: - The scan

    /// The number of banned sites in one file's source.
    static func count(in source: String) -> Int {
        let code = SwiftLiteralMask.maskedLines(
            AppCopyLiteralScanner.removingDebugBranches(source), keepingStrings: true
        )
        var total = 0
        for line in code {
            let range = NSRange(line.startIndex..., in: line)
            for pattern in patterns {
                total += pattern.regex.numberOfMatches(in: line, range: range)
            }
        }
        return total
    }

    /// Repository-relative path to its number of banned sites, for every
    /// scanned file that has at least one.
    static func counts() throws -> [String: Int] {
        var result: [String: Int] = [:]
        for directory in scannedDirectories {
            for file in try SwiftLiteralMask.swiftFiles(under: directory) {
                let sites = count(in: file.source)
                if sites > 0 { result[file.path] = sites }
            }
        }
        return result
    }

    /// `<path> <count>`, optionally followed by ` # <reason>`; blank lines
    /// and lines starting with `#` are comments.
    static func allowlist() throws -> [Entry] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("typography-allowlist.txt")
        return try String(contentsOf: url, encoding: .utf8)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map(parse)
    }

    static func parse(_ line: String) -> Entry {
        let parts = line.components(separatedBy: " # ")
        let fields = parts[0].split(separator: " ", omittingEmptySubsequences: true)
        let reason = parts.count > 1
            ? parts.dropFirst().joined(separator: " # ").trimmingCharacters(in: .whitespaces)
            : nil
        return Entry(
            path: fields.first.map { String($0) } ?? "",
            count: fields.count == 2 ? Int(fields[1]) ?? -1 : -1,
            reason: reason?.isEmpty == true ? nil : reason
        )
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
            """#
        #expect(Self.count(in: banned) == 8)

        let allowed = #"""
            // Text("a").font(.system(size: 9)) in a comment
            /* Image(systemName: "sparkles") */
            Text("b").font(IronroadStyle.font(.body))
            Text("c").font(IronroadStyle.font(.title, size: 20)).ironroadText(.label)
            Image(systemName: "chevron.right")
            Label("Back", systemImage: "chevron.left")
            SectionLabel("Energy")
            @ScaledMetric(relativeTo: .caption) var size = 16.0
            #if DEBUG
            Text("debug").font(.system(size: 9))
            #else
            Text("release").font(IronroadStyle.font(.body))
            #endif
            """#
        #expect(Self.count(in: allowed) == 0)
    }

    @Test("The scan reads the app's sources")
    func scanIsLive() throws {
        // A wrong root would find nothing and pass vacuously.
        let files = try Self.scannedDirectories.flatMap { try SwiftLiteralMask.swiftFiles(under: $0) }
        #expect(files.count > 50, "found only \(files.count) Swift files")
    }

    @Test("No player file gains a system font, a second pixel face or a system symbol")
    func noNewSites() throws {
        let entries = try Self.allowlist()
        let allowed = Dictionary(entries.map { ($0.path, $0.count) }, uniquingKeysWith: { max($0, $1) })
        let counts = try Self.counts()
        for (path, found) in counts.sorted(by: { $0.key < $1.key })
        where found > allowed[path, default: 0] {
            Issue.record("""
                \(path) has \(found) system-font, text-style, celebrationFont or system-symbol \
                sites; the allowlist permits \(allowed[path, default: 0]). Use the house styles \
                (IronroadStyle.font(.body), .ironroadText(.label), SectionLabel) and the app's \
                pixel art (PixelIcon, SkillIcon, the asset catalogues) instead.
                """)
        }
    }

    @Test("The allowlist only shrinks: every count is exact and every entry is well formed")
    func allowlistIsExact() throws {
        let entries = try Self.allowlist()
        let found = try Self.counts()
        var seen: Set<String> = []
        for entry in entries {
            #expect(entry.count > 0 && entry.path.hasPrefix("Apps/"),
                    "Malformed typography-allowlist.txt entry for \(entry.path)")
            let isFirst = seen.insert(entry.path).inserted
            #expect(isFirst, "Duplicate allowlist entry: \(entry.path)")
            let actual = found[entry.path, default: 0]
            if actual < entry.count {
                Issue.record("""
                    \(entry.path) is down to \(actual); lower its typography-allowlist.txt entry \
                    to \(actual)\(actual == 0 ? " (that is, remove it)" : "").
                    """)
            }
        }
    }

    @Test("The audited screens are at zero, or say why not")
    func auditedScreensAreCleanOrJustified() throws {
        let entries = try Self.allowlist()
        for entry in entries where Self.auditedFiles.contains(entry.path) {
            #expect(entry.reason != nil,
                    "\(entry.path) is an audited screen: fix its \(entry.count) sites or give the reason after ' # '")
        }
    }

    @Test("The allowlist parser reads counts and reasons")
    func parserShape() {
        #expect(Self.parse("Apps/iOS/A.swift 3") == Entry(path: "Apps/iOS/A.swift", count: 3, reason: nil))
        #expect(Self.parse("Apps/iOS/B.swift 2 # Atrophy arrow") ==
                Entry(path: "Apps/iOS/B.swift", count: 2, reason: "Atrophy arrow"))
        #expect(Self.parse("Apps/iOS/C.swift") == Entry(path: "Apps/iOS/C.swift", count: -1, reason: nil))
    }
}
