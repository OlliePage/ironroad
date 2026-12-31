import IronroadCore
import SwiftUI
import Testing
import UIKit
@testable import Ironroad

private final class WidgetTestResources {}

@MainActor
@Suite("iPhone skills widget presentation", .serialized)
struct PhoneSkillsWidgetPresentationTests {
    private var gear: WidgetGear? {
        Bundle(for: WidgetTestResources.self).resourceURL.flatMap { WidgetGear(directory: $0.appendingPathComponent("WidgetGear")) }
    }

    @Test func equippedPortraits() throws {
        let gear = try #require(self.gear)
        for suffix in ["1", "20", "40", "60", "80", "99", "Upper", "Lower"] {
            let build = "TravellerFront" + suffix
            let body = try #require(UIImage(named: build)?.cgImage)
            for item in ItemCatalog.all {
                guard let slot = item.slot else { continue }
                try autoreleasepool {
                    let image = try #require(gear.render(body, build: build, worn: [slot.rawValue: item.id.rawValue]))
                    #expect(image.width == 352 && image.height == 512)
                }
            }
        }
    }

    @Test func productionLayoutsAndPortraitAssets() throws {
        for suffix in ["1", "20", "40", "60", "80", "99", "Upper", "Lower"] {
            #expect(UIImage(named: "TravellerFront" + suffix) != nil)
        }
        #expect(gear != nil)
        for skill in Skill.allCases { #expect(UIImage(named: skill.assetName) != nil) }
        let now = Date()
        let generation = UUID()
        let rows = Skill.allCases.enumerated().map {
            SkillsWidgetRow(skill: $1, level: 85 + $0, progress: 0.7)
        }
        let snapshot = SkillsWidgetSnapshot(generation: generation, updatedAt: now,
            totalLevel: rows.reduce(0) { $0 + $1.level }, skills: rows,
            equipment: .init(generation: generation, updatedAt: now, portrait: .ironbound))
        #expect(snapshot.equippedSlots(at: now) == ["weapon": "ironbound_barbell"])
        for width: CGFloat in [329, 364] {
            for large in [false, true] {
                let size = CGSize(width: width, height: large ? 345 : 155)
                let view = SkillsWidgetView(snapshot: snapshot, date: now, isLarge: large, gear: gear)
                    .padding(16).frame(width: size.width, height: size.height)
                    .background(IronroadStyle.background)
                try render(view, size: size,
                    name: "widget-\(large ? "large" : "medium")-\(Int(width)).png")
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
                try render(SkillsWidgetView(snapshot: snapshot, date: now, isLarge: large, gear: gear)
                    .padding(16).frame(width: size.width, height: size.height)
                    .background(IronroadStyle.background), size: size,
                    name: "widget-\(name)-\(large ? "large" : "medium").png")
            }
        }
    }

    @Test func fadingLayouts() throws {
        let now = Date()
        let rows = Skill.allCases.enumerated().map { place, skill in
            SkillsWidgetRow(skill: skill, level: 30 + place, progress: 0.6,
                            fading: SkillFading(level: 30 + place, best: 30 + place + [0, 1, 5][place % 3],
                                                decayStartsAt: now.addingTimeInterval(-86_400),
                                                dropsAt: skill == .flexibility ? nil : now.addingTimeInterval(86_400 * Double(1 + (place + 13) % 15)), now: now))
        }
        let generation = UUID()
        let snapshot = SkillsWidgetSnapshot(generation: generation, updatedAt: now,
            totalLevel: rows.reduce(0) { $0 + $1.level }, skills: rows,
            equipment: .init(generation: generation, updatedAt: now, portrait: .ironbound), holding: .init(title: "Pull B", count: 3))
        #expect(snapshot.isValid)
        #expect(snapshot.fadingSkills.first?.skill == Skill.allCases[2])
        for large in [false, true] {
            let size = CGSize(width: 364, height: large ? 345 : 155)
            try render(SkillsWidgetView(snapshot: snapshot, date: now, isLarge: large, gear: gear)
                .padding(16).frame(width: size.width, height: size.height)
                .background(IronroadStyle.background), size: size, name: "widget-fading-\(large ? "large" : "medium").png")
        }
    }

    @Test("A widget saved by an older build still opens") func olderRow() throws {
        let row = try JSONDecoder().decode(SkillsWidgetRow.self, from: Data(#"{"skill":"chest","level":30,"progress":0.5}"#.utf8))
        #expect(row.fading == nil)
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
