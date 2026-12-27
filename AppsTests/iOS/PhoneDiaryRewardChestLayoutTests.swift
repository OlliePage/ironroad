import CoreGraphics
import IronroadCore
import Testing
import UIKit
@testable import Ironroad

@Suite("Diary reward chest layout")
@MainActor
struct PhoneDiaryRewardChestLayoutTests {
    private typealias Layout = PhoneDiaryRewardChestScreen.Layout

    private static let lamps = ["lamp_lesser", "lamp_standard", "lamp_greater", "lamp_radiant"]
    /// Content widths (screen less 40 pt) from the narrowest iPhone, Display
    /// Zoom included, to the widest.
    private static let widths: [CGFloat] = [280, 335, 362, 400]
    private static let heights: [CGFloat] = [300, 330, Layout.fullHeight]

    @Test func everyLampGradeIsDrawnTheSameWidth() {
        let layout = Layout(width: 362, height: Layout.fullHeight, count: 1)
        let widths = Self.lamps.map { layout.rewardSize($0).width }
        #expect(widths.allSatisfy { abs($0 - widths[0]) < 0.01 }, "\(widths)")
    }

    /// The casket's drawn width is 86% of its picture.
    @Test(arguments: ["lamp_lesser", "lamp_standard", "lamp_greater", "lamp_radiant"])
    func aLampSpansOverHalfItsChest(_ lamp: String) {
        for height in Self.heights {
            let layout = Layout(width: 362, height: height, count: 1)
            let share = layout.rewardSize(lamp).width / (layout.chest.width * 0.86)
            #expect(share > 0.5 && share < 0.65, "\(lamp) spans \(share) of the chest")
        }
    }

    @Test(arguments: ["lamp_lesser", "lamp_standard", "lamp_greater", "lamp_radiant", "summit_hood", "knurled_tabard"])
    func aRewardRestsInsideTheStageClearOfTheLid(_ item: String) {
        for width in Self.widths {
            for height in Self.heights {
                let layout = Layout(width: width, height: height, count: 1)
                let frame = layout.restingFrame(item, index: 0)
                let lid = layout.chest.minY + layout.chest.height * Layout.lidTop
                #expect(frame.minY >= 0 && frame.maxY < lid, "\(item) \(frame) lid \(lid)")
                #expect(abs(frame.midX - width / 2) < 0.01)
            }
        }
    }

    @Test(arguments: ["summit_hood", "knurled_tabard"])
    func twoEliteRewardsNeverTouchOrLeaveTheScreen(_ cosmetic: String) {
        for width in Self.widths {
            for height in Self.heights {
                let layout = Layout(width: width, height: height, count: 2)
                let lamp = layout.restingFrame("lamp_radiant", index: 0)
                let second = layout.restingFrame(cosmetic, index: 1)
                #expect(second.minX - lamp.maxX >= 14, "\(width)x\(height): \(lamp) \(second)")
                #expect(lamp.minX >= 0 && second.maxX <= width)
                #expect(abs(lamp.maxY - second.maxY) < 0.01, "both stand on one line")
            }
        }
    }

    /// An iPad lets the chest grow to one and a half times, in a 560 pt column.
    @Test(arguments: ["summit_hood", "knurled_tabard"])
    func onAnIPadEverythingGrowsTogether(_ cosmetic: String) {
        let full = Layout(width: 560, height: Layout.fullHeight * 1.5, count: 2, largest: 1.5)
        #expect(abs(full.chest.width - Layout.fullChest * 1.5) < 0.01)
        #expect(abs(full.rewardWidth - 210) < 0.01)
        for height in [300, Layout.fullHeight, 480, Layout.fullHeight * 1.5, 900] as [CGFloat] {
            let layout = Layout(width: 560, height: height, count: 2, largest: 1.5)
            let lamp = layout.restingFrame("lamp_radiant", index: 0)
            let second = layout.restingFrame(cosmetic, index: 1)
            #expect(lamp.minX >= 0 && second.maxX <= 560 && min(lamp.minY, second.minY) >= 0, "\(height): \(lamp) \(second)")
            #expect(second.minX - lamp.maxX >= 14)
            #expect(layout.hoodPixel == layout.hoodPixel.rounded())
        }
    }

    /// The fractions the layout uses are the approved pictures' own.
    @Test(arguments: RandomEventLampGrade.allCases)
    func theDrawnLampMatchesItsPicture(_ grade: RandomEventLampGrade) throws {
        let image = try #require(UIImage(named: RandomEventArtwork().lamp(for: grade))?.cgImage)
        let measured = try Self.solidBounds(of: image)
        let expected = Layout.drawnLamp(grade)
        #expect(abs(measured.minX - expected.minX) < 0.005, "\(measured)")
        #expect(abs(measured.minY - expected.minY) < 0.005, "\(measured)")
        #expect(abs(measured.width - expected.width) < 0.005, "\(measured)")
        #expect(abs(measured.height - expected.height) < 0.005, "\(measured)")
    }

    /// The picture has clear edges, so it is drawn larger than its place and
    /// moved until the lamp itself fills the width and stands in the middle.
    @Test(arguments: RandomEventLampGrade.allCases)
    func theLampFillsItsPlace(_ grade: RandomEventLampGrade) throws {
        let image = try #require(UIImage(named: RandomEventArtwork().lamp(for: grade))?.cgImage)
        let lamp = try Self.solidBounds(of: image)
        let layout = Layout(width: 362, height: Layout.fullHeight, count: 1)
        let picture = layout.lampPicture(grade)
        #expect(abs(lamp.width * picture.side - layout.rewardWidth) < 1)
        #expect(abs((lamp.midX - 0.5) * picture.side + picture.offset.width) < 1)
        #expect(abs((lamp.midY - 0.5) * picture.side + picture.offset.height) < 1)
    }

    /// Bounds of the pixels more than half opaque, as fractions of the picture.
    private static func solidBounds(of image: CGImage) throws -> CGRect {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        try #require(drawn)
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 128 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = y
            }
        }
        try #require(maxX >= 0)
        return CGRect(x: CGFloat(minX) / CGFloat(width), y: CGFloat(minY) / CGFloat(height),
                      width: CGFloat(maxX - minX + 1) / CGFloat(width),
                      height: CGFloat(maxY - minY + 1) / CGFloat(height))
    }
}
