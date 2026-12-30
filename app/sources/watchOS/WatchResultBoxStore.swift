import IronroadCore
import Observation

/// What the boxes need from the rest of the app.
struct WatchBoxRequests {
    /// The account being asked. An answer for another one is dropped whole.
    var account: @MainActor () -> String
    /// The server's list of boxes.
    var list: @MainActor () async throws -> WorkoutLogDrops
    var open: @MainActor (_ dropID: String) async -> WatchActionResult<OpenDropsResponse, BoxRefusal>
    /// Reads again what an opening changes: the bag and the results.
    var reread: @MainActor () async -> Void
}

/// A workout's result beside what is known of its box. The result keeps the words it was stored with,
/// which say that its loot box or clue casket waits, so only the server's list or an opening made here
/// can say that it is open. Without either, its words say neither.
struct WatchResultBox {
    enum Button { case openBox, inventory, stored }

    let outcome: WorkoutOutcomePayload
    /// Nil when the workout brought none.
    let reveal: SealedRewardReveal?
    /// Whether the server lists it as shut.
    private let isKnownShut: Bool

    init(outcome: WorkoutOutcomePayload, drops: WorkoutLogDrops, opening: SealedRewardReveal? = nil, isKnownShut: Bool = false) {
        self.outcome = outcome
        reveal = (opening ?? SealedRewardReveal(reward: outcome.reward))?.asListed(in: drops)
        self.isKnownShut = isKnownShut
    }

    /// What was in it. Nil until it is open: the list names the items of a shut box too.
    var opened: OpenedWorkoutDrop? {
        guard case .opened(let opened)? = reveal?.state else { return nil }
        return opened
    }

    var words: WorkoutOutcomePresentationPayload {
        if opened != nil { return outcome.presentation.withRewardOpened }
        return isKnownShut ? outcome.presentation : outcome.presentation.withRewardUnknown
    }

    /// The box comes first whatever the result leads with, as on the iPhone.
    var button: Button {
        if RewardScreenFlow.resultAction(for: reveal) == .continueToReward { return .openBox }
        return reveal != nil && outcome.presentation.actionIdentifier == .openLoot ? .inventory : .stored
    }

    var buttonTitle: String {
        guard button == .openBox, let reveal else { return words.actionTitle }
        return SealedRewardRevealCopy.openTitle(reveal.casket)
    }
}

/// Every loot box and clue casket this Watch has seen since it started, and opening them. The hub keeps
/// it, so an opening outlives the page it was asked from. Nothing is kept beyond that: what the player
/// missed is in the server's list, and a second opening answers with the same items.
@MainActor
@Observable
final class WatchResultBoxStore {
    private var drops = WorkoutLogDrops.none
    /// False until the list has been read, and again once a later reading fails: it may have changed since.
    private var knowsTheList = false
    private var openings: [String: SealedRewardOpening] = [:]
    /// Boxes asked for without an answer, so that no later sentence says that nothing was sent.
    @ObservationIgnored private var unanswered: Set<String> = []
    /// Boxes the server would not open at the last try, which has therefore changed nothing.
    @ObservationIgnored private var refused: Set<String> = []
    @ObservationIgnored private var reading = 0
    @ObservationIgnored private var account: String
    @ObservationIgnored private let requests: WatchBoxRequests

    init(requests: WatchBoxRequests) {
        self.requests = requests
        account = requests.account()
    }

    // MARK: - What to show

    func box(for outcome: WorkoutOutcomePayload) -> WatchResultBox {
        let dropID = SealedRewardReveal(reward: outcome.reward)?.dropID
        return WatchResultBox(outcome: outcome, drops: drops, opening: dropID.flatMap { openings[$0]?.reveal },
                              isKnownShut: dropID.map(isKnownShut) ?? false)
    }

    /// `box` as it stands now.
    func current(_ box: SealedRewardReveal) -> SealedRewardReveal {
        (openings[box.dropID]?.reveal ?? box).asListed(in: drops)
    }

    /// Only the player who watched this opening gets the rise animation.
    func isFresh(_ dropID: String) -> Bool { openings[dropID]?.freshOpenID == dropID }

    /// The first finds among the items of a box opened here.
    func newItemIDs(in dropID: String) -> Set<String> { openings[dropID]?.newItemIDs ?? [] }

    /// Whether the server lists it as shut. Without a list nobody knows.
    func isKnownShut(_ dropID: String) -> Bool { knowsTheList && drops.isUnopened(dropID) }

    /// The next box waiting on an entry of History: its own, then those of the activities kept inside it.
    func next(on entryID: String) -> String? { drops.unopened(for: entryID)?.workoutID }

    // MARK: - Reading and opening

    /// The player may open a box on the iPhone meanwhile, so every page with one asks again when it comes
    /// into view.
    func refresh() async {
        reading &+= 1
        let own = reading, asked = requests.account()
        let list = try? await requests.list()
        guard own == reading, asked == requests.account() else { return }
        knowsTheList = list != nil
        guard var list else { return }
        // This reading may have begun before an opening that has been answered since.
        for (dropID, opening) in openings {
            if case .opened = opening.reveal.state { list.markOpened(dropID) }
        }
        drops = list
    }

    /// Answers a tap on a box. Returns nil and asks for nothing while it is opening or open.
    @discardableResult
    func open(_ box: SealedRewardReveal, isOnScreen: @escaping @MainActor () -> Bool,
              play: @escaping @MainActor (WatchOutcomeHaptic) -> Void) -> Task<Void, Never>? {
        let shown = current(box), dropID = box.dropID
        guard shown.isShut else { return nil }
        let opening = openings[dropID] ?? SealedRewardOpening(shown)
        openings[dropID] = opening
        refused.remove(dropID)
        return opening.open(
            connection: requests.account,
            request: ask,
            failureMessage: { error in
                guard let error = error as? NotOpened else { return WatchActionCopy.unanswered }
                // Without an answer nothing has been turned down: the box may be open.
                if error.changedNothing, isOnScreen() { play(.refused) }
                return error.message
            },
            newItems: { response, _ in WorkoutLogDrops.firstFinds(in: response, requestedWorkoutID: dropID) },
            isOnScreen: isOnScreen,
            celebrate: { play(WatchOutcomeHaptic($0)) },
            opened: { self.drops.markOpened(dropID) },
            refreshItemLog: {
                // Whatever came of it. If only the answer was lost, the list shows the box open without
                // another tap.
                async let list: Void = self.refresh()
                if !self.refused.contains(dropID) { await self.requests.reread() }
                await list
            })
    }

    /// The wrist is down: an answer still on its way is shown, but not celebrated.
    func leave(_ dropID: String) { openings[dropID]?.leave() }

    /// The page has gone, and with it the reason a try failed. That may no longer be so on the next visit.
    func close(_ dropID: String) {
        leave(dropID)
        if case .failed? = openings[dropID]?.reveal.state { openings[dropID] = nil }
    }

    /// Another account has other boxes. The same one, connected again, loses nothing.
    func accountMayHaveChanged() {
        guard account != requests.account() else { return }
        account = requests.account()
        reading &+= 1
        drops = .none
        knowsTheList = false
        openings = [:]
        unanswered = []
        refused = []
    }

    private struct NotOpened: Error {
        let message: String
        /// Whether that is known of this try.
        let changedNothing: Bool
    }

    private func ask(for dropID: String) async throws -> OpenDropsResponse {
        switch await requests.open(dropID) {
        case .done(let response):
            unanswered.remove(dropID)
            return response
        case .refused(let refusal):
            unanswered.remove(dropID)
            refused.insert(dropID)
            throw NotOpened(message: WatchActionCopy.message(for: refusal), changedNothing: true)
        case .notSent(let reason):
            let message = WatchActionCopy.message(for: reason, isRetry: unanswered.contains(dropID))
            throw NotOpened(message: message, changedNothing: true)
        case .unanswered:
            unanswered.insert(dropID)
            throw NotOpened(message: WatchActionCopy.unanswered, changedNothing: false)
        case .superseded:
            throw CancellationError()
        }
    }
}
