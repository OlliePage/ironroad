import Foundation
import CoreGraphics
import IronroadCore
import Testing
@testable import Ironroad

@Suite("Equipped portraits")
struct EquippedPortraitTests {
    @Test func trainingChangesTheWearerUnderTheSameKit() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        for weapon: ItemID in ["wood_axe", "ironbound_barbell"] {
            func subject(_ skill: Skill, _ level: Int) -> PortraitSubject {
                PortraitSubject(traveller: OwnBody(levels: [skill: level], worn: [.weapon: weapon]))
            }
            let start = subject(.chest, 1)
            let biceps = subject(.biceps, 99)
            let chest = subject(.chest, 99)
            #expect(start != subject(.biceps, 6))
            #expect(biceps != chest)
            #expect(start == subject(.endurance, 99))
            func pixels(_ person: PortraitSubject) throws -> Data {
                let image = try #require(art.render(person, detail: false))
                return try #require(image.dataProvider?.data) as Data
            }
            let startingPixels = try pixels(start)
            var paintings = Set<Data>()
            for skill in Skill.lifting {
                let trained = try pixels(subject(skill, 99))
                let changed = trained != startingPixels
                #expect(changed, "Invisible \(skill) with \(weapon)")
                #expect(paintings.insert(trained).inserted, "Repeated build for \(skill) with \(weapon)")
            }
        }
    }

    @Test func outfitsBelongToOneViewerAndOneBody() {
        let traveller = OwnBody(levels: [.chest: 40], worn: [.weapon: "wood_axe", .shield: "wayfarer_shield"])
        let visible = PortraitSubject(traveller: traveller)
        let privateKit = PortraitSubject(traveller: traveller, worn: [:])
        #expect(visible.worn == traveller.worn)
        #expect(privateKit.worn.isEmpty)
        #expect(privateKit != visible)
        #expect(PortraitSubject(traveller: traveller, rival: true) != visible)
        #expect(PortraitSubject(traveller: traveller, worn: [.body: "wood_axe"]).worn.isEmpty)
        #expect(PortraitSubject(traveller: traveller, worn: [.head: "../../unknown"]).worn.isEmpty)
    }

    @Test func everyWearableHasFittingsForBothStances() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        let expected = ItemCatalog.all.filter { $0.slot != nil }
        #expect(Set(art.book.items.keys) == Set(expected.map { $0.id.rawValue }))
        var files = Set<String>()
        for definition in expected {
            let item = try #require(art.book.items[definition.id.rawValue])
            #expect(item.slot == definition.slot)
            if item.slot == .weapon {
                let weapon = try #require(item.weapon)
                #expect(item.twoHanded == ItemCatalog.isTwoHanded(definition.id))
                files.insert(weapon.file)
            } else {
                for pose in art.book.poses.keys {
                    if item.slot == .shield && pose.hasPrefix("two-") { continue }
                    let fit = try #require(item.fits[pose])
                    files.insert(fit.layer.file)
                    if item.slot == .hands {
                        let fingers = try #require(fit.over)
                        files.insert(fingers.file)
                    }
                }
            }
        }
        for file in files {
            #expect(FileManager.default.fileExists(atPath: art.directory.appendingPathComponent(file + ".png").path))
        }
    }

    @Test func equippedDrawingsAcrossBothHandsAndEveryBuild() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        var seen = Set<String>()
        for (upper, lower) in [(1, 1), (20, 20), (40, 40), (60, 60), (80, 80), (99, 99), (20, 80), (80, 20)] {
            let levels = Dictionary(uniqueKeysWithValues: Skill.lifting.map {
                ($0, [Skill.quads, .hamstrings, .glutes, .calves].contains($0) ? lower : upper)
            })
            let body = OwnBody(levels: levels)
            for rival in upper == 1 ? [false, true] : [false] {
                var worn: [WornSlot: ItemID] = [.shield: "wayfarer_shield", .weapon: "wood_axe",
                    .body: "plate_cuirass", .hands: "plate_gauntlets", .cape: "tattered_cape",
                    .legs: "plate_greaves", .feet: "plate_sabatons"]
                let axe = PortraitSubject(traveller: body, rival: rival, worn: worn)
                #expect(axe.worn[.shield] == "wayfarer_shield")
                worn[.weapon] = "ironbound_barbell"
                let guardPose = PortraitSubject(traveller: body, rival: rival, worn: worn)
                #expect(guardPose.worn[.shield] == nil)
                for subject in [axe, guardPose] {
                    seen.insert(subject.figure)
                    #expect(art.render(subject, detail: rival) != nil)
                }
            }
        }
        #expect(seen.count == 18)
        #expect(seen == Set(art.book.poses.keys))
    }
}
