import CryptoKit
import IronroadCore
import UIKit
import XCTest

@testable import Ironroad

final class OwnBodyArtTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// The stand-in's own daylight is given as a body, so the nine lights made from it have to be the nine that were painted.
    func testRestingBodyIsLitAsTheRoadIs() throws {
        for name in ["RestRoadTallSitting", "RestRoadTallStanding", "RestRoadWideSitting", "RestRoadWideStanding"] {
            let standIn = art([:]).figure(name, of: OwnBody(levels: [:]))
            XCTAssertEqual([standIn.drawings.count, Int(standIn.margin)], [9, 0])
            let day = standIn.drawings[8], size = CGSize(width: day.size.width + 24, height: day.size.height + 12)
            try write(sheet(size) { day.draw(at: CGPoint(x: 12, y: 12)) }, "\(name)/figure.png")
            let own = art([name: [.init(name: "figure")]]).figure(name, of: OwnBody(levels: [:]))
            XCTAssertEqual([own.drawings.count, Int(own.margin)], [9, 12])
            for (made, painted) in zip(own.drawings, standIn.drawings) {
                let inside = try XCTUnwrap(made.cgImage?.cropping(to: CGRect(origin: CGPoint(x: 12, y: 12), size: day.size)))
                // Red cannot go over 255, so by day the brightest skin is a little less red than it was painted from.
                let off = zip(zip(try pixels(inside), try pixels(XCTUnwrap(painted.cgImage))), try pixels(XCTUnwrap(day.cgImage))).filter { pair, day in
                    abs(Int(pair.0) - Int(pair.1)) > (day == 255 ? 9 : 3)
                }
                XCTAssertEqual(off.count, 0, name)
            }
        }
    }

    func testLayersLieOneOverAnother() throws {
        try write(paused(.red, height: 68), "TrainRunPaused/body.png")
        try write(paused(.blue, height: 10), "TrainRunPaused/hat-leather_hood.png")
        let art = art(["TrainRunPaused": [.init(name: "body"), .init(name: "hat", slot: .head, items: ["leather_hood"])]])
        let bare = try pixels(XCTUnwrap(art.sheet("TrainRunPaused", of: OwnBody(levels: [:]))))
        let dressed = try pixels(XCTUnwrap(art.sheet("TrainRunPaused", of: OwnBody(levels: [:], worn: [.head: "leather_hood"]))))
        XCTAssertEqual(Array(bare[0..<4]), [255, 0, 0, 255])
        XCTAssertEqual(Array(dressed[0..<4]), [0, 0, 255, 255])
        XCTAssertEqual(Array(dressed.suffix(4)), [255, 0, 0, 255])
    }

    func testDownloadedLayerReplacesTheCompleteBundledFigure() async throws {
        let pose = "TrainRunPaused"
        let body = OwnBody(levels: [.chest: 80], worn: [.head: "leather_hood"])
        let fixture = try wardrobeFixture(pose)
        let cache = try WardrobeCache(local: folder, player: "alice", root: fixture.cacheRoot)
        let ready = WardrobeReady(scope: "alice", body: body, cache: cache)

        let initial = await ready.figure(pose, using: fixture.art)
        XCTAssertNil(initial)
        let base = fixture.art.figure(pose, of: body)
        let frame = try XCTUnwrap(base.drawings.first)
        XCTAssertEqual(frame.size, CGSize(width: 96, height: 68))
        XCTAssertEqual(base.margin, 12)
        XCTAssertEqual(Array(try pixels(XCTUnwrap(frame.cgImage)).prefix(4)), [255, 0, 0, 255])

        try await cache.prepare([pose], of: body) { _ in fixture.hat }
        let downloaded = await ready.figure(pose, using: fixture.art)
        let dressed = try XCTUnwrap(downloaded)
        let dressedFrame = try XCTUnwrap(dressed.drawings.first)
        XCTAssertEqual(dressedFrame.size, frame.size)
        XCTAssertEqual(dressed.margin, base.margin)
        let actual = try pixels(XCTUnwrap(dressedFrame.cgImage))
        XCTAssertEqual(Array(actual.prefix(4)), [0, 0, 255, 255])
        XCTAssertEqual(Array(actual.suffix(4)), [255, 0, 0, 255])
    }

    func testPreparedWardrobeIsOfflineAndAccountScoped() async throws {
        let pose = "TrainRunPaused"
        let body = OwnBody(levels: [:], worn: [.head: "leather_hood"])
        let fixture = try wardrobeFixture(pose)
        let alice = try WardrobeCache(local: folder, player: "alice", root: fixture.cacheRoot)
        try await alice.prepare([pose], of: body) { _ in fixture.hat }

        let reopened = try WardrobeCache(local: folder, player: "alice", root: fixture.cacheRoot)
        try await reopened.prepare([pose], of: body)
        let aliceReady = WardrobeReady(scope: "alice", body: body, cache: reopened)
        let offline = await aliceReady.figure(pose, using: fixture.art)
        XCTAssertNotNil(offline)
        XCTAssertTrue(aliceReady.matches(scope: "alice", body: body))
        XCTAssertFalse(aliceReady.matches(scope: "bob", body: body))
        XCTAssertFalse(aliceReady.matches(scope: "alice", body: body.withoutClothing))

        let bob = try WardrobeCache(local: folder, player: "bob", root: fixture.cacheRoot)
        let bobReady = WardrobeReady(scope: "bob", body: body, cache: bob)
        let unprepared = await bobReady.figure(pose, using: fixture.art)
        XCTAssertNil(unprepared)

        let suite = "wardrobe-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        reopened.stopWrites()
        XCTAssertTrue(PlayerTraces(folder: fixture.cacheRoot, defaults: defaults).clear("alice"))
        do {
            try await reopened.prepare([pose], of: body) { _ in fixture.hat }
            XCTFail("A signed-out player's cache must stay closed")
        } catch WardrobeCache.Fault.retired {}
        let afterSignOut = await aliceReady.figure(pose, using: fixture.art)
        XCTAssertNil(afterSignOut)
    }

    private struct WardrobeFixture: Sendable {
        let art: OwnBodyArt
        let hat: Data
        let cacheRoot: URL
    }

    private func wardrobeFixture(_ pose: String) throws -> WardrobeFixture {
        let local = folder.appendingPathComponent("own-body", isDirectory: true)
        let poseFolder = local.appendingPathComponent(pose, isDirectory: true)
        try FileManager.default.createDirectory(at: poseFolder, withIntermediateDirectories: true)
        let book = BodyArtBook(pictures: [pose: [
            .init(name: "body", skills: [.chest], stages: [1, 20]),
            .init(name: "hat", slot: .head, items: ["leather_hood"]),
        ]])
        let raw = try JSONEncoder().encode(book)
        try raw.write(to: local.appendingPathComponent("book.json"))
        let lean = try XCTUnwrap(UIImage(cgImage: paused(.green, height: 68)).pngData())
        let grown = try XCTUnwrap(UIImage(cgImage: paused(.red, height: 68)).pngData())
        let hat = try XCTUnwrap(UIImage(cgImage: paused(.blue, height: 10)).pngData())
        try lean.write(to: poseFolder.appendingPathComponent("body-01.png"))
        try grown.write(to: poseFolder.appendingPathComponent("body-20.png"))

        func digest(_ data: Data) -> String {
            CryptoKit.SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
        let files: [String: [String: Any]] = [
            "\(pose)/body-01.png": ["bytes": lean.count, "sha256": digest(lean)],
            "\(pose)/body-20.png": ["bytes": grown.count, "sha256": digest(grown)],
            "\(pose)/hat-leather_hood.png": ["bytes": hat.count, "sha256": digest(hat), "item": "leather_hood"],
        ]
        try JSONSerialization.data(withJSONObject: ["schema": 1, "bookSHA256": digest(raw), "files": files])
            .write(to: folder.appendingPathComponent("wardrobe.json"))
        return WardrobeFixture(art: OwnBodyArt(folder: local, baseOnly: true), hat: hat, cacheRoot: folder.appendingPathComponent("cache"))
    }

    func testRestKeepsDetailBeforeAndAfterReadingSkills() throws {
        let loaded = OwnBody(levels: [.chest: 99, .back: 99], worn: [.head: "plate_helm", .body: "plate_cuirass"])
        for name in BodyArtBook.drawings.keys where name.hasPrefix("RestRoad") {
            let day = try XCTUnwrap(UIImage(named: name)?.cgImage)
            for actor: OwnBody? in [nil, loaded] {
                let art = OwnBodyArt.shipped.figure(name, of: actor)
                XCTAssertEqual(art.drawings.count, 9, name)
                for frame in art.drawings {
                    XCTAssertEqual(frame.scale, 6, name)
                    let image = try XCTUnwrap(frame.cgImage)
                    XCTAssertEqual(image.width, (day.width + 24) * 6, name)
                    XCTAssertEqual(image.height, (day.height / 9 + 12) * 6, name)
                }
            }
        }
    }

    func testStandInIsShownForWhatIsNotThere() throws {
        let body = OwnBody(levels: [:]), name = "TrainRunStride"
        func margin(_ pictures: [String: [BodyArtBook.Layer]]) -> CGFloat { art(pictures).figure(name, of: body).margin }
        XCTAssertEqual(margin([:]), 0, "not drawn")
        XCTAssertEqual(margin([name: [.init(name: "body")]]), 0, "a file is missing")
        try write(paused(.red, height: 68), "\(name)/body.png")
        XCTAssertEqual(margin([name: [.init(name: "body")]]), 0, "one drawing where there should be twelve")
        XCTAssertNotNil(OwnBodyArt.shipped.book, "the book is in the app")
        for (name, count) in BodyArtBook.drawings {
            XCTAssertNotNil(OwnBodyArt.shipped.figure(name, of: nil).drawings.last?.cgImage, name)
            XCTAssertEqual(OwnBodyArt.shipped.figure(name, of: nil).drawings.count, name.hasPrefix("RestRoad") ? 9 : count, name)
        }
    }

    func testRiderKeepsTheFullImageInsideTheSameRoadBox() throws {
        let art = OwnBodyArt.shipped
        for body in [OwnBody(levels: [:]), OwnBody(levels: [.calves: 99, .chest: 99], worn: [.head: "plate_helm", .legs: "leather_leggings"])] {
            let ride = art.figure("TrainRideTurn", of: body)
            XCTAssertEqual(ride.drawings.count, 8)
            for frame in ride.drawings {
                XCTAssertEqual(frame.size, CGSize(width: 100, height: 72))
                let pixels = try XCTUnwrap(frame.cgImage)
                XCTAssertEqual([pixels.width, pixels.height], [600, 432])
            }
            XCTAssertEqual(ride.box(CGRect(x: 24, y: 24, width: 152, height: 120)), CGRect(x: 0, y: 0, width: 200, height: 144))
        }
    }

    func testPausedRunnerSplitsAtTheWaistWithoutLosingDetail() throws {
        let source = sheet(CGSize(width: 576, height: 408)) {
            UIColor.red.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: 576, height: 234))
            UIColor.blue.setFill()
            UIRectFill(CGRect(x: 0, y: 234, width: 576, height: 174))
        }
        let frame = UIImage(cgImage: source, scale: 6, orientation: .up)
        let parts = JourneyArt.splitAtWaist(FigureArt(drawings: [frame], margin: 12))
        XCTAssertEqual(parts.margin, 12)
        XCTAssertEqual([parts.body.scale, parts.legs.scale], [6, 6])
        XCTAssertEqual(parts.body.size, CGSize(width: 96, height: 39))
        XCTAssertEqual(parts.legs.size, CGSize(width: 96, height: 29))
        let body = try pixels(XCTUnwrap(parts.body.cgImage)), legs = try pixels(XCTUnwrap(parts.legs.cgImage))
        XCTAssertEqual(Array(body.suffix(4)), [255, 0, 0, 255])
        XCTAssertEqual(Array(legs.prefix(4)), [0, 0, 255, 255])
    }

    func testFeetStandWhereTheStandInsDo() {
        let own = FigureArt(drawings: [sheetImage(CGSize(width: 96, height: 68)) {}], margin: 12)
        XCTAssertEqual(own.box(CGRect(x: 100, y: 200, width: 144, height: 112)), CGRect(x: 76, y: 176, width: 192, height: 136))
    }

    private func art(_ pictures: [String: [BodyArtBook.Layer]]) -> OwnBodyArt {
        try? JSONEncoder().encode(BodyArtBook(pictures: pictures)).write(to: folder.appendingPathComponent("book.json"))
        return OwnBodyArt(folder: folder)
    }

    private func paused(_ colour: UIColor, height: CGFloat) -> CGImage {
        sheet(CGSize(width: 96, height: 68)) {
            colour.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: 96, height: height))
        }
    }

    private func sheet(_ size: CGSize, _ draw: () -> Void) -> CGImage { sheetImage(size, draw).cgImage! }

    private func sheetImage(_ size: CGSize, _ draw: () -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw() }
    }

    private func write(_ image: CGImage, _ path: String) throws {
        let file = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try XCTUnwrap(UIImage(cgImage: image).pngData()).write(to: file)
    }

    private func pixels(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }
}
