import Foundation

/// Actual awarded item count determines the reserved rows; narrow frames reduce
/// each slot's width rather than pushing the outer items behind the metalwork.
public struct RewardCasketLayout: Sendable {
    public let width: Double
    public let itemCount: Int
    public let columns: Int
    public let itemWidth: Double
    public let itemsHeight: Double
    public let chestSize: Double
    public var stageHeight: Double { itemsHeight + chestSize }

    public static let smallestChest = 96.0

    public init(width: Double, itemCount: Int, height: Double? = nil) {
        self.width = max(1, width.isFinite ? width : 1)
        self.itemCount = max(0, itemCount)
        columns = itemCount <= 3 ? max(1, itemCount) : (itemCount <= 6 ? 3 : 4)
        itemWidth = min(104, self.width / Double(columns))
        itemsHeight = Double(max(1, (self.itemCount + columns - 1) / columns)) * 128
        chestSize = min(self.width * 0.68, 260)
    }

    public func itemCentre(index: Int) -> (x: Double, y: Double) {
        let row = index / columns
        let inRow = min(columns, itemCount - row * columns)
        let column = Double(index % columns) - Double(inRow - 1) / 2
        return (width / 2 + column * itemWidth, itemsHeight - 64 - Double(row) * 128)
    }
}
