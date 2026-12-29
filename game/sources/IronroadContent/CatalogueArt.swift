import Foundation
import IronroadCore

/// Looks for the picture each item is drawn with in the asset folders the
/// apps are built from. `ironroad-content check` runs it on the rows and
/// `CatalogueArtTests` on the compiled catalogue, so a missing picture is
/// refused in both places with the same words.
///
/// Every path is relative to the repository root, like
/// `ContentFile.defaultPath`.
public enum CatalogueArt {
    /// Pictures sit at any depth (the Barbell is at the folder's own root,
    /// the rest under `Items`).
    public static let assetFolders = ["app/sources/Shared/SkillAssets.xcassets", "app/sources/iOS/RoadwardenAssets.xcassets"]

    /// The items with no picture yet.
    public static let gapListPath = "game/tests/Allowlists/catalogue-art-gaps.txt"

    /// Mirrors the special cases in `ItemArtworkAsset.name(for:imageExists:)`
    /// (`app/sources/Shared/ItemArtwork.swift`), which draws these items from a
    /// different picture than their row's `asset_name`. The scan checks what
    /// the app actually draws, so a change there must change this too.
    public static let drawnInsteadOfRowName: [String: String] = [
        "ironbound_barbell": "EquipmentIronboundBarbell",
        "roadwarden_boots": "RoadwardenBoots",
        "lamp_lesser": "RoadwardenLampLesser",
        "lamp_standard": "RoadwardenLampStandard",
        "lamp_greater": "RoadwardenLampGreater",
        "lamp_radiant": "RoadwardenLampRadiant"
    ]

    /// An item whose picture is missing, unless it is a listed gap, and a
    /// gap that no longer is one. Throws when the folders or the list cannot
    /// be read, which must not look like a clean pass.
    public static func problems(items: [(id: String, assetName: String)], in repository: URL) throws -> [ContentProblem] {
        let pictures = try drawableImageSets(in: repository)
        let listed = try listedEntries(in: repository.appendingPathComponent(gapListPath))
        var problems: [ContentProblem] = []
        func report(_ id: String, _ message: String) {
            problems.append(ContentProblem(table: "item", row: id, message: message))
        }
        for item in items {
            let name = drawnInsteadOfRowName[item.id] ?? item.assetName
            switch (pictures.contains(name), listed.contains(item.id)) {
            case (false, false):
                report(item.id, "the picture \"\(name)\" is not in the app; check asset_name, export the picture, "
                    + "or (only with a reason) list the id in \(gapListPath)")
            case (true, true):
                report(item.id, "the picture has arrived; delete the id from \(gapListPath)")
            default:
                break
            }
        }
        let known = Set(items.map(\.id))
        for id in Set(listed).sorted() {
            if !known.contains(id) {
                report(id, "\(gapListPath) lists the id, but it is not an item")
            }
            if listed.filter({ $0 == id }).count > 1 {
                report(id, "\(gapListPath) lists the id more than once")
            }
        }
        return problems
    }

    /// Every imageset whose `Contents.json` names at least one image, each
    /// present beside it: an empty or half-exported set draws nothing.
    public static func drawableImageSets(in repository: URL) throws -> Set<String> {
        var names: Set<String> = []
        for path in assetFolders {
            let folder = repository.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: folder.path),
                  let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
            else { throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: folder.path]) }
            for case let set as URL in files where set.pathExtension == "imageset" {
                let data = try Data(contentsOf: set.appendingPathComponent("Contents.json"))
                let images = try JSONDecoder().decode(ImageSetContents.self, from: data).images.compactMap(\.filename)
                let present = images.allSatisfy {
                    FileManager.default.fileExists(atPath: set.appendingPathComponent($0).path)
                }
                if !images.isEmpty && present {
                    names.insert(set.deletingPathExtension().lastPathComponent)
                }
            }
        }
        return names
    }

    /// One entry per line; blank lines and `#` comments ignored.
    public static func listedEntries(in url: URL) throws -> [String] {
        try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                let uncommented = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
                return uncommented.trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
    }

    private struct ImageSetContents: Decodable {
        struct Entry: Decodable { let filename: String? }
        let images: [Entry]
    }
}
