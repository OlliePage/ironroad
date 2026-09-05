import Foundation

/// Schema 1 of the bake atlas, exactly as
/// `docs/superpowers/specs/2026-09-04-avatar-demo-path-design.md`'s
/// "Atlas format, schema 1" section shows it: one JSON file per bake id,
/// alongside its packed sprite sheet PNG.
///
/// Sprite rectangles (`SpriteRect.x/y/w/h`) are in sheet pixels; `origin` is
/// the crop's top-left corner in *canvas* pixels, and `groundByYaw[yaw]` is
/// the root's canvas-pixel projection for that yaw -- the point that must
/// land on the character's map position. `AvatarSpriteGeometry` (in
/// `AvatarSpriteView.swift`) turns those two into a view offset.
public struct BakeAtlas: Decodable, Sendable {
    public struct Canvas: Decodable, Sendable {
        public let width: Int
        public let height: Int
        public let pixelsPerMetre: Double
        public let elevationDeg: Double

        enum CodingKeys: String, CodingKey {
            case width, height
            case pixelsPerMetre = "pixels_per_metre"
            case elevationDeg = "elevation_deg"
        }
    }

    public struct Sheet: Decodable, Sendable, Equatable {
        public let file: String
        public let width: Int
        public let height: Int
    }

    /// One sprite's crop rectangle in sheet pixels, plus where that crop
    /// sat in the render canvas before cropping (`origin`).
    public struct SpriteRect: Decodable, Sendable, Equatable {
        public let x: Int
        public let y: Int
        public let w: Int
        public let h: Int
        public let origin: [Int]
        private let rawPage: Int?

        public var originX: Double { origin.first.map(Double.init) ?? 0 }
        public var originY: Double { origin.count > 1 ? Double(origin[1]) : 0 }
        /// Which of `BakeAtlas.sheets` this rect crops from. Journey sheets
        /// can be up to 2048 x 56784 px -- beyond the 16384 px GPU texture
        /// limit and up to ~465 MB decoded -- so the bake pipeline pages
        /// them; a rect with no `"page"` key (every atlas before paging)
        /// means page 0, the sheet such an atlas already has.
        public var page: Int { rawPage ?? 0 }

        enum CodingKeys: String, CodingKey {
            case x, y, w, h, origin
            case rawPage = "page"
        }
    }

    public struct Frame: Decodable, Sendable {
        public let frame: Int
        /// `socket_halo` projected into canvas pixels, fractional: the bake
        /// writes `[109.0, 67.039…]`, and JSONDecoder refuses a fractional
        /// number as `Int`, which made every real atlas fail to decode.
        public let halo: [Double]?
        public let character: SpriteRect?
        public let props: SpriteRect?
    }

    public struct Clip: Decodable, Sendable {
        public let name: String
        public let kind: String
        public let frames: Int
        public let fps: Int
        public let sampledFrames: [Int]
        public let markers: [String: Int]
        public let rootMotionZMPerCycle: Double
        public let framesByYaw: [String: [Frame]]

        public var isLoop: Bool { kind == "loop" }

        enum CodingKeys: String, CodingKey {
            case name, kind, frames, fps
            case sampledFrames = "sampled_frames"
            case markers
            case rootMotionZMPerCycle = "root_motion_z_m_per_cycle"
            case framesByYaw = "frames_by_yaw"
        }
    }

    public let schema: Int
    public let bakeID: String
    public let appearanceKey: String
    public let canvas: Canvas
    public let yawsDeg: [Int]
    public let groundByYaw: [String: [Double]]
    public let socketsByYaw: [String: [String: [Double]]]
    public let sheet: Sheet
    private let rawSheets: [Sheet]?
    public let clips: [Clip]

    enum CodingKeys: String, CodingKey {
        case schema
        case bakeID = "bake_id"
        case appearanceKey = "appearance_key"
        case canvas
        case yawsDeg = "yaws_deg"
        case groundByYaw = "ground_by_yaw"
        case socketsByYaw = "sockets_by_yaw"
        case sheet
        case rawSheets = "sheets"
        case clips
    }

    /// Every page's sheet, in page order (`sheets[rect.page]` is the sheet a
    /// rect crops from). From the top-level `"sheets"` array when a bake is
    /// paged; otherwise `[sheet]` -- the single sheet every pre-paging atlas
    /// already has is page 0, and this stays exactly as it was for one.
    public var sheets: [Sheet] { rawSheets ?? [sheet] }

    public func clip(named name: String) -> Clip? {
        clips.first { $0.name == name }
    }

    /// The sampled frames of `clip` at the yaw nearest `yawDegrees`, or `[]`
    /// if `clip` does not exist.
    public func frames(clip name: String, yaw: Int) -> [Frame] {
        clip(named: name)?.framesByYaw[String(yaw)] ?? []
    }

    /// The ground point (canvas pixels) for `yaw`, or `nil` if `yaw` is not
    /// one of `yawsDeg`.
    public func ground(yaw: Int) -> (x: Double, y: Double)? {
        guard let pair = groundByYaw[String(yaw)], pair.count == 2 else { return nil }
        return (pair[0], pair[1])
    }

    /// The atlas yaw closest to `degrees` (shortest angular distance, wrapping
    /// at 360°); `0` if the atlas has no yaws at all (should not happen for a
    /// real bake, but this never crashes on one that is malformed).
    public func nearestYaw(toDegrees degrees: Double) -> Int {
        Self.nearestYaw(in: yawsDeg, toDegrees: degrees)
    }

    public static func nearestYaw(in yawsDeg: [Int], toDegrees degrees: Double) -> Int {
        guard !yawsDeg.isEmpty else { return 0 }
        let normalized = degrees.truncatingRemainder(dividingBy: 360)
        let target = normalized < 0 ? normalized + 360 : normalized
        return yawsDeg.min { angularDistance(Double($0), target) < angularDistance(Double($1), target) }
            ?? yawsDeg[0]
    }

    private static func angularDistance(_ a: Double, _ b: Double) -> Double {
        let diff = abs(a - b).truncatingRemainder(dividingBy: 360)
        return min(diff, 360 - diff)
    }
}
