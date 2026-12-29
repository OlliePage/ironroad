import CoreGraphics
import Foundation
import IronroadCore
import Testing
import UIKit

@testable import Ironroad

/// What the painted sheets of a run's map must hold, whatever the run.
@Suite("The run map's painter", .serialized)
struct InkedMapPainterTests {
    private static let size = CGSize(width: 402, height: 318)
    private static let painted = InkedMapLayout.make(course: .paintedRoad(lapMetres: 6_000, repeats: false),
                                                     height: 1_000 * 318 / 402, peaks: peaks, seed: 1)
    private static let peaks = [MapPeak(id: "endurance", atMetres: 5_000, tall: 120, nameWidth: 168),
                                MapPeak(id: "calves", atMetres: 2_500, tall: 76, nameWidth: 168)]

    /// How solid a picture is at places given in the page's units.
    private struct Solid {
        let bytes: [UInt8]
        let width: Int
        let height: Int

        init(_ picture: CGImage) throws {
            (width, height) = (picture.width, picture.height)
            var bytes = [UInt8](repeating: 0, count: 4 * width * height)
            let isDrawn = bytes.withUnsafeMutableBytes { buffer in
                let context = CGContext(data: buffer.baseAddress, width: picture.width, height: picture.height, bitsPerComponent: 8,
                                        bytesPerRow: 4 * picture.width, space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
                return context != nil
            }
            try #require(isDrawn)
            self.bytes = stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
        }

        func at(_ point: PagePoint) -> Int {
            let x = Int(point.x * Double(width) / 1_000), y = Int(point.y * Double(width) / 1_000)
            guard 0..<width ~= x, 0..<height ~= y else { return 0 }
            return Int(bytes[y * width + x])
        }
    }

    private static func holds(_ box: PageBox, _ point: PagePoint) -> Bool {
        (box.left...box.right).contains(point.x) && (box.top...box.bottom).contains(point.y)
    }

    private static func isInside(_ point: PagePoint, _ shape: [PagePoint]) -> Bool {
        let path = CGMutablePath()
        path.addLines(between: shape.map { CGPoint(x: $0.x, y: $0.y) })
        path.closeSubpath()
        return path.contains(CGPoint(x: point.x, y: point.y))
    }

    @Test func everyPieceExists() throws {
        for drawing in MapDrawing.all {
            let art = try InkedMapArt.picture(InkedMapArt.name(of: drawing))
            // The same shape as the box it is laid in, or it would stand beside its own outline.
            let shape = Double(art.width) / Double(art.height)
            #expect(abs(shape - drawing.picture.width / drawing.picture.height) < 0.06 * shape, "\(drawing.name)")
            #expect(art.width >= 26, "\(drawing.name)")
        }
        #expect(Self.painted.country.peaks.count == 2)
        for peak in Self.painted.country.peaks {
            _ = try InkedMapArt.picture(InkedMapArt.name(of: peak, isReached: true))
            _ = try InkedMapArt.picture(InkedMapArt.name(of: peak, isReached: false))
        }
        _ = try InkedMapArt.picture(InkedMapArt.parchment)
        _ = try InkedMapArt.picture(InkedMapArt.shade)
    }

    @Test func inkPassesBehindTrees() async throws {
        let map = Self.painted
        let pictures = try await InkedMapPainter().pictures(for: map, size: Self.size, scale: 2)
        let over = try Solid(pictures.over), land = try Solid(pictures.land), ink = try Solid(try #require(pictures.ink))
        // Red the whole way, but for a hair here and there where the paper shows through.
        #expect(map.way.points.filter { ink.at($0) > 110 }.count > map.way.points.count * 9 / 10)
        var behind = 0
        for point in map.way.points {
            let trees = map.country.trees.filter { Self.holds($0.frame, point) }
            if trees.contains(where: { Self.isInside(point, $0.outline) }) {
                behind += over.at(point) > 150 ? 1 : 0
            } else if trees.isEmpty, map.country.bridges.allSatisfy({ $0.start.distance(to: point) > 60 }) {
                #expect(over.at(point) == 0)
            }
        }
        #expect(behind > 0)
        #expect(land.bytes.allSatisfy { $0 >= 250 })
        for tree in map.country.trees { #expect(ink.at(tree.foot) == 0) }
    }

    @Test func railsAreOver() async throws {
        let pictures = try await InkedMapPainter().pictures(for: Self.painted, size: Self.size, scale: 2)
        let over = try Solid(pictures.over)
        #expect(!Self.painted.country.bridges.isEmpty)
        for bridge in Self.painted.country.bridges {
            let middle = PagePoint(x: (bridge.start.x + bridge.end.x) / 2, y: (bridge.start.y + bridge.end.y) / 2)
            // Straight across it from its middle, on the side that is nearer. A bridge up the page has that rail beside it, not below.
            let long = bridge.start.distance(to: bridge.end)
            let across = PagePoint(x: (bridge.start.y - bridge.end.y) / long, y: (bridge.end.x - bridge.start.x) / long)
            let near = (-20...20).map { over.at(PagePoint(x: middle.x + across.x * Double($0), y: middle.y + across.y * Double($0))) }
            #expect((near.max() ?? 0) > 60)
        }
    }

    @Test func aPageIsMadeOnce() async throws {
        let painter = InkedMapPainter(), size = CGSize(width: 201, height: 159)
        _ = try await painter.pictures(for: Self.painted, size: size, scale: 1)
        let again = InkedMapLayout.make(course: .paintedRoad(lapMetres: 6_000, repeats: false), height: Self.painted.page.height,
                                        peaks: Self.peaks, seed: 1)
        _ = try await painter.pictures(for: again, size: size, scale: 1)
        #expect(await painter.drawn == 1)
        _ = try await painter.pictures(for: again, size: size, scale: 2)
        #expect(await painter.drawn == 2)
    }

    /// The twenty routes of the approved sheet, to hold against `design/concepts/train/map-proof/sheet.png`. It is drawn only
    /// when somebody asks for it: `TEST_RUNNER_INKED_MAP_SHEET=<folder> xcodebuild test ...`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["INKED_MAP_SHEET"] != nil)) func aSheetToLookAt() async throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["INKED_MAP_SHEET"]))
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../game/tests/Fixtures/train-map/demo-routes.json")
        let routes = try JSONDecoder().decode([String: [Double]].self, from: Data(contentsOf: file.standardized))
        var courses: [(name: String, course: MapCourse)] = [("the painted road", .paintedRoad(lapMetres: 6_000, repeats: false)),
                                                            ("the lake", .water(lapMetres: 6_000, repeats: false))]
        for (name, numbers) in routes.sorted(by: { $0.key < $1.key }) {
            var fixes: [RouteFix] = [], metres = 0.0
            for index in stride(from: 0, to: numbers.count - 1, by: 2) {
                if let last = fixes.last { metres += hypot(numbers[index] - last.east, numbers[index + 1] - last.north) }
                fixes.append(RouteFix(at: Date(timeIntervalSince1970: metres / 3), east: numbers[index], north: numbers[index + 1], accuracy: 5, speed: 3))
            }
            courses.append((name, try #require(MapCourse.route(fixes, runMetres: metres, activity: .running, isWhole: true))))
        }
        for (number, entry) in courses.enumerated() {
            let map = InkedMapLayout.make(course: entry.course, height: Self.painted.page.height, seed: UInt64(number))
            let pictures = try await InkedMapPainter().pictures(for: map, size: Self.size, scale: 3)
            let whole = CGRect(origin: .zero, size: Self.size)
            let sheet = UIGraphicsImageRenderer(size: Self.size).image { _ in
                for picture in [pictures.land, pictures.ink, pictures.over].compactMap({ $0 }) { UIImage(cgImage: picture).draw(in: whole) }
            }
            try #require(sheet.pngData()).write(to: folder.appending(path: "\(entry.name).png"))
        }
    }
}
