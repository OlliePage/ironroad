import Foundation
import Testing

@testable import IronroadCore

/// Audit F31/F46 (3 October 2026): the item log drew `Image(entry.assetName)`
/// with a name `ItemCatalog` had derived as `Item_<id>`, for pictures nobody
/// had exported, so the Barbell's tile was blank and fragments fell back to a
/// cardboard box. `ItemArt` is now the one item-to-picture table; these tests
/// read the asset catalogues off disk (the `#filePath` root-finding
/// `BuiltInContentTests` uses) and prove every catalogue entry resolves to a
/// real imageset through it, or sits in the shrinking gap list.
@Suite("Catalogue art")
struct CatalogueArtTests {
    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root

    private static let gapListURL = repositoryRoot
        .appendingPathComponent("Tests/Allowlists/catalogue-art-gaps.txt")

    /// Coins are retired (`it-coins-removed`): the bag draws the Kinetics
    /// pouch for currency, never a coin item's picture, so no art is owed.
    private static let retired: Set<ItemID> = [ItemCatalog.coins]

    private struct ImageSetContents: Decodable {
        struct Entry: Decodable { let filename: String? }
        let images: [Entry]
    }

    /// Every imageset in every `Apps/**.xcassets` catalogue whose
    /// `Contents.json` names at least one image, each present beside it.
    private static func drawableImageSets() throws -> Set<String> {
        let apps = repositoryRoot.appendingPathComponent("Apps")
        guard let enumerator = FileManager.default.enumerator(at: apps, includingPropertiesForKeys: nil) else {
            Issue.record("Could not enumerate \(apps.path)")
            return []
        }
        var names: Set<String> = []
        for case let url as URL in enumerator
        where url.pathExtension == "imageset" && url.path.contains(".xcassets/") {
            let data = try Data(contentsOf: url.appendingPathComponent("Contents.json"))
            let files = try JSONDecoder().decode(ImageSetContents.self, from: data).images.compactMap(\.filename)
            let present = files.allSatisfy {
                FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path)
            }
            if !files.isEmpty && present {
                names.insert(url.deletingPathExtension().lastPathComponent)
            }
        }
        return names
    }

    /// One id per line; blank lines and `#` comments ignored.
    static func listedIDs(in url: URL) throws -> [String] {
        try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                let uncommented = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
                return uncommented.trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
    }

    /// Every item a screen can be asked to draw: the whole catalogue and
    /// every item slot in the item log, in that order, once each.
    private static var drawableItemIDs: [ItemID] {
        var seen: Set<ItemID> = []
        return (ItemCatalog.all.map(\.id) + ItemLogCatalogue.all.compactMap(\.itemID))
            .filter { !retired.contains($0) && seen.insert($0).inserted }
    }

    @Test("Every name in the art table is a real imageset, for a real catalogue item")
    func tableNamesExistOnDisk() throws {
        let imageSets = try Self.drawableImageSets()
        #expect(imageSets.contains("EquipmentIronboundBarbell"), "the scan found no item art; is the root right?")
        for (itemID, name) in ItemArt.assetNames {
            #expect(ItemCatalog.item(itemID) != nil, "\(itemID.rawValue) is not a catalogue item")
            #expect(imageSets.contains(name), "\(itemID.rawValue) names \(name), which no asset catalogue holds")
        }
    }

    @Test("Every ItemCatalog and ItemLogCatalogue item resolves to real art, or is a listed gap")
    func everyEntryResolvesOrIsAListedGap() throws {
        let imageSets = try Self.drawableImageSets()
        let listed = try Self.listedIDs(in: Self.gapListURL)
        #expect(Set(listed).count == listed.count, "the gap list repeats an id")
        let gaps = Set(listed.map(ItemID.init(rawValue:)))
        for itemID in Self.drawableItemIDs {
            if gaps.contains(itemID) {
                #expect(ItemArt.assetName(for: itemID) == nil,
                        "\(itemID.rawValue) has art now; delete it from catalogue-art-gaps.txt")
            } else {
                let name = ItemArt.assetName(for: itemID)
                #expect(name.map { imageSets.contains($0) } == true,
                        "\(itemID.rawValue) has no picture; export its art, or (only with a reason) list it as a gap")
            }
        }
        let known = Set(Self.drawableItemIDs)
        for itemID in gaps {
            #expect(known.contains(itemID), "catalogue-art-gaps.txt lists \(itemID.rawValue), which is no catalogue item")
        }
    }

    @Test("Catalogue records carry the art table's name, never one derived from the id")
    func recordsCarryTheTableName() {
        for item in ItemCatalog.all {
            #expect(item.assetName == ItemArt.catalogueAssetName(for: item.id), "\(item.id.rawValue)")
        }
        for slot in ItemLogCatalogue.all {
            guard let itemID = slot.itemID else { continue }
            #expect(slot.assetName == ItemArt.catalogueAssetName(for: itemID), "\(slot.id)")
        }
        for item in EquipmentCatalog.all {
            #expect(item.assetName == ItemArt.assetName(for: item.id.itemID), "\(item.id.rawValue)")
        }
    }

    /// The bypasses that caused F46: a screen drawing a payload's own asset
    /// name rather than asking `ItemArtwork(itemID:)` (or, on the Watch's
    /// name-taking views, `EquipmentItemDefinition.artworkAssetName`), and
    /// core code inventing `Item_<id>` names.
    @Test("No app screen draws an item from a payload's asset name, and no core code derives one")
    func noScreenBypassesTheLookup() throws {
        let bypass = try NSRegularExpression(pattern: #"\bentry\.assetName\b|\.item\.assetName\b"#)
        let derived = try NSRegularExpression(pattern: #""Item_\\\("#)
        var offenders: [String] = []
        for (directory, pattern) in [("Apps", bypass), ("Sources", derived)] {
            let root = Self.repositoryRoot.appendingPathComponent(directory)
            guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(root.path)")
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let text = try String(contentsOf: url, encoding: .utf8)
                let range = NSRange(text.startIndex..., in: text)
                if pattern.firstMatch(in: text, range: range) != nil {
                    offenders.append(url.path.replacingOccurrences(of: Self.repositoryRoot.path + "/", with: ""))
                }
            }
        }
        #expect(offenders.isEmpty, "draw item art through ItemArtwork(itemID:) / ItemArt: \(offenders)")
    }
}
