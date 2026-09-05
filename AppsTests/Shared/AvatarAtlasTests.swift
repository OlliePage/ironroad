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
              {"frame": 0, "halo": [109.0, 67.03907705096763], "character": {"x": 0, "y": 0, "w": 16, "h": 32, "origin": [0, 0]}, "props": null},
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

    @Test("stageScale fits a 1.80 m character into the stage from the atlas's pixels per metre")
    func stageScaleFitsStandingCharacter() {
        // 160 px/m: a standing character is 288 px; into a 106 pt stage with
        // 8 % headroom that is 97.52 pt, so 0.3386 pt per pixel. Before this,
        // the stage drew the sprite at scale 1: three times the stage.
        let scale = AvatarSpriteGeometry.stageScale(stageHeight: 106, pixelsPerMetre: 160)
        #expect(abs(scale - 0.3386) < 0.001)
        #expect(abs(CGFloat(1.80 * 160) * scale - 106 * 0.92) < 1e-6)
        // Journey pixels per metre into the same stage: proportionally larger.
        #expect(AvatarSpriteGeometry.stageScale(stageHeight: 106, pixelsPerMetre: 64) > scale * 2.4)
        #expect(AvatarSpriteGeometry.stageScale(stageHeight: 0, pixelsPerMetre: 160) == 1)
    }

    @Test("A frame's halo point decodes with fractional pixel coordinates, as the bake writes it")
    func haloDecodesFractional() throws {
        // The first real atlas from `python -m ironroad_bake bake` carried
        // `"halo": [109.0, 67.03907705096763]`; declared as `[Int]` the whole
        // atlas failed to decode and the app silently fell back to the
        // pixel-art figure. A fixture frame carries that exact pair now.
        let atlas = try AvatarAtlasFixture.decode()
        let frames = atlas.frames(clip: "idle_stand", yaw: 180)
        let halo = try #require(frames.first?.halo)
        #expect(halo.count == 2)
        #expect(halo[0] == 109.0)
        #expect(abs(halo[1] - 67.03907705096763) < 1e-9)
        #expect(frames[1].halo == nil)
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

    @Test("AvatarSpriteGeometry's offset accounts for the view's centre anchor, not just origin minus ground")
    func spriteGeometryPlacementArithmetic() throws {
        let atlas = try AvatarAtlasFixture.decode()
        let frame = try #require(atlas.frames(clip: "idle_stand", yaw: 180).first)
        let rect = try #require(frame.character)
        let ground = try #require(atlas.ground(yaw: 180))

        let placement = AvatarSpriteGeometry.placement(
            rect: rect, groundX: ground.x, groundY: ground.y, scale: 1
        )
        // rect.origin == [0, 0], rect.w/h == 16/32, ground == (16, 60):
        // offset = (origin - ground + size/2) * scale -- the `+ size/2` is
        // the correction for AvatarSpriteView's `.frame` + `.position()`
        // being centre-anchored, not top-left-anchored.
        #expect(placement.offset == CGPoint(x: -8, y: -44))
        #expect(placement.size == CGSize(width: 16, height: 32))

        let scaled = AvatarSpriteGeometry.placement(
            rect: rect, groundX: ground.x, groundY: ground.y, scale: 2
        )
        #expect(scaled.offset == CGPoint(x: -16, y: -88))
        #expect(scaled.size == CGSize(width: 32, height: 64))
    }

    @Test("The ground point lands exactly at the marker's view position, for any target position, rect or scale")
    func spriteGeometryGroundLandsAtViewPosition() throws {
        // AvatarSpriteView composes `.frame(placement.size).offset(placement.offset)`
        // and its caller then applies `.position(x:y:)`. SwiftUI's `.position()`
        // centres the (already-offset) view's frame at that point, so a
        // point at local coordinate L (measured from the frame's top-left)
        // lands on screen at `target - size/2 + L`; `.offset()` then adds
        // `placement.offset` on top of that. This reproduces exactly that
        // arithmetic and checks the atlas's ground point always lands
        // exactly on `target`, for several rects, scales and targets --
        // not just that the raw numbers match one hand-picked case.
        let atlas = try AvatarAtlasFixture.decode()
        let ground = try #require(atlas.ground(yaw: 180))
        let rects = try atlas.frames(clip: "idle_stand", yaw: 180).map { try #require($0.character) }
        #expect(rects.count > 1) // exercise more than one origin

        for rect in rects {
            for scale: CGFloat in [1, 2, 0.5] {
                let placement = AvatarSpriteGeometry.placement(
                    rect: rect, groundX: ground.x, groundY: ground.y, scale: scale
                )
                let localGroundX = (ground.x - rect.originX) * Double(scale)
                let localGroundY = (ground.y - rect.originY) * Double(scale)

                for target in [CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 340), CGPoint(x: -50, y: 12)] {
                    let screenX = target.x - placement.size.width / 2 + localGroundX + placement.offset.x
                    let screenY = target.y - placement.size.height / 2 + localGroundY + placement.offset.y
                    #expect(abs(screenX - target.x) < 0.0001, "\(rect) scale \(scale) target \(target)")
                    #expect(abs(screenY - target.y) < 0.0001, "\(rect) scale \(scale) target \(target)")
                }
            }
        }
    }
}

@Suite("Bundled bake store")
struct BundledBakeStoreTests {
    // This test's bundle is the xctest bundle, not Ironroad.app -- it has no
    // Bakes/index.json of its own, which is exactly the case this checks:
    // BundledBakeStore falls back to an empty index rather than crashing
    // when the resource is missing (the same shape the app target is in
    // today, since plan A has not produced real bakes yet).
    @Test("The app bundle's default bake decodes end to end: index, atlas and sheet")
    func bundledDefaultBakeDecodes() async throws {
        // The one test that exercises the real bundled bakes rather than a
        // hand-made fixture. It exists because the first real atlas failed
        // to decode (a fractional halo coordinate declared as Int) and the
        // app fell back to the pixel-art figure with no visible error.
        let store = BundledBakeStore(bundle: .main)
        #expect(store.index.bakes.count >= 3, "index.json decoded \(store.index.bakes.count) bakes")
        let id = store.defaultBakeID
        #expect(!id.isEmpty)
        #expect(store.index.bakes[id] != nil)
        // `try` here surfaces the store's exact error in the failure message.
        let loaded = try #require(try await store.atlas(for: id))
        #expect(loaded.atlas.bakeID == id)
        #expect(loaded.atlas.clip(named: "idle_stand") != nil)
        #expect(loaded.sheet.width == loaded.atlas.sheet.width)
        #expect(loaded.sheet.height == loaded.atlas.sheet.height)
    }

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
