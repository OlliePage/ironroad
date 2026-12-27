import Foundation
import IronroadCore
import Testing
@testable import IronroadAppOrchestration

@Suite("Kit page layout")
struct KitPageLayoutTests {
    /// The page's own size in each iPad, less what the panel round it takes.
    private static let across = [CGSize(width: 1209, height: 884), CGSize(width: 1043, height: 686), CGSize(width: 971, height: 596)]
    private static let stacked = [CGSize(width: 865, height: 1231), CGSize(width: 679, height: 1065), CGSize(width: 594, height: 988)]

    @Test("On its side an iPad shows the bag, the figure and the item side by side, all of it in view", arguments: across)
    func threeAcross(size: CGSize) {
        let layout = KitPageLayout.make(size: size)
        #expect(layout.isThreeAcross)
        #expect(layout.bag.maxX + KitPageLayout.gap == layout.work.minX)
        #expect(layout.work.maxX == size.width)
        #expect(layout.work.contains(layout.figure) && layout.work.contains(layout.item))
        #expect(!layout.figure.intersects(layout.item))
        #expect(layout.bag.maxY <= layout.strip.minY)
        #expect(layout.strip.maxY == layout.count.minY)
        #expect(layout.count.maxY == size.height)
        #expect(layout.item.width >= 300, "The words of an item need this much")
        #expect(layout.cell >= 60)
        #expect(layout.stage == layout.work, "The bag stays in view beside a chest")
    }

    @Test("Upright, the item lies under the bag and the figure", arguments: stacked)
    func itemBeneath(size: CGSize) {
        let layout = KitPageLayout.make(size: size)
        #expect(!layout.isThreeAcross)
        #expect(layout.count.maxY < layout.bag.minY)
        #expect(layout.figure.minX == layout.bag.maxX + KitPageLayout.gap)
        #expect(layout.figure.maxY == layout.bag.maxY)
        #expect(layout.item.minY == layout.bag.maxY + KitPageLayout.gap)
        #expect(layout.item.maxY == size.height)
        #expect(layout.item.height >= 300)
        #expect(layout.cell >= 60)
        #expect(layout.stage == CGRect(origin: .zero, size: size))
    }

    @Test("A message or a link never moves the bag: beneath it, the item gives up the room", arguments: stacked)
    func stripTakesFromTheItem(size: CGSize) {
        let quiet = KitPageLayout.make(size: size)
        let both = KitPageLayout.make(size: size, linkRows: 1, showsStrip: true)
        #expect(both.bag == quiet.bag)
        #expect(both.figure == quiet.figure)
        #expect(both.links.minY == both.strip.maxY)
        #expect(both.item.minY == both.links.maxY + KitPageLayout.gap)
        #expect(both.item.maxY == quiet.item.maxY)
        #expect(both.join(27) == nil, "The band stands between the last row and the item")
        #expect(quiet.join(27) == .bottom)
    }

    @Test("Beside the figure the strip has its place whether or not it says anything", arguments: across)
    func stripIsReserved(size: CGSize) {
        #expect(KitPageLayout.make(size: size, showsStrip: true) == KitPageLayout.make(size: size))
        let links = KitPageLayout.make(size: size, linkRows: 2)
        #expect(links.links.height == 2 * KitPageLayout.stripHeight)
        #expect(links.links.maxY == links.count.minY)
        #expect(links.bag.maxY <= links.strip.minY)
    }

    @Test("Every point of a slot finds that slot, and the gaps find none")
    func slots() {
        let layout = KitPageLayout.make(size: Self.across[0])
        for index in 0..<28 {
            let frame = layout.slotFrame(index)
            #expect(layout.slot(at: CGPoint(x: frame.midX, y: frame.midY)) == index)
            #expect(layout.slot(at: CGPoint(x: frame.maxX + 4, y: frame.midY)) == nil)
        }
        #expect(layout.slotFrame(27).maxX == layout.bag.maxX && layout.slotFrame(27).maxY == layout.bag.maxY)
        #expect(layout.join(3) == .trailing && layout.join(2) == nil)
    }

    @Test("Anywhere on the figure's side is the body, and the item is not", arguments: across + stacked)
    func body(size: CGSize) {
        let layout = KitPageLayout.make(size: size)
        #expect(layout.isBody(CGPoint(x: layout.figure.midX, y: layout.figure.midY)))
        #expect(layout.isBody(CGPoint(x: layout.figure.minX + 2, y: layout.figure.maxY - 2)))
        #expect(!layout.isBody(CGPoint(x: layout.item.midX, y: layout.item.midY)))
        #expect(!layout.isBody(CGPoint(x: layout.bag.midX, y: layout.bag.midY)))
    }

    @Test("The sockets never touch, and stay inside their column", arguments: across + stacked)
    func lattice(size: CGSize) {
        let column = KitPageLayout.make(size: size).figure
        let lattice = KitPageLayout.lattice(in: CGSize(width: column.width, height: column.height - 150))
        // Cape, neck and ammunition stand closest together across; body and neck down.
        #expect(lattice.size.width * 0.22 > lattice.socket)
        #expect(lattice.size.height * 0.19 > lattice.socket)
        #expect(lattice.size.width * 0.6 + lattice.socket <= column.width)
    }
}

@Suite("Kit selection")
struct KitSelectionTests {
    private func contents(_ slots: [String?], worn: [WornSlot: String] = [:], more: Set<String> = []) -> KitContents {
        KitContents(slots: slots + Array(repeating: nil, count: 28 - slots.count),
                    held: Set(slots.compactMap { $0 }).union(more), worn: worn)
    }

    @Test("The first thing shown is the first that is not coins or a clue")
    func first() {
        #expect(KitSelection.first(in: contents(["kinetics", "clue:a", "bag:dirk"])) == .held("bag:dirk"))
        #expect(KitSelection.first(in: contents(["kinetics", "clue:a"])) == nil)
        var unread = contents(["bag:dirk", "bag:axe"])
        unread.held = ["bag:axe"]
        #expect(KitSelection.first(in: unread) == .held("bag:axe"), "A saved slot whose reading has not arrived has no words yet")
    }

    @Test("A piece put on is followed to the body, and one taken off back to the bag")
    func wornAndBack() {
        let held = contents(["bag:dirk", "bag:axe"], worn: [.weapon: "bag:hammer"])
        var on = contents(["bag:dirk", "bag:axe"], worn: [.weapon: "bag:axe"])
        on.held = ["bag:dirk", "bag:hammer"]
        #expect(KitSelection.following(.held("bag:axe"), from: held, to: on) == .worn(.weapon))
        #expect(KitSelection.following(.worn(.weapon), from: held, to: on) == .worn(.weapon))
        let off = contents(["bag:dirk", "bag:hammer", "bag:axe"])
        #expect(KitSelection.following(.worn(.weapon), from: on, to: off) == .held("bag:axe"))
    }

    @Test("Wearing one of several leaves the rest chosen")
    func oneOfSeveral() {
        let old = contents(["bag:dirk"])
        let new = contents(["bag:dirk"], worn: [.weapon: "bag:dirk"])
        #expect(KitSelection.following(.held("bag:dirk"), from: old, to: new) == .held("bag:dirk"))
    }

    @Test("Something that has gone gives way to what is now in its slot, once the slots are settled")
    func gone() {
        let old = contents(["bag:dirk", "bag:shake", "bag:axe"])
        var read = old
        read.held = ["bag:dirk", "bag:axe"]
        #expect(KitSelection.following(.held("bag:shake"), from: old, to: read) == .held("bag:shake"))
        #expect(KitSelection.following(.held("bag:shake"), from: read, to: contents(["bag:dirk", "bag:creatine", "bag:axe"]))
            == .held("bag:creatine"))
        #expect(KitSelection.following(.held("bag:shake"), from: read, to: contents(["bag:dirk", nil, "bag:axe"])) == nil)
        #expect(KitSelection.following(.held("bag:shake"), from: read, to: contents(["bag:dirk", "clue:a", "bag:axe"])) == nil)
    }

    @Test("The arrow keys pass over empty places and stop at the bag's edges")
    func steps() {
        let slots = contents(["kinetics", "bag:a", nil, "bag:b", nil, nil, nil, nil, "bag:c", "bag:d"]).slots
        let held: (String) -> Bool = { $0 != "kinetics" }
        #expect(KitSelection.step(.right, from: 1, in: slots, canChoose: held) == 3)
        #expect(KitSelection.step(.right, from: 3, in: slots, canChoose: held) == nil)
        #expect(KitSelection.step(.left, from: 1, in: slots, canChoose: held) == nil)
        #expect(KitSelection.step(.down, from: 1, in: slots, canChoose: held) == 9)
        #expect(KitSelection.step(.up, from: 9, in: slots, canChoose: held) == 1)
        #expect(KitSelection.step(.down, from: nil, in: slots, canChoose: held) == 1)
    }

    @Test("A piece taken off lands where it was let go, or in the first empty place when that is taken")
    func landing() {
        var bag = InventoryArrangement()
        bag.reconcile(availableIDs: ["bag:a", "bag:b"])
        bag.reconcile(availableIDs: ["bag:a", "bag:b", "bag:c"], landing: ["bag:c": 13])
        #expect(bag.slots[13] == "bag:c")
        bag.reconcile(availableIDs: ["bag:a", "bag:b", "bag:c", "bag:d"], landing: ["bag:d": 0])
        #expect(bag.slots[2] == "bag:d")
        bag.reconcile(availableIDs: ["bag:a", "bag:c", "bag:d", "bag:e"], landing: ["bag:e": 1])
        #expect(bag.slots[1] == "bag:e", "What comes off takes the place of the piece that replaced it")
        #expect(bag.isValid)
    }
}
