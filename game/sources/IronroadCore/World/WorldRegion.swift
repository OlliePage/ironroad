/// A region graph (world contract §3, Appendix B) as the generator builds it.
public struct WorldRegion: Sendable, Equatable {
    public struct Node: Sendable, Equatable {
        /// The `node_ordinal` streams key on; not a document field.
        public let ordinal: Int
        public var id: String
        public var kind: String
        public var depth: Int
        public var lane: Int
        public var name: String
        public var road: WorldPoint
        /// Chart position, origin top-left, `y` down (§7).
        public var position: (x: Int, y: Int)?
        /// What lives in a `den`, and the table a `gather` rolls on (§4.10).
        public var speciesID: String?
        public var gatherTableID: String?

        public static func == (lhs: Node, rhs: Node) -> Bool {
            lhs.ordinal == rhs.ordinal && lhs.id == rhs.id && lhs.kind == rhs.kind && lhs.depth == rhs.depth
                && lhs.lane == rhs.lane && lhs.name == rhs.name && lhs.road == rhs.road
                && lhs.position?.x == rhs.position?.x && lhs.position?.y == rhs.position?.y
                && lhs.speciesID == rhs.speciesID && lhs.gatherTableID == rhs.gatherTableID
        }
    }

    public struct Leg: Sendable, Equatable {
        /// The `leg_ordinal` streams key on; not a document field.
        public let ordinal: Int
        public var id: String
        public var from: String
        public var to: String
        /// `road` or `shortcut`.
        public var kind: String
        public var costMP: Int
        public var lengthM: Int
        public var control: [WorldPoint]
        public var gate: (skill: String, level: Int)?
        /// The sampled polyline and its cumulative arc table (§1.3).
        public var samples: [WorldPoint] = []
        public var arcTable: [Int] = []

        public var arcMM: Int { arcTable.last ?? 0 }

        public static func == (lhs: Leg, rhs: Leg) -> Bool {
            lhs.ordinal == rhs.ordinal && lhs.id == rhs.id && lhs.from == rhs.from && lhs.to == rhs.to
                && lhs.kind == rhs.kind && lhs.costMP == rhs.costMP && lhs.lengthM == rhs.lengthM
                && lhs.control == rhs.control && lhs.gate?.skill == rhs.gate?.skill
                && lhs.gate?.level == rhs.gate?.level && lhs.samples == rhs.samples
        }

        mutating func sample() {
            samples = WorldRoad.samples(control)
            arcTable = WorldRoad.arcTable(samples)
        }
    }

    public struct BiomeBand: Sendable, Equatable {
        public var fromDepth: Int
        /// Exclusive.
        public var toDepth: Int
        public var biome: String
    }

    public var contract: String
    public var generator: String
    public var id = ""
    public var name = ""
    public var seed = ""
    public var levels: [Int]
    public var params: WorldGenParams
    public var biomeBands: [BiomeBand] = []
    public var nodes: [Node]
    public var legs: [Leg]
    public var boss: (id: String, node: String)?
    public var contentSize: (width: Int, height: Int)?
    public var music: [String: Int] = [:]

    public static func == (lhs: WorldRegion, rhs: WorldRegion) -> Bool {
        lhs.document == rhs.document
    }

    // MARK: Appendix B

    /// The region document, ready for either serialised form.
    public var document: WorldJSON {
        var doc: [String: WorldJSON] = [
            "contract": .string(contract), "generator": .string(generator), "id": .string(id),
            "name": .string(name), "seed": .string(seed),
            "levels": .array(levels.map(WorldJSON.int)),
            "params": .object(Dictionary(uniqueKeysWithValues: params.documentFields)),
            "biome_bands": .array(biomeBands.map {
                .object(["from_depth": .int($0.fromDepth), "to_depth": .int($0.toDepth), "biome": .string($0.biome)])
            }),
            "nodes": .array(nodes.map { node in
                var entry: [String: WorldJSON] = [
                    "id": .string(node.id), "kind": .string(node.kind), "depth": .int(node.depth),
                    "lane": .int(node.lane), "name": .string(node.name),
                    "position": node.position.map { .object(["x": .int($0.x), "y": .int($0.y)]) } ?? .null,
                    "road": .object(["x_mm": .int(node.road.x), "y_mm": .int(node.road.y), "z_mm": .int(node.road.z)]),
                ]
                if let species = node.speciesID { entry["species"] = .string(species) }
                if let table = node.gatherTableID { entry["gather_table"] = .string(table) }
                return .object(entry)
            }),
            "legs": .array(legs.map { leg in
                var entry: [String: WorldJSON] = [
                    "id": .string(leg.id), "from": .string(leg.from), "to": .string(leg.to),
                    "kind": .string(leg.kind), "cost_mp": .int(leg.costMP), "length_m": .int(leg.lengthM),
                    "arc_mm": .int(leg.arcMM),
                    "control_mm": .array(leg.control.map { .array([.int($0.x), .int($0.y), .int($0.z)]) }),
                ]
                if let gate = leg.gate {
                    entry["gate"] = .object(["skill": .string(gate.skill), "level": .int(gate.level)])
                }
                return .object(entry)
            }),
            "boss": boss.map { .object(["id": .string($0.id), "node": .string($0.node)]) } ?? .null,
            "content_size": contentSize.map { .object(["width": .int($0.width), "height": .int($0.height)]) } ?? .null,
            "music": .object(music.mapValues(WorldJSON.int)),
        ]
        if music.isEmpty { doc["music"] = .null }
        return .object(doc)
    }

    /// §8.3's canonical SHA-256, recorded in the spend log at region start.
    public var canonicalSHA256: String { document.canonicalSHA256 }

    // MARK: Graph functions (§3)

    func nodeIndex(_ id: String) -> Int {
        guard let index = nodes.firstIndex(where: { $0.id == id }) else { preconditionFailure("no node \(id)") }
        return index
    }

    func node(_ id: String) -> Node { nodes[nodeIndex(id)] }

    /// The unique node with no incoming leg of any kind.
    func entranceID() throws(WorldGraphError) -> String {
        let incoming = Set(legs.map(\.to))
        let candidates = nodes.map(\.id).filter { !incoming.contains($0) }
        guard candidates.count == 1 else { throw .notUnique("entrance", candidates) }
        return candidates[0]
    }

    /// The unique node with no outgoing leg of any kind.
    func bossID() throws(WorldGraphError) -> String {
        let outgoing = Set(legs.map(\.from))
        let candidates = nodes.map(\.id).filter { !outgoing.contains($0) }
        guard candidates.count == 1 else { throw .notUnique("boss", candidates) }
        return candidates[0]
    }

    /// Legs leaving `id`, ascending `leg_ordinal`.
    func outgoing(_ id: String, kind: String? = nil) -> [Leg] {
        legs.filter { $0.from == id && (kind == nil || $0.kind == kind) }.sorted { $0.ordinal < $1.ordinal }
    }

    func incoming(_ id: String, kind: String? = nil) -> [Leg] {
        legs.filter { $0.to == id && (kind == nil || $0.kind == kind) }.sorted { $0.ordinal < $1.ordinal }
    }

    /// The road out of the entrance and the road into the boss, which carry
    /// the two aprons (§6).
    func endLegs() throws(WorldGraphError) -> (entry: Leg, boss: Leg) {
        let (entrance, boss) = (try entranceID(), try bossID())
        guard let first = outgoing(entrance, kind: "road").first else { throw .notUnique("road from the entrance", []) }
        guard let last = incoming(boss, kind: "road").first else { throw .notUnique("road to the boss", []) }
        return (first, last)
    }

    /// The road leg whose end gives a node its stage's frame (§5), and which
    /// the road behind the node follows: at a rejoin, the main path's. Nil
    /// for the entrance, which no road leads to.
    func givingLeg(_ id: String) -> Leg? {
        let roads = incoming(id, kind: "road")
        return roads.first { node($0.from).lane == 0 } ?? roads.first
    }

    /// The biome whose band owns the legs leaving a node at `depth` (§4.3 step 13).
    func biome(atDepth depth: Int) -> WorldBiome {
        let band = biomeBands.first { $0.fromDepth <= depth && depth < $0.toDepth } ?? biomeBands[biomeBands.count - 1]
        return WorldRegistry.biome(band.biome)
    }

    private var roadLegsByOrdinal: [Leg] {
        legs.filter { $0.kind == "road" }.sorted { $0.ordinal < $1.ordinal }
    }

    /// Every entrance→boss path over road legs, depth-first, each node's
    /// outgoing road legs taken in creation order (§3.1, §4.2 step 5).
    func paths() throws(WorldGraphError) -> [[String]] {
        let entrance = try entranceID()
        let boss = try bossID()
        var next: [String: [String]] = [:]
        for leg in roadLegsByOrdinal { next[leg.from, default: []].append(leg.to) }
        var result: [[String]] = []
        var trail = [entrance]
        func dfs(_ node: String) {
            if node == boss { result.append(trail); return }
            for successor in next[node] ?? [] {
                trail.append(successor)
                dfs(successor)
                trail.removeLast()
            }
        }
        dfs(entrance)
        return result
    }

    /// Depth as §3.1 defines it: legs on the longest road path from the entrance.
    func computedDepths() -> [String: Int] {
        var indegree = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, 0) })
        var successors = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, [String]()) })
        for leg in legs where leg.kind == "road" {
            successors[leg.from, default: []].append(leg.to)
            indegree[leg.to, default: 0] += 1
        }
        var queue = nodes.map(\.id).filter { indegree[$0] == 0 }
        var head = 0
        while head < queue.count {
            let u = queue[head]
            head += 1
            for v in successors[u] ?? [] {
                indegree[v]! -= 1
                if indegree[v] == 0 { queue.append(v) }
            }
        }
        var depth = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, 0) })
        for u in queue {
            for v in successors[u] ?? [] where depth[u]! + 1 > depth[v]! { depth[v] = depth[u]! + 1 }
        }
        return depth
    }

    /// Nodes with exactly two outgoing road legs, in node order.
    func forks() -> [String] {
        var outdegree: [String: Int] = [:]
        for leg in legs where leg.kind == "road" { outdegree[leg.from, default: 0] += 1 }
        return nodes.map(\.id).filter { outdegree[$0] == 2 }
    }

    func rejoins() -> [String] {
        var indegree: [String: Int] = [:]
        for leg in legs where leg.kind == "road" { indegree[leg.to, default: 0] += 1 }
        return nodes.map(\.id).filter { indegree[$0] == 2 }
    }

    func isDAG() -> Bool {
        var indegree = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, 0) })
        var successors: [String: [String]] = [:]
        for leg in legs {
            successors[leg.from, default: []].append(leg.to)
            indegree[leg.to, default: 0] += 1
        }
        var queue = nodes.map(\.id).filter { indegree[$0] == 0 }
        var head = 0
        while head < queue.count {
            let u = queue[head]
            head += 1
            for v in successors[u] ?? [] {
                indegree[v]! -= 1
                if indegree[v] == 0 { queue.append(v) }
            }
        }
        return queue.count == nodes.count
    }

    /// Nodes reachable from `start` over at most `hops` legs of either kind,
    /// skipping `foreclosed` legs (§7 step 5(b)).
    public func reachable(from start: String, within hops: Int, foreclosed: Set<String> = []) -> Set<String> {
        var successors: [String: [String]] = [:]
        for leg in legs where !foreclosed.contains(leg.id) { successors[leg.from, default: []].append(leg.to) }
        var seen: Set<String> = [start]
        var frontier: Set<String> = [start]
        for _ in 0..<max(hops, 0) {
            let next = Set(frontier.flatMap { successors[$0] ?? [] }).subtracting(seen)
            if next.isEmpty { break }
            seen.formUnion(next)
            frontier = next
        }
        return seen
    }

    /// §4.5 step 20 / W-GRAPH-06: from every node, anything one spend of
    /// `largest_single_spend` can reach lies within `reveal_legs` of depth.
    /// Costs and depths only grow along a leg, so checking each node's
    /// minimum-cost reach is exact.
    func revealGuardHolds() -> Bool {
        let depthOf = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0.depth) })
        var successors: [String: [(String, Int)]] = [:]
        for leg in legs { successors[leg.from, default: []].append((leg.to, leg.costMP)) }
        let budget = params.largestSingleSpend
        for start in nodes.map(\.id) {
            var best: [String: Int] = [start: 0]
            var pending: Set<String> = [start]
            while let u = pending.min(by: { (best[$0]!, $0) < (best[$1]!, $1) }) {
                pending.remove(u)
                if depthOf[u]! - depthOf[start]! > params.revealLegs { return false }
                for (v, cost) in successors[u] ?? [] {
                    let total = best[u]! + cost
                    if total <= budget && total < (best[v] ?? .max) {
                        best[v] = total
                        pending.insert(v)
                    }
                }
            }
        }
        return true
    }
}

public enum WorldGraphError: Error, Equatable {
    case notUnique(String, [String])
}
