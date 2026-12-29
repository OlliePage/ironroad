/// Platform-neutral geometry for the Watch launcher's regular point-top
/// honeycomb. Keeping the mould here makes its equal-edge and slotting
/// invariants executable rather than relying on a hand-tuned SwiftUI path.
public enum HoneycombMould {
    public struct Point: Sendable, Equatable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public enum FaceDirection: CaseIterable, Sendable {
        case trailing
        case bottomTrailing
        case bottomLeading
        case leading
        case topLeading
        case topTrailing
    }

    public static let rootThree = 3.0.squareRoot()

    /// A regular point-top hexagon is `sqrt(3):2`, width to height.
    public static func height(forWidth width: Double) -> Double {
        precondition(width.isFinite && width >= 0)
        return 2 * width / rootThree
    }

    /// Clockwise vertices around the origin, beginning at the top point.
    public static func vertices(forWidth width: Double) -> [Point] {
        precondition(width.isFinite && width >= 0)
        let apothem = width / 2
        let radius = width / rootThree
        return [
            Point(x: 0, y: -radius),
            Point(x: apothem, y: -radius / 2),
            Point(x: apothem, y: radius / 2),
            Point(x: 0, y: radius),
            Point(x: -apothem, y: radius / 2),
            Point(x: -apothem, y: -radius / 2)
        ]
    }

    /// Unit outward normal for one of the six faces in screen coordinates.
    public static func normal(for direction: FaceDirection) -> Point {
        switch direction {
        case .trailing:
            Point(x: 1, y: 0)
        case .bottomTrailing:
            Point(x: 0.5, y: rootThree / 2)
        case .bottomLeading:
            Point(x: -0.5, y: rootThree / 2)
        case .leading:
            Point(x: -1, y: 0)
        case .topLeading:
            Point(x: -0.5, y: -rootThree / 2)
        case .topTrailing:
            Point(x: 0.5, y: -rootThree / 2)
        }
    }

    /// Offset from one tile to a face-adjacent tile. A regular hexagon's
    /// apothem is half its width, so this puts the two parallel faces exactly
    /// `gap` points apart. Equal widths make the complete faces coincide.
    public static func neighbourOffset(
        centreWidth: Double,
        satelliteWidth: Double,
        gap: Double,
        direction: FaceDirection
    ) -> Point {
        precondition(centreWidth.isFinite && centreWidth >= 0)
        precondition(satelliteWidth.isFinite && satelliteWidth >= 0)
        precondition(gap.isFinite && gap >= 0)
        let distance = (centreWidth + satelliteWidth) / 2 + gap
        let normal = normal(for: direction)
        return Point(x: normal.x * distance, y: normal.y * distance)
    }
}

/// The responsive dimensions consumed directly by the Watch launcher.
public struct WatchHoneycombMetrics: Sendable, Equatable {
    public enum Position: CaseIterable, Hashable, Sendable {
        case topLeading, topTrailing, middleLeading, centre, middleTrailing
        case bottomLeading, bottomTrailing, secondaryTop, secondaryBottom, secondaryBottomLeading
    }

    public let includesSecondaryCells: Bool
    public let canvasWidth: Double
    public let canvasHeight: Double
    public let tileWidth: Double
    public let tileHeight: Double
    public let satelliteWidth: Double
    public let satelliteHeight: Double
    public let centreWidth: Double
    public let centreHeight: Double
    public let gap: Double
    public let viewportWidth: Double
    public let viewportHeight: Double
    public let viewportTop: Double
    public let clusterWidth: Double
    public let clusterHeight: Double
    public let contentWidth: Double
    public let contentHeight: Double
    public let centreX: Double
    public let centreY: Double
    /// How far the list is turned as it opens, with the middle cell in the middle of the screen.
    public let homeOffset: Double
    /// Where the last row's middle stands with the list turned all the way down: whole, above the strip.
    public let footRest: Double
    public let statusHeight: Double
    public let statusTop: Double

    public init(canvasWidth: Double, canvasHeight: Double,
                includesSecondaryCells: Bool = false) {
        self.includesSecondaryCells = includesSecondaryCells
        guard canvasWidth.isFinite, canvasWidth > 0,
              canvasHeight.isFinite, canvasHeight > 0
        else {
            self.canvasWidth = 0
            self.canvasHeight = 0
            tileWidth = 0
            tileHeight = 0
            satelliteWidth = 0
            satelliteHeight = 0
            centreWidth = 0
            centreHeight = 0
            gap = 0
            viewportWidth = 0
            viewportHeight = 0
            viewportTop = 0
            clusterWidth = 0
            clusterHeight = 0
            contentWidth = 0
            contentHeight = 0
            centreX = 0
            centreY = 0
            homeOffset = 0
            footRest = 0
            statusHeight = 0
            statusTop = 0
            return
        }
        self.canvasWidth = canvasWidth
        self.canvasHeight = canvasHeight
        let sizeProgress = min(1, max(0, (canvasWidth - 162) / 46))
        tileWidth = min(78, max(61, canvasWidth * 0.375))
        tileHeight = HoneycombMould.height(forWidth: tileWidth)
        satelliteWidth = tileWidth
        satelliteHeight = tileHeight
        centreWidth = tileWidth
        centreHeight = tileHeight

        // The paths share their complete face. Their inward strokes remain on
        // their own side of that seam, producing a clear boundary without a
        // background wedge between cells.
        gap = 0

        // The cells run to every edge of the screen, and on beneath the strip.
        let share = canvasWidth / 208
        statusHeight = 23 * max(0.85, share)
        statusTop = canvasHeight - 4 * share - statusHeight
        viewportWidth = canvasWidth
        viewportTop = 0
        viewportHeight = canvasHeight

        let neighbourDistance = tileWidth + gap
        clusterWidth = 2 * neighbourDistance + tileWidth
        clusterHeight = (includesSecondaryCells ? 2 : 1) * HoneycombMould.rootThree * neighbourDistance
            + tileHeight

        // The list turns one way, up and down. Turned to either end, that
        // row is whole: below the name and the clock, or above the strip.
        let reach = (clusterHeight - tileHeight) / 2
        let topRest = 39 * share + tileHeight / 2
        footRest = statusTop - 13 * share - tileHeight / 2
        contentWidth = viewportWidth
        centreX = contentWidth / 2
        centreY = topRest + reach
        contentHeight = centreY + reach + viewportHeight - footRest
        homeOffset = centreY - viewportHeight * 125 / 248
    }

    public func offset(
        for direction: HoneycombMould.FaceDirection
    ) -> HoneycombMould.Point {
        HoneycombMould.neighbourOffset(
            centreWidth: tileWidth,
            satelliteWidth: tileWidth,
            gap: gap,
            direction: direction
        )
    }

    public func offset(for position: Position) -> HoneycombMould.Point {
        switch position {
        case .centre: .init(x: 0, y: 0)
        case .topLeading: offset(for: HoneycombMould.FaceDirection.topLeading)
        case .topTrailing: offset(for: HoneycombMould.FaceDirection.topTrailing)
        case .middleLeading: offset(for: HoneycombMould.FaceDirection.leading)
        case .middleTrailing: offset(for: HoneycombMould.FaceDirection.trailing)
        case .bottomLeading: offset(for: HoneycombMould.FaceDirection.bottomLeading)
        case .bottomTrailing: offset(for: HoneycombMould.FaceDirection.bottomTrailing)
        case .secondaryTop: .init(x: 0, y: -HoneycombMould.rootThree * (tileWidth + gap))
        case .secondaryBottom: .init(x: 0, y: HoneycombMould.rootThree * (tileWidth + gap))
        case .secondaryBottomLeading: .init(x: -(tileWidth + gap), y: HoneycombMould.rootThree * (tileWidth + gap))
        }
    }
}
