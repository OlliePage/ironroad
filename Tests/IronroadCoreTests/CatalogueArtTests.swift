import Foundation
import Testing

@testable import IronroadCore

/// Audit F31/F46 (3 October 2026): the item log drew an `Item_<id>` name for
/// pictures nobody had exported, so the Barbell's tile was blank and
/// fragments fell back to a cardboard box. Each item row now carries its own
/// `asset_name`; these tests read the asset catalogues off disk (the
/// `#filePath` root-finding `ReleaseLogFileTests` uses) and prove the picture
/// the app draws for every catalogue item exists, or that the item sits in
/// the shrinking gap list.
@Suite("Catalogue art")
struct CatalogueArtTests {
    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root

    private static let gapListURL = repositoryRoot
        .appendingPathComponent("Tests/Allowlists/catalogue-art-gaps.txt")

    /// Mirrors the special cases in `ItemArtworkAsset.name(for:imageExists:)`
    /// (`Apps/Shared/ItemArtwork.swift`), which draws these items from a
    /// different picture than their row's `asset_name`. The test checks what
    /// the app actually draws, so a change there must change this too.
    private static let drawnInsteadOfRowName: [String: String] = [
        "ironbound_barbell": "EquipmentIronboundBarbell",
        "roadwarden_boots": "RoadwardenBoots",
        "lamp_lesser": "RoadwardenLampLesser",
        "lamp_standard": "RoadwardenLampStandard",
        "lamp_greater": "RoadwardenLampGreater",
        "lamp_radiant": "RoadwardenLampRadiant"
    ]

    /// The asset catalogues the apps draw items from. Pictures sit at any
    /// depth (the Barbell is at the catalogue root, the rest under `Items`).
    private static let catalogueRoots = ["Apps/Shared/SkillAssets.xcassets", "Apps/iOS/RoadwardenAssets.xcassets"]

    private struct ImageSetContents: Decodable {
        struct Entry: Decodable { let filename: String? }
        let images: [Entry]
    }

    /// Every imageset whose `Contents.json` names at least one image, each
    /// present beside it: an empty or half-exported set draws nothing.
    private static func drawableImageSets() throws -> Set<String> {
        var names: Set<String> = []
        for root in catalogueRoots {
            let url = repositoryRoot.appendingPathComponent(root)
            guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(url.path)")
                continue
            }
            for case let set as URL in enumerator where set.pathExtension == "imageset" {
                let data = try Data(contentsOf: set.appendingPathComponent("Contents.json"))
                let files = try JSONDecoder().decode(ImageSetContents.self, from: data).images.compactMap(\.filename)
                let present = files.allSatisfy {
                    FileManager.default.fileExists(atPath: set.appendingPathComponent($0).path)
                }
                if !files.isEmpty && present {
                    names.insert(set.deletingPathExtension().lastPathComponent)
                }
            }
        }
        return names
    }

    /// One entry per line; blank lines and `#` comments ignored.
    static func listedEntries(in url: URL) throws -> [String] {
        try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                let uncommented = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
                return uncommented.trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
    }

    private static func drawnAssetName(for item: ItemDefinition) -> String {
        drawnInsteadOfRowName[item.id.rawValue] ?? item.assetName
    }

    @Test("The scan finds the shipped item art, and every override names a real catalogue item")
    func scanAndOverridesAreSound() throws {
        let imageSets = try Self.drawableImageSets()
        #expect(imageSets.contains("EquipmentIronboundBarbell"), "the scan found no item art; is the root right?")
        for (id, name) in Self.drawnInsteadOfRowName {
            #expect(ItemCatalog.item(ItemID(rawValue: id)) != nil, "\(id) is not a catalogue item")
            #expect(imageSets.contains(name), "\(id) is drawn from \(name), which no asset catalogue holds")
        }
    }

    @Test("Every ItemCatalog item draws a real picture, or is a listed gap")
    func everyItemResolvesOrIsAListedGap() throws {
        let imageSets = try Self.drawableImageSets()
        let listed = try Self.listedEntries(in: Self.gapListURL)
        #expect(Set(listed).count == listed.count, "the gap list repeats an id")
        let gaps = Set(listed)
        for item in ItemCatalog.all {
            let name = Self.drawnAssetName(for: item)
            if gaps.contains(item.id.rawValue) {
                #expect(!imageSets.contains(name),
                        "\(item.id.rawValue) has art now (\(name)); delete it from catalogue-art-gaps.txt")
            } else {
                #expect(imageSets.contains(name),
                        "\(item.id.rawValue) draws \(name), which no asset catalogue holds; export its art, or (only with a reason) list it as a gap")
            }
        }
        let known = Set(ItemCatalog.all.map(\.id.rawValue))
        for id in gaps {
            #expect(known.contains(id), "catalogue-art-gaps.txt lists \(id), which is no catalogue item")
        }
    }
}
