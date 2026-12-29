import Foundation
import Testing

/// A page that writes an item's name or a boost's figure itself goes out of step
/// with the catalogue. An item newer than the app showed its raw id on the phone
/// and a proper name on the Watch. The Barbell's page had its boost typed in on
/// the phone, and worked out in words of its own on the Watch.
/// `ItemCatalog.name(of:)` names every item. `EquipmentBoostSummary` and
/// `EquipmentCatalog.activeEffects` word the boosts.
@Suite("Catalogue fact scan",
       .notBeforeARelease("a word kept in two places breaks nothing"))
struct CatalogueFactScanTests {
    /// A fallback for an unknown item, other than a word for that very place.
    private static let ownName = try! NSRegularExpression(
        pattern: #"ItemCatalog\.item\((?:[^()]|\([^()]*\))*\)\?\.name\s*\?\?\s*[^\s"]"#)
    /// A boost's figure typed in, or worked out from its multiplier.
    private static let ownBoost = try! NSRegularExpression(pattern: #""[^"\n]*\+\d+%[^"\n]*"|\.multiplier\s*-\s*1\b"#)

    /// The line each match starts on, with its number.
    private static func matches(of pattern: NSRegularExpression, in source: String) -> [String] {
        let code = String(decoding: SwiftLiteralMask.mask(source, keepingStrings: true), as: UTF8.self)
        let lines = source.components(separatedBy: "\n")
        return pattern.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            guard let start = Range(match.range, in: code)?.lowerBound else { return nil }
            let number = code[..<start].components(separatedBy: "\n").count
            return "\(number): \(lines[number - 1].trimmingCharacters(in: .whitespaces))"
        }
    }

    private static func found(_ pattern: NSRegularExpression) throws -> [String] {
        var files = 0
        let found = try ["app/sources/iOS", "app/sources/watchOS", "app/sources/Shared"].flatMap { directory in
            try SwiftLiteralMask.swiftFiles(under: directory).flatMap { file in
                files += 1
                return matches(of: pattern, in: file.source).map { "\(file.path):\($0)" }
            }
        }
        #expect(files > 100, "The scan read \(files) files; is it looking in the right place?")
        return found
    }

    @Test("The scan finds a page's own names and figures, over two lines too, and nothing in a comment")
    func scanShape() {
        let source = #"""
            let a = ItemCatalog.item(id)?.name ?? id.rawValue
            let b = ItemCatalog.item(ItemID(rawValue: raw))?.name
                ?? raw.capitalized
            let c = ItemCatalog.item(id)?.name ?? "Keepsake"
            // ItemCatalog.item(id)?.name ?? id.rawValue, and "+5% XP"
            Text("+5% CHEST XP")
            Text("+\(percent)% CHEST XP")
            let percent = (boost.multiplier - 1) * 100
            """#
        #expect(Self.matches(of: Self.ownName, in: source) == [
            "1: let a = ItemCatalog.item(id)?.name ?? id.rawValue",
            "2: let b = ItemCatalog.item(ItemID(rawValue: raw))?.name",
        ])
        #expect(Self.matches(of: Self.ownBoost, in: source) == [
            #"6: Text("+5% CHEST XP")"#,
            "8: let percent = (boost.multiplier - 1) * 100",
        ])
    }

    @Test("Every page names an item it does not know through the catalogue")
    func names() throws {
        let found = try Self.found(Self.ownName)
        #expect(found.isEmpty, "Use ItemCatalog.name(of:) instead:\n\(found.joined(separator: "\n"))")
    }

    @Test("No page types in a boost's figure or works it out")
    func boosts() throws {
        let found = try Self.found(Self.ownBoost)
        #expect(found.isEmpty, "Use EquipmentBoostSummary instead:\n\(found.joined(separator: "\n"))")
    }
}
