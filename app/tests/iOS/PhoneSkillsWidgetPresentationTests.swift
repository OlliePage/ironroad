import IronroadCore
import SwiftUI
import Testing
import UIKit
@testable import Ironroad

@MainActor
@Suite("iPhone skills widget presentation", .serialized)
struct PhoneSkillsWidgetPresentationTests {
    private var gear: WidgetGear? {
        Bundle.main.builtInPlugInsURL.flatMap {
            WidgetGear(directory: $0.appendingPathComponent("IronroadSkillsWidget.appex/PortraitGear"))
        }
    }

    private func pixels(_ image: CGImage, _ rows: Range<Int>) throws -> Data {
        let rect = CGRect(x: 0, y: rows.lowerBound, width: image.width, height: rows.count)
        let crop = try #require(image.cropping(to: rect))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let bitmap = try #require(CGContext(data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8,
            bytesPerRow: crop.width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.draw(crop, in: CGRect(origin: .zero, size: rect.size))
        return Data(bytes: try #require(bitmap.data), count: bitmap.bytesPerRow * bitmap.height)
    }

    @Test func individualSkillsChangeTheFrontPainting() throws {
        let start = try #require(SkillPortrait.image(for: OwnBody(levels: [:])))
        var seen = Set<Data>()
        for skill in Skill.lifting {
            let body = OwnBody(levels: [skill: 99])
            let image = try #require(SkillPortrait.image(for: body))
            let legs = [Skill.quads, .glutes, .hamstrings, .calves].contains(skill)
            let changed = legs ? 215..<440 : 75..<235
            let steady = legs ? 0..<190 : 285..<488
            let muscle = try pixels(image, changed)
            let original = try pixels(start, changed)
            let grew = muscle != original
            let distinct = seen.insert(muscle).inserted
            #expect(grew, "\(skill) must show")
            #expect(distinct, "\(skill) must have its own shape")
            let still = try pixels(image, steady) == pixels(start, steady)
            #expect(still, "Training \(skill) changed the other half of the body")
        }
    }

    @Test func sleevesGrowWithTheArmAndLeaveTheGripInPlace() throws {
        let gear = try #require(self.gear)
        let worn = ["body": "plate_cuirass", "weapon": "ironbound_barbell"]
        func portrait(_ level: Int) throws -> CGImage {
            let body = OwnBody(levels: [.biceps: level])
            return try #require(gear.render(body, worn: worn))
        }
        let start = try portrait(1), firstGain = try portrait(6), strong = try portrait(99)
        let arms = try [start, firstGain, strong].map { try pixels($0, 62..<80) }
        // Both grips are on the diagonal shaft. Sample only the fingers,
        // since the upper hand shares a row with a growing biceps.
        let grips = try [start, firstGain, strong].map { image in
            try [CGPoint(x: 97, y: 74), CGPoint(x: 53, y: 108)].map { centre in
                let hand = try #require(image.cropping(to: CGRect(x: centre.x - 4, y: centre.y - 4,
                                                                  width: 8, height: 8)))
                let samples = try pixels(hand, 0..<8)
                #expect(samples.contains { $0 != 0 })
                return samples
            }
        }
        #expect(Set(arms).count == 3)
        #expect(Set(grips).count == 1)
    }

    @Test func trainedLimbsGainWidthBetweenTheJoints() throws {
        func span(_ image: CGImage, at row: Int) throws -> Int {
            // First opaque run from the left, up to the gap beside the torso
            // or between the legs. A shifted arm has the same width.
            let bytes = try pixels(image, row..<(row + 1))
            let alpha = stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
            return alpha.drop(while: { $0 < 128 }).prefix(while: { $0 >= 128 }).count
        }
        // Crossing from the second intermediate painting to the next used
        // to narrow the arm, even though the player had trained it.
        var levels = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, 50) })
        for skill in [Skill.chest, .back, .shoulders] { levels[skill] = 51 }
        let beforeGain = try #require(SkillPortrait.image(for: OwnBody(levels: levels)))
        levels[.biceps] = 51
        let afterGain = try #require(SkillPortrait.image(for: OwnBody(levels: levels)))
        let previousWidth = try span(beforeGain, at: 165), newWidth = try span(afterGain, at: 165)
        #expect(newWidth >= previousWidth)
        let base = try #require(SkillPortrait.image(for: OwnBody(levels: [:])))
        for (skill, row) in [(Skill.biceps, 160), (.triceps, 165), (.forearms, 195),
                             (.quads, 310), (.hamstrings, 310), (.calves, 375)] {
            let body = OwnBody(levels: [skill: 99])
            let trained = try #require(SkillPortrait.image(for: body))
            let before = try span(base, at: row), after = try span(trained, at: row)
            #expect(after >= before + 5, "\(skill) grew too little")
            #expect(after < 2 * before, "\(skill) closed the gap")
        }
    }

    @Test func equippedPortraits() throws {
        let gear = try #require(self.gear)
        for (upper, lower) in [(1, 1), (20, 20), (40, 40), (60, 60), (80, 80), (99, 99), (80, 20), (20, 80)] {
            var levels = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, upper) })
            for skill in [Skill.quads, .glutes, .hamstrings, .calves] { levels[skill] = lower }
            let body = OwnBody(levels: levels)
            for item in ItemCatalog.all {
                guard let slot = item.slot else { continue }
                try autoreleasepool {
                    let image = try #require(gear.render(body, worn: [slot.rawValue: item.id.rawValue]))
                    let weapon = gear.art.book.items[item.id.rawValue]?.weapon
                    #expect(image.width == Int(Double(weapon?.width ?? 1104) * 0.15))
                    #expect(image.height == Int(Double(weapon?.height ?? 1610) * 0.15))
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
