#if DEBUG
import IronroadCore
import SwiftUI

/// Puts the kit page in the state a picture or a screen test needs, from the
/// words after `kit` in `--ironroad-open=`.
///
/// `item/<id>`, `worn/<slot>`, `wear/<id>`, `pending/<id>`, `take-off/<slot>`,
/// `drag/<id>`, `drop`, `menu/<id>`, `mix/<id>`, `mixed/<id>/<id>`,
/// `drink/<id>`, `more` or `more/<id>`, `lamp-check`, `clue`, `casket`,
/// `casket-open`, `lamp/<id>`, which takes the words in `PadLampReview` after it,
/// and `refresh`. A last word of `to-phone` goes on to draw the iPhone's page, as
/// if the window had been narrowed, `and-back` comes back from it, and `turned`
/// stands the page the other way up.
@MainActor
enum PadKitReview {
    /// `--ironroad-kit-size=971x596` draws the page at another iPad's size, made smaller where it would not fit.
    static let pageSize: CGSize? = {
        let prefix = "--ironroad-kit-size="
        guard let words = CommandLine.arguments.first(where: { $0.hasPrefix(prefix) })?.dropFirst(prefix.count)
            .split(separator: "x").compactMap({ Double($0) }), words.count == 2 else { return nil }
        return CGSize(width: words[0], height: words[1])
    }()

    struct Page {
        let bag: InventoryBag
        let arrangement: InventoryArrangement
        let choose: (KitChoice) -> Void
        let tap: (Int) -> Void
        let openMenu: (Int) -> Void
        let carry: (_ id: String, _ slot: WornSlot) -> Void
    }

    static func open(_ words: [String], on page: Page) async {
        guard let first = words.first else { return }
        let bag = page.bag, place = bag.place
        let name = words.count > 1 ? words[1] : ""
        let id = held(name, in: bag)
        func index(_ id: String?) -> Int? { id.flatMap { page.arrangement.slots.firstIndex(of: $0) } }
        func tap(_ id: String?) { if let index = index(id) { page.tap(index) } }

        switch first {
        case "item": if let id { page.choose(.held(id)) }
        case "worn": if let slot = WornSlot(rawValue: name) { page.choose(.worn(slot)) }
        case "wear": if let id { page.choose(.held(id)); bag.wear(id, swapping: true) }
        case "pending": if let id, let slot = bag.slotToWear(id) { page.choose(.held(id)); place.pending = .init(id: id, slot: slot) }
        case "take-off": if let slot = WornSlot(rawValue: name) { page.choose(.worn(slot)); bag.takeOff(slot) }
        case "drag": if let id, let slot = bag.slotToWear(id) { page.choose(.held(id)); page.carry(id, slot) }
        case "drop":
            guard let item = bag.items.first else { break }
            page.choose(.held(item.id))
            place.pendingDrop = item
        case "menu": if let index = index(id) { page.openMenu(index) }
        case "mix": if let id { page.choose(.held(id)); bag.perform(.use, on: id) { _ in } }
        case "mixed":
            guard let id, words.count > 2 else { break }
            page.choose(.held(id))
            bag.perform(.use, on: id) { _ in }
            tap(held(words[2], in: bag))
        case "drink": if let id { page.choose(.held(id)); bag.perform(.drink, on: id) { _ in } }
        case "more":
            place.showsOverflow = true
            place.overflowChoice = id
        case "lamp-check":
            _ = await bag.lampSpends.spend(grade: .greater, skill: .back, quantity: 3)
            place.showsLampRecovery = true
        case "clue": tap(bag.clueScrolls.bag.entries.first { $0.kind == .scroll }?.id)
        case "casket", "casket-open":
            tap(bag.clueScrolls.bag.entries.first { $0.kind != .scroll }?.id)
            guard first == "casket-open", let shown = place.casket else { break }
            try? await Task.sleep(for: .milliseconds(500))
            shown.chest.open(settings: bag.settings, itemLog: nil, feedback: EnvironmentValues().celebrationFeedback,
                             isOnScreen: { place.casket?.chest === shown.chest }, request: shown.request, opened: shown.opened)
        case "lamp": if let stack = bag.stack(id) {
            page.choose(.held(id ?? ""))
            place.rub(stack)
            place.ritual.reviewWords = Array(words.dropFirst(2))
        }
        case "refresh": await bag.onRefresh()
        default: break
        }
        guard let last = words.last, ["to-phone", "and-back", "turned"].contains(last) else { return }
        try? await Task.sleep(for: .seconds(1))
        if last == "turned" {
            place.reviewSize = CGSize(width: 679, height: 1_048)
            return
        }
        place.reviewPage = .phone
        guard last == "and-back" else { return }
        try? await Task.sleep(for: .seconds(1.5))
        place.reviewPage = .pad
    }

    private static func held(_ name: String, in bag: InventoryBag) -> String? {
        if name == "barbell" { return bag.items.first?.id }
        return bag.availableIDs.first { $0 == "bag:\(name)" }
    }
}
#endif
