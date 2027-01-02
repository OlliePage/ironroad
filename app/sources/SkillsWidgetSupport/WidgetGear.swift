import CoreGraphics
import Foundation
import IronroadCore

/// WidgetKit uses the same hand positions and fitted garments as Equipment.
/// The extension carries only small copies of the registered drawings.
struct WidgetGear {
    let art: EquippedPortraitArt

    init?(directory: URL) {
        guard let art = try? EquippedPortraitArt(directory: directory) else { return nil }
        self.art = art
    }

    static let bundled = Bundle.main.resourceURL.flatMap {
        WidgetGear(directory: $0.appendingPathComponent("PortraitGear"))
    }

    func render(_ traveller: OwnBody, worn: [String: String]) -> CGImage? {
        var kit: [WornSlot: ItemID] = [:]
        for (key, value) in worn {
            let id = ItemID(rawValue: value)
            guard let slot = WornSlot(rawValue: key), ItemCatalog.item(id)?.slot == slot else { return nil }
            kit[slot] = id
        }
        if kit.isEmpty { return SkillPortrait.image(for: traveller) }
        return art.render(PortraitSubject(traveller: traveller, worn: kit), detail: false)
    }
}
