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

    /// The count's point size on the phone, before Dynamic Type; the view caps
    /// the badge at the default size so the reserved box always holds it.
    /// 17pt is the size players already read; Ollie found 13pt hard to read
    /// (4 Oct 2026), so the art gives way instead.
    public static let countFontSize = 17.0
    /// The Watch's slots are as narrow as 40pt, where a 17pt four-digit count
    /// would not fit at all, so the Watch keeps a smaller count.
    public static let watchCountFontSize = 13.0
    /// Widest glyph a count can use, as a fraction of the point size: "m" is
    /// 0.5625em in `runescape_uf.ttf`, digits at most 0.5em (read from the
    /// font's advance widths).
    public static let glyphAdvance = 0.5625
    /// Ascent plus descent in that face (0.75em + 0.25em).
    public static let lineHeight = 1.0
    public static let padding = 3.0

    /// The box a count needs, sized from the widest glyph so a count that
    /// fits the box fits on screen.
    public static func badgeSize(characterCount: Int, fontSize: Double = countFontSize) -> (width: Double, height: Double) {
        (Double(max(1, characterCount)) * glyphAdvance * fontSize + padding * 2,
         lineHeight * fontSize + padding * 2)
    }

    /// The art keeps its requested size when the badge leaves room for it.
    /// Otherwise it shrinks to the larger free strip below or beside the badge.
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
