import Foundation
import IronroadCore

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

    let region: WorldMapRegion
    private let makeClient: (() throws -> SkillsAPIClient)?
    /// `ConnectionSettings.accountScope`: whose journey this is now.
    private let player: () -> String
    /// Whose `state` and `pendingStore` are.
    private var owner: String
    private var pendingStore: JourneyPendingSpendStore
    private let makePendingStore: (String) -> JourneyPendingSpendStore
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
            lastSpendOrdinal: 0, movePointsPerLeg: 1
        )
    }

    /// A local journey for UI tests and previews without a server: walking
    /// moves the avatar and records nothing, the demo-fight precedent.
    static func demo(at leg: Int, region: WorldMapRegion = .lowlands) -> PhoneJourneyStore {
        PhoneJourneyStore(demoAt: leg, region: region)
    }

    // MARK: Reading

    func refresh() async {
        guard !isDemo else { return }
        let asker = player()
        if asker != owner { begin(for: asker) }
        guard let client = try? makeClient?(), let read = try? await client.journey(), asker == player() else { return }
        accept(read)
    }

    /// Somebody else has signed in on this phone: the last player's place, and
    /// what they had left to spend, say nothing about theirs.
    private func begin(for player: String) {
        owner = player
        pendingStore = makePendingStore(player)
        (state, displayedLeg, phase) = (nil, 0, .idle)
        (queue, noticeAfterWalk) = ([], nil)
    }

    private func accept(_ read: JourneyStatePayload) {
        guard JourneySpender.isCurrent(read, comparedWith: state) else { return }
        state = read
        if let pending = pendingStore.pendingSpend, JourneySpendOrdinal.hasLanded(pending, in: read) {
            pendingStore.pendingSpend = nil
        }
        if phase == .idle { displayedLeg = read.position }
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
            if let state { displayedLeg = state.position }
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
            self.state = after
            await walk(steps, then: landed ? JourneyWalkCopy.landedEarlier : JourneyWalkCopy.movedOn)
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

    /// The encounter card for the node the walk stopped on has closed, by
    /// Walk On, a fight's ending, or a failure to open it.
    func encounterClosed() async {
        guard case .arrival(let step) = phase, case .encounter = step.show else { return }
        await continueWalk()
    }

    var waitingEncounter: String? {
        guard case .arrival(let step) = phase, case .encounter(let speciesID) = step.show else { return nil }
        return speciesID
    }

    private func walk(_ steps: [JourneyArrivalStep], then closingNotice: String? = nil) async {
        queue = steps
        noticeAfterWalk = closingNotice
        await continueWalk()
    }

    private func continueWalk() async {
        while !queue.isEmpty {
            let step = queue.removeFirst()
            phase = .walking
            displayedLeg = step.leg
            try? await Task.sleep(for: Self.stepPause)
            if step.show != nil {
                phase = .arrival(step)
                return
            }
        }
        phase = .idle
        if let state { displayedLeg = state.position }
        if let notice = noticeAfterWalk {
            noticeAfterWalk = nil
            phase = .notice(notice)
        }
    }

    // MARK: Helpers

    func title(of node: WorldMapNode) -> String {
        ParchmentMapProjection(region: region, avatarLegIndex: displayedLeg).title(for: node)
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
