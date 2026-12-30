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
