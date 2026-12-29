import Foundation

/// The read shape for `GET /journey`, and the state half of what `POST
/// /journey/spend` returns once a spend is recorded (`JourneySpendResponsePayload`).
public struct JourneyStatePayload: Codable, Sendable, Equatable {
    public let balance: Int
    public let position: Int
    public let regionID: String
    /// `balance / movePointsPerLeg`: the number of legs affordable right now,
    /// at the current region's leg cost.
    public let spendable: Int
    /// The leg of the latest campfire rest — where a knock-out puts the
    /// traveller back (`Journey.standing`) — nil until one has happened,
    /// when that is the entrance. New field, optional on the wire: Decision 6 of
    /// `docs/superpowers/plans/2026-09-06-node-behaviours.md`.
    public let respawnLeg: Int?
    /// `JourneyNodeKind`'s raw value at `position`. Optional on the wire in
    /// both directions (Decision 6, extended by
    /// `docs/superpowers/plans/2026-09-06-node-behaviours.md`'s fixer pass,
    /// item L4): the server always supplies the real one today, but an
    /// older server's response body — one built before this field existed —
    /// carries no `nodeKind` key at all, and this type must still decode
    /// that body rather than fail the whole payload over one missing field.
    public let nodeKind: String?
    /// The most recent gathers, newest first, bounded by
    /// `JourneyNodeRules.maximumRecentGathersListed` (fixer item 8 of the
    /// gathering-nodes plan): read-side recovery for a client that lost the
    /// spend response, so what was gathered is never lost with it. Optional
    /// on the wire in both directions, the `nodeKind` precedent: nil rather
    /// than an empty array when a caller (or an older decoded body) carries
    /// none.
    public let recentGathers: [JourneyRecentGatherPayload]?
    /// The ordinal of the user's latest spend, 0 before any. A spend must
    /// carry the next one, and a client whose spend answer was lost knows it
    /// landed once this reaches the ordinal it sent. Optional on the wire,
    /// the `nodeKind` precedent: an older server sends none.
    public let lastSpendOrdinal: Int64?
    /// What one leg costs in Move Points, so a client can price a walk before
    /// asking. Optional on the wire for the same reason.
    public let movePointsPerLeg: Int?
    /// Whether this player has beaten `regionID`'s boss (`fi-bosses`). Its
    /// node then offers no fight, and `POST /fights` refuses one. Optional on
    /// the wire for the same reason; nil also for a region with no known boss.
    public let bossDefeated: Bool?
    /// What the latest walk met in the wild and has not fought, in leg order:
    /// for a client whose spend answer was lost, as `recentGathers` is.
    /// Optional on the wire for the same reason; nil also when there is none.
    public let recentEncounters: [JourneyRecentEncounterPayload]?
    /// What `regionID` looks like, when it is a region a beaten boss opened
    /// (`wd-region-tiers`). Absent in the Lowlands, which every phone can draw
    /// already, and so optional on the wire.
    public let region: JourneyRegionPayload?
    /// The furthest stop ever reached in this region (`wd-region-lifecycle`).
    /// A knock-out leaves `position` behind it, and the chart keeps what has
    /// been seen. Optional on the wire.
    public let furthestLeg: Int?
    /// The regions behind the last boss beaten, oldest first: a record, never
    /// walked again. Empty before the first; nil from a server that opens no
    /// regions, where nothing is ever closed.
    public let archive: [JourneyArchivedRegionPayload]?
    /// Which document `GET /journey/region` holds now: what the 3D road is
    /// drawn from, in the Lowlands as anywhere. Optional on the wire.
    public let regionDocument: JourneyRegionDocumentKey?
    /// The fight still open. Nobody walks on until it is won, lost or fled, so
    /// a client shows it before anything else on the road. Optional on the wire
    /// for the same reason; nil also when no fight is open.
    public let openFight: JourneyOpenFightPayload?
    /// The last fight, when it was lost by leaving it open and nobody has
    /// walked on since. No phone was there when it was lost, so this is how one
    /// hears of it. Optional on the wire for the same reason.
    public let lostFight: JourneyLostFightPayload?
    /// How the player's fights at this region's dens and its boss have ended,
    /// in the order of the road: only stops where one has. Optional on the wire
    /// for the same reason.
    public let stopRecords: [JourneyStopRecordPayload]?
    /// Stops short of `furthestLeg` that no walk has stood on, because a short
    /// cut went round them. Optional on the wire for the same reason.
    public let goneRoundLegs: [Int]?

    public init(
        balance: Int, position: Int, regionID: String, spendable: Int,
        respawnLeg: Int? = nil, nodeKind: String? = nil,
        recentGathers: [JourneyRecentGatherPayload]? = nil,
        lastSpendOrdinal: Int64? = nil, movePointsPerLeg: Int? = nil,
        bossDefeated: Bool? = nil, recentEncounters: [JourneyRecentEncounterPayload]? = nil,
        region: JourneyRegionPayload? = nil, furthestLeg: Int? = nil,
        archive: [JourneyArchivedRegionPayload]? = nil, regionDocument: JourneyRegionDocumentKey? = nil,
        openFight: JourneyOpenFightPayload? = nil, lostFight: JourneyLostFightPayload? = nil,
        stopRecords: [JourneyStopRecordPayload]? = nil, goneRoundLegs: [Int]? = nil
    ) {
        self.balance = balance
        self.position = position
        self.regionID = regionID
        self.spendable = spendable
        self.respawnLeg = respawnLeg
        self.nodeKind = nodeKind
        self.recentGathers = recentGathers
        self.lastSpendOrdinal = lastSpendOrdinal
        self.movePointsPerLeg = movePointsPerLeg
        self.bossDefeated = bossDefeated
        self.recentEncounters = recentEncounters
        self.region = region
        self.furthestLeg = furthestLeg
        self.archive = archive
        self.regionDocument = regionDocument
        self.openFight = openFight
        self.lostFight = lostFight
        self.stopRecords = stopRecords
        self.goneRoundLegs = goneRoundLegs
    }
}

/// The score between a player and whatever lives at one stop.
public struct JourneyStopRecordPayload: Codable, Sendable, Equatable {
    public let leg: Int
    /// How many times the player was knocked out there, a fight lost by
    /// leaving it open included.
    public let lost: Int
    public let won: Int

    public init(leg: Int, lost: Int, won: Int) {
        self.leg = leg
        self.lost = lost
        self.won = won
    }
}

/// What a region's document is known by. A region is never made again, so a
/// phone asks for each one once.
public struct JourneyRegionDocumentKey: Codable, Sendable, Hashable {
    /// Sixteen hexadecimal digits.
    public let seed: String
    public let generatorVersion: String
    /// Of the document's canonical bytes (the world contract, 8.3). Two servers
    /// can have made different regions from one seed, for different levels.
    public let sha256: String

    public init(seed: String, generatorVersion: String, sha256: String) {
        self.seed = seed
        self.generatorVersion = generatorVersion
        self.sha256 = sha256
    }
}

/// One region a player has finished, and the win that finished it.
public struct JourneyArchivedRegionPayload: Codable, Sendable, Equatable {
    public let index: Int
    public let regionID: String
    /// Nil for the Lowlands, which every phone can name.
    public let name: String?
    public let bossSpeciesID: String
    public let endedAt: Date
    /// From its entrance to its boss.
    public let legs: Int
    /// What was dropped there in lost fights and never got back: rotted, or
    /// still lying there when the road closed.
    public let lost: [ItemStack]

    public init(
        index: Int, regionID: String, name: String?, bossSpeciesID: String, endedAt: Date, legs: Int, lost: [ItemStack]
    ) {
        self.index = index
        self.regionID = regionID
        self.name = name
        self.bossSpeciesID = bossSpeciesID
        self.endedAt = endedAt
        self.legs = legs
        self.lost = lost
    }
}

/// The road of a region a beaten boss opened, entrance first and boss last. A
/// stop's place in `stops` is its leg.
public struct JourneyRegionPayload: Codable, Sendable, Equatable {
    public struct Stop: Codable, Sendable, Equatable {
        public let id: String
        public let name: String
        /// `JourneyNodeKind`'s raw value.
        public let kind: String
        /// On a chart `width` by `height`, measured from its top left.
        public let x: Int
        public let y: Int
        /// What lives in a den, or the boss itself.
        public let speciesID: String?
        public let gatherTableID: String?

        public init(
            id: String, name: String, kind: String, x: Int, y: Int,
            speciesID: String? = nil, gatherTableID: String? = nil
        ) {
            self.id = id
            self.name = name
            self.kind = kind
            self.x = x
            self.y = y
            self.speciesID = speciesID
            self.gatherTableID = gatherTableID
        }
    }

    /// How many regions the player has finished. The Lowlands were 0.
    public let index: Int
    public let name: String
    public let width: Int
    public let height: Int
    /// Where the road divides and nobody has chosen yet, the stops of the first
    /// way: only `forks` has the other's.
    public internal(set) var stops: [Stop]
    /// Ways round some of them, in road order. Absent when the road has none.
    public internal(set) var shortcuts: [Shortcut]?
    /// Where the road divides, in road order. Absent when it does not, and from
    /// an older server.
    public internal(set) var forks: [Fork]?

    public init(
        index: Int, name: String, width: Int, height: Int, stops: [Stop], shortcuts: [Shortcut]? = nil,
        forks: [Fork]? = nil
    ) {
        self.index = index
        self.name = name
        self.width = width
        self.height = height
        self.stops = stops
        self.shortcuts = shortcuts
        self.forks = forks
    }
}

/// `POST /journey/spend`'s request body. `ordinal` makes a retried request
/// idempotent: the server accepts only the next ordinal after the log's
/// last, so a duplicate submission of the same ordinal is rejected rather
/// than spent twice.
public struct JourneySpendRequest: Codable, Sendable, Equatable {
    public let regionID: String
    /// The leg the walk was priced from. A knock-out moves the traveller
    /// without using an ordinal, so only this tells the server that a phone
    /// has not heard of one: from any other leg the walk is refused as
    /// `wrong_ordinal` and nothing is paid. Optional on the wire: an older
    /// phone sends none, and pays from wherever the traveller stands.
    public let fromLeg: Int?
    public let toLeg: Int
    public let ordinal: Int64
    /// The short cuts the walk was priced with, by id. The server takes these
    /// and no others, so a player pays what the card said even if a gate has
    /// opened since. Absent when it keeps to the road.
    public let shortcuts: [String]?
    /// The way it takes at each fork it goes into and nobody has decided yet,
    /// by id. The server refuses a walk that leaves one out, and one down a way
    /// that is closed. Absent when it comes to no such fork.
    public let ways: [String]?

    public init(
        regionID: String, fromLeg: Int? = nil, toLeg: Int, ordinal: Int64, shortcuts: [String]? = nil, ways: [String]? = nil
    ) {
        self.regionID = regionID
        self.fromLeg = fromLeg
        self.toLeg = toLeg
        self.ordinal = ordinal
        self.shortcuts = shortcuts
        self.ways = ways
    }
}

/// One item paid by a node's behaviour, on the wire.
public struct JourneyArrivalItemPayload: Codable, Sendable, Equatable {
    public let itemID: String
    public let quantity: Int

    public init(itemID: String, quantity: Int) {
        self.itemID = itemID
        self.quantity = quantity
    }
}

/// What one gather arrival rolled (Decision 5 of
/// `docs/superpowers/plans/2026-09-06-gathering-nodes.md`): `items` is empty
/// for a bare patch — "the patch was bare" is still a recorded gather, never
/// an absent outcome. `name` is `GatherTable.name` (fixer item 9): put on
/// the wire rather than dropped, so the phone can render "Orchard" instead
/// of the raw table id.
public struct JourneyArrivalGatherPayload: Codable, Sendable, Equatable {
    public let tableID: String
    public let name: String
    public let items: [JourneyArrivalItemPayload]

    public init(tableID: String, name: String, items: [JourneyArrivalItemPayload]) {
        self.tableID = tableID
        self.name = name
        self.items = items
    }
}

/// One past gather, read back on `GET /journey` (fixer item 8): recovery for
/// a client that lost the spend response — what a gather rolled is still on
/// record even when the response that first reported it never arrived.
/// Newest first, bounded by `JourneyNodeRules.maximumRecentGathersListed`.
public struct JourneyRecentGatherPayload: Codable, Sendable, Equatable {
    public let leg: Int
    public let tableID: String
    public let spendOrdinal: Int64
    public let items: [JourneyArrivalItemPayload]
    public let occurredAt: Date

    public init(
        leg: Int, tableID: String, spendOrdinal: Int64,
        items: [JourneyArrivalItemPayload], occurredAt: Date
    ) {
        self.leg = leg
        self.tableID = tableID
        self.spendOrdinal = spendOrdinal
        self.items = items
        self.occurredAt = occurredAt
    }
}

/// A fight that has been opened and has not ended, and the leg it is on.
public struct JourneyOpenFightPayload: Codable, Sendable, Equatable {
    public let speciesID: String
    public let leg: Int

    public init(speciesID: String, leg: Int) {
        self.speciesID = speciesID
        self.leg = leg
    }
}

/// A fight lost by leaving it open: how far it had got, and what losing it cost.
public struct JourneyLostFightPayload: Codable, Sendable, Equatable {
    public let ticket: FightTicketPayload
    public let result: FightResultPayload

    public init(ticket: FightTicketPayload, result: FightResultPayload) {
        self.ticket = ticket
        self.result = result
    }
}

/// One wild encounter of the latest walk, read back on `GET /journey`.
/// Nothing stores it: it is rolled again from the walk's own row.
public struct JourneyRecentEncounterPayload: Codable, Sendable, Equatable {
    public let leg: Int
    public let speciesID: String
    public let spendOrdinal: Int64

    public init(leg: Int, speciesID: String, spendOrdinal: Int64) {
        self.leg = leg
        self.speciesID = speciesID
        self.spendOrdinal = spendOrdinal
    }
}

/// What one arrival's node behaviour paid (Decision 6): exactly one field is
/// ever non-nil — `{rest: true}` for a campfire, `{item: {...}}` for a
/// treasure or a lamp-paying event, `{clueScroll: ref}` for an event that
/// granted one through the seam, `{shop: true}` for a merchant, `{gather:
/// {...}}` for a gather node, or `{alreadyClaimed: true}` for a repeated
/// treasure or event visit. A waypoint, den or boss carries no outcome at
/// all — `JourneyArrivalPayload.outcome` is nil for those, not this type
/// with every field nil.
public struct JourneyArrivalOutcomePayload: Codable, Sendable, Equatable {
    public let rest: Bool?
    public let item: JourneyArrivalItemPayload?
    public let clueScroll: String?
    public let shop: Bool?
    public let gather: JourneyArrivalGatherPayload?
    public let alreadyClaimed: Bool?

    public init(
        rest: Bool? = nil, item: JourneyArrivalItemPayload? = nil,
        clueScroll: String? = nil, shop: Bool? = nil,
        gather: JourneyArrivalGatherPayload? = nil, alreadyClaimed: Bool? = nil
    ) {
        self.rest = rest
        self.item = item
        self.clueScroll = clueScroll
        self.shop = shop
        self.gather = gather
        self.alreadyClaimed = alreadyClaimed
    }

    public static let rest = JourneyArrivalOutcomePayload(rest: true)
    public static func item(_ item: JourneyArrivalItemPayload) -> Self { .init(item: item) }
    public static func clueScroll(_ ref: String) -> Self { .init(clueScroll: ref) }
    public static let shop = JourneyArrivalOutcomePayload(shop: true)
    public static func gather(_ gather: JourneyArrivalGatherPayload) -> Self { .init(gather: gather) }
    public static let alreadyClaimed = JourneyArrivalOutcomePayload(alreadyClaimed: true)
}

/// One node walked through by a spend (Decision 2), in leg order.
public struct JourneyArrivalPayload: Codable, Sendable, Equatable {
    public let leg: Int
    public let kind: String
    public let outcome: JourneyArrivalOutcomePayload?
    /// The creature that stepped onto the road on the way to this node
    /// (`fi-wild-encounters`), met before anything the node holds. It has its
    /// own field because the node's outcome stands beside it. Absent when
    /// nothing did, and from an older server.
    public let wildSpeciesID: String?

    public init(
        leg: Int, kind: String, outcome: JourneyArrivalOutcomePayload? = nil, wildSpeciesID: String? = nil
    ) {
        self.leg = leg
        self.kind = kind
        self.outcome = outcome
        self.wildSpeciesID = wildSpeciesID
    }
}

/// `POST /journey/spend`'s success shape: every field `JourneyStatePayload`
/// carries — this route's success shape used to be exactly that payload, so
/// every existing field is kept, under the same names — plus the ordered
/// `arrivals` Decision 6 adds.
public struct JourneySpendResponsePayload: Codable, Sendable, Equatable {
    public let balance: Int
    public let position: Int
    public let regionID: String
    public let spendable: Int
    public let respawnLeg: Int?
    public let nodeKind: String
    /// `JourneyStatePayload.bossDefeated`, so a walk that reaches the boss
    /// knows whether there is still a fight to stop for.
    public let bossDefeated: Bool?
    public let arrivals: [JourneyArrivalPayload]

    public init(
        balance: Int, position: Int, regionID: String, spendable: Int,
        respawnLeg: Int?, nodeKind: String, bossDefeated: Bool? = nil,
        arrivals: [JourneyArrivalPayload]
    ) {
        self.balance = balance
        self.position = position
        self.regionID = regionID
        self.spendable = spendable
        self.respawnLeg = respawnLeg
        self.nodeKind = nodeKind
        self.bossDefeated = bossDefeated
        self.arrivals = arrivals
    }

    public init(state: JourneyStatePayload, arrivals: [JourneyArrivalPayload]) {
        self.init(
            balance: state.balance, position: state.position, regionID: state.regionID,
            spendable: state.spendable, respawnLeg: state.respawnLeg,
            // The spend response's own `nodeKind` stays non-optional — the
            // store that produces one always knows the real kind — so a nil
            // `state.nodeKind` (an older decoded body, never this store's
            // own output) falls back to `waypoint` rather than failing here.
            nodeKind: state.nodeKind ?? JourneyNodeKind.waypoint.rawValue,
            bossDefeated: state.bossDefeated, arrivals: arrivals
        )
    }
}
