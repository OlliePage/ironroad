import IronroadCore
import RealityKit
import XCTest
@testable import Ironroad

/// The art brief's comparison sheet, drawn as the app draws and then measured:
/// one body on the road and in a fight (decision 37). Whether it is a good
/// picture is for eyes; the sheet is kept with the result for them.
@MainActor
final class TravellerSheetTests: XCTestCase {
    private let violet = SIMD3<Float>(0.60, 0.38, 1.0)

    func testTheRoadAndAFightDrawOneBody() async throws {
        let sheet = try await TravellerSheet(on: .green)
        let road = Drawn(try await sheet.draw(.world(wet: 0)))
        let fight = Drawn(try await sheet.draw(.fight(rim: TravellerSheet.ember)))
        let body = road.figure.count
        XCTAssertGreaterThan(body, 20_000)

        // Nothing of them is lost, and nothing is added but a line: at the most 15 mm of it.
        XCTAssertLessThan(road.figure.without(fight.figure).count, body / 200)
        XCTAssertLessThan(fight.figure.without(road.figure.grown(by: 8)).count, body / 200)
        // Its middle, clear of the traveller within and the ground without.
        let line = fight.figure.shrunk(by: 1).without(road.figure.grown(by: 1))
        XCTAssertGreaterThan(line.count, body / 50)
        // Dark warm brown, and never black.
        let ink = fight.middle(of: line)
        XCTAssertLessThan(ink.x, 90)
        XCTAssertGreaterThan(ink.x, ink.y)
        XCTAssertGreaterThanOrEqual(ink.y, ink.z)

        // Another enemy changes the light along an edge, and not the traveller.
        let other = Drawn(try await sheet.draw(.fight(rim: violet)))
        XCTAssertLessThan(other.figure.without(fight.figure).count + fight.figure.without(other.figure).count, body / 200)
        let edge = fight.changed(in: other)
        XCTAssertGreaterThan(edge.count, body / 500)
        XCTAssertLessThan(edge.count, body / 6)
        XCTAssertGreaterThan(other.middle(of: edge).z, fight.middle(of: edge).z)
    }

    func testInShadowTheSkinIsDarkAndTheShapeIsTheSame() async throws {
        let sheet = try await TravellerSheet(on: .green)
        let seen = Drawn(try await sheet.draw(.opposite(rim: Species.travellerRim, inShadow: false)))
        let hidden = Drawn(try await sheet.draw(.opposite(rim: Species.travellerRim, inShadow: true)))
        let body = seen.figure.count
        XCTAssertGreaterThan(body, 20_000)
        XCTAssertLessThan(seen.figure.without(hidden.figure).count + hidden.figure.without(seen.figure).count, body / 200)
        let skin = seen.changed(in: hidden)
        XCTAssertGreaterThan(skin.count, body / 20)
        XCTAssertLessThan(hidden.middle(of: skin).x, seen.middle(of: skin).x - 30)
    }

    func testLegsLeftOutShowThroughTheLine() async throws {
        let sheet = try await TravellerSheet(on: .green)
        let calf = Drawn.row(metresUp: 0.38)
        let left = Drawn(try await sheet.draw(.fight(rim: TravellerSheet.ember))).figure.widest(around: calf)
        try await sheet.wear(TravellerSheet.body(above: 85, below: 85))
        let trained = Drawn(try await sheet.draw(.fight(rim: TravellerSheet.ember))).figure.widest(around: calf)
        // Wider by more than the line itself, on a calf of about 15 cm.
        XCTAssertGreaterThan(Double(trained - left) / Drawn.pixelsPerMetre, 0.025)
    }

    func testTheDaysAwayLieOnThemAsDust() async throws {
        let sheet = try await TravellerSheet(on: .green)
        func drawn(_ days: Int, wet: Float = 0) async throws -> Drawn {
            Drawn(try await sheet.draw(.world(wet: wet, dust: VistaDust.lies(after: days))))
        }
        let trained = try await drawn(0)
        let body = trained.figure.count
        let (week, weeks) = (try await drawn(7), try await drawn(21))
        // It is still them, and there is more of it the longer it has been.
        XCTAssertLessThan(trained.figure.without(weeks.figure).count, body / 100)
        let (some, most) = (trained.changed(in: week).count, trained.changed(in: weeks).count)
        XCTAssertGreaterThan(some, 0)
        XCTAssertGreaterThan(most, some)
        XCTAssertGreaterThan(most, body / 20)
        // Rain takes it off.
        let (rain, longRain) = (try await drawn(0, wet: 1), try await drawn(21, wet: 1))
        XCTAssertLessThan(rain.changed(in: longRain).count, body / 500)
    }

    func testTheSheetItself() async throws {
        let sheet = try await TravellerSheet()
        for (name, picture) in [
            ("On the road", try await sheet.draw(.world(wet: 0), through: .road)),
            ("Three weeks away", try await sheet.draw(.world(wet: 0, dust: 1), through: .road)),
            ("In the rain", try await sheet.draw(.world(wet: 1), through: .road)),
            ("In a fight", try await sheet.draw(.fight(rim: TravellerSheet.ember))),
            ("Opposite, until the body has a face", try await sheet.draw(.opposite(rim: Species.travellerRim, inShadow: true))),
            ("Opposite, once it has one", try await sheet.draw(.opposite(rim: Species.travellerRim, inShadow: false))),
        ] {
            let kept = XCTAttachment(image: UIImage(cgImage: picture))
            kept.name = name
            kept.lifetime = .keepAlways
            add(kept)
        }
    }
}

/// A picture on a ground of one colour, and where the traveller is in it.
@MainActor
private struct Drawn {
    static let pixelsPerMetre = Double(TravellerSheet.size.height) / FightTravellerStage.pictureHeight

    /// How far down a point of the body is, so high above the ground. The camera
    /// looks a little down, which takes a fortieth off every height.
    static func row(metresUp height: Double) -> Int {
        Int(Double(TravellerSheet.size.height) / 2 + (FightTravellerStage.feetBelowMiddle - height * 0.975) * pixelsPerMetre)
    }

    let pixels: [UInt8]
    /// Above the ankles, which leaves out the shadow a fight lays on the ground.
    let figure: Shape

    init(_ image: CGImage) {
        let (width, height) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        self.pixels = pixels
        var shape = Shape(width: width, height: height)
        for at in 0..<(Self.row(metresUp: 0.3) * width) {
            shape.has[at] = (0..<3).contains { abs(Int(pixels[at * 4 + $0]) - Int(pixels[$0])) > 40 }
        }
        figure = shape
    }

    /// The middle value of each colour there.
    func middle(of shape: Shape) -> SIMD3<Int> {
        let places = shape.has.indices.filter { shape.has[$0] }
        guard !places.isEmpty else { return .zero }
        func middle(_ colour: Int) -> Int { places.map { Int(pixels[$0 * 4 + colour]) }.sorted()[places.count / 2] }
        return SIMD3(middle(0), middle(1), middle(2))
    }

    func changed(in other: Drawn) -> Shape {
        var shape = Shape(width: figure.width, height: figure.height)
        for at in shape.has.indices where figure.has[at] {
            shape.has[at] = (0..<3).contains { abs(Int(pixels[at * 4 + $0]) - Int(other.pixels[at * 4 + $0])) > 24 }
        }
        return shape
    }
}

private struct Shape {
    let width: Int
    let height: Int
    var has: [Bool]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        has = [Bool](repeating: false, count: width * height)
    }

    var count: Int { has.count(where: { $0 }) }

    func without(_ other: Shape) -> Shape {
        var shape = self
        for at in has.indices where other.has[at] { shape.has[at] = false }
        return shape
    }

    /// With everything as near as this to it, across and down.
    func grown(by reach: Int) -> Shape {
        spread(over: reach, step: 1, along: width, lines: height, apart: width)
            .spread(over: reach, step: width, along: height, lines: width, apart: 1)
    }

    func shrunk(by reach: Int) -> Shape {
        var outside = self
        outside.has = has.map { !$0 }
        return without(outside.grown(by: reach))
    }

    private func spread(over reach: Int, step: Int, along: Int, lines: Int, apart: Int) -> Shape {
        var shape = self
        for line in 0..<lines {
            let start = line * apart
            for order in [Array(0..<along), Array((0..<along).reversed())] {
                var last = reach + 1
                for place in order {
                    let at = start + place * step
                    last = has[at] ? 0 : last + 1
                    if last <= reach { shape.has[at] = true }
                }
            }
        }
        return shape
    }

    /// The longest run in a row, on the average of the rows close by.
    func widest(around row: Int) -> Int {
        let rows = (row - 6)...(row + 6)
        return rows.reduce(0) { sum, row in
            var (longest, run) = (0, 0)
            for at in (row * width)..<((row + 1) * width) {
                run = has[at] ? run + 1 : 0
                longest = max(longest, run)
            }
            return sum + longest
        } / rows.count
    }
}
