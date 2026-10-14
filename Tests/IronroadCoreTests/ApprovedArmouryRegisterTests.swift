import Foundation
import Testing

@testable import IronroadCore

/// Audit F26 (3 October 2026): 48 armoury pictures are approved (AD-032) and
/// none was a game item. Until the equipment ladder registers them, every
/// `design/items/approved/armoury-v1/catalogue.csv` row must be accounted
/// for: either registered (its `game_item_id`, or its `asset_id`, names an
/// `ItemCatalog` item) or deferred in `Tests/Allowlists/armoury-v1-deferred.txt`
/// against a real roadmap node. A new approved picture cannot slip in
/// unregistered and unowned, and a registered one must leave the list.
@Suite("Approved armoury register")
struct ApprovedArmouryRegisterTests {
    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root

    private struct Row {
        let assetID: String
        let gameItemID: String
    }

    private struct Deferral {
        let assetID: String
        let node: String
    }

    private static func catalogueRows() throws -> [Row] {
        let url = repositoryRoot.appendingPathComponent("design/items/approved/armoury-v1/catalogue.csv")
        let lines = try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard let header = lines.first?.split(separator: ",", omittingEmptySubsequences: false).map(String.init),
              let assetColumn = header.firstIndex(of: "asset_id"),
              let itemColumn = header.firstIndex(of: "game_item_id")
        else {
            Issue.record("catalogue.csv has no asset_id/game_item_id header")
            return []
        }
        // The pack's own checker keeps the CSV free of quoted fields, so a
        // plain comma split is exact; a row of the wrong width fails here.
        return lines.dropFirst().compactMap { line in
            let fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == header.count else {
                Issue.record("catalogue.csv row has \(fields.count) fields, not \(header.count): \(line)")
                return nil
            }
            return Row(assetID: fields[assetColumn], gameItemID: fields[itemColumn])
        }
    }

    /// `asset_id node-id` pairs; blank lines and `#` comments ignored.
    private static func deferred() throws -> [Deferral] {
        let url = repositoryRoot.appendingPathComponent("Tests/Allowlists/armoury-v1-deferred.txt")
        return try CatalogueArtTests.listedEntries(in: url).map { line -> Deferral in
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            return Deferral(assetID: parts.first ?? "", node: parts.count == 2 ? parts[1] : "")
        }
    }

    private static func roadmapNodeIDs() throws -> Set<String> {
        struct Graph: Decodable {
            struct Node: Decodable { let id: String }
            let nodes: [Node]
        }
        let url = repositoryRoot.appendingPathComponent("docs/roadmap/tech-tree.json")
        return Set(try JSONDecoder().decode(Graph.self, from: Data(contentsOf: url)).nodes.map(\.id))
    }

    private static func isRegistered(_ row: Row) -> Bool {
        if !row.gameItemID.isEmpty { return ItemCatalog.item(ItemID(rawValue: row.gameItemID)) != nil }
        return ItemCatalog.item(ItemID(rawValue: row.assetID)) != nil
    }

    @Test("Every approved armoury picture is a game item or deferred to a roadmap node")
    func everyRowIsRegisteredOrDeferred() throws {
        let rows = try Self.catalogueRows()
        #expect(rows.count == 48, "AD-032 approved 48 pictures; a new pack needs its own version")
        let deferred = try Self.deferred()
        let deferredIDs = deferred.map(\.assetID)
        #expect(Set(deferredIDs).count == deferredIDs.count, "the deferred list repeats an asset")
        let nodes = try Self.roadmapNodeIDs()
        for entry in deferred {
            #expect(nodes.contains(entry.node), "\(entry.assetID) is deferred to '\(entry.node)', which is no roadmap node")
        }
        let rowIDs = Set(rows.map(\.assetID))
        for id in deferredIDs {
            #expect(rowIDs.contains(id), "armoury-v1-deferred.txt lists \(id), which is no catalogue.csv row")
        }
        for row in rows {
            let isDeferred = deferredIDs.contains(row.assetID)
            if Self.isRegistered(row) {
                #expect(!isDeferred, "\(row.assetID) is a game item now; delete it from armoury-v1-deferred.txt")
            } else {
                #expect(isDeferred, "\(row.assetID) is neither a game item nor deferred to a roadmap node")
            }
        }
    }

    @Test("A filled game_item_id names a real catalogue item")
    func mappedIDsAreReal() throws {
        for row in try Self.catalogueRows() where !row.gameItemID.isEmpty {
            #expect(ItemCatalog.item(ItemID(rawValue: row.gameItemID)) != nil, "\(row.assetID) → \(row.gameItemID)")
        }
    }
}
