import Foundation

/// A page that is already there, when its road has grown or a new level is in reach. Everything keeps its place. A piece the
/// road runs into gives way, and nothing new stands up but a bridge and a level's mountain.
extension MapLand {
    mutating func keep(_ before: MapCountry, _ peaks: [MapPeak]) {
        country.bridges = before.bridges
        keepWater(before.water)
        knowShores()
        let wanted = Set(peaks.map(\.id))
        country.peaks = before.peaks.filter { wanted.contains($0.id) && isClearOfRoad($0.rock.outline, by: Self.mountainClear) }
        // A level's mountain stays where it was first laid, whatever its place on the way is thought to be now.
        let standing = Set(country.peaks.map(\.id))
        for peak in peaks where !standing.contains(peak.id) { place(peak) }

        for mountain in before.mountains {
            let shape = mountain.outline
            if !isOnPeak(PageBox(shape), gap: 4), isClearOfRoad(shape, by: Self.mountainClear) { country.mountains.append(mountain) }
        }
        country.trees = before.trees.filter(canStay)
        func canLie(_ piece: SceneryPiece) -> Bool {
            let shape = piece.outline, box = PageBox(shape)
            return !isOnPeak(box) && !isOnBridge(box) && isClearOfRoad(shape, by: 3)
        }
        country.rocks = before.rocks.filter(canLie)
        country.heather = before.heather.filter(canLie)
        // With its lake gone, an island would be a rock in a field.
        country.islands = before.islands.filter { canLie($0) && isInWater($0.foot) }
        country.reeds = before.reeds.filter { canLie($0) && isInWater($0.foot, gap: 24) }
    }

    private func canStay(_ tree: SceneryPiece) -> Bool {
        let shape = tree.outline, box = PageBox(shape), clear = MapRoad.half + Self.treeClear
        if isOnPeak(box) || isOnBridge(box) || tree.roots.contains(where: { road.distance($0, reach: clear) < clear }) { return false }
        return Double(roadBehind(shape, box).count) * MapRoad.step <= Self.mostHidden
    }

    /// A lake the road has run into is gone, and the rivers that led to it. A river stays if a bridge will do.
    private mutating func keepWater(_ water: [MapWater]) {
        let lost = water.filter { $0.kind == .lake && isWet($0, bridges: country.bridges) }
        for body in water where !lost.contains(body) {
            if body.kind == .river {
                let ends = [body.shape.first, body.shape.last].compactMap { $0 }
                if lost.contains(where: { lake in ends.contains { lake.holds($0) } }) { continue }
                guard let bridges = newBridges(over: body) else { continue }
                country.bridges += bridges
            }
            country.water.append(body)
        }
        let rivers = country.water.filter { $0.kind == .river }
        country.bridges.removeAll { bridge in !rivers.contains { $0.holds(bridge.box.middle) } }
    }

    /// The bridges a longer road needs over this river, or nil where it meets it in a way no bridge will do.
    private func newBridges(over river: MapWater) -> [MapBridge]? {
        var found: [MapBridge] = []
        for line in roads {
            let points = MapGeometry.evenly(line, gap: MapRoad.step)
            let isWet = points.map { point in
                river.holds(point, gap: MapRoad.half) && !country.bridges.contains { point.distance(from: $0.start, to: $0.end) < 5 }
            }
            var index = 0
            while index < points.count {
                guard isWet[index] else {
                    index += 1
                    continue
                }
                let first = index
                while index < points.count, isWet[index] { index += 1 }
                // Still on its way over: the far bank is not reached yet.
                if first == 0 || index == points.count { continue }
                let start = points[max(0, first - 2)], end = points[min(points.count - 1, index + 1)]
                let isStraight = points[first..<index].allSatisfy { $0.distance(from: start, to: end) <= 4.5 }
                guard isStraight, start.distance(to: end) <= MapBridge.longest else { return nil }
                found.append(MapBridge(start: start, end: end))
            }
        }
        return found
    }
}
