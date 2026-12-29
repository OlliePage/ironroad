import Foundation

/// Actual awarded item count determines the reserved rows; narrow frames reduce
/// each slot's width rather than pushing the outer items behind the metalwork.
public struct RewardCasketLayout: Sendable {
    /// How large a chest and the things it holds are drawn.
    public struct Metrics: Sendable, Equatable {
        /// The chest's part of the width it is given, up to `largestChest`.
        public var chestShare = 0.68
        public var largestChest = 260.0
        public var widestItem = 104.0
        public var rowHeight = 128.0
        public var artWidth = 70.0
        public var artHeight = 70.0
        public var nameSize = 12.0
        public var countSize = 13.0

        /// The iPhone's, and the Watch's.
        public static let phone = Metrics()

        /// One or two things, large enough to be the picture they are.
        static let few = Metrics(chestShare: 1, largestChest: 512, widestItem: 240, rowHeight: 184,
                                 artWidth: 174, artHeight: 120, nameSize: 18, countSize: 17)
        static let pane = Metrics(chestShare: 1, largestChest: 512, widestItem: 190, rowHeight: 138,
                                  artWidth: 88, artHeight: 84, nameSize: 16, countSize: 16)
        static let tight = Metrics(chestShare: 1, largestChest: 512, widestItem: 150, rowHeight: 108,
                                   artWidth: 60, artHeight: 58, nameSize: 14, countSize: 14)

        /// Nine raised skills leave a small iPad's chest this much.
        static let snug = Metrics(chestShare: 1, largestChest: 512, widestItem: 130, rowHeight: 94,
                                  artWidth: 44, artHeight: 40, nameSize: 13, countSize: 13)

        /// An iPad's chest, in whatever pane it was opened: the largest things
        /// that still leave the chest itself `readableChest`, or nearly half of a
        /// pane too short for that.
        public static func pad(width: Double, height: Double, itemCount: Int) -> Metrics {
            let sizes = itemCount <= 2 ? [few, pane, tight, snug] : [pane, tight, snug]
            return sizes.first { metrics in
                let layout = RewardCasketLayout(width: width, itemCount: itemCount, height: height, metrics: metrics)
                return layout.chestSize >= min(Self.readableChest, width, height * 0.45)
                    && layout.itemWidth >= min(metrics.artWidth, width)
            } ?? snug
        }

        static let readableChest = 250.0
    }

    public let width: Double
    public let itemCount: Int
    public let columns: Int
    public let itemWidth: Double
    public let itemsHeight: Double
    public let chestSize: Double
    public let metrics: Metrics
    public var stageHeight: Double { itemsHeight + chestSize }

    /// The smallest chest that still reads as one, and is easy to tap.
    public static let smallestChest = 96.0

    /// `height` is all a panel has for the stage. The items keep their rows and
    /// the chest takes the rest; without a height the chest has its full size.
    public init(width: Double, itemCount: Int, height: Double? = nil, metrics: Metrics = .phone) {
        self.width = max(1, width.isFinite ? width : 1)
        self.itemCount = max(0, itemCount)
        self.metrics = metrics
        columns = itemCount <= 3 ? max(1, itemCount) : (itemCount <= 6 ? 3 : 4)
        itemWidth = min(metrics.widestItem, self.width / Double(columns))
        itemsHeight = Double(max(1, (self.itemCount + columns - 1) / columns)) * metrics.rowHeight
        let roomy = min(self.width * metrics.chestShare, metrics.largestChest)
        if let height {
            chestSize = min(roomy, max(Self.smallestChest, height - itemsHeight))
        } else {
            chestSize = roomy
        }
    }

    public func itemCentre(index: Int) -> (x: Double, y: Double) {
        let row = index / columns
        let inRow = min(columns, itemCount - row * columns)
        let column = Double(index % columns) - Double(inRow - 1) / 2
        return (width / 2 + column * itemWidth,
                itemsHeight - metrics.rowHeight / 2 - Double(row) * metrics.rowHeight)
    }
}

/// Where the iPad draws a chest. Shut, it is the only thing there and stands in
/// the middle; as its lid lifts it moves down, out of the way of what comes out.
public struct RewardChestPlace: Sendable, Equatable {
    public var size: Double
    /// The top of the chest's square picture, whose upper part is empty.
    public var top: Double

    /// The shut chest fills this much of its picture, from side to side and
    /// from `shutArtTop` down.
    static let shutArtTop = 0.28, shutArtBottom = 0.957
    static let largestShut = 592.0

    public static func shut(width: Double, height: Double) -> Self {
        let drawn = shutArtBottom - shutArtTop
        let size = max(RewardCasketLayout.smallestChest, min(width, height / drawn, largestShut))
        return Self(size: size, top: height / 2 - size * (shutArtTop + shutArtBottom) / 2)
    }

    /// The items and the chest stand together in the middle of what is left.
    public static func open(_ layout: RewardCasketLayout, height: Double) -> (chest: Self, itemsTop: Double) {
        let itemsTop = max(0, (height - layout.stageHeight) / 2)
        return (Self(size: layout.chestSize, top: itemsTop + layout.itemsHeight), itemsTop)
    }

    public static func between(_ from: Self, _ to: Self, _ progress: Double) -> Self {
        let t = min(1, max(0, progress))
        return Self(size: from.size + (to.size - from.size) * t, top: from.top + (to.top - from.top) * t)
    }
}
