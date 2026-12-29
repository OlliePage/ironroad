import Foundation
import IronroadContent
import Testing

@testable import IronroadCore

/// Audit F31/F46 (3 October 2026): the item log drew an `Item_<id>` name for
/// pictures nobody had exported, so the Barbell's tile was blank and
/// fragments fell back to a cardboard box. Each item row now carries its own
/// `asset_name`; these tests read the asset catalogues off disk (the
/// `#filePath` root-finding `ReleaseLogFileTests` uses) and prove the picture
/// the app draws for every catalogue item exists, or that the item sits in
/// the shrinking gap list. The scan is `CatalogueArt`'s, the one
/// `ironroad-content check` runs on the rows before they are compiled in.
@Suite("Catalogue art")
struct CatalogueArtTests {
    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadCoreTests
        .deletingLastPathComponent()   // tests
        .deletingLastPathComponent()   // game
        .deletingLastPathComponent()   // repository root

    @Test("The scan finds the shipped item art, and every override names a real catalogue item")
    func scanAndOverridesAreSound() throws {
        let imageSets = try CatalogueArt.drawableImageSets(in: Self.repositoryRoot)
        #expect(imageSets.contains("EquipmentIronboundBarbell"), "the scan found no item art; is the root right?")
        for (id, name) in CatalogueArt.drawnInsteadOfRowName {
            #expect(ItemCatalog.item(ItemID(rawValue: id)) != nil, "\(id) is not a catalogue item")
            #expect(imageSets.contains(name), "\(id) is drawn from \(name), which no asset catalogue holds")
        }
    }

    @Test("Every ItemCatalog item draws a real picture, or is a listed gap")
    func everyItemResolvesOrIsAListedGap() throws {
        let items = ItemCatalog.all.map { (id: $0.id.rawValue, assetName: $0.assetName) }
        let problems = try CatalogueArt.problems(items: items, in: Self.repositoryRoot)
        #expect(problems.isEmpty, "\(problems.map(\.description).joined(separator: "\n"))")
    }
}
