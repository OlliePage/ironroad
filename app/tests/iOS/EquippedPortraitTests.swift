import Foundation
import CoreGraphics
import IronroadCore
import Testing
import SwiftUI
import UIKit
@testable import Ironroad

@Suite("Equipped portraits")
struct EquippedPortraitTests {
    @Test @MainActor func changingKitKeepsTheSameCameraInNarrowRooms() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        let traveller = OwnBody(levels: [:])
        let weapons: [ItemID?] = [nil, "wood_axe", "ironbound_barbell"]
        for size in [CGSize(width: 65, height: 86), CGSize(width: 92, height: 116),
                     CGSize(width: 110, height: 180), CGSize(width: 240, height: 220)] {
            var extents = [Int]()
            for weapon in weapons {
                let kit: [WornSlot: ItemID] = weapon.map { [.weapon: $0] } ?? [:]
                let subject = PortraitSubject(traveller: traveller, worn: kit)
                let source = try #require(art.render(subject, detail: true, showGear: false))
                let renderer = ImageRenderer(content: StandingPortrait(image: source)
                    .frame(width: size.width, height: size.height))
                renderer.scale = 3
                let image = try #require(renderer.cgImage)
                let bytes = try pixels(image)
                let occupied = (0..<image.height).filter { y in
                    (0..<image.width).contains { x in bytes[4 * (y * image.width + x) + 3] > 128 }
                }
                let start = try #require(occupied.first)
                let end = try #require(occupied.last)
                extents.append(end - start)
            }
            // The raised stance has bent legs. The resting and axe poses are identical.
            #expect(abs(extents[0] - extents[1]) <= 2)
            #expect(abs(extents[0] - extents[2]) < extents[0] / 12)
        }
    }

    // Normalise the colour space and row padding. Regions in the review
    // are measured from the top left of the exported PNG.
    private func pixels(_ image: CGImage, excluding region: CGRect? = nil) throws -> Data {
        let width = image.width, height = image.height
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let canvas = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        if let region {
            canvas.clear(CGRect(x: region.minX, y: CGFloat(height) - region.maxY,
                                width: region.width, height: region.height))
        }
        return Data(bytes: try #require(canvas.data), count: width * height * 4)
    }

    private func expectChange(_ before: CGImage, _ after: CGImage, confinedTo region: CGRect) throws {
        try #require(before.width == after.width && before.height == after.height)
        let changed = try pixels(before) != pixels(after)
        let local = try pixels(before, excluding: region) == pixels(after, excluding: region)
        #expect(changed, "The equipped item is missing")
        #expect(local, "Changing this item affected pixels outside \(region)")
    }

    @Test func rivalStartsBarefootAndGrowsWithHisOwnSkills() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        var builds = Set<Data>()
        let peak = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, 99) })
        let profiles: [[Skill: Int]] = [[:], [.biceps: 99], [.calves: 99], peak]
        for levels in profiles {
            let body = OwnBody(levels: levels)
            let player = try #require(art.render(PortraitSubject(traveller: body), detail: true))
            let rook = try #require(art.render(PortraitSubject(traveller: body, rival: true), detail: true))
            try #require(player.width == 552 && player.height == 805)
            try #require(rook.width == player.width && rook.height == player.height)
            let a = try pixels(player), b = try pixels(rook)
            // The jaw shadow ends at y=283 on the 1536-unit master.
            // Include the 40-unit top margin and the 1:2 detail scale.
            let neck = 162 * rook.width * 4
            let ownFace = zip(a.prefix(neck), b.prefix(neck)).contains { lhs, rhs in abs(Int(lhs) - Int(rhs)) > 32 }
            let sameBody = a.dropFirst(neck) == b.dropFirst(neck)
            #expect(ownFace)
            #expect(sameBody)
            let differentBuild = builds.insert(Data(b.dropFirst(neck))).inserted
            #expect(differentBuild)
        }
    }

    @Test func aRingChangesOnlyTheFinger() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        let body = OwnBody(levels: [.shoulders: 60, .forearms: 99, .quads: 20])
        for rival in [false, true] {
            let plain = try #require(art.render(PortraitSubject(traveller: body, rival: rival), detail: true))
            for ring: ItemID in ["lotus_band", "quarryman_ring"] {
                let subject = PortraitSubject(traveller: body, rival: rival, worn: [.ring: ring])
                let shown = try #require(art.render(subject, detail: true))
                let hidden = try #require(art.render(subject, detail: true, showGear: false))
                try expectChange(plain, shown, confinedTo: CGRect(x: 404, y: 424, width: 32, height: 32))
                let stripped = try pixels(plain) == pixels(hidden)
                #expect(stripped)
            }
        }
    }

    @Test func handwrapsAndBootsKeepTheSameHoodAndJerkin() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        for level in [5, 40, 99] {
            let levels = Dictionary(uniqueKeysWithValues: Skill.lifting.map { ($0, level) })
            let body = OwnBody(levels: levels)
            for rival in [false, true] {
                for raised in [false, true] {
                    try autoreleasepool {
                        var kit: [WornSlot: ItemID] = [.head: "abbey_cowl", .body: "leather_jerkin"]
                        if raised { kit[.weapon] = "ironbound_barbell" }
                        func portrait() throws -> CGImage {
                            let subject = PortraitSubject(traveller: body, rival: rival, worn: kit)
                            return try #require(art.render(subject, detail: true))
                        }
                        let vest = try portrait()
                        kit[.hands] = "abbey_handwraps"
                        let wrapped = try portrait()
                        kit[.feet] = "wayfarer_boots"
                        let booted = try portrait()
                        // Even the raised hand is below the entire 180 px
                        // hood check. Every pixel above it must be identical.
                        let wrists = CGRect(x: 0, y: raised ? 210 : 340, width: vest.width, height: raised ? 200 : 130)
                        try expectChange(vest, wrapped, confinedTo: wrists)
                        try expectChange(wrapped, booted, confinedTo: CGRect(x: 0, y: 580, width: vest.width, height: 225))
                    }
                }
            }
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

    @Test func everyAdjacentUpgradeHasACompleteDistinctFit() throws {
        let art = try #require(EquippedPortraitArt.bundled)
        let grades = OutfitGrade.allCases.map { OutfitLadder.live.pieces(in: $0) }
        let legs: Set<Skill> = [.quads, .hamstrings, .glutes, .calves]
        let builds = [(1, 1), (20, 20), (40, 40), (60, 60), (80, 80), (99, 99), (20, 80), (80, 20)]
        let bodies = builds.map { upper, lower in
            OwnBody(levels: Dictionary(uniqueKeysWithValues: Skill.lifting.map {
                ($0, legs.contains($0) ? lower : upper)
            }))
        }
        var kits = Set<[ItemID]>()
        for (before, after) in zip(grades, grades.dropFirst()) {
            for mask in 0..<32 {
                kits.insert(OutfitLadder.slots.indices.map { i in
                    (mask & (1 << i) == 0 ? before : after)[i].id
                })
            }
        }
        try #require(kits.count == 94)
        // Check every component here. The offline art review also renders
        // the full 94 × 2 × 8 × 2 matrix through this same compositor.
        for body in bodies {
            for weapon: ItemID in ["wood_axe", "ironbound_barbell"] {
                var players = Set<[String]>(), rivals = Set<[String]>()
                for ids in kits {
                    var worn = Dictionary(uniqueKeysWithValues: zip(OutfitLadder.slots, ids))
                    worn[.weapon] = weapon
                    let subject = PortraitSubject(traveller: body, worn: worn)
                    try #require(subject.worn == worn)
                    var player = [String](), rival = [String]()
                    for (slot, id) in zip(OutfitLadder.slots, ids) {
                        guard let item = art.book.items[id.rawValue], item.slot == slot,
                              let fit = item.fits[subject.figure] else {
                            Issue.record("No \(slot) fit for \(id) in \(subject.figure)")
                            return
                        }
                        player.append(fit.layer.file)
                        rival.append((fit.rival ?? fit.layer).file)
                    }
                    players.insert(player)
                    rivals.insert(rival)
                }
                #expect(players.count == 94)
                #expect(rivals.count == 94)
            }
        }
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
            // A distant upgrade and its removal must keep the original
            // jerkin, hands, legs and feet on the very same wearer.
            for rival in [false, true] {
                var distant = kit
                distant[.head] = "blackiron_helm"
                let complete = PortraitSubject(traveller: bodies[6], rival: rival, worn: distant)
                distant[.head] = nil
                let partial = PortraitSubject(traveller: bodies[6], rival: rival, worn: distant)
                let shown = try #require(art.render(complete, detail: true))
                let bare = try #require(art.render(partial, detail: true))
                try expectChange(bare, shown, confinedTo: CGRect(x: 0, y: 0, width: shown.width, height: 180))
            }
        }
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
        let hands = ["bare"] + expected.filter { $0.slot == .hands }.map { $0.id.rawValue }
        #expect(Set(art.book.handles.keys) == Set(hands))
        for pose in art.book.poses.values {
            let rival = try #require(pose.rival)
            let skin = pose.definition
            files.formUnion([pose.base, pose.forearm, pose.fingers, rival, skin.chest,
                             skin.core, skin.shoulders, skin.upper, skin.forearms, skin.legs].map(\.file))
        }
        for definition in expected {
            let item = try #require(art.book.items[definition.id.rawValue])
            #expect(item.slot == definition.slot)
            if item.slot == .weapon {
                let weapon = try #require(item.weapon)
                #expect(item.twoHanded == ItemCatalog.isTwoHanded(definition.id))
                files.insert(weapon.file)
                if !ItemCatalog.isTwoHanded(definition.id) {
                    let angle = try #require(item.handle)
                    for hand in hands {
                        let grip = try #require(art.book.handles[hand]?[angle])
                        files.formUnion([grip.palm.file, grip.fingers.file])
                    }
                }
            } else {
                for pose in art.book.poses.keys {
                    if item.slot == .shield && pose.hasPrefix("two-") { continue }
                    let fit = try #require(item.fits[pose])
                    files.insert(fit.layer.file)
                    files.formUnion([fit.over, fit.erase, fit.withTallBoots, fit.withGreaves].compactMap { $0?.file })
                    if definition.id == "plate_greaves" || definition.id == "blackiron_greaves" {
                        let belt = try #require(fit.belt)
                        files.insert(belt.file)
                    }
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
