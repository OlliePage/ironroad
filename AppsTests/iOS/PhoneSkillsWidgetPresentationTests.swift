import IronroadCore
import SwiftUI
import Testing
import UIKit
@testable import Ironroad

@MainActor
@Suite("iPhone skills widget presentation", .serialized)
struct PhoneSkillsWidgetPresentationTests {
    @Test func productionLayoutsAndPortraitAssets() throws {
        for portrait in [SkillsWidgetPortrait.unarmed, .ironbound] {
            #expect(UIImage(named: portrait.rawValue) != nil)
        }
        for skill in Skill.allCases { #expect(UIImage(named: skill.assetName) != nil) }
        let now = Date()
        let generation = UUID()
        let rows = Skill.allCases.enumerated().map {
            SkillsWidgetRow(skill: $1, level: 85 + $0, progress: 0.7)
        }
        let snapshot = SkillsWidgetSnapshot(generation: generation, updatedAt: now,
            totalLevel: rows.reduce(0) { $0 + $1.level }, skills: rows,
            equipment: .init(generation: generation, updatedAt: now, portrait: .ironbound))
        for width: CGFloat in [329, 364] {
            for typeSize in [DynamicTypeSize.large, .accessibility3] {
                for large in [false, true] {
                    let size = CGSize(width: width, height: large ? 345 : 155)
                    let view = SkillsWidgetView(snapshot: snapshot, date: now, isLarge: large)
                        .padding(16).frame(width: size.width, height: size.height)
                        .background(IronroadStyle.background)
                        .environment(\.dynamicTypeSize, typeSize)
                    try render(view, size: size,
                        name: "widget-\(large ? "large" : "medium")-\(Int(width))-\(typeSize).png")
                }
            }
        }
    }

    @Test func unavailableAndStaleLayouts() throws {
        let now = Date()
        let generation = UUID()
        let rows = Skill.allCases.map { SkillsWidgetRow(skill: $0, level: 1, progress: 0) }
        let stale = SkillsWidgetSnapshot(generation: generation, updatedAt: now.addingTimeInterval(-7_200),
            totalLevel: 15, skills: rows, equipment: nil)
        for (name, snapshot) in [("unavailable", nil), ("stale", stale)] {
            for large in [false, true] {
                let size = CGSize(width: 329, height: large ? 345 : 155)
                try render(SkillsWidgetView(snapshot: snapshot, date: now, isLarge: large)
                    .padding(16).frame(width: size.width, height: size.height)
                    .background(IronroadStyle.background)
                    .environment(\.dynamicTypeSize, .accessibility3), size: size,
                    name: "widget-\(name)-\(large ? "large" : "medium").png")
            }
        }
    }

    private func render<V: View>(_ view: V, size: CGSize, name: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        #expect(image.size == size)
        let data = try #require(image.pngData())
        #expect(data.count > 1_000)
        if let output = ProcessInfo.processInfo.environment["IRONROAD_WIDGET_RENDER_OUTPUT"] {
            let directory = URL(fileURLWithPath: output, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent(name), options: .atomic)
        }
    }
}
