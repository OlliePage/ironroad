import Foundation
import IronroadCore
import Testing

/// Items moved from a Swift literal into the content file on 14 Oct 2026.
/// This proves the move lost nothing: the catalogue equals the frozen copy,
/// apart from items added since, which must be listed here by name.
@Suite("Item catalogue matches its frozen copy")
struct ItemCatalogFixtureTests {
    static let addedSinceFreeze: Set<String> = []

    @Test func catalogueMatchesFrozenCopy() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/item-catalog-2026-10-14.json")
        let frozen = try JSONDecoder().decode([ItemDefinition].self, from: Data(contentsOf: url))
        let current = ItemCatalog.all.filter { !Self.addedSinceFreeze.contains($0.id.rawValue) }
        #expect(current == frozen)
    }
}
