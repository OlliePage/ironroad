import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Drinking from the phone's bag")
struct BagDrinkPresentationTests {
    private let shake: ItemID = "creatine_shake"
    private let waitingLine = "Your next lifting XP is 10% higher."
    private let request = ItemDrinkRequest(requestID: "r1", itemID: "creatine_shake")

    private func bag(_ shakes: Int, waiting: [ItemID] = []) -> BagPayload {
        BagPayload(stacks: shakes == 0 ? [] : [ItemStack(itemID: shake, quantity: shakes)], worn: [], coins: 0,
                   mixingAvailable: true, waitingDrinks: waiting)
    }

    private func reply(_ bag: BagPayload, item: ItemID = "creatine_shake", duplicate: Bool = false) -> BagDrinkPresentation.Answer {
        .reply(ItemDrinkResponse(bag: bag, itemID: item, message: "You drink the creatine shake. " + waitingLine, duplicate: duplicate))
    }

    @Test("A creatine shake or a potion offers Drink, one that is also an ingredient offers Use after it, and nothing else in the bag gains a menu", arguments: [
        ("creatine_shake", [.drink, .use]), ("fortified_creatine_shake", [.drink]), ("whey_shake", [.use]),
        ("fortified_whey_shake", [.use]), ("whey_lump", [.use]), ("creatine_salts", [.use]),
        ("lamp_lesser", []), ("bread", []), ("bonus_xp_potion", [.drink]), ("preservation_potion", []), ("no_such_item", [])
    ] as [(ItemID, [BagDrinkPresentation.Action])])
    func menu(item: ItemID, actions: [BagDrinkPresentation.Action]) {
        #expect(BagDrinkPresentation.actions(for: item, mixingAvailable: true) == actions)
        #expect(BagDrinkPresentation.actions(for: item, mixingAvailable: false).isEmpty)
    }

    @Test("Every item that mixes or can be drunk is offered something")
    func menuCoversTheCatalogue() {
        #expect(BagDrinkPresentation.Action.drink.verb == "Drink" && BagDrinkPresentation.Action.use.verb == "Use")
        for item in ItemCatalog.all.map(\.id) {
            let actions = BagDrinkPresentation.actions(for: item, mixingAvailable: true)
            #expect(actions.contains(.use) == ItemRecipeBook.builtIn.uses(item), "\(item.rawValue)")
            #expect(actions.contains(.drink) == (ItemDrinking.message(for: item) != nil), "\(item.rawValue)")
        }
    }

    @Test("The strip under the grid shows the last result, else what waits, else nothing", arguments: [false, true])
    func footer(bagIsLastKnown: Bool) {
        let strip = { BagDrinkPresentation.footer(lastResult: $0, waitingDrinks: $1, bagIsLastKnown: bagIsLastKnown) }
        #expect(strip(nil, []) == nil)
        #expect(strip(nil, [shake]) == waitingLine)
        #expect(strip(.other("Nothing interesting happens."), [shake]) == "Nothing interesting happens.")
        #expect(strip(.drink("Your bag does not hold that drink."), []) == "Your bag does not hold that drink.")
    }

    @Test("A fresh bag that shows the boost waiting confirms a drink whose answer was lost; the last saved bag confirms nothing")
    func footerAfterALostAnswer() {
        let lost = BagDrinkPresentation.Notice.drink(ItemDrinking.unconfirmedMessage)
        #expect(BagDrinkPresentation.footer(lastResult: lost, waitingDrinks: [], bagIsLastKnown: false) == ItemDrinking.unconfirmedMessage)
        #expect(BagDrinkPresentation.footer(lastResult: lost, waitingDrinks: [shake], bagIsLastKnown: false) == waitingLine)
        // No signal: the saved bag shows a boost a workout may have used, and the drink may never have been sent.
        #expect(BagDrinkPresentation.footer(lastResult: lost, waitingDrinks: [shake], bagIsLastKnown: true) == ItemDrinking.unconfirmedMessage)
    }

    @Test("Once the boost is used, what a drink said goes, whatever a later server's words for it", arguments: [
        "You drink the creatine shake. Your next lifting XP is 10% higher.",
        "Your earlier drink had landed. Your next lifting XP is 10% higher.",
        "Your next lifting XP is already 10% higher, so this one stays in your bag.",
        "Your next lifting XP is 10% higher.",
        "You drink the creatine shake. Your next lifting XP is 15% higher.",
        "Gulp. Your next lifting session earns 10% more XP."
    ])
    func promiseOnceTheBoostIsUsed(sentence: String) {
        #expect(BagDrinkPresentation.lastResult(.drink(sentence), nowWaiting: []) == nil)
        // Something this build cannot speak for may still wait; the shake's boost has gone all the same.
        #expect(BagDrinkPresentation.lastResult(.drink(sentence), nowWaiting: ["no_such_item"]) == nil)
    }

    @Test("Once the boost is used, a mix's own result stays, and so does a drink that says what became of it", arguments: [
        .other("You stir the salts into the whey shake."), .other("Nothing interesting happens."),
        // The bag still showed an older boost when this answer was lost, so nothing has confirmed it.
        .drink(ItemDrinking.unconfirmedMessage),
        .drink("Your earlier drink had landed. It has been used, and nothing was drunk this time.")
    ] as [BagDrinkPresentation.Notice])
    func keptOnceTheBoostIsUsed(result: BagDrinkPresentation.Notice) {
        #expect(BagDrinkPresentation.lastResult(result, nowWaiting: []) == result)
        #expect(BagDrinkPresentation.lastResult(result, nowWaiting: ["no_such_item"]) == result)
        #expect(BagDrinkPresentation.lastResult(nil, nowWaiting: []) == nil)
    }

    @Test("Once a boost waits, only a drink that couldn't be confirmed goes: the bag has confirmed it")
    func resultOnceABoostWaits() {
        #expect(BagDrinkPresentation.lastResult(.drink(ItemDrinking.unconfirmedMessage), nowWaiting: [shake]) == nil)
        #expect(BagDrinkPresentation.lastResult(nil, nowWaiting: [shake]) == nil)
        for kept in [.drink("You drink the creatine shake. " + waitingLine), .other("Nothing interesting happens.")] as [BagDrinkPresentation.Notice] {
            #expect(BagDrinkPresentation.lastResult(kept, nowWaiting: [shake]) == kept)
        }
    }

    @Test("The first answer is shown in the server's words, with its bag")
    func firstAnswer() {
        let drunk = bag(1, waiting: [shake])
        #expect(BagDrinkPresentation.outcome(of: request, reply(drunk)) == .drunk(drunk, notice: "You drink the creatine shake. " + waitingLine))
    }

    @Test("A replay says the earlier drink had landed, then that its boost waits or that it has been used")
    func replay() {
        let waiting = bag(1, waiting: [shake]), spent = bag(1)
        #expect(BagDrinkPresentation.outcome(of: request, reply(waiting, duplicate: true))
            == .drunk(waiting, notice: "Your earlier drink had landed. " + waitingLine))
        #expect(BagDrinkPresentation.outcome(of: request, reply(spent, duplicate: true))
            == .drunk(spent, notice: "Your earlier drink had landed. It has been used, and nothing was drunk this time."))
    }

    @Test("A refusal is told in the server's own sentence", arguments: [
        ItemDrinking.alreadyWaitingMessage(for: "creatine_shake"), "Your bag does not hold that drink.",
        "Drinking that does nothing, so it stays in your bag.", "This drinking request has already been used."
    ])
    func refusal(sentence: String) {
        #expect(BagDrinkPresentation.outcome(of: request, .refusal(sentence)) == .refused(notice: sentence))
    }

    @Test("A lost answer, one about another item and one with an impossible bag change nothing")
    func notBelieved() {
        let impossible = BagPayload(stacks: [ItemStack(itemID: shake, quantity: -1)], worn: [], coins: 0)
        let another = reply(bag(1, waiting: ["fortified_creatine_shake"]), item: "fortified_creatine_shake")
        for answer in [.lost, another, reply(impossible), reply(impossible, duplicate: true)] as [BagDrinkPresentation.Answer] {
            #expect(BagDrinkPresentation.outcome(of: request, answer) == .unconfirmed)
        }
    }

    @Test("Trying again after a lost answer sends the same request, and once one is settled the next drink is a new one")
    func requestIDs() {
        var issued = 0
        let next = { issued += 1; return "id\(issued)" }
        var pending = BagDrinkPendingRequests()
        let first = pending.request(for: shake, newRequestID: next)
        #expect(first == ItemDrinkRequest(requestID: "id1", itemID: shake))
        #expect(pending.request(for: shake, newRequestID: next) == first)

        // Another drink is another request, and settling one leaves the other alone.
        let thick = pending.request(for: "fortified_creatine_shake", newRequestID: next)
        #expect(thick == ItemDrinkRequest(requestID: "id2", itemID: "fortified_creatine_shake"))
        pending.settle(first)
        #expect(pending.request(for: shake, newRequestID: next).requestID == "id3")
        #expect(pending.request(for: "fortified_creatine_shake", newRequestID: next) == thick)
    }

    @Test("A bag that shows the unanswered drink waiting has answered it, so the shake after that boost is spent is drunk, not replayed")
    func theBagCanAnswer() {
        var issued = 0
        let next = { issued += 1; return "id\(issued)" }
        var pending = BagDrinkPendingRequests()
        let lost = pending.request(for: shake, newRequestID: next)
        pending.settle(waiting: [])
        pending.settle(waiting: ["fortified_creatine_shake"])
        #expect(pending.request(for: shake, newRequestID: next) == lost && pending.isUnanswered(lost))
        pending.settle(waiting: [shake])
        #expect(!pending.isUnanswered(lost))
        #expect(pending.request(for: shake, newRequestID: next).requestID == "id2")
    }

    @Test("A new request carries an id the server takes")
    func freshRequestID() {
        var pending = BagDrinkPendingRequests()
        let id = pending.request(for: shake).requestID
        #expect(UUID(uuidString: id) != nil && id == id.lowercased())
    }
}
