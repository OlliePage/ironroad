import Foundation

/// A run as a drawn map, in numbers: the road first, and the country round it. The same course, height, peaks and seed give the
/// same map on every device, after any restart. It says where things stand and never how far anybody has run.
///
/// Laying a country out is slow, so it is done once for a page and kept: hand the last layout in as `previous`.
public struct InkedMapLayout: Equatable, Sendable {
    public let page: MapPage
    public let ground: MapCourse.Ground
    public let way: MapRoad
    /// The roads to draw, with a point every four units. On the lake they are the road round it, and the way is a line of dashes
    /// on the water.
    public let roads: [[PagePoint]]
    /// Where two roads meet, the slivers between them are too thin to be land. Each is a short piece of road that fills one.
    public let patches: [[PagePoint]]
    public let country: MapCountry
    /// False while a new route is still growing. Its road is where somebody has run, and no more.
    public let isWhole: Bool
    public let seed: UInt64
    /// The peaks asked for, with those there was no room for.
    private let asked: Set<String>

    /// `written` is where something else will be written over the map. A level stands clear of it wherever there is room to.
    public static func make(course: MapCourse, height: Double, peaks: [MapPeak] = [], written: PageBox? = nil, seed: UInt64,
                            previous: InkedMapLayout? = nil) -> InkedMapLayout {
        let height = min(4_000, max(300, height.isFinite ? height : 300))
        // Every run on the painted road is through the same country, so it is known again the next time.
        let seed = course.ground == .route ? seed : paintedSeed
        let laid = lay(course, height: height, previous: previous)
        let before = previous.flatMap { last -> InkedMapLayout? in
            last.page == laid.page && last.ground == course.ground && last.seed == seed ? last : nil
        }
        let isGrowing = !course.isWhole
        // On a new route only the strip shows the levels: nobody knows yet where the road will be.
        let peaks = isGrowing ? [] : peaks, asked = Set(peaks.map(\.id))
        if let before, before.way == laid.way, before.asked == asked { return before }

        var land = MapLand(way: laid.way, roads: laid.roads, height: height, seed: seed, tip: isGrowing ? laid.way.points.last : nil,
                           paintedLake: course.ground == .route ? nil : lake(on: laid.page), written: written)
        if let before { land.keep(before.country, peaks) } else { land.lay(peaks) }
        let roads = land.roads.map { MapGeometry.evenly($0, gap: MapRoad.step) }
        return InkedMapLayout(page: laid.page, ground: course.ground, way: laid.way, roads: roads, patches: patches(roads, height: height),
                              country: land.country, isWhole: course.isWhole, seed: seed, asked: asked)
    }

    public func point(atMetres metres: Double) -> PagePoint { way.point(atMetres: metres) }

    /// Whether the still picture of the other would do for this one. The road of a new route is not in its picture, so that it
    /// can grow without a new one.
    public func looksTheSame(as other: InkedMapLayout) -> Bool {
        guard page == other.page, country == other.country, isWhole == other.isWhole, ground == other.ground else { return false }
        return !isWhole || way == other.way
    }

    private static func lay(_ course: MapCourse, height: Double, previous: InkedMapLayout?) -> (way: MapRoad, page: MapPage, roads: [[PagePoint]]?) {
        switch course.ground {
        case .route:
            let last = previous.flatMap { $0.ground == .route ? $0.page : nil }
            let page = course.isWhole ? nil : MapPage.growing(course.points, height: height, last: last)
            let laid = MapRoad.lay(course, height: height, on: page)
            return (laid.road, laid.page, nil)
        case .paintedRoad:
            let laid = MapRoad.lay(course, height: height, on: nil, margin: MapPage.paintedMargin)
            return (laid.road, laid.page, nil)
        case .water:
            let shore = MapRoad.lay(.paintedRoad(lapMetres: 1, repeats: false), height: height, on: nil, margin: MapPage.paintedMargin)
            return (MapRoad.lay(course, height: height, on: shore.page).road, shore.page, shore.road.lines)
        }
    }

    // MARK: the painted country

    /// Chosen by eye: a river comes down under one bridge into the lake, and leaves it under another beside the flag.
    private static let paintedSeed: UInt64 = 4

    private static func lake(on page: MapPage) -> (middle: PagePoint, wide: Double, tall: Double) {
        (page.place(GroundPoint(east: -45, north: -125)), 320 * page.scale, 118 * page.scale)
    }

    // MARK: where roads meet

    private static func patches(_ lines: [[PagePoint]], height: Double) -> [[PagePoint]] {
        var near = MapNear(height: height), patches: [[PagePoint]] = []
        // Points of different lines are never neighbours along the road, however close they lie.
        let apart = 1_000_000
        for (number, line) in lines.enumerated() {
            for (index, point) in line.enumerated() { near.add(point, as: number * apart + index) }
        }
        for (number, line) in lines.enumerated() {
            for (index, point) in line.enumerated() {
                var best: (gap: Double, name: Int)?
                near.visit(around: point, reach: MapRoad.width + 8) { gap, name in
                    guard abs(name - (number * apart + index)) > 15, gap > MapRoad.half, gap < best?.gap ?? .infinity else { return }
                    best = (gap, name)
                }
                if let best { patches.append([point, lines[best.name / apart][best.name % apart]]) }
            }
        }
        return patches
    }
}
