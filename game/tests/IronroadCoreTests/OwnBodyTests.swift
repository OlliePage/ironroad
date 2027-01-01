import Foundation
import Testing

@testable import IronroadCore

@Suite("The player's own body")
struct OwnBodyTests {
    @Test("One muscle never advances the entire base drawing")
    func isolatedTraining() {
        for skill in Skill.lifting {
            let trained = OwnBody(levels: [skill: 99])
            #expect(trained.frontPortrait == "TravellerFront1")
        }
    }

    @Test("The same eight front portraits as the illustrated growth guide")
    func portraits() {
        func portrait(_ top: Int, _ legs: Int) -> String {
            var levels = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, top) })
            for leg in [Skill.quads, .hamstrings, .glutes, .calves] { levels[leg] = legs }
            return OwnBody(levels: levels).frontPortrait
        }
        for level in [1, 20, 40, 60, 80, 99] {
            #expect(portrait(level, level) == "TravellerFront\(level)")
        }
        #expect(portrait(80, 20) == "TravellerFrontUpper")
        #expect(portrait(20, 80) == "TravellerFrontLower")
        #expect(portrait(50, 50) == "TravellerFront40")
        #expect(OwnBody(levels: [.endurance: 99]).frontPortrait == "TravellerFront1")
    }

    /// Worked out by `tools/character/pixel/levels.py`, which the art is drawn to.
    @Test("Levels fall on the same twenty stages as the art", arguments: [(1, 1), (5, 1), (6, 2), (50, 10), (51, 11), (95, 19), (96, 20), (99, 20)])
    func stages(level: Int, stage: Int) {
        #expect(OwnBody.stage(level: level) == stage)
    }

    private let book = BodyArtBook(pictures: ["Run": [
        .init(name: "head"),
        .init(name: "legs", skills: [.quads, .calves], stages: [20, 1, 10]),
        .init(name: "loincloth", hiddenBy: [.legs]),
        .init(name: "trousers", skills: [.quads], stages: [1, 20], slot: .legs, items: ["leather_leggings"]),
    ]])

    @Test("Each muscle takes the drawn stage nearest its own skill, and the smaller of two as near")
    func nearest() {
        func legs(_ quads: Int, _ calves: Int) -> String? { book.files(for: "Run", of: OwnBody(levels: [.quads: quads, .calves: calves, .chest: 99]))?[1] }
        #expect(legs(1, 1) == "Run/legs-01.png")
        #expect(legs(99, 99) == "Run/legs-20.png")
        #expect(legs(99, 1) == "Run/legs-10.png")
        // Stage 15 is as far from 10 as from 20.
        #expect(legs(71, 71) == "Run/legs-10.png")
    }

    @Test("Gear goes on over the muscle and grows with it, and takes off what it covers")
    func gear() {
        let levels: [Skill: Int] = [.quads: 99, .calves: 99]
        #expect(book.files(for: "Run", of: OwnBody(levels: levels)) == ["Run/head.png", "Run/legs-20.png", "Run/loincloth.png"])
        #expect(book.files(for: "Run", of: OwnBody(levels: levels, worn: [.legs: "leather_leggings"]))
            == ["Run/head.png", "Run/legs-20.png", "Run/trousers-leather_leggings-20.png"])
        // Not drawn yet, so nobody is left with nothing on.
        #expect(book.files(for: "Run", of: OwnBody(levels: levels, worn: [.legs: "plate_legs"]))?.last == "Run/loincloth.png")
        #expect(book.files(for: "Ride", of: OwnBody(levels: levels)) == nil)
    }

    @Test("A skills read says what is worn, but for a place this app does not know, and an older server says nothing")
    func fromSkills() throws {
        func read(_ worn: [WornItemPayload]?) throws -> [WornSlot: ItemID]? {
            let sent = try JSONEncoder().encode(SkillsPayload(skills: [], totalLevel: 15, worn: worn))
            return try JSONDecoder().decode(SkillsPayload.self, from: sent).wornBySlot
        }
        #expect(try read([.init(slot: "legs", itemID: "leather_leggings"), .init(slot: "wings", itemID: "x")]) == [.legs: "leather_leggings"])
        #expect(try read([]) == [:])
        #expect(try read(nil) == nil)
    }

    @Test("Every picture that the shipped book promises is there")
    func shipped() throws {
        let folder = URL(fileURLWithPath: #filePath).appendingPathComponent("../../../../design/assets/own-body").standardized
        let book = try JSONDecoder().decode(BodyArtBook.self, from: Data(contentsOf: folder.appendingPathComponent("book.json")))
        for pose in ["TrainRunPaused", "RestRoadTallStanding", "RestRoadWideStanding"] {
            for level in [1, 20, 40, 60, 80, 99] {
                let levels = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, level) })
                let stage = String(format: "%02d", OwnBody.stage(level: level))
                let ground = pose.hasPrefix("Rest") ? ["\(pose)/ground.png"] : []
                #expect(book.files(for: pose, of: OwnBody(levels: levels)) == ground + ["\(pose)/whole-\(stage).png"])
            }
            for (stag, fit) in [(SmithArmour.silver, "plate_cuirass"), (SmithArmour.gold, "blackiron_cuirass")] {
                let armoured = OwnBody(levels: [:], worn: [.body: ItemID(rawValue: stag.productID)])
                let layers = try #require(book.files(for: pose, of: armoured))
                #expect(layers.contains { $0.contains(fit) })
            }
            let dressed = OwnBody(levels: [:], worn: [.head: ItemID(rawValue: "plate_helm")])
            let files = try #require(book.files(for: pose, of: dressed))
            #expect(files.contains("\(pose)/headgear-plate_helm.png"))
            #expect(!files.contains { $0.contains("/whole-") })
        }
        let missing = book.allFiles.filter { !FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
        #expect(missing.isEmpty)
        #expect(Set(book.pictures.keys).isSubset(of: BodyArtBook.drawings.keys))
    }
}
