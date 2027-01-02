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
        if let build = subject.build, subject.worn.isEmpty {
            SkillPortrait(traveller: build).equatable()
        } else if subject.worn.isEmpty {
            // Rook has a complete standing illustration in his own clothes.
            GeometryReader { room in
                Image("RookFront").resizable().interpolation(.high).scaledToFit()
                    .frame(width: room.size.width, height: room.size.height * 0.94)
                    .position(x: room.size.width / 2, y: room.size.height / 2)
            }
        } else {
            equipped
        }
    }

    private var equipped: some View {
        GeometryReader { room in
            let detail = room.size.height * scale > 240
            ZStack {
                if let painting, painting.subject == subject {
                    Image(decorative: painting.image, scale: 1)
                        .resizable().interpolation(.high).scaledToFit()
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

struct PortraitSubject: Equatable, Sendable {
    let figure: String
    let worn: [WornSlot: ItemID]
    let build: OwnBody?

    init(traveller: OwnBody, rival: Bool = false, worn: [WornSlot: ItemID]? = nil) {
        var kit = (worn ?? traveller.worn).filter { ItemCatalog.item($0.value)?.slot == $0.key }
        let guardPose = kit[.weapon].map(ItemCatalog.isTwoHanded) == true
        if guardPose { kit.removeValue(forKey: .shield) }
        self.worn = kit
        build = rival ? nil : traveller.withoutClothing
        figure = (guardPose ? "two-" : "one-") + (rival ? "Rook" : traveller.frontPortrait)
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

    struct Pose: Decodable {
        let base, forearm, fingers: Layer
    }

    struct Fit: Decodable {
        let layer: Layer
        let over: Layer?
        var cuff: Int? = nil
        var ankle: Layer? = nil
    }

    struct Item: Decodable {
        let slot: WornSlot
        let weapon: Layer?
        let twoHanded: Bool?
        let fits: [String: Fit]
    }

    struct Book: Decodable {
        let poses: [String: Pose]
        let items: [String: Item]
    }

    // Each entry describes a complete dressed figure. Neighbouring outfits
    // share a painting only where both sides of the join are unchanged.
    struct Outfit: Decodable {
        let layers: [Layer]
        let fingers: Layer
        let rival: Layer?
        let relaxed: Layer?
    }

    let directory: URL
    let book: Book
    let outfits: [String: Outfit]
    let accessories: [String: Layer]

    static var bundled: Self? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("PortraitGear") else { return nil }
        return try? Self(directory: url)
    }

    init(directory: URL) throws {
        self.directory = directory
        let decoder = JSONDecoder()
        book = try decoder.decode(Book.self, from: Data(contentsOf: directory.appendingPathComponent("index.json")))
        outfits = try decoder.decode([String: Outfit].self,
            from: Data(contentsOf: directory.appendingPathComponent("armour/index.json")))
        accessories = try decoder.decode([String: Layer].self,
            from: Data(contentsOf: directory.appendingPathComponent("armour/extras.json")))
    }

    private static let grades = Dictionary(uniqueKeysWithValues: OutfitGrade.allCases.flatMap { grade in
        OutfitLadder.live.pieces(in: grade).map { ($0.id, String(grade.rawValue + 1)) }
    })

    func outfitKey(_ subject: PortraitSubject) -> String? {
        let stance = subject.figure.hasPrefix("two-") ? "two-" : "one-"
        let kit = subject.worn
        if subject.build != nil, kit[.head] == "abbey_cowl", kit[.body] == "leather_jerkin",
           kit[.hands] == "abbey_handwraps", kit[.legs] == nil, kit[.feet] == nil {
            return stance + "abbey"
        }
        let grades = OutfitLadder.slots.compactMap { kit[$0].flatMap { Self.grades[$0] } }
        guard grades.count == OutfitLadder.slots.count else { return nil }
        let key = stance + grades.joined()
        return outfits[key] == nil ? nil : key
    }

    func render(_ subject: PortraitSubject, detail: Bool, showGear: Bool = true) -> CGImage? {
        guard let pose = book.poses[subject.figure] else { return nil }
        // Hide only the fitted layers and their masks. The grip and the
        // weapon's canvas still determine where this traveller stands.
        let worn = showGear ? subject.worn : [:]
        let outfit = showGear ? outfitKey(subject).flatMap { outfits[$0] } : nil
        let two = subject.figure.hasPrefix("two-")
        var fits = [WornSlot: Fit]()
        var weapon: Layer?
        for (slot, id) in subject.worn {
            guard let item = book.items[id.rawValue], item.slot == slot else { return nil }
            if slot == .weapon {
                guard item.twoHanded == ItemCatalog.isTwoHanded(id), let layer = item.weapon else { return nil }
                weapon = layer
            } else if showGear && (outfit == nil || !OutfitLadder.slots.contains(slot)) {
                guard let fit = item.fits[subject.figure] else { return nil }
                if let layer = accessories[(two ? "two-" : "one-") + id.rawValue], outfit != nil || subject.build == nil {
                    fits[slot] = Fit(layer: layer, over: nil)
                } else {
                    fits[slot] = fit
                }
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
            // File names come exclusively from the bundled index.
            let url = directory.appendingPathComponent(layer.file + ".png")
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
            canvas.draw(image, in: rect(layer.x, layer.y, layer.width, layer.height))
            return true
        }

        // Recover the broad tones of the exposed skin from this painting
        // before adding accessories. Leave the straps and metal in focus.
        func soften(_ region: CGRect, opacity: Double) {
            guard opacity > 0,
                  let original = canvas.makeImage(),
                  let patch = original.cropping(to: CGRect(
                    x: region.minX * scale, y: CGFloat(canvas.height) - region.maxY * scale,
                    width: region.width * scale, height: region.height * scale)),
                  let small = CGContext(data: nil, width: 9, height: 7, bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            small.interpolationQuality = .high
            small.draw(patch, in: CGRect(x: 0, y: 0, width: small.width, height: small.height))
            guard let tones = small.makeImage() else { return }
            canvas.saveGState()
            canvas.setBlendMode(.sourceAtop)
            for i in 0..<6 {
                let inset = CGFloat(i) / 24
                canvas.addEllipse(in: region.insetBy(dx: inset * region.width, dy: inset * region.height))
                canvas.clip()
                canvas.setAlpha(opacity / CGFloat(6 - i))
                canvas.draw(tones, in: region)
            }
            canvas.restoreGState()
        }

        let sash = worn[.cape] == "ironbelly_sash"
        guard sash || draw(fits[.cape]?.layer) else { return nil }
        let bookInHand = (outfit != nil || subject.build == nil) && worn[.shield] == "book_of_the_dead"
        if bookInHand, !draw(fits[.shield]?.layer) { return nil }
        if let outfit {
            for (index, layer) in outfit.layers.enumerated() {
                let rivalHead = index == 0 && subject.build == nil ? outfit.rival : nil
                guard draw(rivalHead ?? layer) else { return nil }
            }
            if let relaxed = outfit.relaxed, let body = subject.build {
                canvas.saveGState()
                canvas.setAlpha(max(0, 1 - body.growth(.core) * 1.6))
                guard draw(relaxed) else { return nil }
                canvas.restoreGState()
            }
            guard !sash || draw(fits[.cape]?.layer), draw(fits[.neck]?.layer) else { return nil }
        } else {
            canvas.saveGState()
            // A short kilt reveals the calves. Full breeches hide both the
            // linen wrap and the legs. Preserve the toes for open sandals.
            let shoes = fits[.feet]
            let low = shoes?.ankle != nil
            let short = ["leather_leggings", "fellrunners_breeches", "heather_kilt"].contains(worn[.legs]?.rawValue ?? "")
            let footwear = low && !short && worn[.legs] != nil ? shoes?.ankle : shoes?.layer
            let bottom = shoes == nil ? 1536 : (low ? 1230 : 1420)
            if let legs = worn[.legs] {
                // Rook's trousers include his own belt and its shadow.
                canvas.addRect(rect(0, 0, 1024, subject.build == nil ? 621 : 601))
                if !low && legs.rawValue.hasSuffix("_skirt") {
                    // Both robes rise at the sides. Follow the splayed stance
                    // under the folds so the ankles meet the fabric on each side.
                    let centre = subject.figure.hasPrefix("two-") ? 398 : 497
                    func point(_ offset: Int, _ y: Int) -> CGPoint {
                        CGPoint(x: centre + offset - left, y: height + top - y)
                    }
                    canvas.addLines(between: [
                        point(-215, 1190), point(215, 1190), point(310, 1285),
                        point(390, bottom), point(-390, bottom), point(-310, 1285),
                    ])
                    canvas.closePath()
                } else {
                    // Rook's wide stance needs both knees behind the folds of the kilt.
                    let knee = subject.build != nil ? 1116 : (legs == "heather_kilt" ? 1010 : 1072)
                    let hem = short ? knee : 1380
                    if bottom > hem { canvas.addRect(rect(0, hem, 1024, bottom - hem)) }
                }
                canvas.clip()
            } else {
                canvas.clip(to: rect(0, 0, 1024, bottom))
            }
            if let head = worn[.head]?.rawValue, !head.contains("goggles") && !head.contains("wreath") && !head.contains("laurel") {
                // The hair is inside the helmet or lining. Preserve the eyes
                // through the opening and the shoulders under the collar.
                let centre = subject.figure.hasPrefix("two-") ? 375 : 505
                canvas.addRect(rect(0, 214, 1024, 1322))
                // Rook's fitted head includes his face and the lining.
                if subject.build != nil { canvas.addRect(rect(centre - 78, 71, 156, 143)) }
                canvas.clip()
            }
            guard draw(pose.base) else { return nil }
            if let body = subject.build {
                let centre = two ? 383 : 498
                soften(rect(centre - 147, 260, 294, 196), opacity: 0.42 - body.growth(.chest) * 0.75)
                soften(rect(centre - 116, 385, 232, 226), opacity: 0.42 - body.growth(.core) * 0.75)
            }
            canvas.restoreGState()
            let robe = subject.build == nil && worn[.legs]?.rawValue.hasSuffix("_skirt") == true
            // Long hems overlap both the stocking and the shoe. Tuck
            // trousers inside tall boots at each painting's own cuff.
            if robe || low, !draw(footwear) { return nil }
            canvas.saveGState()
            if low && !robe {
                canvas.addRect(rect(0, 0, 400, two ? 1360 : 1394))
                canvas.addRect(rect(400, 0, 624, 1394))
                canvas.clip()
            } else if !robe, let cuff = shoes?.cuff {
                canvas.clip(to: rect(0, 0, 1024, cuff))
            }
            guard draw(fits[.legs]?.layer) else { return nil }
            canvas.restoreGState()
            if !robe && !low, !draw(footwear) { return nil }
            guard draw(fits[.body]?.layer),
                  !sash || draw(fits[.cape]?.layer), draw(fits[.neck]?.layer), draw(fits[.head]?.layer),
                  draw(pose.forearm) else { return nil }
        }
        if let body = subject.build {
            guard let clothed = canvas.makeImage(),
                  let person = Self.fit(clothed, body: body, two: two, scale: scale, left: left, top: top,
                                        dressed: outfit != nil)
            else { return nil }
            canvas.saveGState()
            canvas.setBlendMode(.copy)
            canvas.draw(person, in: CGRect(x: 0, y: 0, width: CGFloat(canvas.width) / scale,
                                          height: CGFloat(canvas.height) / scale))
            canvas.restoreGState()
        }
        guard draw(fits[.hands]?.layer), draw(showGear ? weapon : nil),
              !showGear || weapon == nil || draw(outfit?.fingers ?? fits[.hands]?.over ?? pose.fingers),
              draw(fits[.ring]?.layer),
              bookInHand || draw(fits[.shield]?.layer) else { return nil }
        return canvas.makeImage()
    }

    /// Centres in the two 1024 × 1536 grip paintings. A skill pushes the
    /// nearby contour outwards, falling to zero before the next joint. Keep
    /// the fitted clothes on the same surface and the weapon perfectly rigid.
    private static func fit(_ image: CGImage, body: OwnBody, two: Bool, scale: Double,
                            left: Int, top: Int, dressed: Bool) -> CGImage? {
        let centre = two ? 391.0 : 498.0
        // These whole-figure paintings start at the middle build. The
        // older individual pieces already incorporate their nearest anchor.
        let base = dressed ? (upper: 0.48, lower: 0.48) : body.frontPortraitGrowth
        let shoulder = body.growth(.shoulders) - base.upper
        let chest = body.growth(.chest) - base.upper
        let back = body.growth(.back) - base.upper
        let core = body.growth(.core) - base.upper
        // Forearms and the outer edges of the lower legs are fixed in the
        // fitted paintings. Shape those from the middle build in every pose.
        let biceps = body.growth(.biceps) - 0.48
        let triceps = body.growth(.triceps) - 0.48
        let forearms = body.growth(.forearms) - 0.48
        let hips = body.growth(.glutes) - base.lower
        let quads = body.growth(.quads) - base.lower
        let hamstrings = body.growth(.hamstrings) - base.lower
        let calves = body.growth(.calves) - 0.45
        func bell(_ position: Double, _ radius: Double) -> Double {
            let t = max(0, 1 - abs(position) / radius)
            return t * t * (3 - 2 * t)
        }
        let area = CGRect(x: -Double(left) * scale, y: (210 - Double(top)) * scale,
                          width: 905 * scale, height: 1190 * scale)
        return PhysiqueRaster.warp(image, regions: [area], step: max(2, Int(10 * scale))) { px, py in
            let x = px / scale + Double(left), y = py / scale + Double(top)
            let side = x < centre ? -1.0 : 1.0
            let u = abs(x - centre)
            var dx = 0.0, dy = 0.0
            if y < 720 {
                let pec = chest * bell(y - 363, 106)
                dx += (pec * 36 + back * 34 * bell(y - 432, 122)
                       - core * 16 * bell(y - 536, 83)) * bell(u - 126, 120)
                dy += pec * bell(u - 78, 91) * 23
                let cap = shoulder * bell(y - 324, 100) * bell(u - (two ? 210 : 205), 112)
                dx += cap * 49
                dy -= cap * 20
                if two && side > 0 {
                    // The raised arm crosses the trunk. The hand and wrist
                    // remain on the shaft while the elbow opens outwards.
                    let arm = bell(x - 607, 107)
                    dy += arm * (biceps * 34 * bell(y - 452, 71) - triceps * 39 * bell(y - 361, 79))
                    dy += forearms * 39 * bell(y - 544, 82) * bell(x - 664, 90)
                } else {
                    let axis = two ? 212 + (y - 385) * 0.65 : 197 + (y - 385) * 0.38
                    dx += (triceps * 35 * bell(u - axis - 48, 76)
                           - biceps * 37 * bell(u - axis + 37, 75)) * bell(y - 451, 99)
                    let forearm = two ? 271 - (y - 534) * 0.55 : 268 + (y - 560) * 0.23
                    dx += forearms * (u - forearm) * 0.82 * bell(u - forearm, 129)
                        * bell(y - (two ? 562 : 598), two ? 60 : 110)
                }
            }
            if y > 610 {
                dx += hips * 32 * bell(y - 791, 180) * bell(u - 174, 100)
                let stance = two ? 193.0 : 157.0
                dx += (quads * 45 * bell(y - 944, 148) + hamstrings * 34 * bell(y - 1007, 112))
                    * bell(u - stance - 47, 105)
                let shin = (two ? 225.0 : 169.0) + (y - 1100) * (two ? 0.26 : 0.14)
                dx += calves * (u - shin) * 0.65 * bell(u - shin, 165) * bell(y - 1201, 182)
            }
            if dressed {
                // Carry the whole silhouette with the skeleton, including
                // the outside edge of the armour. Lock the closed fists to
                // the shaft and the boots to the ground in both poses.
                let lift = shoulder * 0.52 + chest * 0.28 + back * 0.20
                let torso = bell(y - 388, 232) * min(u, 256) * 0.19 * lift
                let thigh = (quads + hamstrings + hips) / 3
                // Both legs meet at the same stationary centre seam.
                let leg = bell(y - 925, 310) * (u - (two ? 184 : 147)) * 0.27 * thigh
                dx = (dx * (y < 640 ? 0.46 : 0.68) + torso + leg) * (1 - bell(u, 116))
                dy *= 0.52
            }
            // An isolated cuirass or a first weapon needs the same fixed
            // contact points as a complete suit, even as the upper arm grows.
            if dressed || two {
                let grip = two
                    ? max(bell(x - 512, 180) * bell(y - 459, 176),
                          bell(x - 216, 180) * bell(y - 685, 176))
                    : bell(u - 275, 155) * bell(y - 819, 180)
                let free = max(0, 1 - grip * 2.8)
                dx *= free
                dy *= free
            }
            return (px - dx * side * scale, py - dy * scale)
        }
    }
}
