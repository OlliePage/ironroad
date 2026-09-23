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
    static let pendingSpendKey = "ironroad.journey.pendingSpend"

    @Published private(set) var state: JourneyStatePayload?
    @Published private(set) var displayedLeg: Int
    @Published private(set) var phase: Phase = .idle

    let region: WorldMapRegion
    private let makeClient: (() throws -> SkillsAPIClient)?
    private let defaults: UserDefaults
    private let isDemo: Bool
    private var queue: [JourneyArrivalStep] = []

    convenience init(settings: ConnectionSettings, region: WorldMapRegion = .lowlands, defaults: UserDefaults = .standard) {
        self.init(region: region, defaults: defaults, makeClient: {
            guard let read = settings.configuration else { throw SkillsAPIError.notConfigured }
            let write = settings.writeConfiguration
            return SkillsAPIClient(
                baseURL: read.url, readKey: read.key,
                appWriteKey: write?.url == read.url ? write?.key : nil
            )
        })
    }

    init(region: WorldMapRegion, defaults: UserDefaults, makeClient: @escaping () throws -> SkillsAPIClient) {
        self.region = region
        self.defaults = defaults
        self.makeClient = makeClient
        isDemo = false
        displayedLeg = 0
    }

    private init(demoAt leg: Int, region: WorldMapRegion) {
        self.region = region
        defaults = .standard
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

    private var pending: JourneyPendingSpend? {
        get {
            defaults.data(forKey: Self.pendingSpendKey)
                .flatMap { try? JSONDecoder().decode(JourneyPendingSpend.self, from: $0) }
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Self.pendingSpendKey)
            } else {
                defaults.removeObject(forKey: Self.pendingSpendKey)
            }
        }
    }

    // MARK: Reading

    func refresh() async {
        guard !isDemo, let client = try? makeClient?() else { return }
        guard let read = try? await client.journey() else { return }
        accept(read)
    }

    private func accept(_ read: JourneyStatePayload) {
        state = read
        if let pending, JourneySpendOrdinal.hasLanded(pending, in: read) {
            self.pending = nil
        }
        if phase == .idle { displayedLeg = read.position }
    }

    // MARK: Walking

    func tap(_ node: WorldMapNode) {
        guard phase == .idle else { return }
        guard let state else {
            phase = .notice(JourneyWalkCopy.notLoaded)
            return
        }
        switch JourneyWalkPlanner.decide(tapped: node, state: state, region: region) {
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
        guard let request = JourneySpendOrdinal.request(for: plan, state: state, pending: pending) else {
            phase = .notice(JourneyWalkCopy.olderServer)
            return
        }
        pending = JourneyPendingSpend(ordinal: request.ordinal, toLeg: request.toLeg)
        do {
            let client = try client()
            switch try await client.spendJourney(request) {
            case .spent(let response):
                pending = nil
                self.state = JourneyStatePayload(
                    balance: response.balance, position: response.position, regionID: response.regionID,
                    spendable: response.spendable, respawnLeg: response.respawnLeg, nodeKind: response.nodeKind,
                    recentGathers: state.recentGathers, lastSpendOrdinal: request.ordinal,
                    movePointsPerLeg: state.movePointsPerLeg
                )
                await walk(JourneyArrivalSteps.steps(for: response.arrivals, region: region))
            case .insufficientMovePoints:
                pending = nil
                let read = try? await client.journey()
                if let read { accept(read) }
                phase = .notice(JourneyWalkCopy.cannotAfford(
                    affordableLegs: max(0, read?.spendable ?? 0), destination: title(of: plan.destination)
                ))
            case .refused:
                pending = nil
                phase = .notice(JourneyWalkCopy.refused)
            case .wrongOrdinal:
                // The ordinal was used already: read which way it went.
                let read = try await client.journey()
                let landed = pending.map { JourneySpendOrdinal.hasLanded($0, in: read) } ?? false
                pending = nil
                accept(read)
                phase = .notice(landed ? JourneyWalkCopy.landedEarlier : JourneyWalkCopy.movedOn)
            }
        } catch {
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

    private func walk(_ steps: [JourneyArrivalStep]) async {
        queue = steps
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
