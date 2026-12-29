/// The world generator (world contract §4): `generate(seed, levels, params)`
/// runs §4.0–§4.8 in the order the contract writes them, with the streams and
/// ordinals it names, then applies the §12 checks a single region must pass
/// and throws if any fails.
///
/// This is a port of `tools/world/ironroad_world/generate.py`, and its output
/// must match that reference byte for byte (W-DET-02): for each generator
/// version, the three golden regions under `design/assets/world/regions/<version>/`
/// and the wider sweep in `design/assets/world/parity/<version>/` are the proof. Where the reference resolved
/// an ambiguity in the contract (branch legs take no wiggle draw, a later
/// road segment drops its duplicate joint sample), this follows the reference.
public enum WorldGenerator {
    /// What a new region is made with. 1.1.0 adds dens, gathers and the
    /// boss's campfire gap (§4.10).
    public static let version = "1.1.0"
    /// Every generator version this build can replay (§8.3).
    public static let supportedVersions = Set(WorldRegistry.contractVersions.keys)

    /// Attempts per generation input: the first under `seed`, then seven
    /// reseeds (§4.8 step 25, amended 2026-09-22).
    public static let attempts = 8

    /// §4.8 step 25: the seed of retry `k`, `fnv1a64(seed ‖ "reseed" ‖ k)`.
    public static func reseed(_ seed: UInt64, _ k: Int) -> UInt64 {
        WorldStreams.initialState(seed: seed, key: .init(name: "reseed", ordinals: [Int64(k)]))
    }

    /// An attempt that fails a §12 MUST is discarded and retried under
    /// `reseed(seed, k)`; the first attempt that passes is the region, and the
    /// last refusal is thrown if none does. A region that passes first time is
    /// exactly what it was before the amendment.
    ///
    /// Replay passes the recorded generator version (§8.3). `params` are that
    /// version's own, and its defaults when absent.
    public static func generate(
        version: String = version, seed: UInt64, levels: [Int], params: WorldGenParams? = nil
    ) throws -> WorldRegion {
        guard supportedVersions.contains(version) else { throw WorldGenerationError.unsupportedVersion(version) }
        let params = params ?? WorldGenParams(generator: version)
        guard (params.stops == nil) == (version == "1.0.0") else {
            throw WorldGenerationError.paramsOfAnotherVersion(version)
        }
        guard levels.count == WorldRegistry.skillIDs.count else { throw WorldGenerationError.levelCount(levels.count) }
        var refusal: Error?
        for k in 0..<attempts {
            do {
                return try attempt(version: version, seed: k == 0 ? seed : reseed(seed, k), levels: levels, params: params)
            } catch WorldGenerationError.checksFailed(let region, let failures) {
                refusal = WorldGenerationError.checksFailed(region: region, failures: failures)
            }
        }
        throw refusal!
    }

    static func attempt(version: String, seed: UInt64, levels: [Int], params: WorldGenParams) throws -> WorldRegion {
        var run = Run(version: version, streams: WorldStreams(seed: seed), params: params, levels: levels)
        try run.buildSkeleton()
        try run.campfireGaps()
        try run.placeKinds()
        let bands = try run.assignBiomes()
        if let counts = params.stops { try run.placeDensAndGathers(counts, bands: bands) }
        try run.assignCosts()
        try run.mainPathGeometry()
        run.branchGeometry()
        try run.roadLegGeometry()
        try run.addShortcuts()
        let boss = try pickBoss(regionIndex: params.regionIndex)
        try run.assignNamesAndIDs(bands: bands, boss: boss)
        try run.finish(seed: seed, bands: bands, boss: boss)

        let failures = try WorldRegionChecks.failures(of: run.region)
        guard failures.isEmpty else { throw WorldGenerationError.checksFailed(region: run.region, failures: failures) }
        return run.region
    }

    /// §4.5 step 21: a pure rotation by region index, no draw. Python's `%`
    /// and `//` floor, so a negative index finds no tier, as the reference does.
    public static func pickBoss(regionIndex: Int) throws -> WorldBoss {
        let lean = WorldRegistry.leans[regionIndex - 3 * WorldMath.floorDiv(regionIndex, 3)]
        let tier = min(3, 1 + WorldMath.floorDiv(regionIndex, 3))
        guard let boss = WorldRegistry.bosses.first(where: { $0.tier == tier && $0.lean == lean }) else {
            throw WorldGenerationError.noBoss(regionIndex: regionIndex)
        }
        return boss
    }

    /// `u(l) = ((l − 1) × 1000) // 98`: a 1…99 level on a per-mille scale.
    static func u(_ level: Int) -> Int { WorldMath.floorDiv((level - 1) * 1000, 98) }

    /// §4.7, per mille. "Mean" floors, as every integer formula in the contract does.
    static func musicGains(levels: [Int]) -> [String: Int] {
        func uOf(_ skill: String) -> Int { u(levels[WorldRegistry.skillIndex(skill)]) }
        let lifting = (0..<10).map { u(levels[$0]) }
        return [
            "weight": max(150, WorldMath.floorDiv(lifting.reduce(0, +), lifting.count)),
            "drone": max(150, uOf("prayer")),
            "tempo": max(150, WorldMath.floorDiv(uOf("endurance") + uOf("conditioning"), 2)),
            "air": max(150, uOf("flexibility")),
        ]
    }

    /// A road through stops that are already chosen, one after another in one
    /// land: how a region made by hand gets ground to stand on. The generator's
    /// own steps lay it (§4.4 steps 16 and 17), so it bends and climbs as any
    /// other. It has no costs, forks, chart or music, and is never stored.
    static func road(
        id: String, name: String, seed: UInt64, biome: String, boss: String, legMetres: Int,
        stops: [(id: String, kind: String, name: String)]
    ) throws -> WorldRegion {
        var run = Run(streams: WorldStreams(seed: seed), params: .default, levels: WorldRegistry.skillIDs.map { _ in 1 })
        try run.layRoad(through: stops, legMetres: legMetres)
        run.region.id = id
        run.region.name = name
        run.region.seed = Run.hex(seed)
        run.region.biomeBands = [.init(fromDepth: 0, toDepth: stops.count, biome: biome)]
        run.region.boss = (boss, stops[stops.count - 1].id)
        return run.region
    }
}

public enum WorldGenerationError: Error {
    case unsupportedVersion(String)
    /// The parameters are not the ones this generator version records.
    case paramsOfAnotherVersion(String)
    /// `levels` must hold one level per skill, in `WorldRegistry.skillIDs` order.
    case levelCount(Int)
    case noBoss(regionIndex: Int)
    /// The region was fully built but failed a MUST; `failures` carries each
    /// §12 row id with a message.
    case checksFailed(region: WorldRegion, failures: [WorldCheckFailure])
}

private let placementKinds = ["merchant", "treasure", "event"]

/// One `generate` call's state. The region is built with placeholder ids
/// (`"0"`, `"1"`, …; `"leg0"`, …) and renamed at step 22, as the reference does.
private struct Run {
    let streams: WorldStreams
    let params: WorldGenParams
    let levels: [Int]
    var region: WorldRegion
    var legCount = 0
    /// Accepted forks `(a, b, sign, k)` in acceptance order.
    var forks: [(a: Int, b: Int, sign: Int, k: Int)] = []

    init(version: String = WorldGenerator.version, streams: WorldStreams, params: WorldGenParams, levels: [Int]) {
        self.streams = streams
        self.params = params
        self.levels = levels
        region = WorldRegion(
            contract: WorldRegistry.contractVersions[version]!, generator: version,
            levels: levels, params: params, nodes: [], legs: [])
    }

    private func draw(_ name: String, _ lo: Int, _ hi: Int, _ ordinals: Int...) throws -> Int {
        try streams.draw(name, lo, hi, ordinals: ordinals)
    }

    private func mainNode(depth: Int) -> Int {
        region.nodes.firstIndex { $0.lane == 0 && $0.depth == depth }!
    }

    private func forkOf(_ node: WorldRegion.Node) -> Int? {
        forks.first { $0.a < node.depth && node.depth < $0.b }?.k
    }

    private func branchNodes(of fork: (a: Int, b: Int, sign: Int, k: Int)) -> [Int] {
        region.nodes.indices
            .filter {
                let n = region.nodes[$0]
                return n.lane != 0 && fork.a < n.depth && n.depth < fork.b && forkOf(n) == fork.k
            }
            .sorted { region.nodes[$0].depth < region.nodes[$1].depth }
    }

    private static func node(_ ordinal: Int, depth: Int, lane: Int) -> WorldRegion.Node {
        WorldRegion.Node(
            ordinal: ordinal, id: String(ordinal), kind: "waypoint", depth: depth, lane: lane, name: "",
            road: WorldPoint(0, 0, 0))
    }

    private static func leg(_ ordinal: Int, from: String, to: String) -> WorldRegion.Leg {
        WorldRegion.Leg(ordinal: ordinal, id: "leg\(ordinal)", from: from, to: to, kind: "road", costMP: 0, lengthM: 0, control: [])
    }

    // MARK: §4.1 steps 1–4

    mutating func buildSkeleton() throws {
        legCount = try draw("length", params.legsMin, params.legsMax)
        region.nodes = (0...legCount).map { Self.node($0, depth: $0, lane: 0) }
        region.legs = (0..<legCount).map { Self.leg($0, from: String($0), to: String($0 + 1)) }

        let firstCamp = try draw("camp_first", 1, params.campFirstMax)
        region.nodes[firstCamp].kind = "campfire"

        let forkCount = try draw("forks", 0, params.forksMax)
        var nextNode = legCount + 1
        var nextLeg = legCount
        for k in 0..<forkCount {
            for _ in 0..<8 {
                let length = try draw("fork_len", 2, 3, k)
                let lo = max(3, firstCamp)
                let hi = legCount - 4
                if lo > hi { continue }
                let a = try draw("fork_at", lo, hi, k)
                let b = a + length
                guard forks.allSatisfy({ b <= $0.a || a >= $0.b }) else { continue }
                let sign = k % 2 == 0 ? 1 : -1
                let branch = Array(nextNode..<(nextNode + b - a - 1))
                nextNode += b - a - 1
                for (offset, ordinal) in branch.enumerated() {
                    region.nodes.append(Self.node(ordinal, depth: a + offset + 1, lane: sign))
                }
                let chain = [String(a)] + branch.map(String.init) + [String(b)]
                for (from, to) in zip(chain, chain.dropFirst()) {
                    region.legs.append(Self.leg(nextLeg, from: from, to: to))
                    nextLeg += 1
                }
                forks.append((a, b, sign, k))
                break
            }
        }
    }

    // MARK: §4.2 steps 5–11

    /// Step 5: along every path, the `camp_gap_max`-th leg without a campfire
    /// ends at one — or, if that node is the boss, the node before it.
    ///
    /// From generator 1.1.0, step 5′ (§4.10): a campfire due deeper than
    /// `legCount − bossCampGapMin` goes to that depth instead, and the count
    /// goes on from there. Every road leg joins one depth to the next, so a
    /// path's node at depth `d` is `path[d]`.
    mutating func campfireGaps() throws {
        for path in try region.paths() {
            var legsSince = 0
            for i in 1..<path.count {
                let index = region.nodeIndex(path[i])
                if region.nodes[index].kind == "campfire" { legsSince = 0; continue }
                legsSince += 1
                if legsSince == params.campGapMax {
                    if let deepest = params.stops.map({ legCount - $0.bossCampGapMin }), i > deepest {
                        region.nodes[region.nodeIndex(path[deepest])].kind = "campfire"
                        legsSince = i - deepest
                    } else if i == path.count - 1 {
                        region.nodes[region.nodeIndex(path[i - 1])].kind = "campfire"
                    } else {
                        region.nodes[index].kind = "campfire"
                        legsSince = 0
                    }
                }
            }
        }
    }

    /// Step 9: a kind still owed and not yet placed, in merchant/treasure/event
    /// order; else the kind owed most (ties in that order); `event` if none is owed.
    private static func chooseKind(_ remaining: [String: Int], _ placed: Set<String>) -> String {
        if let kind = placementKinds.first(where: { remaining[$0]! > 0 && !placed.contains($0) }) { return kind }
        if placementKinds.allSatisfy({ remaining[$0] == 0 }) { return "event" }
        var best = placementKinds[0]
        for kind in placementKinds.dropFirst() where remaining[kind]! > remaining[best]! { best = kind }
        return best
    }

    mutating func placeKinds() throws {
        region.nodes[mainNode(depth: legCount)].kind = "boss"
        var remaining = [
            "merchant": try draw("n_merchant", 1, 2),
            "treasure": try draw("n_treasure", 1, 3),
            "event": try draw("n_event", 1, 3),
        ]
        var placed: Set<String> = []
        let forkDepths = Set(forks.map(\.a))
        let rejoinDepths = Set(forks.map(\.b))
        let candidates = region.nodes.indices.filter {
            let n = region.nodes[$0]
            return n.kind == "waypoint" && 2 <= n.depth && n.depth <= legCount - 2
                && !forkDepths.contains(n.depth) && !rejoinDepths.contains(n.depth)
        }

        func place(_ index: Int, _ kind: String) {
            region.nodes[index].kind = kind
            placed.insert(kind)
            if remaining[kind]! > 0 { remaining[kind]! -= 1 }
        }

        // Step 10: each fork's two sides get their shallowest waypoint filled.
        for fork in forks {
            let main = ((fork.a + 1)..<fork.b).map { mainNode(depth: $0) }
            for side in [main, branchNodes(of: fork)] {
                if let target = side.first(where: { region.nodes[$0].kind == "waypoint" }) {
                    place(target, Self.chooseKind(remaining, placed))
                }
            }
        }

        // Step 11: free placements until every count is met or the pool is dry.
        var counters = ["merchant": 0, "treasure": 0, "event": 0]
        while placementKinds.contains(where: { remaining[$0]! > 0 }) {
            let pool = candidates.filter { region.nodes[$0].kind == "waypoint" }
            if pool.isEmpty { break }
            let kind = Self.chooseKind(remaining, placed)
            let pick = try draw("place_" + kind, 0, pool.count - 1, counters[kind]!)
            place(pool[pick], kind)
            counters[kind]! += 1
        }
    }

    // MARK: §4.3 steps 12–14

    /// Returns bands as `(from, to, biome ordinal)`.
    mutating func assignBiomes() throws -> [(from: Int, to: Int, biome: Int)] {
        let weights = WorldRegistry.biomes.map { biome -> Int in
            guard !biome.affinity.isEmpty else { return biome.floorPermille }
            let total = biome.affinity.map { WorldGenerator.u(levels[WorldRegistry.skillIndex($0)]) }.reduce(0, +)
            return biome.floorPermille + WorldMath.floorDiv(params.affinityGain * total, 1000 * biome.affinity.count)
        }

        let bandCount = try draw("bands", 2, 4)
        var cuts: [Int] = []
        for j in 0..<(bandCount - 1) {
            let open = (2..<max(2, legCount - 1)).filter { p in cuts.allSatisfy { abs(p - $0) >= 2 } }
            if open.isEmpty { break }
            cuts.append(open[try draw("band_cut", 0, open.count - 1, j)])
        }
        let bounds = [0] + cuts.sorted() + [legCount]

        var bands: [(from: Int, to: Int, biome: Int)] = []
        var previous: Int?
        for m in 0..<(bounds.count - 1) {
            var w = weights
            if m >= 1, let previous { w[previous] = 0 }
            let biome = try streams.drawWeighted("biome", w, m)
            bands.append((bounds[m], bounds[m + 1], biome))
            previous = biome
        }
        return bands
    }

    // MARK: §4.10 steps 14a–14b, from generator 1.1.0

    /// Dens and gathers take turns, so a road with one place left for a gather
    /// keeps it. Each takes a stop still plain: any but the entrance, a fork or
    /// a rejoin, the first and the last of the road included, which steps 10
    /// and 11 never fill and no shortcut passes by.
    mutating func placeDensAndGathers(_ counts: WorldGenParams.Stops, bands: [(from: Int, to: Int, biome: Int)]) throws {
        let joins = Set(forks.flatMap { [$0.a, $0.b] })
        let stops = region.nodes.indices.filter {
            let n = region.nodes[$0]
            return n.kind == "waypoint" && n.depth >= 1 && !joins.contains(n.depth)
        }
        let biomes = region.nodes.map { WorldRegistry.biomes[band(forDepth: $0.depth, bands).biome].id }
        func livesAt(_ index: Int) -> [WorldSpecies] {
            WorldRegistry.eligibleSpecies(biome: biomes[index], tier: params.tier, generator: region.generator)
        }

        let denCount = try draw("n_den", counts.denMin, counts.denMax)
        let gatherCount = try draw("n_gather", counts.gatherMin, counts.gatherMax)
        for i in 0..<max(denCount, gatherCount) {
            let homes = stops.filter { region.nodes[$0].kind == "waypoint" && !livesAt($0).isEmpty }
            if i < denCount, !homes.isEmpty {
                let index = homes[try draw("place_den", 0, homes.count - 1, i)]
                let eligible = livesAt(index)
                region.nodes[index].kind = "den"
                region.nodes[index].speciesID = eligible[try draw("den_species", 0, eligible.count - 1, i)].id
            }
            let plain = stops.filter { region.nodes[$0].kind == "waypoint" }
            if i < gatherCount, !plain.isEmpty {
                let index = plain[try draw("place_gather", 0, plain.count - 1, i)]
                let tables = WorldRegistry.gatherTables(biome: biomes[index])
                region.nodes[index].kind = "gather"
                region.nodes[index].gatherTableID = tables[try draw("gather_table", 0, tables.count - 1, i)]
            }
        }
    }

    // MARK: §4.4 steps 15–18

    mutating func assignCosts() throws {
        for index in region.legs.indices.sorted(by: { region.legs[$0].ordinal < region.legs[$1].ordinal }) {
            let cost = try draw("cost", params.legCostMin, params.legCostMax, region.legs[index].ordinal)
            region.legs[index].costMP = cost
            region.legs[index].lengthM = cost * params.metresPerMP
        }
    }

    /// Step 16: the heading walk along the main path, running `theta` clamped to ±60°.
    mutating func mainPathGeometry() throws {
        var theta = 0
        for j in 0..<legCount {
            let from = region.nodes[mainNode(depth: j)].road
            let to = mainNode(depth: j + 1)
            let leg = region.legs[j]
            precondition(leg.ordinal == j, "main-path legs come first, in order")
            theta = min(60, max(-60, theta + (try draw("heading", -25, 25, j))))
            let step = WorldRoad.headingStep(x: from.x, z: from.z, lengthMM: leg.lengthM * 1000, theta: theta)
            let grade = 100 * leg.lengthM
            let climb = try draw("climb", -grade, grade, j)
            region.nodes[to].road = WorldPoint(step.x, from.y + climb, step.z)
        }
    }

    /// Steps 16 and 17 for a road whose stops are given.
    mutating func layRoad(through stops: [(id: String, kind: String, name: String)], legMetres: Int) throws {
        region.nodes = stops.enumerated().map { depth, stop in
            var node = Self.node(depth, depth: depth, lane: 0)
            (node.id, node.kind, node.name) = (stop.id, stop.kind, stop.name)
            return node
        }
        legCount = stops.count - 1
        region.legs = (0..<legCount).map { index in
            let (from, to) = (stops[index].id, stops[index + 1].id)
            var leg = Self.leg(index, from: from, to: to)
            (leg.id, leg.lengthM) = ("\(from)_\(to)", legMetres)
            return leg
        }
        try mainPathGeometry()
        try roadLegGeometry()
    }

    /// Step 18: a branch node sits 20 m to one side of its main-path twin.
    mutating func branchGeometry() {
        for fork in forks {
            for index in branchNodes(of: fork) {
                let depth = region.nodes[index].depth
                let side = WorldRoad.leftPerp(
                    region.nodes[mainNode(depth: depth - 1)].road, region.nodes[mainNode(depth: depth + 1)].road)
                let base = region.nodes[mainNode(depth: depth)].road
                let offset = Double(fork.sign * 20_000)
                region.nodes[index].road = WorldPoint(
                    WorldMath.mm(Double(base.x) + offset * side.x), base.y, WorldMath.mm(Double(base.z) + offset * side.z))
            }
        }
    }

    /// Steps 17–18: control points and samples for every road leg. Only a
    /// main-path leg takes the `wiggle` draw; a branch leg is a pure lerp.
    mutating func roadLegGeometry() throws {
        let order = region.legs.indices
            .filter { region.legs[$0].kind == "road" }
            .sorted { region.legs[$0].ordinal < region.legs[$1].ordinal }
        for index in order {
            let leg = region.legs[index]
            let from = region.node(leg.from)
            let to = region.node(leg.to)
            let isBranch = from.lane != 0 || to.lane != 0
            let side = WorldRoad.leftPerp(from.road, to.road)
            var points = [from.road]
            for i in 1...2 {
                let w = Double(i) / 3
                var p = (
                    Double(from.road.x) + Double(to.road.x - from.road.x) * w,
                    Double(from.road.y) + Double(to.road.y - from.road.y) * w,
                    Double(from.road.z) + Double(to.road.z - from.road.z) * w)
                if !isBranch {
                    let wiggle = Double(try draw("wiggle", -3000, 3000, leg.ordinal, i))
                    p = (p.0 + wiggle * side.x, p.1 + wiggle * side.y, p.2 + wiggle * side.z)
                }
                points.append(WorldPoint(WorldMath.mm(p.0), WorldMath.mm(p.1), WorldMath.mm(p.2)))
            }
            points.append(to.road)
            region.legs[index].control = points
            region.legs[index].sample()
        }
    }

    // MARK: §4.5 steps 19–20

    mutating func addShortcuts() throws {
        let shortcutCount = try draw("n_shortcut", 0, params.shortcutsMax)
        var accepted: [(d: Int, length: Int)] = []
        var nextLeg = region.legs.map(\.ordinal).max()! + 1

        for k in 0..<shortcutCount {
            for _ in 0..<8 {
                let length = try draw("short_len", 2, 3, k)
                let d = try draw("short_at", 1, legCount - length - 1, k)
                let interiorOK = ((d + 1)..<(d + length)).allSatisfy { depth in
                    let node = region.nodes[mainNode(depth: depth)]
                    return node.kind == "waypoint"
                        && region.incoming(node.id, kind: "road").count == 1
                        && region.outgoing(node.id, kind: "road").count == 1
                }
                guard interiorOK else { continue }
                let span = Set(d...(d + length))
                guard accepted.allSatisfy({ span.isDisjoint(with: $0.d...($0.d + $0.length)) }) else { continue }

                let from = region.nodes[mainNode(depth: d)]
                let to = region.nodes[mainNode(depth: d + length)]
                let bypassed = region.legs[d..<(d + length)].map(\.costMP).reduce(0, +)
                let cost = max(params.legCostMin, WorldMath.floorDiv(2 * bypassed + 2, 5))

                var control = [from.road]
                for i in 1..<length {
                    let depth = d + i
                    let side = WorldRoad.leftPerp(
                        region.nodes[mainNode(depth: depth - 1)].road, region.nodes[mainNode(depth: depth + 1)].road)
                    let base = region.nodes[mainNode(depth: depth)].road
                    control.append(WorldPoint(
                        WorldMath.mm(Double(base.x) - 36_000 * side.x), base.y,
                        WorldMath.mm(Double(base.z) - 36_000 * side.z)))
                }
                control.append(to.road)

                var candidate = WorldRegion.Leg(
                    ordinal: nextLeg, id: "leg\(nextLeg)", from: from.id, to: to.id, kind: "shortcut",
                    costMP: cost, lengthM: cost * params.metresPerMP, control: control)
                candidate.sample()
                region.legs.append(candidate)
                guard region.revealGuardHolds(), clearsOtherRoads(candidate) else {
                    region.legs.removeLast()
                    continue
                }

                let skill = try streams.drawWeighted("gate_skill", params.gateWeights, k)
                let level = params.gateLadder[try draw("gate_level", 0, params.gateLadder.count - 1, k)]
                region.legs[region.legs.count - 1].gate = (WorldRegistry.skillIDs[skill], level)
                accepted.append((d, length))
                nextLeg += 1
                break
            }
        }
    }

    /// The step-19 early reject: the candidate keeps 4 m in XZ from every leg
    /// it shares no node with. (A leg sharing a node is exempt here over its
    /// whole length; the literal near-half rule runs on the finished region.)
    private func clearsOtherRoads(_ candidate: WorldRegion.Leg) -> Bool {
        let ends: Set<String> = [candidate.from, candidate.to]
        for leg in region.legs.dropLast() where !ends.contains(leg.from) && !ends.contains(leg.to) {
            if WorldRegionChecks.samplesWithin4m(candidate.samples, leg.samples) { return false }
        }
        return true
    }

    // MARK: §4.8 steps 22–24

    private func band(forDepth depth: Int, _ bands: [(from: Int, to: Int, biome: Int)]) -> (from: Int, to: Int, biome: Int) {
        if let band = bands.first(where: { $0.from <= depth && depth < $0.to }) { return band }
        precondition(depth == legCount, "depth \(depth) not covered by any band")
        return bands[bands.count - 1]
    }

    /// Step 22: names and ids replace the placeholders, nodes in ordinal order
    /// then legs. Node ids and leg ids are separate collision namespaces.
    mutating func assignNamesAndIDs(bands: [(from: Int, to: Int, biome: Int)], boss: WorldBoss) throws {
        var renamed: [String: String] = [:]
        var takenNodeIDs: Set<String> = []
        for index in region.nodes.indices.sorted(by: { region.nodes[$0].ordinal < region.nodes[$1].ordinal }) {
            let node = region.nodes[index]
            let newID: String
            if node.kind == "boss" {
                region.nodes[index].name = boss.name
                newID = boss.name.hasPrefix("The") ? "the_\(boss.id)" : boss.id
            } else {
                let biome = WorldRegistry.biomes[band(forDepth: node.depth, bands).biome]
                let tails = switch node.kind {
                case "waypoint": biome.tails
                case "gather": [WorldRegistry.gatherNames[node.gatherTableID!]!]
                default: WorldRegistry.kindTails[node.kind]!
                }
                let head = biome.heads[try draw("name_head", 0, biome.heads.count - 1, node.ordinal)]
                let tail = tails[try draw("name_tail", 0, tails.count - 1, node.ordinal)]
                region.nodes[index].name = "\(head) \(tail)"
                newID = Self.dedupe(Self.slug(region.nodes[index].name), takenNodeIDs)
            }
            renamed[node.id] = newID
            takenNodeIDs.insert(newID)
            region.nodes[index].id = newID
        }
        for index in region.legs.indices {
            region.legs[index].from = renamed[region.legs[index].from]!
            region.legs[index].to = renamed[region.legs[index].to]!
        }
        var takenLegIDs: Set<String> = []
        for index in region.legs.indices.sorted(by: { region.legs[$0].ordinal < region.legs[$1].ordinal }) {
            let leg = region.legs[index]
            let base = leg.kind == "road" ? "\(leg.from)_\(leg.to)" : "\(leg.from)_\(leg.to)_short"
            let newID = Self.dedupe(base, takenLegIDs)
            takenLegIDs.insert(newID)
            region.legs[index].id = newID
        }
    }

    /// §9.2: lower-cased, every run outside `[a-z0-9]` becomes `_`, trimmed.
    static func slug(_ name: String) -> String {
        var out = ""
        var pendingSeparator = false
        for scalar in name.lowercased().unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                if pendingSeparator && !out.isEmpty { out += "_" }
                pendingSeparator = false
                out.unicodeScalars.append(scalar)
            } else {
                pendingSeparator = true
            }
        }
        return out
    }

    static func dedupe(_ base: String, _ taken: Set<String>) -> String {
        guard taken.contains(base) else { return base }
        var n = 2
        while taken.contains("\(base)_\(n)") { n += 1 }
        return "\(base)_\(n)"
    }

    /// Steps 22 (tail), 23 and 24: band biomes, region name, boss, music,
    /// the route-map chart and the seed.
    mutating func finish(seed: UInt64, bands: [(from: Int, to: Int, biome: Int)], boss: WorldBoss) throws {
        region.biomeBands = bands.map { .init(fromDepth: $0.from, toDepth: $0.to, biome: WorldRegistry.biomes[$0.biome].id) }
        let firstBiome = WorldRegistry.biomes[bands[0].biome]
        region.name = "The " + firstBiome.heads[try draw("region_name", 0, firstBiome.heads.count - 1)]
        region.boss = (boss.id, try region.bossID())
        region.music = WorldGenerator.musicGains(levels: levels)

        // §7 steps 1–3: rows by depth, entrance at the bottom; lanes to x; jitter.
        let maxDepth = region.nodes.map(\.depth).max()!
        region.contentSize = (1024, 190 + maxDepth * 130)
        let laneX = [0: 512, 1: 662, -1: 362]
        for index in region.nodes.indices.sorted(by: { region.nodes[$0].ordinal < region.nodes[$1].ordinal }) {
            let node = region.nodes[index]
            let jitter = try draw("chart_jitter", -40, 40, node.ordinal)
            region.nodes[index].position = (laneX[node.lane]! + jitter, 95 + (maxDepth - node.depth) * 130)
        }

        region.seed = Self.hex(seed)
        region.id = "region_" + region.seed
    }

    static func hex(_ seed: UInt64) -> String {
        let hex = String(seed, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }
}
