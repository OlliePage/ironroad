/// One failed §12 row.
public struct WorldCheckFailure: Sendable, Equatable, CustomStringConvertible {
    /// The contract's test id, e.g. `W-ROAD-04`.
    public let id: String
    public let message: String

    public var description: String { "\(id): \(message)" }
}

/// The §12 rows a single generated region must pass before `generate`
/// returns it: W-ROAD-01…04, W-GRAPH-01…06 and W-BIO-02, ported from the
/// reference's `generate._validate` and `validate._road_04`. A region the
/// reference refuses, this refuses too, with the same row ids.
public enum WorldRegionChecks {
    /// Throws, as the reference does, when the region has no unique entrance
    /// or boss to walk paths between.
    public static func failures(of region: WorldRegion) throws -> [WorldCheckFailure] {
        road(region) + (try graph(region)) + bio(region)
    }

    private static func fail(_ id: String, _ message: String) -> WorldCheckFailure {
        WorldCheckFailure(id: id, message: message)
    }

    private static func horizontal(_ a: WorldPoint, _ b: WorldPoint) -> Double {
        let (dx, dz) = (b.x - a.x, b.z - a.z)
        return Double(dx * dx + dz * dz).squareRoot()
    }

    // MARK: W-ROAD

    private static func road(_ region: WorldRegion) -> [WorldCheckFailure] {
        var failures: [WorldCheckFailure] = []
        let mainLegIDs = Set(region.legs.filter { leg in
            guard leg.kind == "road" else { return false }
            let (from, to) = (region.node(leg.from), region.node(leg.to))
            return from.lane == 0 && to.lane == 0 && to.depth == from.depth + 1
        }.map(\.id))

        for leg in region.legs {
            let points = leg.samples
            for i in 1..<points.count {
                let run = horizontal(points[i - 1], points[i])
                let rise = abs(points[i].y - points[i - 1].y)
                if run == 0 {
                    if rise != 0 { failures.append(fail("W-ROAD-01", "leg \(leg.id) sample \(i) is vertical")) }
                } else if Double(rise) > 0.15 * run {
                    failures.append(fail("W-ROAD-01", "leg \(leg.id) sample \(i) grade above 0.15"))
                }
            }
            for i in 1..<points.count where horizontal(points[i - 1], points[i]) < 100 {
                failures.append(fail("W-ROAD-03", "leg \(leg.id) samples \(i - 1)/\(i) under 100 mm apart"))
            }
            if leg.control.first != region.node(leg.from).road {
                failures.append(fail("W-ROAD-02", "leg \(leg.id) does not start on its node"))
            }
            if leg.control.last != region.node(leg.to).road {
                failures.append(fail("W-ROAD-02", "leg \(leg.id) does not end on its node"))
            }
            if WorldRoad.arcTable(leg.samples).last != leg.arcMM {
                failures.append(fail("W-ROAD-02", "leg \(leg.id) arc_mm disagrees with its samples"))
            }
            let nominal = leg.lengthM * 1000
            if mainLegIDs.contains(leg.id), nominal > 0, Double(abs(leg.arcMM - nominal)) > 0.15 * Double(nominal) {
                failures.append(fail("W-ROAD-02", "main-path leg \(leg.id) arc \(leg.arcMM) not within 15% of \(nominal)"))
            }
        }
        return failures + roadSeparation(region)
    }

    /// Whether any sample of `a` lies under 4 m from any sample of `b` in XZ,
    /// skipping pairs where both are flagged in `nearA` and `nearB`.
    ///
    /// The reference takes `sqrt(dx² + dz²) < 4000.0` over float64 samples.
    /// Every sample is an integer millimetre, so `dx² + dz²` is an exact
    /// integer and correctly rounded `sqrt` is monotonic: the comparison is
    /// exactly `dx² + dz² < 16 000 000`. Legs whose XZ bounding boxes are 4 m
    /// apart cannot have a close pair, so they are skipped without a loop.
    static func samplesWithin4m(
        _ a: [WorldPoint], _ b: [WorldPoint], exemptA nearA: [Bool]? = nil, exemptB nearB: [Bool]? = nil
    ) -> Bool {
        let limit = 4000
        func box(_ points: [WorldPoint]) -> (minX: Int, maxX: Int, minZ: Int, maxZ: Int) {
            points.reduce((Int.max, Int.min, Int.max, Int.min)) {
                (min($0.0, $1.x), max($0.1, $1.x), min($0.2, $1.z), max($0.3, $1.z))
            }
        }
        let (ba, bb) = (box(a), box(b))
        if ba.minX - bb.maxX >= limit || bb.minX - ba.maxX >= limit
            || ba.minZ - bb.maxZ >= limit || bb.minZ - ba.maxZ >= limit {
            return false
        }
        // Sweep over `b` sorted by x: only samples with |dx| < 4 m can be close.
        let squaredLimit = limit * limit
        let sorted = b.indices.sorted { b[$0].x < b[$1].x }
        let xs = sorted.map { b[$0].x }
        for i in a.indices {
            let (px, pz) = (a[i].x, a[i].z)
            let exemptRow = nearA?[i] ?? false
            var lo = 0, hi = xs.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if xs[mid] <= px - limit { lo = mid + 1 } else { hi = mid }
            }
            var k = lo
            while k < xs.count && xs[k] < px + limit {
                let j = sorted[k]
                k += 1
                if exemptRow && nearB![j] { continue }
                let (dx, dz) = (px - b[j].x, pz - b[j].z)
                if dx * dx + dz * dz < squaredLimit { return true }
            }
        }
        return false
    }

    /// W-ROAD-04 as §13.14 revised it: samples of two legs stay 4 m apart in
    /// XZ, except where both samples lie in the half of their own leg (by
    /// arc) nearest a node the two legs share.
    private static func roadSeparation(_ region: WorldRegion) -> [WorldCheckFailure] {
        var failures: [WorldCheckFailure] = []
        let legs = region.legs
        for i in legs.indices {
            for j in legs.indices where j > i {
                let (a, b) = (legs[i], legs[j])
                let shared = Set([a.from, a.to]).intersection([b.from, b.to])
                let close = shared.isEmpty
                    ? samplesWithin4m(a.samples, b.samples)
                    : samplesWithin4m(a.samples, b.samples, exemptA: nearHalf(a, shared), exemptB: nearHalf(b, shared))
                if close { failures.append(fail("W-ROAD-04", "legs \(a.id)/\(b.id) under 4000 mm apart in XZ")) }
            }
        }
        return failures
    }

    private static func nearHalf(_ leg: WorldRegion.Leg, _ shared: Set<String>) -> [Bool] {
        let half = Double(leg.arcMM) / 2
        return leg.arcTable.map { s in
            (shared.contains(leg.from) && Double(s) <= half) || (shared.contains(leg.to) && Double(s) >= half)
        }
    }

    // MARK: W-GRAPH

    private static func graph(_ region: WorldRegion) throws -> [WorldCheckFailure] {
        var failures: [WorldCheckFailure] = []
        let params = region.params
        var entrance: String?
        var boss: String?
        do { entrance = try region.entranceID() } catch { failures.append(fail("W-GRAPH-01", "\(error)")) }
        do { boss = try region.bossID() } catch { failures.append(fail("W-GRAPH-01", "\(error)")) }
        if !region.isDAG() { failures.append(fail("W-GRAPH-01", "region is not acyclic")) }
        if let entrance, let boss {
            let all = Set(region.nodes.map(\.id))
            let forward = closure(from: entrance, region.legs.map { ($0.from, $0.to) })
            let backward = closure(from: boss, region.legs.map { ($0.to, $0.from) })
            if forward != all { failures.append(fail("W-GRAPH-01", "nodes unreachable from the entrance")) }
            if backward != all { failures.append(fail("W-GRAPH-01", "nodes that cannot reach the boss")) }
        }

        let stored = Dictionary(uniqueKeysWithValues: region.nodes.map { ($0.id, $0.depth) })
        if region.computedDepths() != stored {
            failures.append(fail("W-GRAPH-02", "stored node depths disagree with the graph"))
        }
        let maxDepth = stored.values.max()
        if let boss, maxDepth != nil, stored[boss] != maxDepth {
            failures.append(fail("W-GRAPH-02", "boss does not have the greatest depth"))
        }

        let forks = region.forks()
        let rejoins = Set(region.rejoins())
        if forks.count > 2 { failures.append(fail("W-GRAPH-03", "\(forks.count) forks > 2")) }
        for fork in forks {
            let outs = region.outgoing(fork, kind: "road")
            guard outs.count == 2 else {
                failures.append(fail("W-GRAPH-03", "fork \(fork) has \(outs.count) outgoing road legs"))
                continue
            }
            for leg in outs {
                var interior: [String] = []
                var current = leg.to
                while !rejoins.contains(current) {
                    interior.append(current)
                    let next = region.outgoing(current, kind: "road")
                    if next.count != 1 { break }
                    current = next[0].to
                }
                if !interior.contains(where: { region.node($0).kind != "waypoint" }) {
                    failures.append(fail("W-GRAPH-03", "fork \(fork) branch via \(leg.id) has no non-waypoint interior"))
                }
            }
        }

        var kindCounts: [String: Int] = [:]
        for node in region.nodes { kindCounts[node.kind, default: 0] += 1 }
        for (kind, range) in [("merchant", 1...2), ("treasure", 1...3), ("event", 1...3)]
        where !range.contains(kindCounts[kind] ?? 0) {
            failures.append(fail("W-GRAPH-04", "\(kind) count \(kindCounts[kind] ?? 0) out of range"))
        }
        if let maxDepth, !(params.legsMin...params.legsMax).contains(maxDepth) {
            failures.append(fail("W-GRAPH-04", "longest path \(maxDepth) out of range"))
        }
        let paths = try region.paths()
        for path in paths {
            var legsSince = 0
            var firstCampfire: Int?
            for i in 1..<path.count {
                if region.node(path[i]).kind == "campfire" {
                    if firstCampfire == nil { firstCampfire = i }
                    legsSince = 0
                    continue
                }
                legsSince += 1
                if legsSince > params.campGapMax {
                    failures.append(fail("W-GRAPH-04", "path through \(path[i]) exceeds camp_gap_max"))
                }
            }
            if firstCampfire.map({ $0 > params.campFirstMax }) ?? true {
                failures.append(fail("W-GRAPH-04", "no campfire within camp_first_max of the entrance on some path"))
            }
        }
        if let stops = params.stops { failures += densAndGathers(region, stops, kindCounts) }

        var shortcutNodes: Set<String> = []
        for shortcut in region.legs where shortcut.kind == "shortcut" {
            if shortcut.to == boss { failures.append(fail("W-GRAPH-05", "shortcut \(shortcut.id) ends at the boss")) }
            if shortcutNodes.contains(shortcut.from) || shortcutNodes.contains(shortcut.to) {
                failures.append(fail("W-GRAPH-05", "shortcut \(shortcut.id) shares a node with another"))
            }
            shortcutNodes.formUnion([shortcut.from, shortcut.to])
            guard let bypass = roadPathNodes(region, from: shortcut.from, to: shortcut.to) else {
                failures.append(fail("W-GRAPH-05", "shortcut \(shortcut.id) bypasses no road path"))
                continue
            }
            for id in bypass.dropFirst().dropLast() where region.node(id).kind != "waypoint" {
                failures.append(fail("W-GRAPH-05", "shortcut \(shortcut.id) interior \(id) is not a plain waypoint"))
            }
            let position = Dictionary(bypass.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            let bypassedCost = region.legs.filter { leg in
                guard leg.kind == "road", let from = position[leg.from], let to = position[leg.to] else { return false }
                return from < bypass.count - 1 && to > 0 && to == from + 1
            }.map(\.costMP).reduce(0, +)
            if shortcut.costMP >= bypassedCost {
                failures.append(fail("W-GRAPH-05", "shortcut \(shortcut.id) costs no less than its bypass"))
            }
        }

        if !region.revealGuardHolds() { failures.append(fail("W-GRAPH-06", "reveal guard violated")) }
        return failures
    }

    /// What §4.10 adds to W-GRAPH-04 from generator 1.1.0. A den or gather
    /// count under its minimum is no failure: the candidates ran out.
    private static func densAndGathers(
        _ region: WorldRegion, _ stops: WorldGenParams.Stops, _ kindCounts: [String: Int]
    ) -> [WorldCheckFailure] {
        var failures: [WorldCheckFailure] = []
        let legCount = region.nodes.map(\.depth).max() ?? 0
        for (kind, most) in [("den", stops.denMax), ("gather", stops.gatherMax)] where kindCounts[kind, default: 0] > most {
            failures.append(fail("W-GRAPH-04", "\(kind) count \(kindCounts[kind]!) over \(most)"))
        }
        for node in region.nodes {
            if node.kind == "campfire", node.depth > legCount - stops.bossCampGapMin {
                failures.append(fail("W-GRAPH-04", "campfire \(node.id) is within boss_camp_gap_min of the boss"))
            }
            let biome = region.biomeBands.first { $0.fromDepth <= node.depth && node.depth < $0.toDepth }?.biome
            switch node.kind {
            case "den":
                let homes = biome.map {
                    WorldRegistry.eligibleSpecies(biome: $0, tier: region.params.tier, generator: region.generator).map(\.id)
                } ?? []
                if !homes.contains(node.speciesID ?? "") {
                    failures.append(fail("W-GRAPH-04", "den \(node.id) holds what does not live there"))
                }
            case "gather":
                let tables = biome.map { WorldRegistry.gatherTables(biome: $0) } ?? []
                if !tables.contains(node.gatherTableID ?? "") {
                    failures.append(fail("W-GRAPH-04", "gather \(node.id) holds what its biome does not"))
                }
            default:
                if node.speciesID != nil || node.gatherTableID != nil {
                    failures.append(fail("W-GRAPH-04", "\(node.kind) \(node.id) holds what only a den or a gather does"))
                }
            }
        }
        return failures
    }

    private static func closure(from start: String, _ edges: [(String, String)]) -> Set<String> {
        var next: [String: [String]] = [:]
        for (u, v) in edges { next[u, default: []].append(v) }
        var seen: Set<String> = [start]
        var frontier = [start]
        while let u = frontier.popLast() {
            for v in next[u] ?? [] where seen.insert(v).inserted { frontier.append(v) }
        }
        return seen
    }

    /// The first road-only node path from `a` to `b`, depth-first, legs in
    /// creation order.
    private static func roadPathNodes(_ region: WorldRegion, from a: String, to b: String) -> [String]? {
        var next: [String: [String]] = [:]
        for leg in region.legs.filter({ $0.kind == "road" }).sorted(by: { $0.ordinal < $1.ordinal }) {
            next[leg.from, default: []].append(leg.to)
        }
        var trail = [a]
        func dfs(_ node: String) -> [String]? {
            if node == b { return trail }
            for successor in next[node] ?? [] {
                trail.append(successor)
                if let found = dfs(successor) { return found }
                trail.removeLast()
            }
            return nil
        }
        return dfs(a)
    }

    // MARK: W-BIO-02

    private static func bio(_ region: WorldRegion) -> [WorldCheckFailure] {
        let bands = region.biomeBands
        guard let first = bands.first else { return [fail("W-BIO-02", "no biome bands")] }
        var failures: [WorldCheckFailure] = []
        if first.fromDepth != 0 { failures.append(fail("W-BIO-02", "first band does not start at depth 0")) }
        var previousTo = first.fromDepth
        var previousBiome: String?
        for band in bands {
            if band.fromDepth != previousTo { failures.append(fail("W-BIO-02", "band gap or overlap at \(band.fromDepth)")) }
            if band.toDepth - band.fromDepth < 2 { failures.append(fail("W-BIO-02", "band shorter than 2 legs")) }
            if band.biome == previousBiome { failures.append(fail("W-BIO-02", "adjacent bands repeat \(band.biome)")) }
            previousTo = band.toDepth
            previousBiome = band.biome
        }
        if let deepest = region.nodes.map(\.depth).max(), previousTo != deepest {
            failures.append(fail("W-BIO-02", "last band ends at \(previousTo), expected \(deepest)"))
        }
        return failures
    }
}
