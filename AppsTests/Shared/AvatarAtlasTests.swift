import CoreGraphics
import Foundation
import Testing

@testable import Ironroad

/// A hand-made, four-sprite fixture atlas -- one `loop` clip, one yaw, four
/// sampled frames packed into a 2x2 grid -- small enough to write and check
/// by hand rather than depending on plan A's real bake output, which does
/// not exist yet. Both the atlas JSON and the sheet image are built in code
/// here rather than committed as fixture files, so nothing about this test
/// depends on how Xcode bundles test resources.
private enum AvatarAtlasFixture {
    static let bakeID = "demo_fixture"
    static let sheetWidth = 32
    static let sheetHeight = 64
    static let spriteWidth = 16
    static let spriteHeight = 32

    static let json = """
    {
      "schema": 1,
      "bake_id": "\(bakeID)",
      "appearance_key": "\(String(repeating: "0", count: 64))",
      "canvas": {"width": 32, "height": 64, "pixels_per_metre": 64, "elevation_deg": 20},
      "yaws_deg": [180, 0],
      "ground_by_yaw": {"180": [16, 60], "0": [16, 60]},
      "sockets_by_yaw": {"180": {}, "0": {}},
      "sheet": {"file": "sheet.png", "width": \(sheetWidth), "height": \(sheetHeight)},
      "clips": [
        {
          "name": "idle_stand",
          "kind": "loop",
          "frames": 120,
          "fps": 30,
          "sampled_frames": [0, 30, 60, 90],
          "markers": {},
          "root_motion_z_m_per_cycle": 0.0,
          "frames_by_yaw": {
            "180": [
              {"frame": 0, "halo": null, "character": {"x": 0, "y": 0, "w": 16, "h": 32, "origin": [0, 0]}, "props": null},
              {"frame": 30, "halo": null, "character": {"x": 16, "y": 0, "w": 16, "h": 32, "origin": [16, 0]}, "props": null},
              {"frame": 60, "halo": null, "character": {"x": 0, "y": 32, "w": 16, "h": 32, "origin": [0, 32]}, "props": null},
              {"frame": 90, "halo": null, "character": {"x": 16, "y": 32, "w": 16, "h": 32, "origin": [16, 32]}, "props": null}
            ]
          }
        },
        {
          "name": "sit_down",
          "kind": "once",
          "frames": 45,
          "fps": 30,
          "sampled_frames": [0, 22, 44],
          "markers": {},
          "root_motion_z_m_per_cycle": 0.0,
          "frames_by_yaw": {
            "180": [
              {"frame": 0, "halo": null, "character": {"x": 0, "y": 0, "w": 16, "h": 32, "origin": [0, 0]}, "props": null},
              {"frame": 22, "halo": null, "character": {"x": 16, "y": 0, "w": 16, "h": 32, "origin": [16, 0]}, "props": null},
              {"frame": 44, "halo": null, "character": {"x": 0, "y": 32, "w": 16, "h": 32, "origin": [0, 32]}, "props": null}
            ]
          }
        }
      ]
    }
    """

    static func decode() throws -> BakeAtlas {
        try JSONDecoder().decode(BakeAtlas.self, from: Data(json.utf8))
    }

    /// A 32x64 sheet with four distinctly-coloured 16x32 quadrants, matching
    /// `idle_stand`'s four sprite rects above.
    static func drawSheet() throws -> CGImage {
        let colourSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(
            CGContext(
                data: nil,
                width: sheetWidth,
                height: sheetHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colourSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        let quadrants: [(CGRect, CGColor)] = [
            (CGRect(x: 0, y: 32, width: 16, height: 32), CGColor(red: 1, green: 0, blue: 0, alpha: 1)),
            (CGRect(x: 16, y: 32, width: 16, height: 32), CGColor(red: 0, green: 1, blue: 0, alpha: 1)),
            (CGRect(x: 0, y: 0, width: 16, height: 32), CGColor(red: 0, green: 0, blue: 1, alpha: 1)),
            (CGRect(x: 16, y: 0, width: 16, height: 32), CGColor(red: 1, green: 1, blue: 0, alpha: 1))
        ]
        for (rect, colour) in quadrants {
            context.setFillColor(colour)
            context.fill(rect)
        }
        return try #require(context.makeImage())
    }
}

@Suite("Bake atlas")
struct AvatarAtlasTests {
    @Test("Decodes schema 1 and finds the fixture's clips")
    func decodesClips() throws {
        let atlas = try AvatarAtlasFixture.decode()
        #expect(atlas.schema == 1)
        #expect(atlas.bakeID == AvatarAtlasFixture.bakeID)
        #expect(atlas.clip(named: "idle_stand") != nil)
        #expect(atlas.clip(named: "sit_down") != nil)
        #expect(atlas.clip(named: "no_such_clip") == nil)
        #expect(atlas.clip(named: "idle_stand")?.isLoop == true)
        #expect(atlas.clip(named: "sit_down")?.isLoop == false)
    }

    @Test("frames(clip:yaw:) returns the sampled frames at that yaw")
    func framesLookup() throws {
        let atlas = try AvatarAtlasFixture.decode()
        let frames = atlas.frames(clip: "idle_stand", yaw: 180)
        #expect(frames.count == 4)
        #expect(frames.map(\.frame) == [0, 30, 60, 90])
        #expect(atlas.frames(clip: "idle_stand", yaw: 999).isEmpty)
        #expect(atlas.frames(clip: "missing", yaw: 180).isEmpty)
    }

    @Test("ground(yaw:) reads the atlas's ground_by_yaw pair")
    func groundLookup() throws {
        let atlas = try AvatarAtlasFixture.decode()
        let ground = try #require(atlas.ground(yaw: 180))
        #expect(ground.x == 16)
        #expect(ground.y == 60)
        #expect(atlas.ground(yaw: 999) == nil)
    }

    @Test("nearestYaw picks the closer of the fixture's two yaws")
    func nearestYaw() throws {
        let atlas = try AvatarAtlasFixture.decode()
        #expect(atlas.nearestYaw(toDegrees: 10) == 0)
        #expect(atlas.nearestYaw(toDegrees: 170) == 180)
        #expect(atlas.nearestYaw(toDegrees: -10) == 0) // wraps to 350
        #expect(atlas.nearestYaw(toDegrees: 350) == 0)
    }

    @Test("The sheet draws four distinctly-coloured quadrants")
    func sheetDrawsFourQuadrants() throws {
        let sheet = try AvatarAtlasFixture.drawSheet()
        #expect(sheet.width == AvatarAtlasFixture.sheetWidth)
        #expect(sheet.height == AvatarAtlasFixture.sheetHeight)
        let atlas = try AvatarAtlasFixture.decode()
        let frames = atlas.frames(clip: "idle_stand", yaw: 180)
        for frame in frames {
            let rect = try #require(frame.character)
            let cropRect = CGRect(x: rect.x, y: rect.y, width: rect.w, height: rect.h)
            #expect(sheet.cropping(to: cropRect) != nil, "\(frame.frame)")
        }
    }

    @Test("AvatarSpriteGeometry places a sprite so its ground point lands at the view origin")
    func spriteGeometryPlacement() throws {
        let atlas = try AvatarAtlasFixture.decode()
        let frame = try #require(atlas.frames(clip: "idle_stand", yaw: 180).first)
        let rect = try #require(frame.character)
        let ground = try #require(atlas.ground(yaw: 180))

        let placement = AvatarSpriteGeometry.placement(
            rect: rect, groundX: ground.x, groundY: ground.y, scale: 1
        )
        // rect.origin == [0, 0], ground == (16, 60); offset = (origin - ground) * scale.
        #expect(placement.offset == CGPoint(x: -16, y: -60))
        #expect(placement.size == CGSize(width: 16, height: 32))

        let scaled = AvatarSpriteGeometry.placement(
            rect: rect, groundX: ground.x, groundY: ground.y, scale: 2
        )
        #expect(scaled.offset == CGPoint(x: -32, y: -120))
        #expect(scaled.size == CGSize(width: 32, height: 64))
    }
}

@Suite("Bundled bake store")
struct BundledBakeStoreTests {
    // This test's bundle is the xctest bundle, not Ironroad.app -- it has no
    // Bakes/index.json of its own, which is exactly the case this checks:
    // BundledBakeStore falls back to an empty index rather than crashing
    // when the resource is missing (the same shape the app target is in
    // today, since plan A has not produced real bakes yet).
    @Test("A bundle with no Bakes/index.json falls back to an empty index")
    func missingIndexFallsBackToEmpty() async throws {
        let store = BundledBakeStore(bundle: Bundle(for: BundledBakeStoreProbe.self))
        #expect(store.defaultBakeID.isEmpty)
        #expect(try await store.atlas(for: "anything") == nil)
        #expect(try await store.atlas(for: "") == nil)
    }
}

/// A class purely so `Bundle(for:)` can resolve the test bundle -- Swift
/// Testing has no XCTestCase to hang this off.
private final class BundledBakeStoreProbe {}
