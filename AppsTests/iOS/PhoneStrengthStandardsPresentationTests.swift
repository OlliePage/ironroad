import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Ironroad

@MainActor
@Suite("Strength standards production view", .serialized)
struct PhoneStrengthStandardsPresentationTests {
    @Test("The five-standard report lays out at narrow width")
    func rendersNarrow() throws {
        for name in ["narrow"] {
            let view = PhoneStrengthStandardsReportView(
                report: strengthStandardsFixture(), readAt: Date(timeIntervalSince1970: 1_800_000_000))
                .padding(16)
                .frame(width: 320)
                .fixedSize(horizontal: false, vertical: true)
                .background(IronroadStyle.background)
                // PhoneRootScreen and IronroadApp force this in production.
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try #require(renderer.uiImage)
            let pixels = try #require(image.cgImage)
            let dimensions = "\(name): \(image.size.width)×\(image.size.height)pt, scale \(renderer.scale), \(pixels.width)×\(pixels.height)px"
            print("Strength standards render: \(dimensions)")
            #expect(image.size.width == 320)
            #expect(image.size.height > 500)
            // Fail explicitly before encoding an unbounded allocation.
            try #require(pixels.width <= 8_192 && pixels.height <= 8_192)
            try #require(pixels.width * pixels.height <= 8_000_000)
            if let root = ProcessInfo.processInfo.environment["IRONROAD_STRENGTH_RENDER_ROOT"] {
                let folder = URL(fileURLWithPath: root, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try dimensions.write(to: folder.appendingPathComponent("standards-\(name)-dimensions.txt"),
                                     atomically: true, encoding: .utf8)
                try #require(image.pngData()).write(to: folder.appendingPathComponent("standards-\(name).png"))
            }
        }
    }
}
