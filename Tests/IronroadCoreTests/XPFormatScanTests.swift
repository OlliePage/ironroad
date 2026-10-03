import Foundation
import Testing

/// Source scan over `Apps/`: XP has one formatter (`XPFormat` in IronroadCore)
/// and a second one, or a two-decimal number format, is how fractional XP
/// reached the Chest and Log screens (audit findings F23, F40).
@Suite("XP format scan")
struct XPFormatScanTests {
    /// File name -> (how many occurrences are allowed, why). Counted rather
    /// than file-wide so a new XP format in the same file still fails.
    private static let allowedTwoDecimals: [String: (count: Int, reason: String)] = [
        "PhoneMindfulAwardDetailScreen.swift": (1, "formats the seconds remainder of a duration, not XP"),
        "PhoneAdventureLogScreen.swift": (1, "PhoneLogFormat.number formats weight, reps, distance and RPE, not XP"),
        "PhoneSkillDetailScreen.swift": (1, "PhoneSkillDetailFormat.number formats RPE, not XP"),
        "WatchEquipmentScreens.swift": (1, "formats an equipment percentage, not XP"),
    ]

    private static var appsURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Apps")
    }

    private static func swiftFiles() -> [URL] {
        let walker = FileManager.default.enumerator(at: appsURL, includingPropertiesForKeys: nil)
        return (walker?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
    }

    @Test("no two-decimal number format outside the allowlist")
    func noTwoDecimalFormats() throws {
        let files = Self.swiftFiles()
        #expect(files.count > 50)
        var offenders: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let found = text.components(separatedBy: "fractionLength(0...2)").count - 1
            let allowed = Self.allowedTwoDecimals[file.lastPathComponent]?.count ?? 0
            if found > allowed { offenders.append("\(file.lastPathComponent) x\(found)") }
        }
        #expect(offenders.isEmpty, "use XPFormat.whole for XP, or allowlist the file with a reason: \(offenders)")
    }

    @Test("no XP formatter type other than the shared one")
    func noSecondXPFormatter() throws {
        let declaration = try NSRegularExpression(
            pattern: #"\b(enum|struct|class|final class|extension)\s+\w*XPFormat\b"#)
        var offenders: [String] = []
        for file in Self.swiftFiles() {
            let text = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(text.startIndex..., in: text)
            if declaration.firstMatch(in: text, range: range) != nil { offenders.append(file.lastPathComponent) }
        }
        #expect(offenders.isEmpty, "XP is formatted by XPFormat in IronroadCore only: \(offenders)")
    }
}
