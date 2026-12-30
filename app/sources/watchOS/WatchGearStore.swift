import Combine
import Foundation
import IronroadCore

/// Putting gear on, taking it off and drinking from the Watch. One at a time,
/// and never kept to be sent later: what is on when lifts arrive is what counts,
/// so a change that went out hours after the tap could undo a newer one.
///
/// It outlives the pages, so a page opened again shows what is still under way.
@MainActor
final class WatchGearStore: ObservableObject {
    /// Something with a page of its own. The Barbell has a record and a route
    /// apart from the bag's.
    enum Piece: Hashable { case barbell(copyID: String), bag(ItemID) }

    /// What a piece's one button does now.
    enum Offer: Equatable {
        case wieldBarbell(EquipmentItemID, EquipmentSlot, copyID: String)
        case takeOffBarbell(EquipmentSlot)
        case wear(ItemID, WornSlot)
        case takeOff(WornSlot)
        case drink(ItemID)

        var title: String {
            switch self {
            case .wieldBarbell(let itemID, _, _):
                BagWearAction.verb(for: ItemID(rawValue: itemID.rawValue)) ?? WatchGearCopy.wear
            case .wear(let itemID, _): BagWearAction.verb(for: itemID) ?? WatchGearCopy.wear
            case .takeOffBarbell, .takeOff: WatchGearCopy.takeOff
            case .drink: ItemDrinking.menuVerb
            }
        }
        /// Whether it changes what is worn, which a drink does not.
        var changesKit: Bool { if case .drink = self { false } else { true } }
    }

    /// Until what is worn has been read again, and not only until the answer.
    @Published private(set) var sending: Piece?
    /// What the last try said, until the page is left.
    @Published private var notes: [Piece: String] = [:]
    /// Tries that got no answer and may have landed all the same.
    @Published private var unanswered: [Piece: (offer: Offer, sentAt: Date)] = [:]
    private var drinks = BagDrinkPendingRequests()
    private var generation = 0
    private var scope: String
    private let settings: ConnectionSettings
    private let actions: WatchActions
    private let equipment: WatchEquipmentReadModel
    private let bag: WatchBagReadModel
    private let now: () -> Date
    private var observations: Set<AnyCancellable> = []

    init(settings: ConnectionSettings, actions: WatchActions, equipment: WatchEquipmentReadModel,
         bag: WatchBagReadModel, now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.actions = actions
        self.equipment = equipment
        self.bag = bag
        self.now = now
        scope = ReadRequestIdentity.current(settings).scope
        settings.$configurationVersion.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.matchAccount() } }
            .store(in: &observations)
        // After the reads have changed, not as they do: any of them may be the
        // one that shows what a lost answer would have said.
        equipment.objectWillChange.merge(with: bag.objectWillChange).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.readsDidChange() } }
            .store(in: &observations)
    }

    /// Nil for a piece that is not held, or has nothing to be done with it.
    func offer(for piece: Piece) -> Offer? {
        switch piece {
        case .barbell(let copyID):
            guard let owned = equipment.item(copyID: copyID) else { return nil }
            if owned.isEquipped { return .takeOffBarbell(owned.item.slot) }
            return isBroken(piece) ? nil : .wieldBarbell(owned.item.id, owned.item.slot, copyID: owned.copyID)
        case .bag(let itemID):
            if let slot = bag.worn.first(where: { $0.value == itemID })?.key { return .takeOff(slot) }
            guard (bag.quantity(for: itemID) ?? 0) > 0, !isBroken(piece) else { return nil }
            if case .wear(let slot)? = BagWearAction.action(for: itemID) { return .wear(itemID, slot) }
            return BagDrinkPresentation.actions(for: itemID, mixingAvailable: bag.mixingAvailable).contains(.drink)
                ? .drink(itemID) : nil
        }
    }

    func smithPiece(_ itemID: ItemID) -> SmithGear? { bag.smithPiece(itemID) }

    /// What a held piece has left. Nil for a thing that never wears out.
    func left(for piece: Piece) -> Int? {
        switch piece {
        case .barbell(let copyID): equipment.item(copyID: copyID).flatMap { bag.gearLeft(ItemID(rawValue: $0.item.id.rawValue)) }
        case .bag(let itemID): bag.gearLeft(itemID)
        }
    }

    /// Broken, it cannot be put on. The iPhone repairs it, for a Watch's key spends no Kinetics.
    private func isBroken(_ piece: Piece) -> Bool { left(for: piece) == 0 }

    /// What to say under the button. A drink says that one is already waiting.
    func note(for piece: Piece) -> String? {
        if isBroken(piece) { return bag.repairsStopped ? GearWearCopy.brokenAndStopped : GearWearCopy.repairOnPhone }
        if let note = notes[piece] { return note }
        if unanswered[piece] != nil { return WatchActionCopy.unanswered }
        guard case .bag(let itemID) = piece, ItemDrinking.message(for: itemID) != nil else { return nil }
        return ItemDrinking.waitingMessage(for: bag.waitingDrinks)
    }

    /// The page has been left, so what it said has been read.
    func forget(_ piece: Piece) { notes[piece] = nil }

    /// Does what the button offers, and reads again what it can have changed.
    /// Whether it was done; nil when there is nothing to say about it.
    @discardableResult
    func act(on piece: Piece) async -> Bool? {
        matchAccount()
        settleLanded()
        guard sending == nil, let offer = offer(for: piece) else { return nil }
        let owner = generation, sentAt = now(), isRetry = unanswered[piece] != nil
        sending = piece
        notes[piece] = nil
        defer { if owner == generation { sending = nil } }
        let ending = await send(offer)
        guard owner == generation else { return nil }
        switch ending {
        case .done(let sentence):
            unanswered[piece] = nil
            await reread(after: offer)
            guard owner == generation else { return nil }
            notes[piece] = sentence
            return true
        case .refused(let sentence):
            unanswered[piece] = nil
            notes[piece] = sentence
            // It broke since the bag was last read.
            if sentence == GearWearCopy.repairOnPhone { await reread(after: offer) }
            return false
        case .notSent(let reason):
            notes[piece] = WatchActionCopy.message(for: reason, isRetry: isRetry)
            // An earlier try may have landed. The player need not wait to hear that this one did not.
            Task { await reread(after: offer) }
            return false
        case .unanswered:
            unanswered[piece] = (offer, sentAt)
            await reread(after: offer)
            guard owner == generation else { return nil }
            settleLanded()
            return unanswered[piece] == nil
        case .superseded:
            matchAccount()
            return nil
        }
    }

    // MARK: - One try

    private enum Ending {
        /// With the server's sentence about it, when it has one.
        case done(String?), refused(String), notSent(WatchNotSent), unanswered, superseded

        init<Value>(_ result: WatchActionResult<Value, String>) {
            self = switch result {
            case .done: .done(nil)
            case .refused(let sentence): .refused(sentence)
            case .notSent(let reason): .notSent(reason)
            case .unanswered: .unanswered
            case .superseded: .superseded
            }
        }
    }

    private func send(_ offer: Offer) async -> Ending {
        switch offer {
        case .wieldBarbell(let itemID, let slot, let copyID):
            .init(await actions.wearBarbell(slot: slot, itemID: itemID, copyID: copyID))
        case .takeOffBarbell(let slot):
            // Nothing in the bag's own list of slots can take it off.
            .init(await actions.wearBarbell(slot: slot, itemID: nil, copyID: nil))
        case .wear(let itemID, let slot): .init(await actions.wear(itemID: itemID.rawValue, slot: slot))
        case .takeOff(let slot): .init(await actions.wear(itemID: nil, slot: slot))
        case .drink(let itemID): await drink(itemID)
        }
    }

    /// The same drink goes out under the same ID until something settles it, so
    /// that trying again never drinks a second one.
    private func drink(_ itemID: ItemID) async -> Ending {
        let request = drinks.request(for: itemID)
        let answer: BagDrinkPresentation.Answer
        switch await actions.drink(request) {
        case .done(let reply): answer = .reply(reply)
        case .refused(let sentence): answer = .refusal(sentence)
        case .unanswered: answer = .lost
        case .notSent(let reason): return .notSent(reason)
        case .superseded: return .superseded
        }
        switch BagDrinkPresentation.outcome(of: request, answer) {
        case .drunk(_, let notice):
            drinks.settle(request)
            return .done(notice)
        case .refused(let notice):
            drinks.settle(request)
            return .refused(notice)
        case .unconfirmed:
            return .unanswered
        }
    }

    /// Asked directly, as `WatchWorkoutHub.reread` does and for its reason. A
    /// weapon from the bag takes the Barbell off and the other way round, which
    /// neither answer says of the other, so both are read.
    private func reread(after offer: Offer) async {
        guard offer.changesKit else { return await bag.refresh() }
        async let gear: Void = equipment.refresh()
        async let stacks: Void = bag.refresh()
        _ = await (gear, stacks)
    }

    // MARK: - What the reads show

    private func readsDidChange() {
        // While one is being sent, `act` looks for itself once it has read again.
        if sending == nil { settleLanded() }
        objectWillChange.send()
    }

    private func settleLanded() {
        for (piece, last) in unanswered where hasLanded(last.offer, on: piece, since: last.sentAt) {
            unanswered[piece] = nil
            notes[piece] = nil
            if case .drink(let itemID) = last.offer { drinks.settle(waiting: [itemID]) }
        }
    }

    private func hasLanded(_ tried: Offer, on piece: Piece, since sentAt: Date) -> Bool {
        // Only a bag asked for since then can say that this is the drink waiting, or that none is
        // left to drink: its boost may be used up already, and there is no button to tap any more.
        if case .drink(let itemID) = tried {
            return bag.hasAnswered(since: sentAt)
                && (bag.waitingDrinks.contains(itemID) || (bag.quantity(for: itemID) ?? 0) == 0)
        }
        // The button offers the way back, so what it offered has been done.
        return offer(for: piece) != tried
    }

    /// Nothing here is about another account than the one now connected.
    private func matchAccount() {
        let current = ReadRequestIdentity.current(settings).scope
        guard current != scope else { return }
        scope = current
        generation &+= 1
        sending = nil
        notes = [:]
        unanswered = [:]
        drinks = .init()
    }
}
