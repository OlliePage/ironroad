import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Ironroad

@MainActor
@Suite("Strength standards production view", .serialized)
struct PhoneStrengthStandardsPresentationTests {
    @Test("The five-standard report lays out at narrow width and accessibility text sizes")
    func rendersNarrowAndAccessible() throws {
        for (name, typeSize) in [("narrow", DynamicTypeSize.large), ("accessibility", .accessibility3)] {
            let view = PhoneStrengthStandardsReportView(
                report: strengthStandardsFixture(), readAt: Date(timeIntervalSince1970: 1_800_000_000))
                .padding(16)
                .frame(width: 320)
                .fixedSize(horizontal: false, vertical: true)
                .background(IronroadStyle.background)
                .environment(\.dynamicTypeSize, typeSize)
                // PhoneRootScreen and IronroadApp force this in production.
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: view)
            // Accessibility expands this whole scrollable report beyond
            // 4,000pt. Keep its actual layout, but capture at one pixel per
            // point instead of producing a texture over 8,000px high.
            renderer.scale = typeSize.isAccessibilitySize ? 1 : 2
            let image = try #require(renderer.uiImage)
            let pixels = try #require(image.cgImage)
            let dimensions = "\(name): \(image.size.width)×\(image.size.height)pt, scale \(renderer.scale), \(pixels.width)×\(pixels.height)px"
            print("Strength standards render: \(dimensions)")
            #expect(image.size.width == 320)
            #expect(image.size.height > 500)
            // Fail explicitly before encoding an unbounded allocation; do
            // not silently omit the accessibility case if layout regresses.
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
