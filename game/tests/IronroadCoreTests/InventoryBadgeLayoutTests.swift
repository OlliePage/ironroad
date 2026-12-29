import Foundation
import Testing
@testable import IronroadCore
#if canImport(CoreText)
import CoreText
#endif

@Suite("Inventory badge layout")
struct InventoryBadgeLayoutTests {
    /// Balances as `InventoryQuantity.text` renders them: 2547 stays whole,
    /// 10,000 becomes "10k", 999,999 becomes "999k", plus a grouped "4,444"
    /// (the widest four digits with the pixel comma) in case a count is ever
    /// written with its comma. "4" is the widest digit, so "4444" is the
    /// widest four-digit count.
    private static let counts = ["1", "59", "249", "2547", "9999", "4444", "10k", "999k", "4,444"]
    /// (slot width, slot height, art scale). The phone slot is measured on an
    /// iPhone 17 Pro (402x874pt) from the 20-inventory capture: borders 248px
    /// apart horizontally and a 185.5px row pitch at 3x, so 82.7pt wide and
    /// 55.8pt tall (the grid's 6pt gaps taken out). The smaller phone sizes and
    /// the Watch range (40 to 94pt wide, 48 or 64 tall) are the other slots the
    /// layout has to clear; `phone-min` is `PhoneInventoryScreen`'s 30pt row floor.
    private static let phone = InventoryBadgeLayout.countFontSize
    private static let watch = InventoryBadgeLayout.watchCountFontSize
    private static let slots: [(name: String, w: Double, h: Double, scale: Double, font: Double)] = [
        ("phone", 82.7, 55.8, 1.3, phone), ("phone-small", 76, 51, 1.3, phone), ("phone-min", 70, 30, 1.3, phone),
        ("watch", 52, 48, 1, watch), ("watch-large", 60, 64, 1, watch), ("watch-narrow", 40, 48, 1, watch),
        ("watch-wide", 94, 64, 1, watch), ("watch-narrow-tall", 40, 64, 1, watch),
    ]

    private static func result(_ slot: (name: String, w: Double, h: Double, scale: Double, font: Double), text: String)
        -> InventoryBadgeLayout.Result {
        let size = InventoryBadgeLayout.badgeSize(text: text, fontSize: slot.font)
        return InventoryBadgeLayout.layout(
            slotWidth: slot.w, slotHeight: slot.h, artScale: slot.scale, relativeWidth: 1,
            badgeWidth: size.width, badgeHeight: size.height)
    }

    @Test("the art never intersects the count, for every count and slot size")
    func noOverlap() {
        for slot in Self.slots {
            for count in Self.counts {
                let result = Self.result(slot, text: count)
                #expect(!result.art.intersects(result.badge), "\(slot.name) count \(count)")
                #expect(result.art.width > 0, "\(slot.name) count \(count) left no room for art")
                // The box as measured, before the layout clamps it to the slot.
                let wanted = InventoryBadgeLayout.badgeSize(text: count, fontSize: slot.font)
                #expect(wanted.width <= slot.w && wanted.height <= slot.h, "\(slot.name) \(count): the count box is bigger than the slot")
            }
        }
    }

    /// The count is 17pt on the phone and 13pt on the Watch, its box measured
    /// from the face's own advances, so even the widest four-digit count
    /// leaves the art at least half the shorter side of every slot.
    @Test("art keeps at least half the slot's shorter side, on every slot and count")
    func artKeepsUsableSize() {
        var smallest = 1.0
        for slot in Self.slots {
            for count in Self.counts {
                let ratio = Self.result(slot, text: count).art.width / min(slot.w, slot.h)
                smallest = min(smallest, ratio)
                #expect(ratio >= 0.50, "\(slot.name) count \(count): art is \(ratio) of the slot")
            }
        }
        #expect(smallest < 0.60, "raise the floor above: the smallest case is \(smallest)")
    }

    @Test("a three-digit balance puts the pouch beside its count, not under it")
    func pouchSitsBesideCount() {
        let phone = Self.result(Self.slots[0], text: "132")
        #expect(phone.art.x >= phone.badge.maxX)
        #expect(abs(phone.art.maxX - Self.slots[0].w) < 0.001)
        #expect(phone.art.width > 54)
    }

    @Test("the box is the count's measured width, not a per-character estimate")
    func badgeBoxMeasure() {
        // "2547" is 7 + 7 + 8 + 7 = 29 pixels of a 16-pixel em; "1111" only 20.
        let phone = InventoryBadgeLayout.countFontSize
        #expect(InventoryBadgeLayout.textWidth("2547", fontSize: 16) == 29)
        #expect(InventoryBadgeLayout.badgeSize(text: "2547").width == 29 * phone / 16 + 6)
        #expect(InventoryBadgeLayout.badgeSize(text: "1111").width < InventoryBadgeLayout.badgeSize(text: "4444").width)
        // The pixel comma keeps the font comma's 3-pixel advance.
        #expect(InventoryBadgeLayout.textWidth("2,547", fontSize: 16) == 32)
        #expect(InventoryBadgeLayout.badgeSize(text: "2547").height == phone + 6)
        // An unexpected character is never sized narrower than "m".
        #expect(InventoryBadgeLayout.textWidth("?", fontSize: 16) == 9)
    }

    #if canImport(CoreText)
    /// The advances are the font's own. A different or updated face file
    /// would change them, and the badges would then clip or float.
    @Test("every advance in the table is the house face's, measured from the font file")
    func advancesMatchTheFont() throws {
        let url = SwiftLiteralMask.repositoryRoot.appendingPathComponent("app/sources/Shared/Fonts/runescape_uf.ttf")
        let descriptors = try #require(CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])
        let font = CTFontCreateWithFontDescriptor(try #require(descriptors.first), InventoryBadgeLayout.pixelsPerEm, nil)
        #expect(InventoryBadgeLayout.pixelAdvances.count == 13)
        for (character, pixels) in InventoryBadgeLayout.pixelAdvances {
            var units = Array(String(character).utf16)
            var glyph = CGGlyph(0)
            #expect(CTFontGetGlyphsForCharacters(font, &units, &glyph, 1), "no glyph for \(character)")
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            #expect(Double(advance.width) == Double(pixels), "\(character) is \(advance.width) pixels in the font")
        }
        let widest = InventoryBadgeLayout.pixelAdvances.values.max()
        #expect(widest == InventoryBadgeLayout.fallbackPixelAdvance)
    }
    #endif

    @Test("art that already clears the badge keeps its size")
    func smallArtUnchanged() {
        let result = InventoryBadgeLayout.layout(
            slotWidth: 84, slotHeight: 84, artScale: 1.3, relativeWidth: 28.0 / 61,
            badgeWidth: 20, badgeHeight: 30)
        #expect(abs(result.art.width - 84 * 0.9 * 1.3 * 28.0 / 61) < 0.001)
    }
}
