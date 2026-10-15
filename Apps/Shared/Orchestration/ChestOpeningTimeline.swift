import Foundation

/// The clock of a loot-box opening (`nt-reward-opening-animation`), kept as
/// plain numbers so the view only has to draw them. Times are milliseconds.
/// The lid clock starts at the tap and runs without waiting for the server;
/// the items start only when the answer is in and the lid is up, so nothing
/// is shown before the server has said what was inside.
public enum ChestOpeningTimeline {
    public static let pressMS = 150.0
    public static let lidMS = 550.0
    public static let lidUpMS = pressMS + lidMS
    public static let itemStaggerMS = 160.0
    public static let itemRiseMS = 650.0
    public static let shakeMS = 450.0

    /// How far the chest sinks as the player presses it, 0 to 1 and back to 0
    /// over the press.
    public static func press(at ms: Double) -> Double {
        guard ms > 0, ms < pressMS else { return 0 }
        return sin(ms / pressMS * .pi)
    }

    /// The lid, 0 closed to 1 fully lifted, eased out after the press.
    public static func lid(at ms: Double) -> Double {
        let t = min(1, max(0, (ms - pressMS) / lidMS))
        return 1 - (1 - t) * (1 - t)
    }

    /// Milliseconds after the tap at which item 0 starts to rise: when the
    /// answer arrived, but never before the lid is up.
    public static func itemsStart(answeredAtMS: Double) -> Double {
        max(answeredAtMS, lidUpMS)
    }

    /// Rise progress of one item, 0 inside the chest to 1 at rest.
    public static func rise(item: Int, itemsAgeMS: Double) -> Double {
        let t = (itemsAgeMS - Double(item) * itemStaggerMS) / itemRiseMS
        let clamped = min(1, max(0, t))
        return 1 - pow(1 - clamped, 3)
    }

    /// When the last item has landed, relative to the first item's start.
    public static func settledAfter(itemCount: Int) -> Double {
        guard itemCount > 0 else { return 0 }
        return Double(itemCount - 1) * itemStaggerMS + itemRiseMS
    }

    public static func isSettled(itemCount: Int, itemsAgeMS: Double) -> Bool {
        itemsAgeMS >= settledAfter(itemCount: itemCount)
    }

    /// The NEW badge pops from nothing to full size, with a small overshoot,
    /// over 250 ms once its item has landed.
    public static func badgeScale(item: Int, itemsAgeMS: Double) -> Double {
        let landed = Double(item) * itemStaggerMS + itemRiseMS
        let t = min(1, max(0, (itemsAgeMS - landed) / 250))
        guard t > 0 else { return 0 }
        return 1 + 1.7 * pow(t - 1, 3) + 0.7 * pow(t - 1, 2)
    }

    /// Sideways shake of a chest that failed to open, damped to nothing.
    public static func shake(at ms: Double) -> Double {
        guard ms >= 0, ms < shakeMS else { return 0 }
        return sin(ms / 28) * 7 * (1 - ms / shakeMS)
    }

    /// Where item `index` rests: items per row, and the (row, column) offset
    /// from the centre in item widths, so a row of three sits at -1, 0, 1.
    /// Row 0 is the row nearest the chest.
    public static func restingSlot(index: Int, count: Int) -> (row: Int, column: Double) {
        let perRow = count <= 3 ? max(1, count) : (count <= 6 ? 3 : 4)
        let row = index / perRow
        let inRow = min(perRow, count - row * perRow)
        return (row, Double(index % perRow) - Double(inRow - 1) / 2)
    }

    public static func rows(count: Int) -> Int {
        guard count > 0 else { return 0 }
        return restingSlot(index: count - 1, count: count).row + 1
    }
}
