import Foundation
import IronroadCore
import Testing

@testable import IronroadContent

/// `CatalogueArt`'s rule against a small repository made on the spot.
/// `CatalogueArtTests` runs it on the real one.
@Suite("Item pictures the content check looks for")
struct CatalogueArtCheckTests {
    /// Two pictures an app can draw, one whose file never arrived, and one
    /// whose list of files is empty.
    private func withRepository(gaps: String, _ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("catalogue-art-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ text: String, to path: String) throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        let one = #"{"images":[{"filename":"icon.png","idiom":"universal"},{"idiom":"universal"}]}"#
        try write(one, to: "app/sources/Shared/SkillAssets.xcassets/Items/Item_dirk.imageset/Contents.json")
        try write("picture", to: "app/sources/Shared/SkillAssets.xcassets/Items/Item_dirk.imageset/icon.png")
        try write(one, to: "app/sources/iOS/RoadwardenAssets.xcassets/RoadwardenBoots.imageset/Contents.json")
        try write("picture", to: "app/sources/iOS/RoadwardenAssets.xcassets/RoadwardenBoots.imageset/icon.png")
        try write(one, to: "app/sources/Shared/SkillAssets.xcassets/Items/Item_half.imageset/Contents.json")
        try write(#"{"images":[{"idiom":"universal"}]}"#, to: "app/sources/Shared/SkillAssets.xcassets/Items/Item_empty.imageset/Contents.json")
        try write(gaps, to: "game/tests/Allowlists/catalogue-art-gaps.txt")
        try body(root)
    }

    private static func item(_ id: String, _ assetName: String) -> (id: String, assetName: String) { (id, assetName) }

    @Test("A picture in either asset folder passes, and a missing, half-exported or empty one is refused by name")
    func missingPictures() throws {
        try withRepository(gaps: "") { root in
            #expect(try CatalogueArt.problems(items: [Self.item("dirk", "Item_dirk")], in: root).isEmpty)
            for name in ["Item_dirt", "Item_half", "Item_empty"] {
                let problems = try CatalogueArt.problems(items: [Self.item("dirk", name)], in: root)
                #expect(problems.map(\.description) == [
                    "item dirk: the picture \"\(name)\" is not in the app; check asset_name, export the picture, "
                        + "or (only with a reason) list the id in game/tests/Allowlists/catalogue-art-gaps.txt"
                ])
            }
        }
    }

    /// The boots' row names `Item_roadwarden_boots`, which does not exist: the
    /// phone draws them from the Roadwarden's own picture.
    @Test("An item the phone draws from another picture is judged on that picture")
    func drawnFromAnotherPicture() throws {
        try withRepository(gaps: "") { root in
            let problems = try CatalogueArt.problems(items: [Self.item("roadwarden_boots", "Item_roadwarden_boots")], in: root)
            #expect(problems.isEmpty, "\(problems)")
        }
    }

    @Test("A listed gap passes until its picture arrives, and the list names only real items, once each")
    func gapList() throws {
        try withRepository(gaps: "# waiting for art\nstew\n\n") { root in
            let problems = try CatalogueArt.problems(items: [Self.item("stew", "Item_stew")], in: root)
            #expect(problems.isEmpty, "\(problems)")
        }
        try withRepository(gaps: "dirk # done\nghost\nstew\nstew\n") { root in
            let items = [Self.item("dirk", "Item_dirk"), Self.item("stew", "Item_stew")]
            let problems = try CatalogueArt.problems(items: items, in: root)
            #expect(problems.map(\.description) == [
                "item dirk: the picture has arrived; delete the id from game/tests/Allowlists/catalogue-art-gaps.txt",
                "item ghost: game/tests/Allowlists/catalogue-art-gaps.txt lists the id, but it is not an item",
                "item stew: game/tests/Allowlists/catalogue-art-gaps.txt lists the id more than once"
            ])
        }
    }

    @Test("A folder without the app's pictures is an error, not a clean pass")
    func unreadableRepository() {
        let nowhere = FileManager.default.temporaryDirectory.appendingPathComponent("catalogue-art-\(UUID().uuidString)")
        #expect(throws: (any Error).self) { try CatalogueArt.problems(items: [], in: nowhere) }
    }
}
