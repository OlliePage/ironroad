import Foundation
import ImageIO
import IronroadCore
import SwiftUI
import Testing
@testable import Ironroad

@MainActor
@Suite("Watch celebration plate")
struct WatchCelebrationPlateTests {
    @Test func actualSkillAndPowerPlatesAtBothWidths() throws {
        for width in [CGFloat(162), 198] {
            for subject: LevelUpSubject in [.skill(.conditioning), .fitness] {
                let preview = try LevelUpNotificationContent.make(eventID: "evt_00000000000000000000000000000001", subject: subject, finalLevel: 61)
                let plate = WatchCelebrationPlate(subject: subject, title: preview.title, message: preview.body)
                let renderer = ImageRenderer(content: plate.frame(width: width).background(.black))
                renderer.scale = 2
                let image = try #require(renderer.cgImage)
                #expect(image.width == Int(width * 2))
                #expect(image.height > 160 && image.height < 900)
                let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("celebration-presenter-captures")
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                let file = root.appendingPathComponent("watch-\(subject.rawValue)-\(Int(width)).png")
                let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
                CGImageDestinationAddImage(destination, image, nil)
                #expect(CGImageDestinationFinalize(destination))
                Attachment.record(try Data(contentsOf: file), named: file.lastPathComponent)
            }
        }
    }
}
