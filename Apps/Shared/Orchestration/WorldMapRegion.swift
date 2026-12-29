import Foundation
import IronroadCore

/// One landmark on a region's route.
///
/// Landmarks sit *on* the trail rather than beside it: the route runs up to a
/// node and away from it, because a node is a place the avatar lands rather
/// than scenery it passes.
public struct WorldMapNode: Sendable, Equatable, Codable, Identifiable {
    public enum Kind: String, Sendable, Equatable, Codable, CaseIterable {
        case waypoint
        case campfire
        case merchant
        case treasure
        case event
        case boss
        case den
        case gather
    }

    public let id: String
    public let kind: Kind
    /// Distance along the route, counted in legs from the region's entrance.
    public let legIndex: Int
    /// Position in the map plate's own coordinate space, origin top-left.
    public let position: MapPoint
    /// The species that lives here. Required for a den, nil otherwise.
    public let speciesID: String?
    /// The gather table id rolled here. Required for a gather, nil otherwise —
    /// the den precedent (`speciesID`), extended for the gathering-nodes plan.
    public let gatherTableID: String?
    /// What a region the server made calls this stop. Nil in the Lowlands,
    /// whose names are `ParchmentMapProjection`'s.
    public let name: String?

    public init(
        id: String, kind: Kind, legIndex: Int, position: MapPoint,
        speciesID: String? = nil, gatherTableID: String? = nil, name: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.legIndex = legIndex
        self.position = position
        self.speciesID = speciesID
        self.gatherTableID = gatherTableID
        self.name = name
    }

    /// The species this node offers a fight with. A den's creature comes back;
    /// a boss the player has beaten does not (`fi-bosses`), so its node is
    /// then only somewhere to stand. `bossDefeated` is the journey's own
    /// answer, nil from a server too old to give one.
    public func speciesToFight(bossDefeated: Bool?) -> String? {
        kind == .boss && bossDefeated == true ? nil : speciesID
    }
}

/// An authored stretch of the world with one boss at its end.
///
/// Procedural regions later emit this same structure, so authored regions are
/// hand-written instances of what a generator will produce rather than a
/// separate representation.
public struct WorldMapRegion: Sendable, Equatable, Codable, Identifiable {
    public enum ValidationError: Error, Sendable, Equatable {
        case invalidContentSize
        case duplicateNodeID(String)
        case duplicateLegIndex(Int)
        case nodeOutsideContent(String)
        case negativeLegIndex(String)
        case legIndexGap(Int)
        case missingBoss
        case multipleBosses
        case bossIsNotFurthest(String)
        case noCampfire
        case denWithoutSpecies(String)
        case gatherWithoutTable(String)
        /// It leads nowhere, or round something the player would miss.
        case badShortcut(String)
        /// Its ways do not both run from the stop it is at to one further on.
        case badFork(fromLeg: Int)
    }

    public let id: String
    public let name: String
    public let contentSize: MapSize
    public let nodes: [WorldMapNode]
    /// Ways round some of them, open and locked, in road order. The Lowlands
    /// have none.
    public let shortcuts: [JourneyRegionPayload.Shortcut]
    /// Where the road divides, in road order. While both ways of one are open,
    /// `nodes` has the stops of its first. The Lowlands have none.
    public let forks: [JourneyRegionPayload.Fork]

    public init(
        id: String,
        name: String,
        contentSize: MapSize,
        nodes: [WorldMapNode],
        shortcuts: [JourneyRegionPayload.Shortcut] = [],
        forks: [JourneyRegionPayload.Fork] = []
    ) {
        self.id = id
        self.name = name
        self.contentSize = contentSize
        self.nodes = nodes
        self.shortcuts = shortcuts
        self.forks = forks
    }

    /// The region the journey says the player is in, when beating a boss opened
    /// it (`wd-region-tiers`). Nil in the Lowlands, and for a road this build
    /// cannot draw.
    public init?(opened journey: JourneyStatePayload) {
        guard let opened = journey.region else { return nil }
        self.init(
            id: journey.regionID, name: opened.name,
            contentSize: MapSize(width: Double(opened.width), height: Double(opened.height)),
            nodes: opened.stops.enumerated().map { WorldMapNode($1, atLeg: $0) },
            shortcuts: opened.shortcuts ?? [], forks: opened.forks ?? []
        )
        guard (try? validate()) != nil else { return nil }
    }

    /// This road once a walk to `leg` has gone by `ways`, or nil when there is
    /// no such walk (`JourneyRegionPayload.Fork`).
    public func taking(_ ways: [String], to leg: Int) -> WorldMapRegion? {
        guard let taken = forks.taken(by: ways, to: leg) else { return nil }
        let chosen = taken.filter { !$0.isOpen }.flatMap { fork in
            fork.ways[0].stops.enumerated().map { WorldMapNode($1, atLeg: fork.fromLeg + 1 + $0) }
        }
        return WorldMapRegion(
            id: id, name: name, contentSize: contentSize,
            nodes: nodes.map { node in chosen.first { $0.legIndex == node.legIndex } ?? node },
            shortcuts: shortcuts, forks: taken)
    }

    /// A stop, on either way of a fork that is still open.
    public func stop(_ id: String) -> WorldMapNode? {
        nodes.first { $0.id == id } ?? forks.flatMap { fork in
            fork.ways.flatMap { $0.stops.enumerated().map { WorldMapNode($1, atLeg: fork.fromLeg + 1 + $0) } }
        }.first { $0.id == id }
    }

    /// The stop where the road next divides for somebody at `leg`, if they have
    /// not chosen a way there yet.
    public func nextFork(from leg: Int) -> Int? {
        forks.first { $0.isOpen && $0.fromLeg >= leg }?.fromLeg
    }

    /// The span implied by the furthest authored leg.
    ///
    /// Invalid data can still be decoded or constructed before `validate()` is
    /// called, so a maximum integer index saturates instead of trapping while
    /// trying to add one.
    public var legCount: Int {
        guard let furthest = nodes.map(\.legIndex).max(), furthest >= 0 else {
            return 0
        }
        let (count, overflow) = furthest.addingReportingOverflow(1)
        return overflow ? Int.max : count
    }

    public func node(atLegIndex index: Int) -> WorldMapNode? {
        nodes.first { $0.legIndex == index }
    }

    /// Regions are authored by hand, so a mistake must fail a test rather than
    /// render a map that quietly does not work.
    public func validate() throws {
        guard contentSize.width.isFinite,
              contentSize.height.isFinite,
              contentSize.width > 0,
              contentSize.height > 0
        else {
            throw ValidationError.invalidContentSize
        }

        var seenIDs = Set<String>()
        var seenLegIndexes = Set<Int>()

        for node in nodes {
            guard seenIDs.insert(node.id).inserted else {
                throw ValidationError.duplicateNodeID(node.id)
            }
            guard node.legIndex >= 0 else {
                throw ValidationError.negativeLegIndex(node.id)
            }
            guard seenLegIndexes.insert(node.legIndex).inserted else {
                throw ValidationError.duplicateLegIndex(node.legIndex)
            }

            let position = node.position
            let isInsideContent = position.x.isFinite
                && position.y.isFinite
                && position.x >= 0
                && position.y >= 0
                && position.x <= contentSize.width
                && position.y <= contentSize.height
            guard isInsideContent else {
                throw ValidationError.nodeOutsideContent(node.id)
            }
        }

        let sortedLegIndexes = seenLegIndexes.sorted()
        for (expected, actual) in sortedLegIndexes.enumerated()
        where actual != expected {
            throw ValidationError.legIndexGap(expected)
        }

        let bosses = nodes.filter { $0.kind == .boss }
        guard let boss = bosses.first else {
            throw ValidationError.missingBoss
        }
        guard bosses.count == 1 else {
            throw ValidationError.multipleBosses
        }
        guard sortedLegIndexes.last == boss.legIndex else {
            throw ValidationError.bossIsNotFurthest(boss.id)
        }
        guard nodes.contains(where: { $0.kind == .campfire }) else {
            throw ValidationError.noCampfire
        }

        for node in nodes where node.kind == .den {
            guard let speciesID = node.speciesID, !speciesID.isEmpty else {
                throw ValidationError.denWithoutSpecies(node.id)
            }
        }

        for node in nodes where node.kind == .gather {
            guard let gatherTableID = node.gatherTableID, !gatherTableID.isEmpty else {
                throw ValidationError.gatherWithoutTable(node.id)
            }
        }

        for shortcut in shortcuts {
            guard shortcut.fromLeg >= 0, shortcut.toLeg > shortcut.fromLeg + 1, shortcut.toLeg < boss.legIndex,
                  nodes.allSatisfy({ $0.legIndex <= shortcut.fromLeg || $0.legIndex >= shortcut.toLeg || $0.kind == .waypoint })
            else {
                throw ValidationError.badShortcut(shortcut.id)
            }
        }

        for fork in forks {
            guard fork.fromLeg >= 0, fork.toLeg > fork.fromLeg + 1, fork.toLeg < boss.legIndex, !fork.ways.isEmpty,
                  fork.ways.allSatisfy({ $0.stops.count == fork.toLeg - fork.fromLeg - 1 && $0.stops.first?.id == $0.id }),
                  fork.ways.dropFirst().flatMap(\.stops).allSatisfy({ seenIDs.insert($0.id).inserted })
            else {
                throw ValidationError.badFork(fromLeg: fork.fromLeg)
            }
        }
    }
}

extension WorldMapNode {
    /// A stop of a region the server made.
    init(_ stop: JourneyRegionPayload.Stop, atLeg leg: Int) {
        self.init(
            id: stop.id, kind: Kind(rawValue: stop.kind) ?? .waypoint, legIndex: leg,
            position: MapPoint(x: Double(stop.x), y: Double(stop.y)),
            speciesID: stop.speciesID, gatherTableID: stop.gatherTableID, name: stop.name
        )
    }
}

public extension WorldMapRegion {
    /// The first authored region. Positions are in the coordinate space of the
    /// `WorldMapRegion01` plate and must be re-measured if that art is replaced.
    static let lowlands = WorldMapRegion(
        id: "lowlands",
        name: "The Lowlands",
        contentSize: MapSize(width: 1_024, height: 1_536),
        nodes: [
            WorldMapNode(
                id: "gate",
                kind: .waypoint,
                legIndex: 0,
                position: MapPoint(x: 512, y: 1_360)
            ),
            WorldMapNode(
                id: "banner",
                kind: .waypoint,
                legIndex: 1,
                position: MapPoint(x: 512, y: 1_320)
            ),
            WorldMapNode(
                id: "hearth",
                kind: .campfire,
                legIndex: 2,
                position: MapPoint(x: 486, y: 1_195)
            ),
            WorldMapNode(
                id: "pedlar",
                kind: .merchant,
                legIndex: 3,
                position: MapPoint(x: 548, y: 1_070)
            ),
            WorldMapNode(
                id: "crossing",
                kind: .gather,
                legIndex: 4,
                position: MapPoint(x: 512, y: 950),
                gatherTableID: "orchard"
            ),
            WorldMapNode(
                id: "cache",
                kind: .treasure,
                legIndex: 5,
                position: MapPoint(x: 470, y: 830)
            ),
            WorldMapNode(
                id: "cairn",
                kind: .event,
                legIndex: 6,
                position: MapPoint(x: 524, y: 705)
            ),
            WorldMapNode(
                id: "scarp",
                kind: .waypoint,
                legIndex: 7,
                position: MapPoint(x: 512, y: 580)
            ),
            WorldMapNode(
                id: "moor",
                kind: .den,
                legIndex: 8,
                position: MapPoint(x: 500, y: 450),
                speciesID: "moor_bandit"
            ),
            WorldMapNode(
                id: "shallows",
                kind: .campfire,
                legIndex: 9,
                position: MapPoint(x: 512, y: 330)
            ),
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
}
