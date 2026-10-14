import Foundation

/// Width maths for a receipt skill tile: icon on the left, name above value on
/// the right. `PhoneAttributionTile` and its grid read every number here, so a
/// layout change moves the fit test (`SkillNameFitTests`) with it.
public enum TileLabelMetrics {
    public static let iconWidth = 34.0
    public static let iconGap = 7.0
    public static let tileHorizontalPadding = 8.0
    public static let gridMinimum = 135.0
    public static let gridSpacing = 6.0

    /// Screen edge to grid, per side, on the workout detail screen (the
    /// narrower of the two places the grid appears):
    /// the scroll content's `.padding(.horizontal, 12)`
    /// (PhoneAdventureLogScreen.swift, PhoneWorkoutDetailScreen) plus
    /// `PhoneAttributionPanel`'s `.padding(9)`. The Log list route is wider:
    /// list row inset 2 plus the workout card's `.padding(12)`.
    /// [ASSUMPTION] the navigation shell adds no horizontal margin of its own.
    public static let screenContentPadding = 12.0
    public static let panelPadding = 9.0
    public static var gridInsetPerSide: Double { screenContentPadding + panelPadding }

    /// SwiftUI's `.adaptive(minimum:)` column count and resulting tile width.
    public static func tileWidth(screenWidth: Double) -> Double {
        let grid = screenWidth - 2 * gridInsetPerSide
        let columns = max(1, ((grid + gridSpacing) / (gridMinimum + gridSpacing)).rounded(.down))
        return (grid - gridSpacing * (columns - 1)) / columns
    }

    /// Width the name may use. The value sits below the name, so it takes none.
    public static func nameWidth(tileWidth: Double) -> Double {
        tileWidth - 2 * tileHorizontalPadding - iconWidth - iconGap
    }
}

/// Where the art and the count badge go inside an inventory slot, with the
/// room for the count reserved first so the two never overlap.
public enum InventoryBadgeLayout {
    public struct Rect: Equatable, Sendable {
        public var x, y, width, height: Double
        public var maxX: Double { x + width }
        public var maxY: Double { y + height }
        public func intersects(_ other: Rect) -> Bool {
            x < other.maxX && other.x < maxX && y < other.maxY && other.y < maxY
        }
    }

    public struct Result: Equatable, Sendable {
        public var art: Rect
        public var badge: Rect
    }

    public static let gap = 2.0

    /// The count's point size on the phone. The count is drawn at this fixed
    /// size (`IronroadStyle.numberText`), so the box measured here always
    /// holds it. 17pt is the size players already read; Ollie found 13pt hard
    /// to read (4 Oct 2026), so the art gives way instead.
    public static let countFontSize = 17.0
    /// The Watch's slots are as narrow as 40pt, where a 17pt four-digit count
    /// would not fit at all, so the Watch keeps a smaller count.
    public static let watchCountFontSize = 13.0
    /// The house face (`runescape_uf.ttf`) is drawn on a grid of 16 pixels
    /// to the em.
    public static let pixelsPerEm = 16.0
    /// Advance widths, in those pixels, of every character a count can show:
    /// the digits, the "k" and "m" that `InventoryQuantity` writes, and the
    /// grouping comma, which `HouseComma` draws with the font comma's own
    /// 3-pixel advance. Read from the font with CoreText;
    /// `InventoryBadgeLayoutTests` measures the file again and fails if any
    /// entry drifts.
    public static let pixelAdvances: [Character: Int] = [
        "0": 7, "1": 5, "2": 7, "3": 7, "4": 8, "5": 7, "6": 7, "7": 7, "8": 7, "9": 7,
        "k": 7, "m": 9, ",": 3,
    ]
    /// A character outside the table is sized as "m", the widest of them.
    public static let fallbackPixelAdvance = 9
    /// Ascent plus descent in that face (0.75em + 0.25em).
    public static let lineHeight = 1.0
    public static let padding = 3.0

    /// The width the house face gives `text` at `fontSize`: the sum of its
    /// characters' advances, so a "1" takes less room than a "4".
    public static func textWidth(_ text: String, fontSize: Double) -> Double {
        let pixels = text.reduce(0) { $0 + (pixelAdvances[$1] ?? fallbackPixelAdvance) }
        return Double(pixels) * fontSize / pixelsPerEm
    }

    /// The box the count needs: its measured width and the face's line
    /// height, with `padding` all round.
    public static func badgeSize(text: String, fontSize: Double = countFontSize) -> (width: Double, height: Double) {
        (textWidth(text, fontSize: fontSize) + padding * 2,
         lineHeight * fontSize + padding * 2)
    }

    /// The art keeps its requested size when the badge leaves room for it.
    /// Otherwise it shrinks to the larger free strip below or beside the badge.
    /// On the phone that is beside, so the pouch stays large right of its
    /// count: the 7 Oct centring squeezed it under the count, and Ollie chose
    /// this placement back on 14 Oct 2026 (TestFlight, build 3596).
    public static func layout(
        slotWidth: Double, slotHeight: Double,
        artScale: Double, relativeWidth: Double,
        badgeWidth: Double, badgeHeight: Double
    ) -> Result {
        let available = min(slotWidth, slotHeight)
        let wanted = min(available * 0.9 * artScale * relativeWidth, available * 0.98)
        let badge = Rect(x: 0, y: 0, width: min(badgeWidth, slotWidth), height: min(badgeHeight, slotHeight))
        func centred(_ size: Double) -> Rect {
            Rect(x: (slotWidth - size) / 2, y: (slotHeight - size) / 2, width: size, height: size)
        }
        let natural = centred(wanted)
        if !natural.intersects(badge) { return Result(art: natural, badge: badge) }

        let below = max(0, min(slotHeight - badge.maxY - gap, slotWidth))
        let beside = max(0, min(slotWidth - badge.maxX - gap, slotHeight))
        if below >= beside {
            let size = min(wanted, below)
            return Result(art: Rect(x: (slotWidth - size) / 2, y: slotHeight - size, width: size, height: size), badge: badge)
        }
        let size = min(wanted, beside)
        return Result(art: Rect(x: slotWidth - size, y: (slotHeight - size) / 2, width: size, height: size), badge: badge)
    }
}
