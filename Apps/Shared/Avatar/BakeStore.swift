import CoreGraphics
import Foundation
import ImageIO
import IronroadCore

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

    /// The bake id, among entries for `profileID`, whose own recorded
    /// fingerprints recompute -- via `BakeID.bakeID`, with `key` substituted
    /// for the entry's own `appearanceKey` -- to exactly its own dictionary
    /// key. This is the design's actual bake selection: it goes through the
    /// same §9.5 definition the bake pipeline used to name the bake, rather
    /// than trusting a separately-stored `appearance_key` field to still be
    /// consistent with it. `wornFingerprints`/`campFingerprints` are stored
    /// as maps (slot/prop id -> fingerprint); the fixed §2.8 slot order and
    /// `BakeID.campPropOrder` are imposed here since `bake_id` is
    /// order-sensitive and a `[String: String]` has none.
    public func matchingBakeID(forKey key: String, profileID: String) -> String? {
        for (bakeID, entry) in bakes where entry.profileID == profileID {
            let wornFingerprints = AppearanceKey.slotOrder.compactMap { entry.wornFingerprints[$0] }
            let campFingerprints = BakeID.campPropOrder.compactMap { entry.campFingerprints[$0] }
            let computed = BakeID.bakeID(
                key: key,
                profileSHA256: entry.profileSHA256,
                bodyFingerprint: entry.bodyFingerprint,
                clipsFingerprint: entry.clipsFingerprint,
                wornFingerprints: wornFingerprints,
                campFingerprints: campFingerprints
            )
            if computed == bakeID {
                return bakeID
            }
        }
        return nil
    }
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

    /// Reads `Bakes/index.json` from `bundle`'s `Bakes` folder reference, if
    /// present.
    public convenience init(bundle: Bundle, onIndexDecodeError: ((Error) -> Void)? = nil) {
        let url = bundle.url(forResource: "index", withExtension: "json", subdirectory: "Bakes")
        let data = url.flatMap { try? Data(contentsOf: $0) }
        self.init(bundle: bundle, indexData: data, onIndexDecodeError: onIndexDecodeError)
    }

    /// Decodes `indexData` directly (`nil` when there is no `Bakes/index.json`
    /// at all, e.g. a bundle without a `Bakes` folder -- not an error, since
    /// that is the shape of every test and app bundle until plan A's bake
    /// pipeline produces real output). A malformed `indexData` is reported
    /// through `onIndexDecodeError` -- or, absent a caller-supplied one,
    /// printed in DEBUG builds -- rather than swallowed by a silent `try?`;
    /// either way the store falls back to an empty index so a bad
    /// `index.json` degrades to the pixel-art avatar instead of crashing.
    public init(bundle: Bundle, indexData: Data?, onIndexDecodeError: ((Error) -> Void)? = nil) {
        self.bundle = bundle
        guard let indexData else {
            index = .empty
            return
        }
        do {
            index = try JSONDecoder().decode(BakeIndex.self, from: indexData)
        } catch {
            if let onIndexDecodeError {
                onIndexDecodeError(error)
            } else {
                #if DEBUG
                    print("BundledBakeStore: failed to decode Bakes/index.json: \(error)")
                #endif
            }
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
