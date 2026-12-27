import IronroadCore

/// What stands in the iPad's item pane: something in the bag, by the name its
/// slot has, or whatever is worn in one place.
enum KitChoice: Hashable, Sendable {
    case held(String)
    case worn(WornSlot)
}

/// The bag and the body at one moment.
struct KitContents: Equatable, Sendable {
    var slots: [String?] = []
    /// Everything held, with or without a slot of its own.
    var held: Set<String> = []
    /// What is worn, by the name it would have in the bag.
    var worn: [WornSlot: String] = [:]
}

/// Keeps the item pane on the thing the player is looking at while it moves
/// between the bag and the body, or goes.
enum KitSelection {
    /// The coins have nothing to show, and a clue is read or opened only when the player asks.
    static func opensByItself(_ id: String) -> Bool {
        id != InventoryArrangement.currencyID && !ClueScrollBag.isClueID(id)
    }

    /// What the page shows before anything is chosen.
    static func first(in contents: KitContents) -> KitChoice? {
        contents.slots.lazy.compactMap { $0 }.first { opensByItself($0) && contents.held.contains($0) }.map(KitChoice.held)
    }

    /// Where the choice stands after a change. A piece just put on is followed
    /// to the body and one taken off back to the bag. Something that has gone
    /// gives way to what is now in its slot, or to nothing.
    static func following(_ choice: KitChoice, from old: KitContents, to new: KitContents) -> KitChoice? {
        switch choice {
        case .held(let id):
            if new.held.contains(id) { return choice }
            if let slot = WornSlot.allCases.first(where: { new.worn[$0] == id && old.worn[$0] != id }) { return .worn(slot) }
            guard let index = old.slots.firstIndex(of: id), new.slots.indices.contains(index) else { return nil }
            // The slots are put in order just after the reading that shows it gone.
            if new.slots[index] == id { return choice }
            guard let next = new.slots[index], opensByItself(next), new.held.contains(next) else { return nil }
            return .held(next)
        case .worn(let slot):
            if new.worn[slot] != nil { return choice }
            guard let id = old.worn[slot], new.held.contains(id) else { return nil }
            return .held(id)
        }
    }

    enum Step: Sendable { case left, right, up, down }

    /// The nearest slot that way holding something that can be chosen, for the
    /// arrow keys. Empty slots are passed over, and the bag's edge stops it.
    static func step(_ step: Step, from index: Int?, in slots: [String?], canChoose: (String) -> Bool) -> Int? {
        let columns = KitPageLayout.columns
        guard let index else { return slots.indices.first { slots[$0].map(canChoose) == true } }
        var next = index
        while true {
            switch step {
            case .left: guard next % columns > 0 else { return nil }; next -= 1
            case .right: guard next % columns < columns - 1 else { return nil }; next += 1
            case .up: next -= columns
            case .down: next += columns
            }
            guard slots.indices.contains(next) else { return nil }
            if slots[next].map(canChoose) == true { return next }
        }
    }
}
