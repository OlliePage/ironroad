import Foundation
import IronroadCore
import Observation

/// What a result's page needs to show its box and to open it.
struct WatchBoxRequests {
    var identity: @MainActor () -> ReadRequestIdentity
    /// The server's list of boxes, read with the Watch's own key.
    var list: @MainActor () async throws -> WorkoutLogDrops
    /// Opens one through the iPhone: the Watch never holds the app write key (binding decision 7).
    var open: @MainActor (_ dropID: String) async throws -> OpenDropsResponse
    /// Runs after each opening, because the Watch's inventory has changed.
    var opened: @MainActor () async -> Void

    static let none = WatchBoxRequests(identity: { .init(scope: "", configurationVersion: 0) }, list: { .none },
                                       open: { _ in throw DropRelayFailure.phoneAway }, opened: {})
}

/// A workout's result beside what is known of its box. The result keeps the words it was stored with,
/// which say that its loot box or clue casket waits, so only the server's list or an opening made here
/// can say that it is open.
struct WatchResultBox {
    enum Button { case openBox, inventory, stored }

    let outcome: WorkoutOutcomePayload
    /// Nil when the workout brought none.
    let reveal: SealedRewardReveal?
    var newItemIDs: Set<String> = []

    init(outcome: WorkoutOutcomePayload, drops: WorkoutLogDrops, opening: SealedRewardReveal? = nil) {
        self.outcome = outcome
        reveal = (opening ?? SealedRewardReveal(reward: outcome.reward))?.asListed(in: drops)
    }

    var words: WorkoutOutcomePresentationPayload {
        if case .opened? = reveal?.state { return outcome.presentation.withRewardOpened }
        return outcome.presentation
    }

    /// The box comes first whatever the result leads with, as on the iPhone.
    var button: Button {
        guard let reveal else { return .stored }
        if RewardScreenFlow.resultAction(for: reveal) == .continueToReward { return .openBox }
        return outcome.presentation.actionIdentifier == .openLoot ? .inventory : .stored
    }

    var buttonTitle: String {
        guard button == .openBox, let reveal else { return words.actionTitle }
        return SealedRewardRevealCopy.openTitle(reveal.casket)
    }
}

/// The box of the result on show, and opening it.
@MainActor
@Observable
final class WatchResultBoxStore {
    private var drops = WorkoutLogDrops.none
    private var opening: SealedRewardOpening?
    @ObservationIgnored private let requests: WatchBoxRequests

    init(requests: WatchBoxRequests) { self.requests = requests }

    func box(for outcome: WorkoutOutcomePayload) -> WatchResultBox {
        var box = WatchResultBox(outcome: outcome, drops: drops, opening: opening?.reveal)
        box.newItemIDs = opening?.newItemIDs ?? []
        return box
    }

    /// The player may open the box on the iPhone with this page still on show.
    func refresh() async {
        guard let list = try? await requests.list() else { return }
        drops = list
    }

    /// Answers a tap on the box. Returns nil and asks for nothing while it is opening or open.
    @discardableResult
    func open(_ outcome: WorkoutOutcomePayload, isOnScreen: @escaping @MainActor () -> Bool,
              play: @escaping @MainActor (WatchOutcomeHaptic) -> Void) -> Task<Void, Never>? {
        guard let reveal = box(for: outcome).reveal, reveal.isShut else { return nil }
        let opening = opening ?? SealedRewardOpening(reveal)
        self.opening = opening
        return opening.open(
            connection: requests.identity,
            request: requests.open,
            failureMessage: { error in
                // After a lost answer the box may be open, so nothing has been refused.
                if isOnScreen(), (error as? DropRelayFailure ?? .unconfirmed) != .unconfirmed { play(.refused) }
                return SealedRewardRevealCopy.watchFailure(error)
            },
            newItems: { response, _ in WorkoutLogDrops.firstFinds(in: response, requestedWorkoutID: reveal.dropID) },
            isOnScreen: isOnScreen,
            celebrate: { play(WatchOutcomeHaptic($0)) },
            opened: requests.opened,
            // If only the answer was lost, the list shows the box open without another tap.
            refreshItemLog: refresh)
    }

    /// The page has gone, or the wrist is down: an answer still on its way is shown, but not celebrated.
    func leave() { opening?.leave() }
}
