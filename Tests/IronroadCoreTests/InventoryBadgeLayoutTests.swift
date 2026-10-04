import Testing
@testable import IronroadCore

@Suite("Inventory badge layout")
struct InventoryBadgeLayoutTests {
    /// Balances as `InventoryQuantity.text` renders them: 2547 stays whole,
    /// 10,000 becomes "10k", 999,999 becomes "999k". Only the length matters:
    /// the box is sized for the widest glyph in every position.
    private static let counts: [(label: String, characters: Int)] = [
        ("1", 1), ("59", 2), ("249", 3), ("2547", 4), ("9999", 4), ("10k", 3), ("999k", 4),
    ]
    /// (slot width, slot height, art scale). The phone slot is measured on an
    /// iPhone 17 Pro (402x874pt) from the 20-inventory capture: borders 248px
    /// apart horizontally and a 185.5px row pitch at 3x, so 82.7pt wide and
    /// 55.8pt tall (the grid's 6pt gaps taken out). The smaller phone sizes and
    /// the Watch range (40 to 94pt wide, 48 or 64 tall) are the other slots the
    /// layout has to clear; `phone-min` is `PhoneInventoryScreen`'s 30pt row floor.
    private static let slots: [(name: String, w: Double, h: Double, scale: Double)] = [
        ("phone", 82.7, 55.8, 1.3), ("phone-small", 76, 51, 1.3), ("phone-min", 70, 30, 1.3),
        ("watch", 52, 48, 1), ("watch-large", 60, 64, 1), ("watch-narrow", 40, 48, 1),
        ("watch-wide", 94, 64, 1), ("watch-narrow-tall", 40, 64, 1),
    ]

    private static func result(_ slot: (name: String, w: Double, h: Double, scale: Double), characters: Int)
        -> InventoryBadgeLayout.Result {
        let size = InventoryBadgeLayout.badgeSize(characterCount: characters)
        return InventoryBadgeLayout.layout(
            slotWidth: slot.w, slotHeight: slot.h, artScale: slot.scale, relativeWidth: 1,
            badgeWidth: size.width, badgeHeight: size.height)
    }

    @Test("the art never intersects the count, for every count and slot size")
    func noOverlap() {
        for slot in Self.slots {
            for count in Self.counts {
                let result = Self.result(slot, characters: count.characters)
                #expect(!result.art.intersects(result.badge), "\(slot.name) count \(count.label)")
                #expect(result.art.width > 0, "\(slot.name) count \(count.label) left no room for art")
                // The box as measured, before the layout clamps it to the slot.
                let wanted = InventoryBadgeLayout.badgeSize(characterCount: count.characters)
                #expect(wanted.width <= slot.w && wanted.height <= slot.h, "\(slot.name) \(count.label): the count box is bigger than the slot")
            }
        }
    }

    /// The count is 13pt and its box is measured from the font's widest glyph
    /// (0.5625em), so even a four-digit count leaves the art at least half the
    /// shorter side of the narrowest slot. The old 17pt count left the narrow
    /// Watch slot about a third (recorded then as a known limit).
    @Test("art keeps at least half the slot's shorter side, on every slot and count")
    func artKeepsUsableSize() {
        var smallest = 1.0
        for slot in Self.slots {
            for count in Self.counts {
                let ratio = Self.result(slot, characters: count.characters).art.width / min(slot.w, slot.h)
                smallest = min(smallest, ratio)
                #expect(ratio >= 0.50, "\(slot.name) count \(count.label): art is \(ratio) of the slot")
            }
        }
        #expect(smallest < 0.60, "raise the floor above: the smallest case is \(smallest)")
    }

    @Test("the box is sized from the face's widest glyph at the capped size")
    func badgeBoxMeasure() {
        let size = InventoryBadgeLayout.badgeSize(characterCount: 4)
        #expect(InventoryBadgeLayout.countFontSize == 13)
        #expect(size.width >= 4 * 0.5625 * 13)
        #expect(size.height >= 1.0 * 13)
    }

    @Test("art that already clears the badge keeps its size")
    func smallArtUnchanged() {
        let result = InventoryBadgeLayout.layout(
            slotWidth: 84, slotHeight: 84, artScale: 1.3, relativeWidth: 28.0 / 61,
            badgeWidth: 20, badgeHeight: 30)
        #expect(abs(result.art.width - 84 * 0.9 * 1.3 * 28.0 / 61) < 0.001)
    }
}
