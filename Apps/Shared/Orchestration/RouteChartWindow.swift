import IronroadCore

/// How much of a chart is on the screen, and which part. The page is 1,000 units across, and whatever is asked for it never
/// leaves a gap at an edge that it could fill.
public struct RouteChartWindow: Sendable, Equatable {
    public static let closest = 2.5

    /// In points.
    public let width: Double
    public let height: Double
    /// In units.
    public let pageHeight: Double
    /// 1 has the whole page in it.
    public let zoom: Double
    /// What lies in the middle, in units.
    public let middle: PagePoint

    public init(width: Double, height: Double, pageHeight: Double, zoom: Double, middle: PagePoint) {
        self.width = max(1, width)
        self.height = max(1, height)
        self.pageHeight = max(1, pageHeight)
        self.zoom = min(Self.closest, max(1, zoom))
        let unit = Self.whole(self.width, self.height, self.pageHeight) * self.zoom
        func held(_ wanted: Double, _ half: Double, _ page: Double) -> Double {
            2 * half >= page ? page / 2 : min(page - half, max(half, wanted))
        }
        self.middle = PagePoint(x: held(middle.x, self.width / 2 / unit, 1_000), y: held(middle.y, self.height / 2 / unit, self.pageHeight))
    }

    /// The whole page, or the full width of one too tall for its names to be read like that, with this place in the middle.
    public static func opening(width: Double, height: Double, pageHeight: Double, on place: PagePoint?) -> RouteChartWindow {
        let fill = width / 1_000 / max(0.000_1, whole(width, height, pageHeight))
        return RouteChartWindow(width: width, height: height, pageHeight: pageHeight, zoom: fill > 1.2 ? fill : 1,
                                middle: place ?? PagePoint(x: 500, y: pageHeight))
    }

    private static func whole(_ width: Double, _ height: Double, _ pageHeight: Double) -> Double { min(width / 1_000, height / pageHeight) }

    /// Points to a unit.
    public var unit: Double { Self.whole(width, height, pageHeight) * zoom }

    public func spot(_ point: PagePoint) -> MapPoint {
        MapPoint(x: width / 2 + (point.x - middle.x) * unit, y: height / 2 + (point.y - middle.y) * unit)
    }

    public func moved(across: Double, down: Double) -> RouteChartWindow {
        with(zoom: zoom, middle: PagePoint(x: middle.x - across / unit, y: middle.y - down / unit))
    }

    public func zoomed(to zoom: Double) -> RouteChartWindow { with(zoom: zoom, middle: middle) }
    public func centred(on place: PagePoint) -> RouteChartWindow { with(zoom: zoom, middle: place) }

    public func resized(width: Double, height: Double) -> RouteChartWindow {
        RouteChartWindow(width: width, height: height, pageHeight: pageHeight, zoom: zoom, middle: middle)
    }

    private func with(zoom: Double, middle: PagePoint) -> RouteChartWindow {
        RouteChartWindow(width: width, height: height, pageHeight: pageHeight, zoom: zoom, middle: middle)
    }

    /// The place under a finger: the nearest, if any is near enough to have been meant.
    public func place(at touch: MapPoint, of spots: [String: PagePoint], within reach: Double = 34) -> String? {
        let gaps = spots.map { id, point -> (gap: Double, id: String) in
            let spot = self.spot(point), across = spot.x - touch.x, down = spot.y - touch.y
            return ((across * across + down * down).squareRoot(), id)
        }
        return gaps.min { ($0.gap, $0.id) < ($1.gap, $1.id) }.flatMap { $0.gap <= reach ? $0.id : nil }
    }
}
