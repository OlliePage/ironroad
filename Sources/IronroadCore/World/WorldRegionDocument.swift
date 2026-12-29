extension WorldRegion {
    /// A region read back from the document it was kept as (Appendix B), so
    /// that it is drawn as it was made and never made again. `document` gives
    /// the same document back.
    ///
    /// Throws for one that this build cannot draw exactly: a later generator's,
    /// country it has not heard of, or a road it would lay differently.
    public init(document: WorldJSON) throws {
        func field<Value>(_ value: Value?, _ name: String) throws -> Value {
            guard let value else { throw WorldSpecError.malformed("a region without \(name)") }
            return value
        }
        func text(_ json: WorldJSON, _ name: String) throws -> String { try field(json[name]?.stringValue, name) }
        func number(_ json: WorldJSON, _ name: String) throws -> Int { try field(json[name]?.intValue, name) }
        func list(_ json: WorldJSON, _ name: String) throws -> [WorldJSON] { try field(json[name]?.arrayValue, name) }
        /// Nil for one that is not there, or is null.
        func part(_ json: WorldJSON, _ name: String) -> WorldJSON? {
            if case .object = json[name] { return json[name] }
            return nil
        }

        let generator = try text(document, "generator")
        guard WorldRegistry.contractVersions[generator] != nil else {
            throw WorldGenerationError.unsupportedVersion(generator)
        }
        var params = WorldGenParams(generator: generator)
        guard case .object(let recorded) = document["params"] else { throw WorldSpecError.malformed("a region without params") }
        try params.apply(overrides: recorded)

        // The streams are keyed on ordinals, which a document keeps as its order.
        let nodes = try list(document, "nodes").enumerated().map { ordinal, node in
            let road = try field(part(node, "road"), "road")
            var stop = Node(
                ordinal: ordinal, id: try text(node, "id"), kind: try text(node, "kind"), depth: try number(node, "depth"),
                lane: try number(node, "lane"), name: try text(node, "name"),
                road: WorldPoint(try number(road, "x_mm"), try number(road, "y_mm"), try number(road, "z_mm")))
            stop.position = try part(node, "position").map { (x: try number($0, "x"), y: try number($0, "y")) }
            stop.speciesID = node["species"]?.stringValue
            stop.gatherTableID = node["gather_table"]?.stringValue
            return stop
        }
        let stops = Set(nodes.map(\.id))
        guard stops.count == nodes.count, nodes.allSatisfy({ JourneyNodeKind(rawValue: $0.kind) != nil }) else {
            throw WorldSpecError.malformed("a region with a stop twice, or of no known kind")
        }

        let legs = try list(document, "legs").enumerated().map { ordinal, leg in
            let control = try list(leg, "control_mm").map { point in
                let at = (point.arrayValue ?? []).compactMap(\.intValue)
                guard at.count == 3 else { throw WorldSpecError.malformed("a road through no place") }
                return WorldPoint(at[0], at[1], at[2])
            }
            var road = Leg(
                ordinal: ordinal, id: try text(leg, "id"), from: try text(leg, "from"), to: try text(leg, "to"),
                kind: try text(leg, "kind"), costMP: try number(leg, "cost_mp"), lengthM: try number(leg, "length_m"),
                control: control)
            road.gate = try part(leg, "gate").map { (skill: try text($0, "skill"), level: try number($0, "level")) }
            guard control.count >= 2, stops.contains(road.from), stops.contains(road.to) else {
                throw WorldSpecError.malformed("the road \(road.id) leads nowhere")
            }
            road.sample()
            guard road.arcMM == (try number(leg, "arc_mm")) else {
                throw WorldSpecError.malformed("the road \(road.id) is laid differently now")
            }
            return road
        }

        self.init(
            contract: try text(document, "contract"), generator: generator,
            levels: try list(document, "levels").map { try field($0.intValue, "levels") }, params: params,
            nodes: nodes, legs: legs)
        id = try text(document, "id")
        name = try text(document, "name")
        seed = try text(document, "seed")
        biomeBands = try list(document, "biome_bands").map { band in
            BiomeBand(
                fromDepth: try number(band, "from_depth"), toDepth: try number(band, "to_depth"),
                biome: try text(band, "biome"))
        }
        boss = try part(document, "boss").map { (id: try text($0, "id"), node: try text($0, "node")) }
        contentSize = try part(document, "content_size").map {
            (width: try number($0, "width"), height: try number($0, "height"))
        }
        if case .object(let gains) = document["music"] { music = try gains.mapValues { try field($0.intValue, "music") } }

        guard UInt64(seed, radix: 16) != nil, !biomeBands.isEmpty,
              biomeBands.allSatisfy({ band in WorldRegistry.biomes.contains { $0.id == band.biome } })
        else { throw WorldSpecError.malformed("a region with no seed, or in no known country") }
        // Both throw for a road without one beginning or one end.
        _ = try entranceID()
        _ = try bossID()
    }

    /// What a phone keeps the document by.
    public var documentKey: JourneyRegionDocumentKey {
        JourneyRegionDocumentKey(seed: seed, generatorVersion: generator, sha256: canonicalSHA256)
    }
}
