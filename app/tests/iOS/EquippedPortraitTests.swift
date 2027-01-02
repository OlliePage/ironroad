import Foundation
import CoreGraphics
import IronroadCore
import Testing
import UIKit
@testable import Ironroad

@Suite("Equipped portraits")
struct EquippedPortraitTests {
    @MainActor @Test func rivalStartsBarefootAndGrowsWithHisOwnSkills() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        // The asset catalogue and the wardrobe decode into different pixel
        // formats. Compare the two painted figures in a common colour space.
        func pixels(_ image: CGImage) throws -> Data {
            let width = image.width, height = image.height
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let canvas = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            canvas.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return Data(bytes: try #require(canvas.data), count: width * height * 4)
        }
        var builds = Set<Data>()
        let peak = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, 99) })
        let profiles: [[Skill: Int]] = [[:], [.biceps: 99], [.calves: 99], peak]
        for levels in profiles {
            let body = OwnBody(levels: levels)
            let player = try #require(SkillPortrait.image(for: body))
            let rook = try #require(art.render(PortraitSubject(traveller: body, rival: true), detail: true))
            try #require(rook.width == player.width && rook.height == player.height)
            let a = try pixels(player), b = try pixels(rook)
            // Hair, face and the neck transition end above row 88 of 488.
            let neck = 88 * rook.width * 4
            let ownFace = zip(a.prefix(neck), b.prefix(neck)).contains { lhs, rhs in abs(Int(lhs) - Int(rhs)) > 32 }
            let sameBody = zip(a.dropFirst(neck), b.dropFirst(neck)).allSatisfy { lhs, rhs in abs(Int(lhs) - Int(rhs)) <= 2 }
            #expect(ownFace)
            #expect(sameBody)
            let differentBuild = builds.insert(Data(b.dropFirst(neck))).inserted
            #expect(differentBuild)
        }
    }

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

    @Test func everyAdjacentUpgradeHasItsOwnPaintingAndKeepsTheWearer() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        let grades = OutfitGrade.allCases.map { OutfitLadder.live.pieces(in: $0) }
        let legs: Set<Skill> = [.quads, .hamstrings, .glutes, .calves]
        let builds = [(1, 1), (20, 20), (40, 40), (60, 60), (80, 80), (99, 99), (20, 80), (80, 20)]
        let bodies = builds.map { upper, lower in
            OwnBody(levels: Dictionary(uniqueKeysWithValues: Skill.lifting.map {
                ($0, legs.contains($0) ? lower : upper)
            }))
        }
        var seen = Set<String>()
        for (before, after) in zip(grades, grades.dropFirst()) {
            for mask in 0..<32 {
                var kit = [WornSlot: ItemID]()
                for (i, slot) in OutfitLadder.slots.enumerated() {
                    kit[slot] = (mask & (1 << i) == 0 ? before : after)[i].id
                }
                for weapon: ItemID in ["wood_axe", "ironbound_barbell"] {
                    kit[.weapon] = weapon
                    for body in bodies {
                        let subject = PortraitSubject(traveller: body, worn: kit)
                        let key = try #require(art.outfitKey(subject))
                        guard seen.insert(key).inserted else { continue }
                        let painting = try #require(art.outfits[key])
                        for layer in painting.layers + [painting.fingers, painting.rival].compactMap({ $0 }) {
                            let url = art.directory.appendingPathComponent(layer.file + ".png")
                            #expect(FileManager.default.fileExists(atPath: url.path))
                        }
                    }
                }
            }
        }
        #expect(seen.count == 188)
        var kit: [WornSlot: ItemID] = [.head: "ironbound_headguard", .body: "leather_jerkin",
            .hands: "knurled_gauntlets", .legs: "leather_leggings", .feet: "wayfarer_boots"]
        for weapon: ItemID in ["wood_axe", "ironbound_barbell"] {
            kit[.weapon] = weapon
            var drawn = Set<Data>()
            for body in bodies {
                let subject = PortraitSubject(traveller: body, worn: kit)
                let image = try #require(art.render(subject, detail: false))
                let pixels = try #require(image.dataProvider?.data) as Data
                #expect(drawn.insert(pixels).inserted)
            }
        }
        kit[.head] = "blackiron_helm"
        #expect(art.outfitKey(PortraitSubject(traveller: bodies[0], worn: kit)) == nil)
    }

    @Test func outfitsBelongToOneViewerAndOneBody() {
        let traveller = OwnBody(levels: [.chest: 40], worn: [.weapon: "wood_axe", .shield: "wayfarer_shield"])
        let visible = PortraitSubject(traveller: traveller)
        let emptyKit = PortraitSubject(traveller: traveller, worn: [:])
        #expect(visible.worn == traveller.worn)
        #expect(emptyKit.worn.isEmpty)
        #expect(emptyKit != visible)
        #expect(PortraitSubject(traveller: traveller, rival: true) != visible)
        #expect(PortraitSubject(traveller: traveller, worn: [.body: "wood_axe"]).worn.isEmpty)
        #expect(PortraitSubject(traveller: traveller, worn: [.head: "../../unknown"]).worn.isEmpty)
    }

    @Test(.notBeforeARelease("compares the Combat portrait with gear shown and hidden"))
    func hidingGearPreservesTheWearerAndBothWeaponStances() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        var levels = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, 40) })
        levels[.chest] = 64
        levels[.calves] = 55
        let traveller = OwnBody(levels: levels)
        for weapon: ItemID in ["wood_axe", "ironbound_barbell"] {
            let held = PortraitSubject(traveller: traveller, worn: [.weapon: weapon])
            let dressed = PortraitSubject(traveller: traveller, worn: [.weapon: weapon,
                .head: "plate_helm", .body: "blackiron_cuirass", .legs: "plate_greaves", .feet: "plate_sabatons", .hands: "plate_gauntlets"])
            let shown = try #require(art.render(held, detail: true))
            let hidden = try #require(art.render(held, detail: true, showGear: false))
            let stripped = try #require(art.render(dressed, detail: true, showGear: false))
            if weapon == "ironbound_barbell" {
                Attachment.record(try #require(UIImage(cgImage: shown).pngData()), named: "combat-barbell-shown.png")
                Attachment.record(try #require(UIImage(cgImage: hidden).pngData()), named: "combat-barbell-hidden.png")
            }
            #expect(shown.width == hidden.width)
            #expect(shown.height == hidden.height)
            let armed = try #require(shown.dataProvider?.data) as Data
            let bare = try #require(hidden.dataProvider?.data) as Data
            let unmasked = try #require(stripped.dataProvider?.data) as Data
            let weaponDisappears = armed != bare
            let allClothesAndMasksDisappear = unmasked == bare
            // Both weapons end above the lower third. Every pixel of the
            // exposed legs and linen there should stay exactly in place.
            let rows = shown.bytesPerRow * (shown.height / 3)
            let sameStance = armed.suffix(rows) == bare.suffix(rows)
            #expect(weaponDisappears)
            #expect(allClothesAndMasksDisappear)
            #expect(sameStance)
        }
    }

    @Test func everyWearableHasFittingsForBothStances() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        let expected = ItemCatalog.all.filter { $0.slot != nil }
        #expect(Set(art.book.items.keys) == Set(expected.map { $0.id.rawValue }))
        var files = Set<String>()
        let plain = try #require(art.book.rival)
        for (key, pose) in art.book.poses {
            let rival = try #require(pose.rival)
            let bare = try #require(plain[String(key.dropFirst(4))])
            files.formUnion([pose.base.file, rival.file, bare.file])
        }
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
                    if let rival = fit.rival {
                        #expect(item.slot == .head)
                        files.insert(rival.file)
                    }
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
            for rival in [false, true] {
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
                    #expect(art.render(subject, detail: rival && upper == 1) != nil)
                }
            }
        }
        #expect(seen.count == 16)
        #expect(seen == Set(art.book.poses.keys))
    }
}
