import CoreGraphics
import Foundation
import ImageIO
import IronroadCore
import SwiftUI

/// Display-only. The caller decides which outfit this viewer is allowed to see.
/// A nil override uses this traveller's items, while [:] deliberately hides them.
struct EquippedPortrait: View {
    let subject: PortraitSubject
    @Environment(\.displayScale) private var scale
    @State private var painting: (subject: PortraitSubject, image: CGImage)?

    init(traveller: OwnBody, rival: Bool = false, worn: [WornSlot: ItemID]? = nil) {
        subject = PortraitSubject(traveller: traveller, rival: rival, worn: worn)
    }

    var body: some View {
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
            .task(id: Request(subject: subject, detail: detail)) {
                let picture = await PortraitPainter.shared.draw(subject, detail: detail)
                guard !Task.isCancelled else { return }
                painting = picture.map { (subject, $0) }
            }
        }
    }

    private struct Request: Equatable {
        let subject: PortraitSubject
        let detail: Bool
    }
}

struct PortraitSubject: Equatable, Sendable {
    let figure: String
    let worn: [WornSlot: ItemID]

    init(traveller: OwnBody, rival: Bool = false, worn: [WornSlot: ItemID]? = nil) {
        var kit = (worn ?? traveller.worn).filter { ItemCatalog.item($0.value)?.slot == $0.key }
        let guardPose = kit[.weapon].map(ItemCatalog.isTwoHanded) == true
        if guardPose { kit.removeValue(forKey: .shield) }
        self.worn = kit
        figure = (guardPose ? "two-" : "one-") + (rival ? "Rook" : traveller.frontPortrait)
    }
}

/// Decode away from the main actor. Only the requesting view keeps its painting.
/// No persistent cache or fallback to a previous wearer, even while offline.
private actor PortraitPainter {
    static let shared = PortraitPainter()
    private lazy var art = EquippedPortraitArt.bundled

    func draw(_ subject: PortraitSubject, detail: Bool) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return autoreleasepool { art?.render(subject, detail: detail) }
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

    func render(_ subject: PortraitSubject, detail: Bool) -> CGImage? {
        guard let pose = book.poses[subject.figure] else { return nil }
        let worn = subject.worn
        var fits = [WornSlot: Fit]()
        var weapon: Layer?
        for (slot, id) in worn {
            guard let item = book.items[id.rawValue], item.slot == slot else { return nil }
            if slot == .weapon {
                guard item.twoHanded == ItemCatalog.isTwoHanded(id), let layer = item.weapon else { return nil }
                weapon = layer
            } else {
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
        canvas.restoreGState()
        guard draw(fits[.legs]?.layer), draw(fits[.feet]?.layer), draw(fits[.body]?.layer),
              !sash || draw(fits[.cape]?.layer), draw(fits[.neck]?.layer), draw(fits[.head]?.layer),
              draw(pose.forearm), draw(fits[.hands]?.layer), draw(weapon),
              draw(fits[.hands]?.over ?? pose.fingers), draw(fits[.ring]?.layer),
              draw(fits[.shield]?.layer) else { return nil }
        return canvas.makeImage()
    }
}
