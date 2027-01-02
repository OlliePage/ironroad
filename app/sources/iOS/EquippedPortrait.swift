import CoreGraphics
import Foundation
import ImageIO
import IronroadCore
import SwiftUI

/// Draw only this traveller's current kit. An explicit empty loadout clears all slots.
struct EquippedPortrait: View {
    let subject: PortraitSubject
    let showGear: Bool
    @Environment(\.displayScale) private var scale
    @State private var painting: (subject: PortraitSubject, image: CGImage)?

    init(traveller: OwnBody, rival: Bool = false, worn: [WornSlot: ItemID]? = nil, showGear: Bool = true) {
        subject = PortraitSubject(traveller: traveller, rival: rival, worn: worn)
        self.showGear = showGear
    }

    var body: some View {
        GeometryReader { room in
            let detail = room.size.height * scale > 240
            ZStack {
                if let painting, painting.subject == subject {
                    StandingPortrait(image: painting.image)
                } else {
                    Color.clear
                }
            }
            .frame(width: room.size.width, height: room.size.height)
            .task(id: Request(subject: subject, detail: detail, showGear: showGear)) {
                let picture = await PortraitPainter.shared.draw(subject, detail: detail, showGear: showGear)
                guard !Task.isCancelled else { return }
                painting = picture.map { (subject, $0) }
            }
        }
    }

    private struct Request: Equatable {
        let subject: PortraitSubject
        let detail: Bool
        let showGear: Bool
    }
}

/// All canvases share a 1610-unit vertical scale. Fit the widest weapon
/// envelope once, so a change in transparent margins never shrinks a wearer.
struct StandingPortrait: View {
    let image: CGImage
    static let aspect: CGFloat = 1440 / 1610

    static func height(in room: CGSize) -> CGFloat {
        min(room.height, room.width / aspect)
    }

    var body: some View {
        GeometryReader { room in
            let height = Self.height(in: room.size)
            Image(decorative: image, scale: 1)
                .resizable().interpolation(.high)
                .frame(width: height * CGFloat(image.width) / CGFloat(image.height), height: height)
                .position(x: room.size.width / 2, y: room.size.height / 2)
        }
    }
}

struct PortraitSubject: Equatable, Sendable {
    let figure: String
    let worn: [WornSlot: ItemID]
    let build: OwnBody
    let rival: Bool

    init(traveller: OwnBody, rival: Bool = false, worn: [WornSlot: ItemID]? = nil) {
        var kit = (worn ?? traveller.worn).filter { ItemCatalog.item($0.value)?.slot == $0.key }
        let guardPose = kit[.weapon].map(ItemCatalog.isTwoHanded) == true
        if guardPose { kit.removeValue(forKey: .shield) }
        self.worn = kit
        self.rival = rival
        build = traveller.withoutClothing
        figure = (guardPose ? "two-" : "one-") + traveller.frontPortrait
    }
}

/// Decode away from the main actor. Only the requesting view keeps its painting.
/// No persistent cache or fallback to a previous wearer, even while offline.
private actor PortraitPainter {
    static let shared = PortraitPainter()
    private lazy var art = EquippedPortraitArt.bundled

    func draw(_ subject: PortraitSubject, detail: Bool, showGear: Bool) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return autoreleasepool { art?.render(subject, detail: detail, showGear: showGear) }
    }
}

struct EquippedPortraitArt {
    struct Layer: Decodable {
        let file: String
        let x, y, width, height: Int
    }

    struct Definition: Decodable {
        let chest, core, shoulders, upper, forearms, legs: Layer
    }

    struct Pose: Decodable {
        let definition: Definition
        let base, forearm, fingers: Layer
        let rival: Layer?
    }

    struct Fit: Decodable {
        let layer: Layer
        let over: Layer?
        var rival: Layer? = nil
        var erase: Layer? = nil
        var belt: Layer? = nil
        var withGreaves: Layer? = nil
        var withTallBoots: Layer? = nil
    }

    struct Item: Decodable {
        let slot: WornSlot
        let weapon: Layer?
        let twoHanded: Bool?
        let handle: String?
        let fits: [String: Fit]
    }

    struct Book: Decodable {
        let poses: [String: Pose]
        let items: [String: Item]
        let handles: [String: [String: Grip]]
    }

    struct Grip: Decodable {
        let palm, fingers: Layer
    }

    let directory: URL
    let book: Book

    static var bundled: Self? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("PortraitGear") else { return nil }
        return try? Self(directory: url)
    }

    init(directory: URL) throws {
        self.directory = directory
        let decoder = JSONDecoder()
        book = try decoder.decode(Book.self, from: Data(contentsOf: directory.appendingPathComponent("index.json")))
    }

    private func read(_ layer: Layer) -> CGImage? {
        let url = directory.appendingPathComponent(layer.file + ".png")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    func render(_ subject: PortraitSubject, detail: Bool, showGear: Bool = true) -> CGImage? {
        let body = subject.build
        guard let pose = book.poses[subject.figure],
              let base = subject.rival ? pose.rival : pose.base else { return nil }
        // Hide only the fitted layers and their masks. The grip and the
        // weapon's canvas still determine where this traveller stands.
        let worn = showGear ? subject.worn : [:]
        let two = subject.figure.hasPrefix("two-")
        var fits = [WornSlot: Fit]()
        var weapon: Layer?
        var hold: Grip?
        for (slot, id) in subject.worn {
            guard let item = book.items[id.rawValue], item.slot == slot else { return nil }
            if slot == .weapon {
                guard item.twoHanded == ItemCatalog.isTwoHanded(id), let layer = item.weapon else { return nil }
                weapon = layer
                if showGear && !two {
                    let glove = worn[.hands]?.rawValue ?? "bare"
                    guard let angle = item.handle, let grip = book.handles[glove]?[angle] else { return nil }
                    hold = grip
                }
            } else if showGear {
                guard let fit = item.fits[subject.figure] else { return nil }
                fits[slot] = fit
            }
        }

        // Use the weapon's own registration, including the negative origin
        // needed for the long flail, caber and double-ended bars.
        let left = weapon?.x ?? -52
        let top = weapon?.y ?? -40
        let width = weapon?.width ?? 1104
        let height = weapon?.height ?? 1610
        let scale: CGFloat = detail ? 0.5 : 0.15
        guard let canvas = CGContext(data: nil, width: Int(CGFloat(width) * scale),
                                     height: Int(CGFloat(height) * scale), bitsPerComponent: 8,
                                     bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        canvas.scaleBy(x: scale, y: scale)
        canvas.interpolationQuality = .high

        func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> CGRect {
            CGRect(x: x - left, y: height + top - y - h, width: w, height: h)
        }

        func draw(_ layer: Layer?) -> Bool {
            guard let layer else { return true }
            guard let image = read(layer) else { return false }
            canvas.draw(image, in: rect(layer.x, layer.y, layer.width, layer.height))
            return true
        }

        // Anatomical highlights belong to the wearer. The endpoints were
        // painted in the same light, then registered at the skin landmarks.
        // Training a single muscle must never swap the whole illustration.
        func definition(_ layer: Layer, _ level: Double) -> Bool {
            let t = min(1, max(0, (level - 0.14) / 0.86))
            guard t > 0 else { return true }
            canvas.saveGState()
            defer { canvas.restoreGState() }
            canvas.setAlpha(t * t * (3 - 2 * t))
            canvas.setBlendMode(.sourceAtop)
            return draw(layer)
        }

        let sash = worn[.cape] == "ironbelly_sash"
        let bookInHand = worn[.shield] == "book_of_the_dead"
        canvas.saveGState()
        let shoes = fits[.feet]
        if let head = worn[.head]?.rawValue, !head.contains("goggles") && !head.contains("wreath") && !head.contains("laurel") {
            // The lining includes the face. Preserve only the neck and
            // shoulders beneath it. No skin window can cross the rim.
            let neck = head == "plate_helm" || head == "blackiron_helm" ? 229 : 214
            canvas.clip(to: rect(0, neck, 1024, 1536 - neck))
        }
        let skin = pose.definition
        guard draw(base),
              definition(skin.shoulders, body.growth(.shoulders)),
              definition(skin.chest, body.growth(.chest)),
              definition(skin.core, body.growth(.core)),
              definition(skin.upper, (body.growth(.biceps) + body.growth(.triceps)) / 2),
              definition(skin.forearms, body.growth(.forearms)),
              definition(skin.legs, body.growth(.calves)) else { return nil }
        canvas.setBlendMode(.destinationOut)
        for slot in [WornSlot.legs, .feet, .hands] {
            guard draw(fits[slot]?.erase) else { return nil }
        }
        if hold != nil { canvas.clear(rect(121, 725, 161, 172)) }
        canvas.restoreGState()
        let head = fits[.head]
        let legwear = fits[.legs]
        let tallBoots = worn[.feet].map {
            ["wayfarer_boots", "wooden_heeled_boots", "roadwarden_boots", "hobnailed_boots",
             "tidewalker_boots"].contains($0.rawValue)
        } ?? false
        let greaves = worn[.legs] == "plate_greaves" || worn[.legs] == "blackiron_greaves"
        let lower = (tallBoots ? legwear?.withTallBoots : nil) ?? legwear?.layer
        let feet = (greaves ? shoes?.withGreaves : nil) ?? shoes?.layer
        let longChest = worn[.body].map {
            ["plate_cuirass", "blackiron_cuirass", "silver_stag_cuirass",
             "golden_stag_cuirass", "chain_hauberk"].contains($0.rawValue)
        } ?? false
        let skirt = worn[.legs]?.rawValue.hasSuffix("_skirt") == true
        let covered = longChest || (skirt && worn[.body] != nil)
        guard !skirt || draw(feet), draw(lower), covered || draw(legwear?.belt),
              skirt || draw(feet), draw(fits[.body]?.layer), draw(fits[.cape]?.over),
              !sash || draw(fits[.cape]?.layer), draw(fits[.neck]?.layer),
              draw(subject.rival ? head?.rival ?? head?.layer : head?.layer) else { return nil }
        // Only the high arm crosses the torso. Bring it back across a
        // new garment before closing the fingers around the shaft.
        if two && (fits[.body] != nil || fits[.legs] != nil || sash || fits[.neck] != nil) {
            guard draw(pose.forearm) else { return nil }
        }
        canvas.saveGState()
        if hold != nil { canvas.clip(to: rect(498, 0, 526, 1536)) }
        guard draw(fits[.hands]?.layer) else { return nil }
        canvas.restoreGState()
        // Behind the wearer so masks cannot cut holes through the cloak.
        canvas.saveGState()
        canvas.setBlendMode(.destinationOver)
        guard !bookInHand || (draw(fits[.shield]?.over) && draw(fits[.shield]?.layer)),
              sash || draw(fits[.cape]?.layer) else { return nil }
        canvas.restoreGState()
        guard let clothed = canvas.makeImage(),
              let person = Self.fit(clothed, body: body, two: two, scale: scale, left: left, top: top)
        else { return nil }
        canvas.saveGState()
        canvas.setBlendMode(.copy)
        canvas.draw(person, in: CGRect(x: 0, y: 0, width: CGFloat(canvas.width) / scale,
                                      height: CGFloat(canvas.height) / scale))
        canvas.restoreGState()
        let ringCovered = worn[.hands].map { !["twinbell_bracers", "linen_wrist_wraps"].contains($0.rawValue) } ?? false
        // A tool goes through the grasp. The palm and curled fingers
        // are painted around its centreline, not cut from a resting fist.
        guard draw(hold?.palm), draw(showGear ? weapon : nil),
              !showGear || weapon == nil || draw(hold?.fingers ?? fits[.hands]?.over ?? pose.fingers),
              ringCovered || draw(fits[.ring]?.layer),
              bookInHand || draw(fits[.shield]?.layer) else { return nil }
        return canvas.makeImage()
    }

    /// Independent of the equipment list, outfit completeness, level
    /// requirements and selected catalogue key. Inverse sample around the
    /// two skeletons, in the 1024 × 1536 coordinates of the master paintings.
    private static func fit(_ image: CGImage, body: OwnBody, two: Bool, scale: Double,
                            left: Int, top: Int) -> CGImage? {
        let centre = two ? 391.0 : 498.0
        let shoulder = body.growth(.shoulders) - 0.22
        let chest = body.growth(.chest) - 0.22
        let back = body.growth(.back) - 0.22
        let core = body.growth(.core)
        let biceps = body.growth(.biceps) - (two ? 0.34 : 0.22)
        let triceps = body.growth(.triceps) - (two ? 0.34 : 0.22)
        let forearms = body.growth(.forearms) - (two ? 0.34 : 0.22)
        let hips = body.growth(.glutes) - 0.28
        let quads = body.growth(.quads) - 0.30
        let hamstrings = body.growth(.hamstrings) - 0.30
        let calves = body.growth(.calves) - 0.38
        func bell(_ position: Double, _ radius: Double) -> Double {
            let t = max(0, 1 - abs(position) / radius)
            return t * t * (3 - 2 * t)
        }
        let area = CGRect(x: -Double(left) * scale, y: (210 - Double(top)) * scale,
                          width: 966 * scale, height: 1190 * scale)
        return PhysiqueRaster.warp(image, regions: [area], step: max(2, Int(8 * scale))) { px, py in
            let x = px / scale + Double(left), y = py / scale + Double(top)
            let side = x < centre ? -1.0 : 1.0
            let u = abs(x - centre)
            var dx = 0.0, dy = 0.0
            if y < 720 {
                let pec = chest * bell(y - 378, 133)
                // Spread the chest over a broad plane. Keep the sternum
                // and fasteners steady and let both shoulders sit outside it.
                let reach = min(1, max(0, (u - 35) / 142))
                let breadth = reach * (2 - reach)
                let lats = back * bell(y - 418, 141)
                dx += (pec * 13 + lats * 12) * breadth * bell(u - 152, 204)
                dx -= core * 9 * bell(y - 551, 103) * bell(u - 137, 99)
                let cap = shoulder * bell(y - 351, 157) * breadth
                dx += cap * (two ? 23 : 29) * bell(u - 245, 155)
                dy += pec * 9 * bell(u - 86, 100) - cap * 11 * bell(u - 213, 164)

                // Keep the planes carrying the two shoulder straps broad
                // and flat at peak strength. This is part of the skeleton
                // in both poses, even when there is no harness.
                let strap = bell(u - 143, 64) * bell(y - 355, 75)
                dx -= (u - 143) * 0.16 * body.growth(.shoulders) * strap

                // The upper arm, with two independent muscle bellies.
                // The outside edge carries more mass to clear the ribs.
                if two && side > 0 {
                    let high = bell(x - 620, 153)
                    dx += high * (triceps * 25 + biceps * 17) * bell(y - 405, 144)
                    dy += high * (biceps * 22 * bell(y - 457, 117) - triceps * 23 * bell(y - 353, 129))
                    dy += forearms * 25 * bell(y - 539, 96) * bell(x - 664, 126)
                } else {
                    let axis = (two ? 189.0 : 171.0) + (y - 400) * (two ? 0.58 : 0.34)
                    let across = u - axis
                    let arm = bell(y - (two ? 447 : 460), 145)
                    let outside = bell(across - 65, 124)
                    let inside = bell(across + 43, 93)
                    dx += ((triceps * 28 + biceps * 13) * outside - biceps * 12 * inside) * arm
                    let forearm = two ? 258 - (y - 549) * 0.45 : 246 + (y - 569) * 0.25
                    let distance = u - forearm
                    dx += forearms * max(-18, min(28, distance * 0.52)) * bell(distance, 185)
                        * bell(y - (two ? 548 : 592), two ? 105 : 129)
                }
            }
            if y > 610 {
                dx += hips * 22 * bell(y - 792, 185) * bell(u - 187, 126)
                let thigh = two ? 248.0 : 214.0
                dx += (quads * 23 * bell(y - 928, 212) + hamstrings * 20 * bell(y - 1016, 190))
                    * bell(u - thigh, 149)
                let shin = (two ? 216.0 : 166.0) + (y - 1100) * (two ? 0.24 : 0.14)
                let distance = u - shin
                dx += calves * max(-18, min(22, distance * 0.39)) * bell(distance, 245) * bell(y - 1190, 210)
            }
            // No deflection in either palm. Let the wrist take the strain.
            let grip = two
                ? max(bell(x - 512, 164) * bell(y - 459, 157),
                      bell(x - 216, 174) * bell(y - 685, 175))
                : bell(u - 275, 165) * bell(y - 819, 169)
            let free = max(0, 1 - grip * 3.2)
            return (px - dx * side * scale * free, py - dy * scale * free)
        }
    }
}
