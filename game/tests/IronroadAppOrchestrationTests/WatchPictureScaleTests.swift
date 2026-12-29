import Foundation
import Testing

/// A Watch's screen has two pixels to the point, and its app is built without the pictures for three. One that comes
/// at 3x only is not there at all, and the page has a hole where it should be, as TRAIN's cell had.
@Suite("Pictures the Watch can draw")
struct WatchPictureScaleTests {
    private struct Catalogue: Decodable {
        struct Picture: Decodable { let filename: String?, scale: String? }
        let images: [Picture]
    }

    /// Only the iPhone's map draws it.
    private static let phoneOnly: Set = ["WorldMapAvatar"]

    @Test("Every picture the Watch's app is built with has one at 1x or 2x")
    func scales() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var read = 0, missing: [String] = []
        // `project.yml` builds the Watch's app from these three.
        for folder in ["app/sources/Shared", "app/sources/watchOS", "app/sources/WatchComplicationSupport"] {
            let files = try #require(FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil))
            for case let set as URL in files where set.pathExtension == "imageset" {
                let pictures = try JSONDecoder().decode(Catalogue.self, from: Data(contentsOf: set.appendingPathComponent("Contents.json"))).images
                let name = set.deletingPathExtension().lastPathComponent
                read += 1
                if !pictures.contains(where: { $0.filename != nil && $0.scale != "3x" }), !Self.phoneOnly.contains(name) { missing.append(name) }
            }
        }
        #expect(read > 300)
        #expect(missing.isEmpty)
    }
}
