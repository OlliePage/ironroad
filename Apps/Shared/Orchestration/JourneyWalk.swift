import Foundation
import IronroadCore

/// A walk the player has asked for: from where the avatar stands to a
/// revealed node ahead, through every leg between.
public struct JourneyWalkPlan: Sendable, Equatable {
    public let fromLeg: Int
    public let destination: WorldMapNode
    /// Nil when the server did not say what a leg costs (an older server).
    public let cost: Int?
    /// The short cuts that lie on the way. The walk takes the open ones; the
    /// card says what would open the others.
    public let shortcuts: [JourneyRegionPayload.Shortcut]
    /// The way it takes at each fork that is still open, by id. Walking it
    /// closes the other.
    public let ways: [String]

    public init(
        fromLeg: Int, destination: WorldMapNode, cost: Int?, shortcuts: [JourneyRegionPayload.Shortcut] = [],
        ways: [String] = []
    ) {
        self.fromLeg = fromLeg
        self.destination = destination
        self.cost = cost
        self.shortcuts = shortcuts
        self.ways = ways
    }

    public var toLeg: Int { destination.legIndex }
    public var route: JourneyRoute { JourneyRoute(from: fromLeg, to: toLeg, on: shortcuts) }
    public var legs: Int { route.arrivals.count }
}

/// What a tap on the road means. Movement only ever runs forward, and only
/// into ground the player can see (the world map document, *Movement*).
public enum JourneyTapDecision: Sendable, Equatable {
    case walk(JourneyWalkPlan)
    /// Too few Move Points; `affordableLegs` is how far the balance reaches.
    case cannotAfford(JourneyWalkPlan, affordableLegs: Int)
    /// The node under the avatar, or one behind it.
    case notAhead
    case notRevealed
    /// The road divides before it, and the choice is made on the chart.
    case divides
}

public enum JourneyWalkPlanner {
    /// `chosen` names the open short cuts to take. Left out, it is all of them,
    /// which is the cheapest way. `ways` names the way at each fork that is
    /// still open: nobody is taken down one by not having said.
    public static func decide(
        tapped node: WorldMapNode,
        state: JourneyStatePayload,
        region: WorldMapRegion,
        revealLegs: Int = WorldMapReveal.defaultRevealLegs,
        taking chosen: Set<String>? = nil,
        through ways: [String] = []
    ) -> JourneyTapDecision {
        // The boss just beaten opened another region, and this is still the
        // last one's road: its legs say nothing about the new one.
        guard region.id == state.regionID else { return .notRevealed }
        guard node.legIndex > state.position else { return .notAhead }
        guard let region = region.taking(ways, to: node.legIndex) else { return ways.isEmpty ? .divides : .notRevealed }
        let revealed = WorldMapReveal.revealedNodes(
            in: region, atLegIndex: state.position, furthestLeg: state.furthestLeg, revealLegs: revealLegs
        )
        guard revealed.contains(where: { $0.id == node.id }) else { return .notRevealed }
        let shortcuts = region.shortcuts.filter { !$0.isOpen || chosen?.contains($0.id) ?? true }
        let route = JourneyRoute(from: state.position, to: node.legIndex, on: shortcuts)
        let plan = JourneyWalkPlan(
            fromLeg: state.position, destination: node,
            cost: state.movePointsPerLeg.map { route.cost(movePointsPerLeg: $0) },
            shortcuts: JourneyRoute.along(shortcuts, from: state.position, to: node.legIndex), ways: ways
        )
        guard isAffordable(route, state: state) else {
            let furthest = (state.position..<node.legIndex)
                .map { JourneyRoute(from: state.position, to: $0, on: shortcuts) }
                .last { isAffordable($0, state: state) }
            return .cannotAfford(plan, affordableLegs: furthest?.arrivals.count ?? 0)
        }
        return .walk(plan)
    }

    /// `spendable` is the server's own count of affordable legs, already zero
    /// for a negative balance, so a debt reads as "cannot walk". It counts by
    /// the road, so a walk with a short cut on it is held up to the balance.
    private static func isAffordable(_ route: JourneyRoute, state: JourneyStatePayload) -> Bool {
        guard !route.shortcuts.isEmpty, let price = state.movePointsPerLeg else {
            return state.spendable >= route.toLeg - route.fromLeg
        }
        return route.cost(movePointsPerLeg: price) <= state.balance
    }
}

/// A spend sent and not yet answered. Kept on the device so that a lost
/// answer is retried under the same ordinal, even after the app restarts:
/// the server takes each ordinal once, so a retry can never pay twice.
public struct JourneyPendingSpend: Codable, Sendable, Equatable {
    public let ordinal: Int64
    public let toLeg: Int
    /// Where the walk set out from. Nil in one kept by an earlier build.
    public let fromLeg: Int?

    public init(ordinal: Int64, toLeg: Int, fromLeg: Int? = nil) {
        self.ordinal = ordinal
        self.toLeg = toLeg
        self.fromLeg = fromLeg
    }
}

/// A walk that is paid for and has not all been walked on the screen: its
/// answer was lost, or the app closed before the end of it. Kept on the device
/// so that closing the app is no way past what waits on the road.
public struct JourneyUntoldWalk: Codable, Sendable, Equatable {
    public let ordinal: Int64
    /// The last leg already walked on the screen.
    public let fromLeg: Int
    public let toLeg: Int

    public init(ordinal: Int64, fromLeg: Int, toLeg: Int) {
        self.ordinal = ordinal
        self.fromLeg = fromLeg
        self.toLeg = toLeg
    }

    /// The pending spend, if `read` shows it landed as it was asked for.
    public init?(_ pending: JourneyPendingSpend, landedIn read: JourneyStatePayload) {
        guard let fromLeg = pending.fromLeg, read.lastSpendOrdinal == pending.ordinal, read.position == pending.toLeg
        else { return nil }
        self.init(ordinal: pending.ordinal, fromLeg: fromLeg, toLeg: pending.toLeg)
    }

    /// The same walk once `leg` has been walked to.
    public func walked(to leg: Int) -> JourneyUntoldWalk {
        JourneyUntoldWalk(ordinal: ordinal, fromLeg: max(fromLeg, leg), toLeg: toLeg)
    }

    /// The rest of it, or nothing when no creature waits there, and when a
    /// later walk or a knock-out has ended it.
    public func steps(in read: JourneyStatePayload, region: WorldMapRegion) -> [JourneyArrivalStep] {
        guard read.lastSpendOrdinal == ordinal, read.position == toLeg else { return [] }
        let steps = JourneyArrivalSteps.passThrough(
            from: fromLeg, to: toLeg, region: region, bossDefeated: read.bossDefeated, met: read.recentEncounters
        )
        return steps.contains { $0.isEncounter } ? steps : []
    }
}

public enum JourneySpendOrdinal {
    /// The request for `plan`. An unanswered spend's ordinal is reused,
    /// whatever the new destination, because it may still have landed; only
    /// once a read shows it did does the next ordinal follow the server's
    /// last. Nil when the server does not report its last ordinal (an older
    /// server): a guess could collide with a spend made elsewhere. The leg the
    /// plan was priced from goes too, so the server can refuse a walk from
    /// before a knock-out this phone has not heard of.
    public static func request(
        for plan: JourneyWalkPlan,
        state: JourneyStatePayload,
        pending: JourneyPendingSpend?
    ) -> JourneySpendRequest? {
        let ordinal: Int64
        if let pending, !hasLanded(pending, in: state) {
            ordinal = pending.ordinal
        } else {
            guard let last = state.lastSpendOrdinal else { return nil }
            ordinal = last + 1
        }
        let shortcuts = plan.route.shortcuts.map(\.id)
        return JourneySpendRequest(
            regionID: state.regionID, fromLeg: plan.fromLeg, toLeg: plan.toLeg, ordinal: ordinal,
            shortcuts: shortcuts.isEmpty ? nil : shortcuts, ways: plan.ways.isEmpty ? nil : plan.ways
        )
    }

    /// Where a spend nobody has answered would put the traveller. It may have
    /// landed or not, so the road shows it as neither walked nor to be had.
    public static func awaited(_ pending: JourneyPendingSpend?, in state: JourneyStatePayload) -> Int? {
        guard let pending, !hasLanded(pending, in: state), pending.toLeg > state.position else { return nil }
        return pending.toLeg
    }

    /// Whether the server's log has reached the pending spend's ordinal:
    /// then it landed (or another device used that ordinal first), and
    /// either way it must never be sent again.
    public static func hasLanded(_ pending: JourneyPendingSpend, in state: JourneyStatePayload) -> Bool {
        guard let last = state.lastSpendOrdinal else { return false }
        return last >= pending.ordinal
    }
}

/// `POST /journey/spend`'s answers, read from the status and the error code
/// (three refusals are 409).
public enum JourneySpendReply: Sendable, Equatable {
    case spent(JourneySpendResponsePayload)
    /// The ordinal was already used: the spend landed earlier, or another
    /// device spent first. Or the avatar no longer stands where the walk was
    /// priced from. Nothing new was written.
    case wrongOrdinal
    case insufficientMovePoints
    /// An unknown region or an unreachable leg. Nothing was written.
    case refused
    /// A fight is open, and nobody walks on until it ends. Nothing was written.
    case fightOpen

    public enum Failure: Error, Sendable, Equatable {
        case unauthorised
        /// A 409 whose code this build does not know.
        case otherConflict
        case server(status: Int)
        case malformed
    }

    /// Reads an HTTP answer. Three refusals are 409, so the error code in the
    /// body decides which.
    public static func read(status: Int, body: Data) -> Result<JourneySpendReply, Failure> {
        switch status {
        case 200..<300:
            guard let response = try? APIJSONCoding.decode(JourneySpendResponsePayload.self, from: body) else {
                return .failure(.malformed)
            }
            return .success(.spent(response))
        case 400:
            return .success(.refused)
        case 401, 403:
            return .failure(.unauthorised)
        case 409:
            switch (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error.code {
            case "wrong_ordinal": return .success(.wrongOrdinal)
            case "insufficient_move_points": return .success(.insufficientMovePoints)
            case "encounter_open": return .success(.fightOpen)
            default: return .failure(.otherConflict)
            }
        default:
            return .failure(.server(status: status))
        }
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable { let code: String }
        let error: Detail
    }
}

/// One stop on a walk: the leg the avatar stands on, and what to show
/// there, if anything, before walking on.
public struct JourneyArrivalStep: Sendable, Equatable {
    public enum Show: Sendable, Equatable {
        /// A den, a boss, or something met on the road: its encounter card,
        /// which never issues a seed until the player presses Fight
        /// (decision 10).
        case encounter(speciesID: String)
        /// What a lost fight left here.
        case pile(JourneyPile)
        /// A campfire, where the traveller rests (`JourneyCamp`).
        case camp
        case notice(JourneyArrivalNotice)
    }

    public let leg: Int
    public let show: Show?

    public init(leg: Int, show: Show?) {
        self.leg = leg
        self.show = show
    }

    public var isEncounter: Bool {
        if case .encounter? = show { true } else { false }
    }
}

public struct JourneyArrivalNotice: Sendable, Equatable {
    public let title: String
    public let lines: [String]

    public init(title: String, lines: [String]) {
        self.title = title
        self.lines = lines
    }
}

public enum JourneyArrivalSteps {
    /// Every node walked through, in leg order, each with what it shows. A
    /// leg with a wild encounter stops for that first and then for the node,
    /// because the creature was on the road there.
    /// `bossDefeated` is the journey's: a beaten boss is walked past in silence.
    public static func steps(
        for arrivals: [JourneyArrivalPayload], region: WorldMapRegion, bossDefeated: Bool? = nil
    ) -> [JourneyArrivalStep] {
        let chart = ParchmentMapProjection(region: region, avatarLegIndex: 0)
        return arrivals.sorted { $0.leg < $1.leg }.flatMap { arrival -> [JourneyArrivalStep] in
            let atNode = nodeShow(arrival, region: region, chart: chart, bossDefeated: bossDefeated)
            guard let wild = arrival.wildSpeciesID else {
                return [JourneyArrivalStep(leg: arrival.leg, show: atNode)]
            }
            let met = JourneyArrivalStep(leg: arrival.leg, show: .encounter(speciesID: wild))
            return atNode == nil ? [met] : [met, JourneyArrivalStep(leg: arrival.leg, show: atNode)]
        }
    }

    private static func nodeShow(
        _ arrival: JourneyArrivalPayload, region: WorldMapRegion, chart: ParchmentMapProjection, bossDefeated: Bool?
    ) -> JourneyArrivalStep.Show? {
        let node = region.node(atLegIndex: arrival.leg)
        if let speciesID = node?.speciesToFight(bossDefeated: bossDefeated) {
            return .encounter(speciesID: speciesID)
        }
        if arrival.outcome?.rest == true { return .camp }
        guard let outcome = arrival.outcome, let lines = JourneyWalkCopy.lines(for: outcome) else { return nil }
        let title = node.map { chart.title(for: $0) } ?? region.name
        return .notice(JourneyArrivalNotice(title: title, lines: lines))
    }

    /// A walk with nothing reported: the demo journey, or a spend whose
    /// answer was lost after it landed. Every leg is walked through; only the
    /// nodes with a species to fight still stop the walk, and what the read
    /// says the latest walk met on the road (`recentEncounters`).
    public static func passThrough(
        from fromLeg: Int, to toLeg: Int, region: WorldMapRegion, bossDefeated: Bool? = nil,
        met: [JourneyRecentEncounterPayload]? = nil
    ) -> [JourneyArrivalStep] {
        guard toLeg > fromLeg else { return [] }
        let wild = Dictionary((met ?? []).map { ($0.leg, $0.speciesID) }, uniquingKeysWith: { first, _ in first })
        return steps(
            for: ((fromLeg + 1)...toLeg).map {
                JourneyArrivalPayload(leg: $0, kind: "waypoint", wildSpeciesID: wild[$0])
            },
            region: region, bossDefeated: bossDefeated
        )
    }
}

/// Where the unanswered spend and the walk not yet shown live between launches:
/// `UserDefaults` on the phone, memory in tests.
public protocol JourneyPendingSpendStore: AnyObject {
    var pendingSpend: JourneyPendingSpend? { get set }
    var untoldWalk: JourneyUntoldWalk? { get set }
    /// The last fight lost by leaving it open whose ending has been read here.
    var toldLostFight: Int64? { get set }
}

/// One player's, so that somebody else's walk on the same phone is never sent
/// under theirs.
public final class UserDefaultsJourneyPendingSpendStore: JourneyPendingSpendStore {
    private let player: String
    private let defaults: UserDefaults

    public init(player: String, defaults: UserDefaults) {
        self.player = player
        self.defaults = defaults
    }

    public var pendingSpend: JourneyPendingSpend? {
        get { read("ironroad.journey.pendingSpend.\(player)") }
        set { write(newValue, "ironroad.journey.pendingSpend.\(player)") }
    }

    public var untoldWalk: JourneyUntoldWalk? {
        get { read("ironroad.journey.untoldWalk.\(player)") }
        set { write(newValue, "ironroad.journey.untoldWalk.\(player)") }
    }

    public var toldLostFight: Int64? {
        get { read("ironroad.journey.toldLostFight.\(player)") }
        set { write(newValue, "ironroad.journey.toldLostFight.\(player)") }
    }

    private func read<Value: Decodable>(_ key: String) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    private func write(_ value: (some Encodable)?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

/// What one attempt to walk came to.
public enum JourneySpendOutcome {
    /// The server took the spend: the new state, and every node walked
    /// through in order.
    case walked(JourneyStatePayload, [JourneyArrivalStep])
    /// Too few Move Points after all, with a fresh read when one came back.
    case cannotAfford(JourneyStatePayload?)
    /// An unknown region or an unreachable leg, or a walk agreed to before a
    /// knock-out moved the avatar back; nothing was written.
    case refused
    /// A fight is open, and the road is closed until it ends; nothing was
    /// written. With a fresh read when one came back.
    case fightOpen(JourneyStatePayload?)
    /// The ordinal had been used already, or the avatar no longer stood where
    /// the walk was priced from. `landed` says whether it was this spend that
    /// used the ordinal (its answer was lost). Either way the avatar walks the
    /// legs between where it stood and where the server says it is, so a den
    /// passed on the way still offers its card. Knocked out since, it is
    /// further back, and there is nothing to walk again.
    case alreadySettled(landed: Bool, JourneyStatePayload, [JourneyArrivalStep])
    /// The server does not report its last ordinal (an older server).
    case olderServer
    /// No definitive answer: the spend may or may not have landed, so its
    /// ordinal stays pending for the retry.
    case unanswered(any Error)
}

private extension JourneyStatePayload {
    /// `goneRoundLegs` once a walk has been paid for: what it stood on is
    /// taken off, and what it was the first to go round is added.
    func goneRound(after route: JourneyRoute) -> [Int]? {
        guard let goneRoundLegs, let furthestLeg else { return nil }
        return Set(goneRoundLegs + route.skippedLegs.filter { $0 > furthestLeg }).subtracting(route.arrivals).sorted()
    }
}

/// The double-spend protection, kept out of the view layer so `swift test`
/// holds it. The pending ordinal is written before the request leaves, kept
/// through any failure that leaves the outcome unknown (transport, a server
/// error, an unrecognised conflict), and cleared only by a definitive answer
/// or by a read proving the ordinal was used.
public enum JourneySpender {
    public static func walk(
        _ plan: JourneyWalkPlan,
        state: JourneyStatePayload,
        region: WorldMapRegion,
        store: JourneyPendingSpendStore,
        send: (JourneySpendRequest) async throws -> JourneySpendReply,
        read: () async throws -> JourneyStatePayload,
        isolation: isolated (any Actor)? = #isolation
    ) async -> JourneySpendOutcome {
        // A knock-out can move the avatar back after the plan was shown. The
        // same walk is then longer, and costs more than the player agreed to.
        // For a knock-out this phone has not heard of, the server checks the
        // same thing by `fromLeg`.
        guard state.position >= plan.fromLeg else { return .refused }
        guard let request = JourneySpendOrdinal.request(for: plan, state: state, pending: store.pendingSpend) else {
            return .olderServer
        }
        let walked = region.taking(plan.ways, to: plan.toLeg) ?? region
        let pending = JourneyPendingSpend(ordinal: request.ordinal, toLeg: request.toLeg, fromLeg: plan.fromLeg)
        store.pendingSpend = pending
        let reply: JourneySpendReply
        do {
            reply = try await send(request)
        } catch {
            return .unanswered(error)
        }
        switch reply {
        case .spent(let response):
            store.pendingSpend = nil
            let after = JourneyStatePayload(
                balance: response.balance, position: response.position, regionID: response.regionID,
                spendable: response.spendable, respawnLeg: response.respawnLeg, nodeKind: response.nodeKind,
                recentGathers: state.recentGathers, lastSpendOrdinal: request.ordinal,
                movePointsPerLeg: state.movePointsPerLeg, bossDefeated: response.bossDefeated ?? state.bossDefeated,
                region: plan.ways.isEmpty ? state.region : state.region?.taking(plan.ways, to: plan.toLeg) ?? state.region,
                furthestLeg: state.furthestLeg.map { max($0, response.position) }, archive: state.archive,
                regionDocument: state.regionDocument, stopRecords: state.stopRecords,
                goneRoundLegs: state.goneRound(after: plan.route)
            )
            return .walked(after, JourneyArrivalSteps.steps(
                for: response.arrivals, region: walked, bossDefeated: after.bossDefeated
            ))
        case .insufficientMovePoints:
            store.pendingSpend = nil
            return .cannotAfford(try? await read())
        case .refused:
            store.pendingSpend = nil
            return .refused
        case .fightOpen:
            store.pendingSpend = nil
            return .fightOpen(try? await read())
        case .wrongOrdinal:
            let after: JourneyStatePayload
            do {
                after = try await read()
            } catch {
                return .unanswered(error)
            }
            let landed = JourneySpendOrdinal.hasLanded(pending, in: after)
                && after.position == pending.toLeg
            store.pendingSpend = nil
            return .alreadySettled(
                landed: landed, after,
                JourneyArrivalSteps.passThrough(
                    from: state.position, to: after.position, region: WorldMapRegion(opened: after) ?? region,
                    bossDefeated: after.bossDefeated, met: after.recentEncounters
                )
            )
        }
    }

    /// Whether a read may replace the state already held. A read that
    /// started before a spend can arrive after it; one whose last ordinal is
    /// behind the known one is older and would undo the walk. Between two
    /// spends only a knock-out moves the avatar, and only back, so of two
    /// reads with the same last ordinal the one further on is the older.
    public static func isCurrent(_ read: JourneyStatePayload, comparedWith known: JourneyStatePayload?) -> Bool {
        guard let known, let knownOrdinal = known.lastSpendOrdinal, let readOrdinal = read.lastSpendOrdinal
        else { return true }
        return readOrdinal > knownOrdinal || (readOrdinal == knownOrdinal && read.position <= known.position)
    }

    /// A tap decided on a state that may be stale deserves a fresh read
    /// before it is refused: nothing loaded yet, or Move Points that may have
    /// arrived since the last read.
    public static func wantsFreshRead(_ decision: JourneyTapDecision?) -> Bool {
        switch decision {
        case nil, .cannotAfford: true
        case .walk, .notAhead, .notRevealed, .divides: false
        }
    }
}

/// Every word the journey's walk shows. UK English, and none of the banned
/// training vocabulary (the world contract's no-coaching boundary).
public enum JourneyWalkCopy {
    public static let walk = "Walk"
    public static let notNow = "Not now"
    public static let carryOn = "Carry on"
    public static let tryAgain = "Try again"
    public static let dismiss = "Dismiss"
    public static let cannotWalkYet = "Not enough Move Points to walk yet."
    public static let olderServer = "This server cannot take walks from the phone yet."
    public static let landedEarlier = "Your earlier walk had already landed."
    public static let movedOn = "The road had moved on before this walk arrived. Nothing more was paid; look again and choose."
    public static let unreachable = "Couldn't reach the server. Trying again is safe: a walk is never paid for twice."
    public static let writeKey = ConnectionCopy.needsFullAccess(to: "walk")
    public static let failed = "The server couldn't take this walk. Trying again is safe: a walk is never paid for twice."
    public static let rested = "You rest here. This campfire is where you will wake if you fall."
    public static let clueScroll = "You found a clue scroll."
    public static let merchant = "A merchant keeps a stall here."
    public static let alreadyClaimed = "Nothing left here: you took it on an earlier visit."
    public static let notLoaded = "Still finding your place on the road. Try again in a moment."
    public static let refused = "That walk can't be taken from here. Nothing was spent."
    public static let divides = "The road divides. Choose your way on the chart."
    public static let closesTheOther = "The other way closes for good."
    public static let roadNotRead = "The road could not be read from the server."
    public static let fightOpen = "A fight is still open. The road is closed until it ends."

    public static let staticCopy = [
        walk, notNow, carryOn, tryAgain, dismiss, cannotWalkYet, olderServer, landedEarlier, movedOn,
        unreachable, writeKey, failed, rested, clueScroll, merchant, alreadyClaimed, notLoaded, refused,
        roadNotRead, fightOpen, divides, closesTheOther
    ]

    public static func confirmTitle(destination: String) -> String {
        "Walk to \(destination)?"
    }

    /// How far, what it costs and any short cut it takes, "2 legs · 4 Move
    /// Points · Haul"; then what each locked one on the way asks for.
    public static func confirmLines(_ plan: JourneyWalkPlan) -> [String] {
        let detail = [confirmDetail(plan)] + plan.route.shortcuts.map(\.verb)
        return [detail.joined(separator: " · ")]
            + plan.shortcuts.compactMap(\.shortfall).map { "Locked short cut: \($0)" }
            + (plan.ways.isEmpty ? [] : [closesTheOther])
    }

    static func confirmDetail(_ plan: JourneyWalkPlan) -> String {
        let legs = plan.legs == 1 ? "1 leg" : "\(plan.legs) legs"
        guard let cost = plan.cost else { return legs }
        return "\(legs) · \(cost) Move \(cost == 1 ? "Point" : "Points")"
    }

    public static func cannotAfford(affordableLegs: Int, destination: String) -> String {
        guard affordableLegs > 0 else { return cannotWalkYet }
        let reach = affordableLegs == 1 ? "1 leg" : "\(affordableLegs) legs"
        return "Not enough Move Points to reach \(destination). You can walk \(reach) from here."
    }

    /// What a knock-out cost, and where it leaves the traveller. `fellOn` is
    /// nil when the phone does not know where the fight was; `paidTo` is the
    /// end of the walk it broke off, whose Move Points are spent.
    public static func wakes(
        fellOn: Int?, paidTo: Int? = nil, state: JourneyStatePayload?, region: WorldMapRegion
    ) -> String {
        guard let state, let stop = region.node(atLegIndex: state.respawnLeg ?? 0) else {
            return "You wake at the last campfire."
        }
        let name = ParchmentMapProjection(region: region, avatarLegIndex: stop.legIndex).title(for: stop)
        var words = [state.respawnLeg == nil
            ? "You have rested at no campfire, so you wake at \(name)." : "You wake at \(name)."]
        guard let fellOn else { return words[0] }
        // Counted as they are walked, by the short cuts that are open.
        let again = JourneyRoute(from: stop.legIndex, to: fellOn, on: region.shortcuts)
        let back = again.arrivals.count
        if back > 0 {
            let cost = state.movePointsPerLeg.map {
                ": \(counted(again.cost(movePointsPerLeg: $0), "Move Point")) to walk again"
            }
            words.append("That is \(counted(back, "leg")) back\(cost ?? "").")
        }
        let beyond = JourneyRoute(from: max(fellOn, stop.legIndex), to: paidTo ?? 0, on: region.shortcuts)
        let unwalked = beyond.arrivals.count
        if unwalked > 0 { words.append("The \(counted(unwalked, "leg")) you had paid for beyond that \(unwalked == 1 ? "is" : "are") lost.") }
        return words.joined(separator: " ")
    }

    static func counted(_ count: Int, _ thing: String) -> String {
        "\(count) \(thing)\(count == 1 ? "" : "s")"
    }

    /// Beating a boss closed `last` and opened `next`.
    public static func regionOpened(_ next: WorldMapRegion, after last: WorldMapRegion, movePointsPerLeg: Int?) -> String {
        let goesOn = "There is no way back to \(last.name). The road goes on in \(next.name)"
        guard let price = movePointsPerLeg else { return "\(goesOn)." }
        return "\(goesOn), at \(price) Move \(price == 1 ? "Point" : "Points") a leg."
    }

    /// Nil for an outcome with nothing to say.
    public static func lines(for outcome: JourneyArrivalOutcomePayload) -> [String]? {
        if let item = outcome.item { return ["Found \(itemPhrase(item))."] }
        if outcome.clueScroll != nil { return [clueScroll] }
        if outcome.shop == true { return [merchant] }
        if let gather = outcome.gather {
            guard !gather.items.isEmpty else { return ["\(gather.name): nothing to gather this time."] }
            return ["\(gather.name): \(gather.items.map(itemPhrase).joined(separator: ", "))."]
        }
        if outcome.alreadyClaimed == true { return [alreadyClaimed] }
        return nil
    }

    static func itemPhrase(_ item: JourneyArrivalItemPayload) -> String {
        let name = ItemCatalog.name(of: ItemID(rawValue: item.itemID))
        return item.quantity == 1 ? name : "\(item.quantity) × \(name)"
    }
}
