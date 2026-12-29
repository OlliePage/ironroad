import Foundation
import IronroadCore
import SwiftUI

/// The phone's side of the journey: where the server says the avatar
/// stands, a tap on the road turned into a spend, and the walk through every
/// node on the way. The decisions are `JourneyWalk`'s (orchestration, tested
/// under `swift test`); this holds the network, the phase and the one piece of
/// state that must outlive the app, the unanswered spend.
@MainActor
final class PhoneJourneyStore: ObservableObject {
    enum Phase: Equatable {
        case idle
        /// Reading the journey again before answering a tap.
        case reading
        case confirming(JourneyWalkPlan)
        case spending(JourneyWalkPlan)
        case walking
        /// Stopped on a node until its notice is read or its encounter closes.
        case arrival(JourneyArrivalStep)
        /// The card for what a lost fight left, come to on a walk or opened
        /// from the map, with what went wrong if picking it up did.
        case pile(JourneyPile, failure: String?)
        case pickingUp(JourneyPile)
        /// The page at a campfire, come to on a walk or opened from the map.
        case camp(leg: Int)
        case notice(String)
        /// The spend's answer never arrived; the same ordinal goes out again.
        case failed(JourneyWalkPlan, String)
    }

    /// How long the avatar stands on each leg while walking through, so the
    /// camera visibly passes every node.
    static let stepPause: Duration = .milliseconds(600)

    @Published private(set) var state: JourneyStatePayload?
    @Published private(set) var displayedLeg: Int
    @Published private(set) var phase: Phase = .idle
    /// Nil until the server has said, and from one too old to say where.
    @Published private var fallen: PilePayload?
    private var timesPickedUp = 0

    /// The road the traveller is on: the one this began with, until a beaten
    /// boss opens another.
    @Published private(set) var region: WorldMapRegion
    private let firstRegion: WorldMapRegion
    /// Whether the traveller has been seen to get to a stop. The 3D road takes
    /// its own time over a walk, and nothing met there may show before.
    var hasArrived: (@MainActor (Int) -> Bool)?
    /// A walk on a road that is not being drawn is not waited for longer.
    private static let longestWalk = 40
    private let makeClient: (() throws -> SkillsAPIClient)?
    /// `ConnectionSettings.accountScope`: whose journey this is now.
    private let player: () -> String
    /// Whose `state` and `pendingStore` are.
    private var owner: String
    private var pendingStore: JourneyPendingSpendStore
    private let makePendingStore: (String) -> JourneyPendingSpendStore
    private let documents = RegionDocumentFiles()
    private let isDemo: Bool
    private var queue: [JourneyArrivalStep] = []
    private var noticeAfterWalk: String?

    convenience init(settings: ConnectionSettings, region: WorldMapRegion = .lowlands, defaults: UserDefaults = .standard) {
        self.init(region: region, defaults: defaults, player: { settings.accountScope }, makeClient: {
            guard let read = settings.configuration else { throw SkillsAPIError.notConfigured }
            let write = settings.writeConfiguration
            return SkillsAPIClient(
                baseURL: read.url, readKey: read.key,
                appWriteKey: write?.url == read.url ? write?.key : nil
            )
        })
    }

    init(region: WorldMapRegion, defaults: UserDefaults, player: @escaping () -> String,
         makeClient: @escaping () throws -> SkillsAPIClient) {
        self.region = region
        firstRegion = region
        self.player = player
        let makePendingStore: (String) -> JourneyPendingSpendStore = {
            UserDefaultsJourneyPendingSpendStore(player: $0, defaults: defaults)
        }
        let owner = player()
        self.makePendingStore = makePendingStore
        self.owner = owner
        pendingStore = makePendingStore(owner)
        self.makeClient = makeClient
        isDemo = false
        displayedLeg = 0
    }

    private init(demoAt leg: Int, region: WorldMapRegion) {
        self.region = region
        firstRegion = region
        player = { "demo" }
        makePendingStore = { _ in MemoryJourneyPendingSpendStore() }
        owner = "demo"
        pendingStore = MemoryJourneyPendingSpendStore()
        makeClient = nil
        isDemo = true
        let clamped = max(0, min(region.legCount - 1, leg))
        displayedLeg = clamped
        state = JourneyStatePayload(
            balance: region.legCount, position: clamped, regionID: region.id, spendable: region.legCount,
            lastSpendOrdinal: 0, movePointsPerLeg: 1, regionDocument: WorldRegion.lowlands.documentKey
        )
    }

    /// A local journey for UI tests and previews without a server: walking
    /// moves the avatar and records nothing, the demo-fight precedent.
    static func demo(at leg: Int, region: WorldMapRegion = .lowlands) -> PhoneJourneyStore {
        PhoneJourneyStore(demoAt: leg, region: region)
    }

    /// The stop asked for in a spend nobody has answered yet.
    var sentFor: Int? {
        if case .spending(let plan) = phase { return plan.toLeg }
        return state.flatMap { JourneySpendOrdinal.awaited(pendingStore.pendingSpend, in: $0) }
    }

    // MARK: Reading

    func refresh() async {
        guard !isDemo else { return }
        let asker = player()
        if asker != owner { begin(for: asker) }
        guard let client = try? makeClient?() else { return }
        let pickedUpBefore = timesPickedUp
        async let dropped = try? client.pile()
        if let read = try? await client.journey(), asker == player() { accept(read) }
        // One asked for before a pile was picked up would put it back.
        if let read = await dropped, timesPickedUp == pickedUpBefore, asker == player() { fallen = read }
    }

    /// The region itself, as the server keeps it: what the 3D road is drawn from.
    func land(_ key: JourneyRegionDocumentKey) async throws -> WorldRegion {
        // With no server to ask, the first region is the only one there is.
        if isDemo { return .lowlands }
        let client = try client()
        return try await documents.region(key, of: player()) { try await client.regionDocument() }
    }

    /// What lies on the road from lost fights, for the plate on the map.
    var pile: JourneyPile? {
        state.flatMap { JourneyPile(in: fallen, regionID: region.id, position: $0.position) }
    }

    /// Somebody else has signed in on this phone: the last player's place, what
    /// they had left to spend and what they dropped say nothing about theirs.
    private func begin(for player: String) {
        owner = player
        pendingStore = makePendingStore(player)
        (state, displayedLeg, phase) = (nil, 0, .idle)
        (queue, noticeAfterWalk, fallen) = ([], nil, nil)
        region = firstRegion
    }

    private func accept(_ read: JourneyStatePayload) {
        guard JourneySpender.isCurrent(read, comparedWith: state) else { return }
        if let opened = follow(read) { noticeAfterWalk = opened }
        if let pending = pendingStore.pendingSpend, JourneySpendOrdinal.hasLanded(pending, in: read) {
            pendingStore.pendingSpend = nil
        }
        guard phase == .idle else { return }
        stand(at: read.position)
        if let notice = noticeAfterWalk {
            noticeAfterWalk = nil
            phase = .notice(notice)
        }
    }

    /// Takes `read` as where things stand, and says so when it is on a road a
    /// beaten boss has opened since the last. The traveller is at its entrance,
    /// and what was left of the old road's walk has ended with it.
    private func follow(_ read: JourneyStatePayload) -> String? {
        let last = state == nil ? nil : region
        state = read
        region = WorldMapRegion(opened: read) ?? firstRegion
        guard let last, last.id != region.id else { return nil }
        queue = []
        stand(at: read.position)
        return JourneyWalkCopy.regionOpened(region, after: last, movePointsPerLeg: read.movePointsPerLeg)
    }

    /// Puts the traveller somewhere without walking them there.
    private func stand(at leg: Int) {
        var cut = Transaction()
        cut.disablesAnimations = true
        withTransaction(cut) { displayedLeg = leg }
    }

    /// What the pile's card says besides, where regions end for good.
    var pileWarning: String? {
        guard state?.archive != nil else { return nil }
        return JourneyPileCopy.lostWithTheRoad(boss: title(ofLeg: region.legCount - 1))
    }

    // MARK: Walking

    /// A tap decided on a stale read (nothing loaded yet, or Move Points
    /// earned since) reads again before it answers.
    func tap(_ node: WorldMapNode) async {
        if player() != owner { await refresh() }
        guard phase == .idle else { return }
        var decision = state.map { JourneyWalkPlanner.decide(tapped: node, state: $0, region: region) }
        if JourneySpender.wantsFreshRead(decision), !isDemo {
            phase = .reading
            await refresh()
            phase = .idle
            decision = state.map { JourneyWalkPlanner.decide(tapped: node, state: $0, region: region) }
        }
        switch decision {
        case nil:
            phase = .notice(JourneyWalkCopy.notLoaded)
        case .walk(let plan):
            phase = .confirming(plan)
        case .cannotAfford(let plan, let affordableLegs):
            phase = .notice(JourneyWalkCopy.cannotAfford(
                affordableLegs: affordableLegs, destination: title(of: plan.destination)
            ))
        case .notAhead, .notRevealed:
            break
        }
    }

    func cancel() {
        switch phase {
        case .confirming, .notice, .failed:
            phase = .idle
            if let state { stand(at: state.position) }
        default:
            break
        }
    }

    func retry() {
        guard case .failed(let plan, _) = phase else { return }
        phase = .confirming(plan)
    }

    func confirm() async {
        // Agreed to by somebody who has since signed out.
        guard player() == owner else { return await refresh() }
        guard case .confirming(let plan) = phase, let state else { return }
        phase = .spending(plan)
        if isDemo {
            self.state = JourneyStatePayload(
                balance: state.balance - plan.legs, position: plan.toLeg, regionID: state.regionID,
                spendable: max(0, state.spendable - plan.legs), lastSpendOrdinal: (state.lastSpendOrdinal ?? 0) + 1,
                movePointsPerLeg: state.movePointsPerLeg
            )
            await walk(JourneyArrivalSteps.passThrough(from: plan.fromLeg, to: plan.toLeg, region: region))
            return
        }
        let client: SkillsAPIClient
        do {
            client = try self.client()
        } catch {
            phase = .failed(plan, message(for: error))
            return
        }
        let walker = owner
        let outcome = await JourneySpender.walk(
            plan, state: state, region: region, store: pendingStore,
            send: { try await client.spendJourney($0) },
            read: { try await client.journey() }
        )
        guard walker == owner else { return }
        switch outcome {
        case .walked(let after, let steps):
            self.state = after
            await walk(steps)
        case .cannotAfford(let fresh):
            if let fresh { accept(fresh) }
            phase = .notice(JourneyWalkCopy.cannotAfford(
                affordableLegs: max(0, fresh?.spendable ?? 0), destination: title(of: plan.destination)
            ))
        case .refused:
            phase = .notice(JourneyWalkCopy.refused)
        case .alreadySettled(let landed, let after, let steps):
            let opened = follow(after)
            await walk(steps, then: opened ?? (landed ? JourneyWalkCopy.landedEarlier : JourneyWalkCopy.movedOn))
        case .olderServer:
            phase = .notice(JourneyWalkCopy.olderServer)
        case .unanswered(let error):
            phase = .failed(plan, message(for: error))
        }
    }

    // MARK: Arrivals

    func acknowledgeNotice() async {
        guard case .arrival(let step) = phase, case .notice = step.show else { return }
        await continueWalk()
    }

    /// The encounter card the walk stopped for has closed, by Walk On, a
    /// fight's ending, or a failure to open it. A traveller knocked out there
    /// is back at a campfire, so the rest of the walk is not walked.
    func encounterClosed(knockedOut: Bool = false) async {
        guard let waiting = waitingEncounter else { return }
        guard knockedOut else { return await continueWalk() }
        let end = walkEnd ?? waiting.leg
        queue = []
        noticeAfterWalk = nil
        phase = .idle
        // Still at the walk's end, the state is from before the fall: the
        // avatar stays where it fell until a read says where it woke.
        if let state, state.position != end { stand(at: state.position) }
    }

    /// Where the walk now stopped at an encounter was paid to go.
    var walkEnd: Int? { waitingEncounter.map { queue.last?.leg ?? $0.leg } }

    struct WaitingEncounter: Equatable {
        let speciesID: String
        let leg: Int
    }

    var waitingEncounter: WaitingEncounter? {
        guard case .arrival(let step) = phase, case .encounter(let speciesID) = step.show else { return nil }
        return WaitingEncounter(speciesID: speciesID, leg: step.leg)
    }

    // MARK: What was dropped

    func openPile() {
        guard phase == .idle, let pile else { return }
        phase = .pile(pile, failure: nil)
    }

    func leavePile() async {
        guard case .pile = phase else { return }
        await continueWalk()
    }

    /// The server takes each pile once, so a retry after a lost answer finds
    /// nothing left and the things already in the inventory.
    func pickUpPile() async {
        // Asked for by somebody who has since signed out.
        guard player() == owner else { return await refresh() }
        guard case .pile(let pile, _) = phase, pile.isInReach else { return }
        phase = .pickingUp(pile)
        let walker = owner
        do {
            let client = try client()
            _ = try await client.recoverPile()
            guard walker == owner else { return }
            timesPickedUp += 1
            let left = try? await client.pile()
            guard walker == owner else { return }
            // Only what is still ahead is left. A read that fails keeps that much.
            fallen = left ?? fallen?.leaving(regionID: region.id, reachedBy: state?.position ?? 0)
            await continueWalk()
        } catch {
            guard walker == owner else { return }
            let writeKeyMissing = (error as? SkillsAPIError) == .writeNotConfigured
            phase = .pile(pile, failure: writeKeyMissing ? JourneyPileCopy.writeKey : JourneyPileCopy.failed)
        }
    }

    // MARK: At a campfire

    /// The campfire the traveller stands at, for the plate on the map.
    var camp: Int? {
        guard let leg = state?.position, leg == displayedLeg, region.node(atLegIndex: leg)?.kind == .campfire else { return nil }
        return leg
    }

    func openCamp() {
        guard phase == .idle, let camp else { return }
        phase = .camp(leg: camp)
    }

    func leaveCamp() async {
        guard case .camp = phase else { return }
        await continueWalk()
    }

    private func walk(_ steps: [JourneyArrivalStep], then closingNotice: String? = nil) async {
        queue = JourneyArrivalSteps.stopping(steps, atPileIn: fallen, regionID: region.id)
        noticeAfterWalk = closingNotice
        await continueWalk()
    }

    private func continueWalk() async {
        let walker = owner
        while !queue.isEmpty {
            let step = queue.removeFirst()
            phase = .walking
            if displayedLeg != step.leg {
                displayedLeg = step.leg
                try? await Task.sleep(for: Self.stepPause)
                // Legs with nothing on them are walked as one.
                if step.show != nil || queue.isEmpty {
                    for _ in 0..<Self.longestWalk where walker == owner && hasArrived?(step.leg) == false {
                        try? await Task.sleep(for: .milliseconds(300))
                    }
                }
                // The next player must not meet what this one was walking to.
                guard walker == owner else { return }
            }
            if case .pile(let pile) = step.show {
                phase = .pile(pile, failure: nil)
                return
            }
            if step.show == .camp {
                phase = .camp(leg: step.leg)
                return
            }
            if step.show != nil {
                phase = .arrival(step)
                return
            }
        }
        phase = .idle
        if let state { stand(at: state.position) }
        if let notice = noticeAfterWalk {
            noticeAfterWalk = nil
            phase = .notice(notice)
        }
    }

    // MARK: Helpers

    func title(of node: WorldMapNode) -> String {
        ParchmentMapProjection(region: region, avatarLegIndex: displayedLeg).title(for: node)
    }

    func title(ofLeg leg: Int) -> String {
        region.node(atLegIndex: leg).map(title(of:)) ?? region.name
    }

    private func client() throws -> SkillsAPIClient {
        guard let makeClient else { throw SkillsAPIError.notConfigured }
        return try makeClient()
    }

    private func message(for error: Error) -> String {
        switch error as? SkillsAPIError {
        case .writeNotConfigured: JourneyWalkCopy.writeKey
        case .transport: JourneyWalkCopy.unreachable
        default: JourneyWalkCopy.failed
        }
    }
}

/// The demo journey records nothing, so it keeps nothing either.
private final class MemoryJourneyPendingSpendStore: JourneyPendingSpendStore {
    var pendingSpend: JourneyPendingSpend?
}
