@testable import IronroadAppOrchestration
import Foundation
import IronroadCore
import Testing

@Suite("World map region")
struct WorldMapRegionTests {
    private func node(
        _ id: String,
        _ kind: WorldMapNode.Kind,
        leg: Int,
        x: Double = 500,
        y: Double = 500
    ) -> WorldMapNode {
        WorldMapNode(
            id: id,
            kind: kind,
            legIndex: leg,
            position: MapPoint(x: x, y: y)
        )
    }

    private func region(
        _ nodes: [WorldMapNode],
        contentSize: MapSize = MapSize(width: 1_024, height: 4_096)
    ) -> WorldMapRegion {
        WorldMapRegion(
            id: "test",
            name: "Test",
            contentSize: contentSize,
            nodes: nodes
        )
    }

    private var validNodes: [WorldMapNode] {
        [
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1),
            node("anvil", .boss, leg: 2)
        ]
    }

    @Test("A well-formed region validates")
    func wellFormedRegionValidates() throws {
        try region(validNodes).validate()
    }

    @Test("Duplicate node identifiers are rejected")
    func duplicateIDsAreRejected() {
        let subject = region([
            node("same", .waypoint, leg: 0),
            node("same", .campfire, leg: 1),
            node("anvil", .boss, leg: 2)
        ])
        #expect(throws: WorldMapRegion.ValidationError.duplicateNodeID("same")) {
            try subject.validate()
        }
    }

    @Test("Duplicate leg indexes are rejected")
    func duplicateLegIndexesAreRejected() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1),
            node("crossing", .waypoint, leg: 1),
            node("anvil", .boss, leg: 2)
        ])
        #expect(throws: WorldMapRegion.ValidationError.duplicateLegIndex(1)) {
            try subject.validate()
        }
    }

    @Test("A node positioned off the map is rejected")
    func offMapNodesAreRejected() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1, x: 2_000),
            node("anvil", .boss, leg: 2)
        ])
        #expect(throws: WorldMapRegion.ValidationError.nodeOutsideContent("fire")) {
            try subject.validate()
        }
    }

    @Test("Nodes exactly on every content edge are valid")
    func exactEdgeCoordinatesAreValid() throws {
        let subject = region([
            node("start", .waypoint, leg: 0, x: 0, y: 0),
            node("fire", .campfire, leg: 1, x: 1_024, y: 4_096),
            node("anvil", .boss, leg: 2, x: 1_024, y: 0)
        ])
        try subject.validate()
    }

    @Test("Non-finite node coordinates are rejected")
    func nonFiniteCoordinatesAreRejected() {
        let coordinates = [
            MapPoint(x: .nan, y: 500),
            MapPoint(x: .infinity, y: 500),
            MapPoint(x: -.infinity, y: 500),
            MapPoint(x: 500, y: .nan),
            MapPoint(x: 500, y: .infinity),
            MapPoint(x: 500, y: -.infinity)
        ]

        for coordinate in coordinates {
            let subject = region([
                node("start", .waypoint, leg: 0),
                WorldMapNode(
                    id: "fire",
                    kind: .campfire,
                    legIndex: 1,
                    position: coordinate
                ),
                node("anvil", .boss, leg: 2)
            ])
            #expect(throws: WorldMapRegion.ValidationError.nodeOutsideContent("fire")) {
                try subject.validate()
            }
        }
    }

    @Test("A negative leg index is rejected")
    func negativeLegIndexIsRejected() {
        let subject = region([
            node("start", .waypoint, leg: -1),
            node("anvil", .boss, leg: 0)
        ])
        #expect(throws: WorldMapRegion.ValidationError.negativeLegIndex("start")) {
            try subject.validate()
        }
    }

    @Test("A region with no boss is rejected")
    func missingBossIsRejected() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1)
        ])
        #expect(throws: WorldMapRegion.ValidationError.missingBoss) {
            try subject.validate()
        }
    }

    @Test("A region with multiple bosses is rejected even when the final boss is first")
    func multipleBossesAreRejected() {
        let subject = region([
            node("anvil", .boss, leg: 3),
            node("start", .waypoint, leg: 0),
            node("pretender", .boss, leg: 1),
            node("fire", .campfire, leg: 2)
        ])
        #expect(throws: WorldMapRegion.ValidationError.multipleBosses) {
            try subject.validate()
        }
    }

    @Test("A boss that is not the furthest node is rejected")
    func bossMustBeLast() {
        let subject = region([
            node("anvil", .boss, leg: 0),
            node("fire", .campfire, leg: 1)
        ])
        #expect(throws: WorldMapRegion.ValidationError.bossIsNotFurthest("anvil")) {
            try subject.validate()
        }
    }

    @Test("A region with no campfire is rejected because death needs a respawn")
    func campfireIsRequired() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("anvil", .boss, leg: 1)
        ])
        #expect(throws: WorldMapRegion.ValidationError.noCampfire) {
            try subject.validate()
        }
    }

    @Test("Multiple campfires are valid")
    func multipleCampfiresAreValid() throws {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("hearth", .campfire, leg: 1),
            node("shallows", .campfire, leg: 2),
            node("anvil", .boss, leg: 3)
        ])
        try subject.validate()
    }

    @Test("Leg indexes must be contiguous from zero")
    func legIndexesAreContiguous() {
        let subject = region([
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1),
            node("anvil", .boss, leg: 4)
        ])
        #expect(throws: WorldMapRegion.ValidationError.legIndexGap(2)) {
            try subject.validate()
        }
    }

    @Test("The first leg index must be zero")
    func missingLegZeroIsRejected() {
        let subject = region([
            node("fire", .campfire, leg: 1),
            node("anvil", .boss, leg: 2)
        ])
        #expect(throws: WorldMapRegion.ValidationError.legIndexGap(0)) {
            try subject.validate()
        }
    }

    @Test("Node storage order does not affect a valid spine")
    func shuffledValidNodesValidate() throws {
        let subject = region([
            node("anvil", .boss, leg: 2),
            node("start", .waypoint, leg: 0),
            node("fire", .campfire, leg: 1)
        ])
        try subject.validate()
    }

    @Test("Content size must be finite and positive")
    func invalidContentSizesAreRejected() {
        let invalidSizes = [
            MapSize(width: 0, height: 4_096),
            MapSize(width: -1, height: 4_096),
            MapSize(width: 1_024, height: 0),
            MapSize(width: 1_024, height: -1),
            MapSize(width: .nan, height: 4_096),
            MapSize(width: .infinity, height: 4_096),
            MapSize(width: -.infinity, height: 4_096),
            MapSize(width: 1_024, height: .nan),
            MapSize(width: 1_024, height: .infinity),
            MapSize(width: 1_024, height: -.infinity)
        ]

        for size in invalidSizes {
            let subject = region(validNodes, contentSize: size)
            #expect(throws: WorldMapRegion.ValidationError.invalidContentSize) {
                try subject.validate()
            }
        }
    }

    @Test("A node can be found by its leg index")
    func lookupByLegIndex() {
        let subject = region(validNodes)
        #expect(subject.node(atLegIndex: 1)?.id == "fire")
        #expect(subject.node(atLegIndex: 99) == nil)
    }

    @Test("Leg count is the number of legs, not the number of nodes")
    func legCountIsDerived() {
        let subject = region(validNodes)
        #expect(subject.legCount == 3)
    }

    @Test("Leg count cannot overflow for a malformed maximum index")
    func legCountDoesNotOverflow() {
        let subject = region([
            node("fire", .campfire, leg: 0),
            node("anvil", .boss, leg: .max)
        ])

        #expect(subject.legCount == Int.max)
        #expect(throws: WorldMapRegion.ValidationError.legIndexGap(1)) {
            try subject.validate()
        }
    }

    @Test("A region round-trips through JSON unchanged")
    func regionIsCodable() throws {
        let subject = WorldMapRegion.lowlands
        let data = try JSONEncoder().encode(subject)
        let restored = try JSONDecoder().decode(WorldMapRegion.self, from: data)
        #expect(restored == subject)
    }

    @Test("The shipped Lowlands region matches its authored spine and is valid")
    func shippedRegionIsValid() throws {
        let subject = WorldMapRegion.lowlands
        let expected = WorldMapRegion(
            id: "lowlands",
            name: "The Lowlands",
            contentSize: MapSize(width: 1_024, height: 1_536),
            nodes: [
                node("gate", .waypoint, leg: 0, x: 512, y: 1_360),
                node("banner", .waypoint, leg: 1, x: 512, y: 1_320),
                node("hearth", .campfire, leg: 2, x: 486, y: 1_195),
                node("pedlar", .merchant, leg: 3, x: 548, y: 1_070),
                WorldMapNode(
                    id: "crossing",
                    kind: .gather,
                    legIndex: 4,
                    position: MapPoint(x: 512, y: 950),
                    gatherTableID: "orchard"
                ),
                node("cache", .treasure, leg: 5, x: 470, y: 830),
                node("cairn", .event, leg: 6, x: 524, y: 705),
                node("scarp", .waypoint, leg: 7, x: 512, y: 580),
                WorldMapNode(
                    id: "moor",
                    kind: .den,
                    legIndex: 8,
                    position: MapPoint(x: 500, y: 450),
                    speciesID: "moor_bandit"
                ),
                node("shallows", .campfire, leg: 9, x: 512, y: 330),
                WorldMapNode(
                    id: "causeway",
                    kind: .gather,
                    legIndex: 10,
                    position: MapPoint(x: 512, y: 210),
                    gatherTableID: "spring"
                ),
                WorldMapNode(
                    id: "anvil",
                    kind: .boss,
                    legIndex: 11,
                    position: MapPoint(x: 512, y: 95),
                    speciesID: "anvil"
                )
            ]
        )

        #expect(subject == expected)
        try subject.validate()
    }

    @Test("The server's journey constants mirror the authored region's leg count")
    func journeyMirrorsTheLegCount() {
        // `Journey.Constants` cannot import this target, so it carries its
        // own copy of the leg count; this is the one place both are visible.
        let mirrored = Journey.Constants.default.regionLegCount(for: WorldMapRegion.lowlands.id)
        #expect(mirrored == WorldMapRegion.lowlands.legCount)
    }

    @Test("The server's journey constants mirror the authored region's node kinds")
    func journeyMirrorsTheNodeKinds() {
        // Same reasoning as `journeyMirrorsTheLegCount`, one node at a time:
        // `Journey.Constants.regionNodeKinds` cannot import this target
        // either, so this is the one place both are visible, and it pins
        // every leg rather than trusting a handful of samples.
        for node in WorldMapRegion.lowlands.nodes {
            let mirrored = Journey.Constants.default.nodeKind(
                regionID: WorldMapRegion.lowlands.id, leg: node.legIndex
            )
            #expect(mirrored?.rawValue == node.kind.rawValue, "leg \(node.legIndex) (\(node.id))")
        }
        // Two-directional (fixer pass L2): every authored node is checked
        // above, but that alone would not notice a *surplus* leg on the
        // server's side — one this map never authored. Matching counts
        // rules that out too.
        #expect(
            Journey.Constants.default.regionNodeKinds[WorldMapRegion.lowlands.id]?.count
                == WorldMapRegion.lowlands.nodes.count
        )
    }

    @Test("The server's journey constants mirror the authored region's boss")
    func journeyMirrorsTheBoss() throws {
        // Same reasoning as `journeyMirrorsTheNodeKinds`: the server decides
        // which boss `bossDefeated` speaks of from its own copy.
        let boss = try #require(WorldMapRegion.lowlands.nodes.first { $0.kind == .boss })
        let mirrored = Journey.Constants.default.regionBoss(for: WorldMapRegion.lowlands.id)
        #expect(mirrored?.rawValue == boss.speciesID)
    }

    @Test("The server's journey constants mirror the creature at every den")
    func journeyMirrorsTheDens() {
        // The server opens a den's fight only for the creature it says is there.
        let authored = WorldMapRegion.lowlands.nodes.filter { $0.kind == .den }.map { ($0.legIndex, $0.speciesID) }
        let mirrored = Journey.Constants.default.regionDens[WorldMapRegion.lowlands.id]?.mapValues(\.rawValue)
        #expect(mirrored == Dictionary(uniqueKeysWithValues: authored).compactMapValues(\.self))
    }

    @Test("Every leg of the server's road is named after the two stops it joins")
    func journeyMirrorsTheRoad() {
        let nodes = WorldMapRegion.lowlands.nodes.sorted { $0.legIndex < $1.legIndex }
        let authored = Dictionary(uniqueKeysWithValues: zip(nodes, nodes.dropFirst()).map { from, to in
            (to.legIndex, "\(from.id)_\(to.id)")
        })
        #expect(Journey.Constants.default.regionWilds[WorldMapRegion.lowlands.id]?.legIDs == authored)
    }

    @Test("Eight node kinds, the den and the gather among them")
    func denKindExists() {
        #expect(WorldMapNode.Kind.allCases.count == 8)
        #expect(WorldMapNode.Kind(rawValue: "den") == .den)
        #expect(WorldMapNode.Kind(rawValue: "gather") == .gather)
    }

    @Test("A den must name its species")
    func denNeedsASpecies() {
        func region(speciesID: String?) -> WorldMapRegion {
            WorldMapRegion(
                id: "r", name: "R", contentSize: MapSize(width: 100, height: 400),
                nodes: [
                    WorldMapNode(id: "a", kind: .waypoint, legIndex: 0, position: MapPoint(x: 50, y: 380)),
                    WorldMapNode(id: "b", kind: .campfire, legIndex: 1, position: MapPoint(x: 50, y: 300)),
                    WorldMapNode(id: "c", kind: .den, legIndex: 2, position: MapPoint(x: 50, y: 200), speciesID: speciesID),
                    WorldMapNode(id: "d", kind: .boss, legIndex: 3, position: MapPoint(x: 50, y: 100))
                ]
            )
        }
        #expect(throws: WorldMapRegion.ValidationError.denWithoutSpecies("c")) {
            try region(speciesID: nil).validate()
        }
        #expect(throws: WorldMapRegion.ValidationError.denWithoutSpecies("c")) {
            try region(speciesID: "").validate()
        }
        #expect(throws: Never.self) { try region(speciesID: "moor_bandit").validate() }
    }

    @Test("A gather must name its table")
    func gatherNeedsATable() {
        func region(gatherTableID: String?) -> WorldMapRegion {
            WorldMapRegion(
                id: "r", name: "R", contentSize: MapSize(width: 100, height: 400),
                nodes: [
                    WorldMapNode(id: "a", kind: .waypoint, legIndex: 0, position: MapPoint(x: 50, y: 380)),
                    WorldMapNode(id: "b", kind: .campfire, legIndex: 1, position: MapPoint(x: 50, y: 300)),
                    WorldMapNode(
                        id: "c", kind: .gather, legIndex: 2, position: MapPoint(x: 50, y: 200),
                        gatherTableID: gatherTableID
                    ),
                    WorldMapNode(id: "d", kind: .boss, legIndex: 3, position: MapPoint(x: 50, y: 100))
                ]
            )
        }
        #expect(throws: WorldMapRegion.ValidationError.gatherWithoutTable("c")) {
            try region(gatherTableID: nil).validate()
        }
        #expect(throws: WorldMapRegion.ValidationError.gatherWithoutTable("c")) {
            try region(gatherTableID: "").validate()
        }
        #expect(throws: Never.self) { try region(gatherTableID: "orchard").validate() }
    }

    @Test("A node without a species still decodes")
    func speciesIsOptionalOnTheWire() throws {
        let json = #"{"id":"x","kind":"waypoint","legIndex":0,"position":{"x":1,"y":2}}"#
        let node = try JSONDecoder().decode(WorldMapNode.self, from: Data(json.utf8))
        #expect(node.speciesID == nil)
    }

    @Test("The lowlands carry one den, on the moor")
    func lowlandsHaveADen() throws {
        try WorldMapRegion.lowlands.validate()
        let dens = WorldMapRegion.lowlands.nodes.filter { $0.kind == .den }
        #expect(dens.map(\.id) == ["moor"])
        #expect(dens.first?.speciesID == "moor_bandit")
        #expect(dens.first?.legIndex == 8)
    }

    @Test("The lowlands carry two gather nodes: the crossing's orchard and the causeway's spring")
    func lowlandsHaveTwoGatherNodes() throws {
        try WorldMapRegion.lowlands.validate()
        let gathers = WorldMapRegion.lowlands.nodes.filter { $0.kind == .gather }
        #expect(gathers.map(\.id) == ["crossing", "causeway"])
        #expect(gathers.map(\.gatherTableID) == ["orchard", "spring"])
        #expect(gathers.map(\.legIndex) == [4, 10])
    }

    @Test("The server's journey constants mirror the authored region's gather tables")
    func journeyMirrorsTheGatherTables() {
        // Same reasoning as `journeyMirrorsTheNodeKinds`: `Journey.Constants
        // .regionGatherTables` cannot import this target, so this is the one
        // place both are visible.
        let gatherNodes = WorldMapRegion.lowlands.nodes.filter { $0.kind == .gather }
        for node in gatherNodes {
            let mirrored = Journey.Constants.default.gatherTableID(
                regionID: WorldMapRegion.lowlands.id, leg: node.legIndex
            )
            #expect(mirrored == node.gatherTableID, "leg \(node.legIndex) (\(node.id))")
        }
        #expect(
            Journey.Constants.default.regionGatherTables[WorldMapRegion.lowlands.id]?.count
                == gatherNodes.count
        )
    }
}
