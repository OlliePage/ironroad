import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Ironroad

/// PNG-encodes `image`, since `LoadedBake.pageImage` decodes from raw file
/// bytes, not a `CGImage` directly.
private func pngData(for image: CGImage) throws -> Data {
    let data = NSMutableData()
    let destination = try #require(
        CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    )
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

/// A solid `width` x `height` image, distinct sizes standing in for "page 0"
/// vs "page 1" without needing pixel-level colour inspection.
private func solidImage(width: Int, height: Int, red: CGFloat, green: CGFloat, blue: CGFloat) throws -> CGImage {
    let context = try #require(
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    )
    context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
}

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

/// A two-page fixture atlas: one loop clip, two sampled frames, the first's
/// sprite on page 0 and the second's on page 1 -- the shape a journey sheet
/// takes once it is too large for one GPU texture and the bake pipeline
/// pages it.
private enum AvatarAtlasPagedFixture {
    static let bakeID = "demo_fixture_paged"

    static let json = """
    {
      "schema": 1,
      "bake_id": "\(bakeID)",
      "appearance_key": "\(String(repeating: "0", count: 64))",
      "canvas": {"width": 16, "height": 32, "pixels_per_metre": 64, "elevation_deg": 20},
      "yaws_deg": [180],
      "ground_by_yaw": {"180": [8, 30]},
      "sockets_by_yaw": {"180": {}},
      "sheet": {"file": "sheet_0.png", "width": 16, "height": 32},
      "sheets": [
        {"file": "sheet_0.png", "width": 16, "height": 32},
        {"file": "sheet_1.png", "width": 16, "height": 32}
      ],
      "clips": [
        {
          "name": "idle_stand",
          "kind": "loop",
          "frames": 2,
          "fps": 30,
          "sampled_frames": [0, 1],
          "markers": {},
          "root_motion_z_m_per_cycle": 0.0,
          "frames_by_yaw": {
            "180": [
              {"frame": 0, "halo": null, "character": {"x": 0, "y": 0, "w": 16, "h": 32, "origin": [0, 0]}, "props": null},
              {"frame": 1, "halo": null, "character": {"x": 0, "y": 0, "w": 16, "h": 32, "origin": [0, 0], "page": 1}, "props": null}
            ]
          }
        }
      ]
    }
    """

    static func decode() throws -> BakeAtlas {
        try JSONDecoder().decode(BakeAtlas.self, from: Data(json.utf8))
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

    @Test("An atlas with no top-level sheets or per-rect page still works unchanged: sheets is [sheet], page is 0")
    func atlasWithoutPagingIsUnchanged() throws {
        let atlas = try AvatarAtlasFixture.decode()
        #expect(atlas.sheets == [atlas.sheet])
        let frames = atlas.frames(clip: "idle_stand", yaw: 180)
        for frame in frames {
            let rect = try #require(frame.character, "\(frame.frame)")
            #expect(rect.page == 0, "\(frame.frame)")
        }
    }

    @Test("An atlas with a top-level sheets array decodes both pages")
    func pagedAtlasDecodesBothSheets() throws {
        let atlas = try AvatarAtlasPagedFixture.decode()
        #expect(atlas.sheets.count == 2)
        #expect(atlas.sheets[0].file == "sheet_0.png")
        #expect(atlas.sheets[1].file == "sheet_1.png")
        // sheet (still required, unchanged) is page 0.
        #expect(atlas.sheet == atlas.sheets[0])
    }

    @Test("A rect with no page key is page 0; one with \"page\": 1 is page 1")
    func pagedAtlasRectsCarryTheirPage() throws {
        let atlas = try AvatarAtlasPagedFixture.decode()
        let frames = atlas.frames(clip: "idle_stand", yaw: 180)
        #expect(frames.count == 2)
        let frame0Rect = try #require(frames[0].character)
        let frame1Rect = try #require(frames[1].character)
        #expect(frame0Rect.page == 0)
        #expect(frame1Rect.page == 1)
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

/// Records which pages a `LoadedBake`'s `pageData` closure was actually
/// asked for, in order -- so a test can prove a page was decoded lazily
/// (only on the call that needed it) and never decoded a second time once
/// cached.
private final class PageRequestRecorder: @unchecked Sendable {
    private(set) var requestedPages: [Int] = []
    func record(_ page: Int) { requestedPages.append(page) }
}

@Suite("LoadedBake page loading")
struct LoadedBakePagingTests {
    @Test("A rect's page decodes from that page's own data, lazily and cached -- never decoding another page as a side effect")
    func pageDecodesLazilyAndIsCached() throws {
        let atlas = try AvatarAtlasPagedFixture.decode()
        // Distinct sizes stand in for "page 0" vs "page 1" so a decoded
        // image's dimensions alone prove which page's bytes it came from.
        let page0Data = try pngData(for: solidImage(width: 4, height: 4, red: 1, green: 0, blue: 0))
        let page1Data = try pngData(for: solidImage(width: 8, height: 8, red: 0, green: 0, blue: 1))
        let recorder = PageRequestRecorder()

        let bake = LoadedBake(atlas: atlas) { page in
            recorder.record(page)
            switch page {
            case 0: return page0Data
            case 1: return page1Data
            default: return nil
            }
        }

        // The second frame's rect is on page 1 (AvatarAtlasPagedFixture):
        // decoding it must read sheets[1]'s data, not sheets[0]'s, and must
        // not touch page 0 at all as a side effect.
        let frame1Rect = try #require(atlas.frames(clip: "idle_stand", yaw: 180)[1].character)
        #expect(frame1Rect.page == 1)
        let page1Image = try #require(try bake.pageImage(frame1Rect.page))
        #expect(page1Image.width == 8)
        #expect(page1Image.height == 8)
        #expect(recorder.requestedPages == [1], "decoding page 1 must never decode all pages up front")

        // Page 0 decodes separately, on its own first request.
        let page0Image = try #require(try bake.pageImage(0))
        #expect(page0Image.width == 4)
        #expect(page0Image.height == 4)
        #expect(recorder.requestedPages == [1, 0])

        // Repeat requests for either page hit the cache: pageData is not
        // called again for a page already decoded.
        _ = try bake.pageImage(0)
        _ = try bake.pageImage(1)
        #expect(recorder.requestedPages == [1, 0], "a cached page must not call pageData again")
    }

    @Test("An out-of-range page returns nil without ever calling pageData")
    func outOfRangePageNeverCallsPageData() throws {
        let atlas = try AvatarAtlasPagedFixture.decode() // 2 pages: indices 0 and 1
        let bake = LoadedBake(atlas: atlas) { page in
            Issue.record("pageData must not be called for out-of-range page \(page)")
            return nil
        }
        #expect(try bake.pageImage(2) == nil)
        #expect(try bake.pageImage(-1) == nil)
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
        // pageImage(0) decodes page 0 on demand (LoadedBake no longer
        // decodes any page eagerly); its size must match the sheet that
        // page's own atlas entry declares.
        let page0Sheet = loaded.atlas.sheets[0]
        let image = try #require(try loaded.pageImage(0))
        #expect(image.width == page0Sheet.width)
        #expect(image.height == page0Sheet.height)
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
