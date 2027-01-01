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

    let directory: URL
    let book: Book

    static var bundled: Self? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("PortraitGear"),
              let data = try? Data(contentsOf: url.appendingPathComponent("index.json")),
              let book = try? JSONDecoder().decode(Book.self, from: data) else { return nil }
        return Self(directory: url, book: book)
    }

    func render(_ subject: PortraitSubject, detail: Bool, showGear: Bool = true) -> CGImage? {
        guard let pose = book.poses[subject.figure] else { return nil }
        // Hide only the fitted layers and their masks. The grip and the
        // weapon's canvas still determine where this traveller stands.
        let worn = showGear ? subject.worn : [:]
        var fits = [WornSlot: Fit]()
        var weapon: Layer?
        for (slot, id) in subject.worn {
            guard let item = book.items[id.rawValue], item.slot == slot else { return nil }
            if slot == .weapon {
                guard item.twoHanded == ItemCatalog.isTwoHanded(id), let layer = item.weapon else { return nil }
                weapon = layer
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
            // File names come exclusively from the bundled index.
            let url = directory.appendingPathComponent(layer.file + ".png")
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
            canvas.draw(image, in: rect(layer.x, layer.y, layer.width, layer.height))
            return true
        }

        let sash = worn[.cape] == "ironbelly_sash"
        guard sash || draw(fits[.cape]?.layer) else { return nil }
        canvas.saveGState()
        // A short kilt reveals the calves. Full breeches hide both the
        // linen wrap and the legs. Preserve the toes for open sandals.
        let bottom = worn[.feet] == nil ? 1536 : 1420
        if let legs = worn[.legs] {
            canvas.addRect(rect(0, 0, 1024, 601))
            if legs.rawValue.hasSuffix("_skirt") {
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
                let short = ["leather_leggings", "fellrunners_breeches", "heather_kilt"].contains(legs.rawValue)
                let hem = short ? 1116 : 1380
                canvas.addRect(rect(0, hem, 1024, bottom - hem))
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
            canvas.addRect(rect(centre - 78, 71, 156, 143))
            canvas.clip()
        }
        guard draw(pose.base) else { return nil }
        let two = subject.figure.hasPrefix("two-")
        if let body = subject.build {
            // Neither weapon stance was painted with an untrained torso.
            // Take the broad tones from this very painting before adding
            // clothes, then let the painted definition return independently.
            let centre = two ? 383 : 498
            func soften(_ region: CGRect, skill: Skill) {
                let opacity = max(0, 0.42 - body.growth(skill) * 0.75)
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
            soften(rect(centre - 147, 260, 294, 196), skill: .chest)
            soften(rect(centre - 116, 385, 232, 226), skill: .core)
        }
        canvas.restoreGState()
        guard draw(fits[.legs]?.layer), draw(fits[.feet]?.layer), draw(fits[.body]?.layer),
              !sash || draw(fits[.cape]?.layer), draw(fits[.neck]?.layer), draw(fits[.head]?.layer),
              draw(pose.forearm) else { return nil }
        if let body = subject.build {
            guard let clothed = canvas.makeImage(),
                  let person = Self.fit(clothed, body: body, two: two, scale: scale, left: left, top: top)
            else { return nil }
            canvas.saveGState()
            canvas.setBlendMode(.copy)
            canvas.draw(person, in: CGRect(x: 0, y: 0, width: CGFloat(canvas.width) / scale,
                                          height: CGFloat(canvas.height) / scale))
            canvas.restoreGState()
        }
        guard draw(fits[.hands]?.layer), draw(showGear ? weapon : nil),
              draw(fits[.hands]?.over ?? pose.fingers), draw(fits[.ring]?.layer),
              draw(fits[.shield]?.layer) else { return nil }
        return canvas.makeImage()
    }

    /// Centres in the two 1024 × 1536 grip paintings. A skill pushes the
    /// nearby contour outwards, falling to zero before the next joint. Keep
    /// the fitted clothes on the same surface and the weapon perfectly rigid.
    private static func fit(_ image: CGImage, body: OwnBody, two: Bool, scale: Double,
                            left: Int, top: Int) -> CGImage? {
        let centre = two ? 391.0 : 498.0
        let base = body.frontPortraitGrowth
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
            return (px - dx * side * scale, py - dy * scale)
        }
    }
}
