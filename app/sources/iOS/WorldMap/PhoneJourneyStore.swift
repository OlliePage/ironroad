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
    /// Where a fight the server still holds open is brought up. It comes before
    /// anything else on the road.
    var fight: PhoneFightCoordinator?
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
    /// From a walk's first leg until its last, stops included.
    private var isOnAWalk = false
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

    /// Reads the road again, and brings up what must be faced on it before
    /// anything else: a fight still open, one lost by leaving it, or a walk not
    /// all shown.
    func refresh() async {
        guard await read() else { return }
        if await !faceOpenFight(), !faceLostFight() { await tellUntoldWalk() }
    }

    /// Whether the server answered.
    @discardableResult
    private func read() async -> Bool {
        guard !isDemo else { return false }
        let asker = player()
        if asker != owner { begin(for: asker) }
        guard let client = try? makeClient?() else { return false }
        let pickedUpBefore = timesPickedUp
        async let dropped = try? client.pile()
        let journey = try? await client.journey()
        let pile = await dropped
        guard asker == player() else { return false }
        // One asked for before a pile was picked up would put it back.
        if let pile, timesPickedUp == pickedUpBefore { fallen = pile }
        guard let journey else { return false }
        accept(journey)
        return true
    }

    /// Nobody walks on while a fight is open: every way forward leads back to it.
    private func faceOpenFight() async -> Bool {
        guard let open = state?.openFight else { return false }
        await fight?.resume(open)
        return true
    }

    /// A fight lost by leaving it open has its ending like any other, once.
    private func faceLostFight() -> Bool {
        guard let lost = state?.lostFight, lost.result.fightID != pendingStore.toldLostFight,
              fight?.show(lost) == true else { return false }
        if waitingEncounter != nil { endWalk() }
        return true
    }

    /// A walk whose answer was lost, or that the app was closed in, is walked
    /// now, so that what waits on it is still met.
    private func tellUntoldWalk() async {
        guard let untold = pendingStore.untoldWalk, let state, state.openFight == nil,
              fight.map({ $0.phase == .idle }) ?? true else { return }
        switch phase {
        case .idle, .confirming, .failed: break
        default: return
        }
        let steps = untold.steps(in: state, region: region)
        guard !steps.isEmpty else {
            pendingStore.untoldWalk = nil
            return
        }
        stand(at: untold.fromLeg)
        await walk(steps)
    }

    /// Where the avatar stands when it is not walking: at the fight it has not
    /// finished, and otherwise where the walks have brought it.
    private var restingLeg: Int? { state.map { $0.openFight?.leg ?? $0.position } }

    /// The region itself, as the server keeps it: what the 3D road is drawn from.
    func land(_ key: JourneyRegionDocumentKey) async throws -> WorldRegion {
        // With no server to ask, the first region is the only one there is.
        if isDemo { return .lowlands }
        let client = try client()
        return try await documents.region(key, of: player()) { try await client.regionDocument() }
    }

    /// What lies on the road from the last lost fight, for the plate on the map.
    var pile: JourneyPile? {
        state.flatMap { JourneyPile(in: fallen, regionID: region.id, position: $0.position) }
    }

    /// Somebody else has signed in on this phone: the last player's place, what
    /// they had left to spend and what they dropped say nothing about theirs.
    private func begin(for player: String) {
        owner = player
        pendingStore = makePendingStore(player)
        (state, displayedLeg, phase) = (nil, 0, .idle)
        (queue, noticeAfterWalk, fallen, isOnAWalk) = ([], nil, nil, false)
        region = firstRegion
        fight?.leave()
    }

    private func accept(_ read: JourneyStatePayload) {
        guard JourneySpender.isCurrent(read, comparedWith: state) else { return }
        if let opened = follow(read) { noticeAfterWalk = opened }
        if let pending = pendingStore.pendingSpend, JourneySpendOrdinal.hasLanded(pending, in: read) {
            pendingStore.pendingSpend = nil
            if let landed = JourneyUntoldWalk(pending, landedIn: read) { pendingStore.untoldWalk = landed }
        }
        // What has been fought is not met again when the walk goes on.
        if let fought = read.openFight?.leg ?? (fight?.isInFight == true ? waitingEncounter?.leg : nil) {
            pendingStore.untoldWalk = pendingStore.untoldWalk?.walked(to: fought)
        }
        if read.openFight != nil {
            switch phase {
            case .confirming, .failed: phase = .idle
            default: break
            }
        }
        if phase == .idle { settle() }
    }

    /// Nothing is under way: the avatar rests, and what the last read had to say
    /// is said, unless a fight comes first.
    private func settle() {
        phase = .idle
        if let restingLeg { stand(at: restingLeg) }
        guard state?.openFight == nil, let notice = noticeAfterWalk else { return }
        noticeAfterWalk = nil
        phase = .notice(notice)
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
    /// `chosen` is the open short cuts to go by, when the way was picked on the chart, and `ways` the way at each fork it decides.
    func tap(_ node: WorldMapNode, taking chosen: Set<String>? = nil, through ways: [String] = []) async {
        if player() != owner { await refresh() }
        guard phase == .idle else { return }
        if await faceOpenFight() { return }
        func decide() -> JourneyTapDecision? {
            state.map { JourneyWalkPlanner.decide(tapped: node, state: $0, region: region, taking: chosen, through: ways) }
        }
        var decision = decide()
        if JourneySpender.wantsFreshRead(decision), !isDemo {
            phase = .reading
            await read()
            settle()
            if await faceOpenFight() { return }
            if faceLostFight() { return }
            await tellUntoldWalk()
            guard phase == .idle else { return }
            decision = decide()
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
        case .divides:
            phase = .notice(JourneyWalkCopy.divides)
        case .notAhead, .notRevealed:
            break
        }
    }

    func cancel() {
        switch phase {
        case .confirming, .notice, .failed:
            phase = .idle
            if let restingLeg { stand(at: restingLeg) }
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
                movePointsPerLeg: state.movePointsPerLeg, regionDocument: state.regionDocument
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
            // The way it took at a fork is the road now.
            region = WorldMapRegion(opened: after) ?? region
            await walk(steps)
        case .cannotAfford(let fresh):
            if let fresh { accept(fresh) }
            phase = .notice(JourneyWalkCopy.cannotAfford(
                affordableLegs: max(0, fresh?.spendable ?? 0), destination: title(of: plan.destination)
            ))
        case .refused:
            phase = .notice(JourneyWalkCopy.refused)
        case .fightOpen(let fresh):
            phase = .idle
            if let fresh { accept(fresh) }
            if await !faceOpenFight() { phase = .notice(JourneyWalkCopy.fightOpen) }
        case .alreadySettled(let landed, let after, let steps):
            let opened = follow(after)
            await walk(steps, then: opened ?? (landed ? JourneyWalkCopy.landedEarlier : JourneyWalkCopy.movedOn))
        case .olderServer:
            phase = .notice(JourneyWalkCopy.olderServer)
        case .unanswered(let error):
            guard pendingStore.pendingSpend == nil else {
                phase = .failed(plan, message(for: error))
                return
            }
            // A read in the meantime has shown that it landed.
            settle()
            await tellUntoldWalk()
        }
    }

    // MARK: Arrivals

    func acknowledgeNotice() async {
        guard case .arrival(let step) = phase, case .notice = step.show else { return }
        await continueWalk()
    }

    /// The fight's card, its ending or its failure has closed, on a walk or not.
    func fightClosed(_ closed: PhoneFightCoordinator.Phase) async {
        if case .ended(_, let result?) = closed, result.leftOpen == true { pendingStore.toldLostFight = result.fightID }
        // One that went wrong may be open on the server all the same. Then the
        // walk waits, and the next tap on the road goes back to the fight.
        if closed.mayHaveLeftAFightOpen, await read() {
            if state?.openFight != nil {
                if waitingEncounter != nil { endWalk() }
                return
            }
            if faceLostFight() { return }
        }
        if closed.isKnockOut { pendingStore.untoldWalk = nil }
        await encounterClosed(knockedOut: closed.isKnockOut)
        if await read() { await tellUntoldWalk() }
    }

    private func endWalk() {
        (queue, noticeAfterWalk, isOnAWalk) = ([], nil, false)
        phase = .idle
        if let restingLeg { stand(at: restingLeg) }
    }

    /// The encounter card the walk stopped for has closed, by Walk On, a
    /// fight's ending, or a failure to open it. A traveller knocked out there
    /// is back at a campfire, so the rest of the walk is not walked.
    func encounterClosed(knockedOut: Bool = false) async {
        guard let waiting = waitingEncounter else { return }
        guard knockedOut else { return await continueWalk() }
        let end = walkEnd ?? waiting.leg
        endWalk()
        // Still at the walk's end, the state is from before the fall: the
        // avatar stays where it fell until a read says where it woke.
        if state?.position == end { stand(at: waiting.leg) }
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
            fallen = left ?? .empty
            await continueWalk()
        } catch {
            guard walker == owner else { return }
            let writeKeyMissing = (error as? SkillsAPIError) == .writeNotConfigured
            phase = .pile(pile, failure: writeKeyMissing ? JourneyPileCopy.writeKey : JourneyPileCopy.failed)
        }
    }

    // MARK: At a campfire

    /// The campfire the traveller stands at, for the plate on the map. Nobody
    /// rests while a fight is open.
    var camp: Int? {
        guard let state, state.openFight == nil, state.position == displayedLeg,
              region.node(atLegIndex: state.position)?.kind == .campfire else { return nil }
        return state.position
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
        isOnAWalk = true
        await continueWalk()
    }

    /// Before each stretch, what of the walk is still to be met, so that an app
    /// closed on the way opens there again.
    private func keepUntoldWalk() {
        guard isOnAWalk else { return }
        guard let next = queue.first(where: \.isEncounter), let end = queue.last?.leg,
              let state, state.position == end, let ordinal = state.lastSpendOrdinal else {
            pendingStore.untoldWalk = nil
            return
        }
        // The stop before it, which a short cut puts further back than one leg.
        let before = queue.last { $0.leg < next.leg }?.leg ?? displayedLeg
        pendingStore.untoldWalk = JourneyUntoldWalk(ordinal: ordinal, fromLeg: before, toLeg: end)
    }

    private func continueWalk() async {
        let walker = owner
        keepUntoldWalk()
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
        isOnAWalk = false
        settle()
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
    var untoldWalk: JourneyUntoldWalk?
    var toldLostFight: Int64?
}
