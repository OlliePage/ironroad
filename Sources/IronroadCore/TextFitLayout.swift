import Foundation

/// Width maths for a receipt skill tile: icon on the left, name above value on
/// the right. The view and the fit test both call this, so they cannot drift.
public enum TileLabelMetrics {
    public static let iconWidth = 34.0
    public static let iconGap = 7.0
    public static let tileHorizontalPadding = 8.0
    public static let gridSpacing = 6.0
    /// Screen margin + workout card padding + attribution panel padding, per
    /// side. Deliberately the widest of the Log's two receipt layouts.
    public static let gridInsetPerSide = 12.0 + 14.0 + 9.0

    public static func tileWidth(screenWidth: Double, columns: Int = 2) -> Double {
        let grid = screenWidth - 2 * gridInsetPerSide
        return (grid - gridSpacing * Double(columns - 1)) / Double(columns)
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

    public static let inset = 4.0
    public static let gap = 2.0

    /// Conservative badge size for a count rendered in the game font.
    public static func badgeSize(characterCount: Int, fontSize: Double) -> (width: Double, height: Double) {
        (Double(max(1, characterCount)) * fontSize * 0.75 + inset * 2, fontSize * 1.3 + inset * 2)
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
