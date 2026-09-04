import CoreGraphics
import Foundation
import ImageIO

/// A decoded bake: the atlas plus its packed sprite sheet, ready to crop.
public struct LoadedBake: Sendable {
    public let atlas: BakeAtlas
    public let sheet: CGImage

    public init(atlas: BakeAtlas, sheet: CGImage) {
        self.atlas = atlas
        self.sheet = sheet
    }
}

/// The bundled index (`Bakes/index.json`): which bake ids exist, what
/// appearance and fingerprints each was baked from, and which one to show
/// when the live appearance key has no matching bake. Schema is this
/// implementation's own -- the design leaves `BundledBakeStore`'s on-disk
/// format unspecified beyond "reads `Bakes/index.json`".
public struct BakeIndex: Decodable, Sendable {
    public struct Entry: Decodable, Sendable {
        public let appearanceKey: String
        public let profileID: String
        public let bodyFingerprint: String
        public let clipsFingerprint: String
        public let wornFingerprints: [String: String]
        public let campFingerprints: [String: String]
        public let profileSHA256: String

        enum CodingKeys: String, CodingKey {
            case appearanceKey = "appearance_key"
            case profileID = "profile_id"
            case bodyFingerprint = "body_fingerprint"
            case clipsFingerprint = "clips_fingerprint"
            case wornFingerprints = "worn_fingerprints"
            case campFingerprints = "camp_fingerprints"
            case profileSHA256 = "profile_sha256"
        }
    }

    public let schema: Int
    public let defaultBakeID: String?
    public let bakes: [String: Entry]

    enum CodingKeys: String, CodingKey {
        case schema
        case defaultBakeID = "default_bake_id"
        case bakes
    }

    public init(schema: Int, defaultBakeID: String?, bakes: [String: Entry]) {
        self.schema = schema
        self.defaultBakeID = defaultBakeID
        self.bakes = bakes
    }

    public static let empty = BakeIndex(schema: 1, defaultBakeID: nil, bakes: [:])
}

public enum BakeStoreError: Error, Equatable {
    case sheetMissing(String)
    case sheetDecodeFailed(String)
}

/// Where the app gets bakes from. `BundledBakeStore` is the only
/// implementation for the demo (S2's server-side bake is out of scope, per
/// the design); a fetching store can conform later without touching the
/// views that consume `BakeStore`.
public protocol BakeStore: Sendable {
    func atlas(for bakeID: String) async throws -> LoadedBake?
    var defaultBakeID: String { get }
    var index: BakeIndex { get }
}

/// Reads bakes from a folder reference in the app bundle (`Apps/iOS/Resources/Bakes`
/// in `project.yml`, so each bake's directory structure -- `Bakes/<bake_id>/atlas.json`
/// and `.../sheet.png` -- survives into the bundle instead of being
/// flattened). Until plan A's bake pipeline lands real output, `Bakes/`
/// holds only `index.json` with an empty `bakes` map, so `atlas(for:)`
/// always returns `nil` and callers fall back to the pixel-art avatar.
public final class BundledBakeStore: BakeStore, @unchecked Sendable {
    public let index: BakeIndex
    private let bundle: Bundle
    // NSCache's own locking makes this safe to share; `LoadedBake` is a
    // value type so it is boxed in `CachedBake` to satisfy NSCache's
    // AnyObject value requirement.
    private let cache = NSCache<NSString, CachedBake>()

    public init(bundle: Bundle) {
        self.bundle = bundle
        if let url = bundle.url(forResource: "index", withExtension: "json", subdirectory: "Bakes"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(BakeIndex.self, from: data) {
            index = decoded
        } else {
            index = .empty
        }
    }

    public var defaultBakeID: String { index.defaultBakeID ?? "" }

    public func atlas(for bakeID: String) async throws -> LoadedBake? {
        guard !bakeID.isEmpty else { return nil }
        if let cached = cache.object(forKey: bakeID as NSString) {
            return cached.bake
        }
        guard let atlasURL = bundle.url(
            forResource: "atlas", withExtension: "json", subdirectory: "Bakes/\(bakeID)"
        ) else {
            return nil
        }

        let atlasData = try Data(contentsOf: atlasURL)
        let atlas = try JSONDecoder().decode(BakeAtlas.self, from: atlasData)

        let sheetFile = atlas.sheet.file as NSString
        guard let sheetURL = bundle.url(
            forResource: sheetFile.deletingPathExtension,
            withExtension: sheetFile.pathExtension,
            subdirectory: "Bakes/\(bakeID)"
        ) else {
            throw BakeStoreError.sheetMissing(bakeID)
        }
        let sheetData = try Data(contentsOf: sheetURL)
        guard let source = CGImageSourceCreateWithData(sheetData as CFData, nil),
              let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            throw BakeStoreError.sheetDecodeFailed(bakeID)
        }

        let bake = LoadedBake(atlas: atlas, sheet: sheet)
        cache.setObject(CachedBake(bake: bake), forKey: bakeID as NSString)
        return bake
    }
}

private final class CachedBake {
    let bake: LoadedBake
    init(bake: LoadedBake) { self.bake = bake }
}
