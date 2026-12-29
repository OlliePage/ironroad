import IronroadCore
import SwiftUI

/// The bag, the worn figure and the chosen item on one page, which both the
/// Inventory and the Equipment tab open. Nothing is put over the bag or the
/// figure to show an item, so a piece can be carried from one to the other.
///
/// Every part is placed by `KitPageLayout` in one coordinate space, because a
/// finger that lifts a piece crosses all of them. The parts stay the same views
/// whichever way the iPad is held: turning it only moves them.
struct PadKitPage: View {
    static let space = "pad.kit"
    /// The panel fades out the last few points of whatever it holds.
    static let fade: CGFloat = 16

    let bag: InventoryBag
    @ObservedObject private var viewModel: PhoneEquipmentViewModel
    @ObservedObject private var skills: SkillGridViewModel
    @ObservedObject private var settings: ConnectionSettings
    @ObservedObject private var lampSpends: PhoneLampSpendBook
    @ObservedObject private var clueScrolls: PhoneClueScrollStore
    private let itemLog: PhoneItemLogStore?
    private let isActive: Bool
    private let opensAtBody: Bool
    @State private var arrangement = InventoryArrangement()
    @State private var arrangementScope: String?
    @State private var lift: PadKitLift?
    /// This touch has had its piece. If that is taken away by a new reading of
    /// the bag, the finger must not pick up whatever lies there now.
    @State private var hasLifted = false
    @State private var sockets: [WornSlot: CGRect] = [:]
    @GestureState private var fingerIsDown = false

    private var place: KitPlace { bag.place }

    /// - Parameter opensAtBody: The Equipment tab opened it, so the first thing
    ///   it shows is something worn, where there is anything.
    init(bag: InventoryBag, itemLog: PhoneItemLogStore? = nil, isActive: Bool, opensAtBody: Bool = false) {
        self.bag = bag
        viewModel = bag.viewModel
        skills = bag.skills
        settings = bag.settings
        lampSpends = bag.lampSpends
        clueScrolls = bag.clueScrolls
        self.itemLog = itemLog
        self.isActive = isActive
        self.opensAtBody = opensAtBody
    }

    var body: some View {
        GeometryReader { proxy in
            let room = CGSize(width: proxy.size.width, height: max(0, proxy.size.height - Self.fade))
            #if DEBUG
            let size = place.reviewSize ?? PadKitReview.pageSize ?? room
            page(size).scaleEffect(min(1, room.width / size.width, room.height / size.height), anchor: .topLeading)
            #else
            page(room)
            #endif
        }
        // A refusal comes in the server's words and would be lost on the next
        // read, so it is held here until dismissed.
        .alert(InventoryCopy.kitNotChanged, isPresented: Binding(
            get: { place.wearNotice != nil || place.takeOffNotice != nil },
            set: { if !$0 { forgetRefusal() } })) {
                Button("OK", role: .cancel) { forgetRefusal() }
            } message: { Text(place.wearNotice ?? place.takeOffNotice ?? "") }
        .keepsInventory(bag, isActive: isActive, cancelDrag: { lift = nil }, adopt: {
            arrangement = $0
            arrangementScope = bag.scope
        }, reconcile: reconcile)
        .onChange(of: contents) { old, new in
            place.follow(from: old, to: new)
            // The body's answer can come after the Barbell's, when something in the bag has already opened.
            if old.worn.isEmpty, !new.worn.isEmpty { chooseSomethingWorn() }
            chooseSomething()
        }
        .onChange(of: opensAtBody) { chooseSomethingWorn() }
        .onChange(of: fingerIsDown) { _, down in
            guard !down else { return }
            hasLifted = false
            if lift?.isGoingBack == false { lift = nil }
        }
        .onChange(of: isActive) { _, active in
            if active { chooseSomething() } else if !stageIsBusy { place.rubbingLamp = nil }
        }
        .onAppear {
            bag.opensOnPad()
            chooseSomething()
        }
        .containerBackground(.clear, for: .navigation)
        .containerIdentifier("pad.kit.screen")
    }

    private func forgetRefusal() {
        place.wearNotice = nil
        place.takeOffNotice = nil
    }

    // MARK: The page

    private func page(_ size: CGSize) -> some View {
        let links = links
        let (layout, sharesCount) = Self.layout(size, links: links, strip: place.mixingFrom != nil || bag.footerNotice != nil)
        // A lamp has the whole page, as the stall and a Whetstone do, and so has a chest where the item lies beneath.
        let bagIsCovered = place.rubbingLamp != nil || place.showsStall || place.showsWhetstone || stageIsUp && !layout.isThreeAcross
        return ZStack(alignment: .topLeading) {
            PadKitPanes(layout: layout)
                .opacity(bagIsCovered ? 0 : 1)
            Group {
                PadKitFigure(bag: bag, layout: layout, lift: lift, choose: { choose(.worn($0)) },
                             drag: { slot, id in carry(id, from: .worn(slot), home: sockets[slot], in: layout) })
                PadKitItem(bag: bag, lampSpends: lampSpends, layout: layout)
            }
            .opacity(stageIsUp ? 0 : 1)
            .allowsHitTesting(!stageIsUp)
            Group {
                PadKitBag(bag: bag, layout: layout, arrangement: arrangement, lift: lift, tap: tap, openMenu: openMenu,
                          drag: { index, id in carry(id, from: .bag(index), home: layout.slotFrame(index), in: layout) })
                PadKitFoot(bag: bag, layout: layout, arrangement: arrangement, links: links, sharesCount: sharesCount,
                           stageIsBusy: stageIsBusy)
            }
            .opacity(bagIsCovered ? 0 : 1)
            .allowsHitTesting(!bagIsCovered)
            PadKitStage(bag: bag, layout: layout, itemLog: itemLog, isActive: isActive)
            PadLampRitual(bag: bag)
            if place.showsStall, let stall = bag.stall {
                PhoneShopScreen(stall: stall, outfitsCount: bag.outfitsCount, onTraded: bag.onRefresh) { place.showsStall = false }
            }
            if place.showsWhetstone, let book = bag.whetstones {
                PhoneWhetstoneSheet(book: book, skills: skills, onUsed: bag.whetstoneWasUsed) { place.showsWhetstone = false }
            }
            PadKitMenu(bag: bag, layout: layout, arrangement: arrangement, examine: { choose(.held($0)) })
            PadKitDropCard(bag: bag, layout: layout)
            if let lift { PadKitLifted(bag: bag, lift: lift, side: layout.cell) }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .onPreferenceChange(PadKitSocketFrames.self) { sockets = $0 }
        .padPageKeys(isActive) { PadKitKeys(chestIsUp: place.casket != nil, lampIsUp: place.rubbingLamp != nil || place.showsStall || place.showsWhetstone, press: press) }
        #if DEBUG
        .task(id: reviewIsReady) { await review(layout) }
        #endif
    }

    /// One link shares the count's line, where the bag is wide enough for both.
    /// The others each take a line of their own above it.
    private static func layout(_ size: CGSize, links: [PadKitLink], strip: Bool) -> (KitPageLayout, sharesCount: Bool) {
        guard size.width >= KitPageLayout.threeAcross else {
            return (.make(size: size, linkRows: links.isEmpty ? 0 : 1, showsStrip: strip), false)
        }
        guard let last = links.last else { return (.make(size: size), false) }
        let shared = KitPageLayout.make(size: size, linkRows: links.count - 1)
        if shared.bag.width >= PadKitLink.countWidth + last.width { return (shared, true) }
        return (.make(size: size, linkRows: links.count), false)
    }

    private var links: [PadKitLink] {
        var links: [PadKitLink] = []
        // Both are also set for as long as an ordinary mix or rub takes to be answered.
        if bag.mixNeedsRecovery, !place.mixIsUpdating { links.append(.mix) }
        if (lampSpends.needsRecovery && !lampSpends.isSpending) || place.showsLampRecovery { links.append(.lamp) }
        if bag.overflowCount > 0 || place.showsOverflow { links.append(.more) }
        return links
    }

    // MARK: What is chosen

    private var contents: KitContents {
        KitContents(slots: arrangement.slots, held: Set(bag.availableIDs),
                    worn: bag.loadout.bySlot.mapValues(InventoryBag.id))
    }

    /// The page's own first choice, made once, when there is something to choose.
    private func chooseSomething() {
        guard isActive, !place.hasOpened, place.choice == nil else { return }
        chooseSomethingWorn()
        if place.choice == nil, let first = KitSelection.first(in: contents) { place.choose(first, byPlayer: false) }
    }

    /// The Equipment tab opens at the body, unless the player has already chosen something.
    private func chooseSomethingWorn() {
        guard isActive, opensAtBody, !place.choiceIsThePlayers, !stageIsUp else { return }
        let worn = contents.worn
        if let first = WornSlot.allCases.first(where: { worn[$0] != nil }) { place.choose(.worn(first), byPlayer: false) }
    }

    private func choose(_ choice: KitChoice) {
        putAway()
        place.choose(choice)
    }

    /// Whatever was open in the item's place gives way to the thing just tapped.
    private func putAway() {
        place.menuIndex = nil
        place.pendingDrop = nil
        place.showsOverflow = false
        place.showsLampRecovery = false
        place.showsStall = false
        place.showsWhetstone = false
        place.casket = nil
        place.rubbingLamp = nil
    }

    private var stageIsUp: Bool { place.casket != nil || place.rubbingLamp != nil || place.showsStall || place.showsWhetstone }
    /// A chest, a lamp or a Whetstone with its answer on the way. Nothing takes its place
    /// until the player has seen what came of it.
    private var stageIsBusy: Bool {
        if place.casket?.chest.reveal.state == .opening || place.showsWhetstone && bag.whetstones?.isSending == true { return true }
        guard place.rubbingLamp != nil else { return false }
        switch place.ritual.phase {
        case .applying, .revealing: return true
        case .choosing, .selected, .result, .failed: return lampSpends.isSpending
        }
    }

    private func tap(_ index: Int) {
        // An open menu covers the bag, so this would be the long press that opened it, let go.
        guard isActive, !stageIsBusy, place.menuIndex == nil else { return }
        let id = arrangement.slots[index]
        if place.mixingFrom != nil {
            if !place.mixIsUpdating, !bag.wearIsUpdating { _ = bag.finishesMix(with: id) }
            return
        }
        if id == InventoryArrangement.currencyID, bag.stallIsReachable {
            putAway()
            place.showsStall = true
            return
        }
        guard let id, id != InventoryArrangement.currencyID, bag.availableIDs.contains(id) else { return }
        if let clue = bag.clue(id), clue.kind != .scroll {
            guard bag.canOpenCasket else { return }
            putAway()
            bag.showCasket(clue)
        } else {
            choose(.held(id))
        }
    }

    private func openMenu(_ index: Int) {
        guard isActive, !stageIsBusy, place.mixingFrom == nil, let id = arrangement.slots[index],
              bag.menuContent(for: id) != nil else { return }
        choose(.held(id))
        place.menuIndex = index
    }

    // MARK: Carrying

    /// The bag's own drag, which starts after four points of movement and never
    /// waits for a long press. Here it reaches the body, and comes back from it.
    private func carry(_ id: String, from origin: PadKitLift.Origin, home: CGRect?, in layout: KitPageLayout) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .updating($fingerIsDown) { _, down, _ in down = true }
            .onChanged { value in
                if lift == nil || lift?.isGoingBack == true {
                    guard !hasLifted, let home, isActive, !stageIsBusy, place.mixingFrom == nil, !place.mixIsUpdating else { return }
                    switch origin {
                    case .bag: guard bag.availableIDs.contains(id) else { return }
                    case .worn: guard !bag.isChangingKit else { return }
                    }
                    // The finger that opened a menu may tremble without taking the piece away from it.
                    if place.menuIndex != nil, hypot(value.translation.width, value.translation.height) < 20 { return }
                    place.menuIndex = nil
                    place.pendingDrop = nil
                    lift = PadKitLift(id: id, origin: origin, scope: bag.scope, home: home, start: value.startLocation)
                    hasLifted = true
                }
                guard lift?.id == id, lift?.scope == bag.scope else { lift = nil; return }
                lift?.move(to: value.location)
                lift?.target = target(at: value.location, for: id, from: origin, in: layout)
            }
            .onEnded { value in
                guard let carried = lift, carried.id == id, isActive, carried.scope == bag.scope else { lift = nil; return }
                putDown(carried, on: target(at: value.location, for: id, from: origin, in: layout))
            }
    }

    private func target(at point: CGPoint, for id: String, from origin: PadKitLift.Origin, in layout: KitPageLayout) -> PadKitLift.Target? {
        if let index = layout.slot(at: point) { return .bag(index) }
        guard case .bag = origin, !stageIsUp, layout.isBody(point), !bag.isChangingKit else { return nil }
        return bag.slotToWear(id).map(PadKitLift.Target.worn)
    }

    private func putDown(_ carried: PadKitLift, on target: PadKitLift.Target?) {
        switch (carried.origin, target) {
        case (.bag, .bag(let index)?):
            lift = nil
            guard arrangementScope == bag.scope, let next = bag.moved(carried.id, to: index, in: arrangement) else { return }
            arrangement = next
        case (.bag, .worn?):
            lift = nil
            choose(.held(carried.id))
            bag.wear(carried.id, swapping: true)
        case (.worn(let slot), .bag(let index)?):
            lift = nil
            choose(.worn(slot))
            bag.takeOff(slot, landingAt: index)
        default: sendBack()
        }
    }

    /// What cannot go where it was let go returns to where it was.
    private func sendBack() {
        lift?.target = nil
        withAnimation(.snappy(duration: 0.22)) { lift?.goBack() } completion: {
            if lift?.isGoingBack == true { lift = nil }
        }
    }

    private func reconcile() {
        if arrangementScope != bag.scope { lift = nil }
        arrangement = bag.reconciledArrangement()
        arrangementScope = bag.scope
        if let lift, case .bag = lift.origin, !arrangement.slots.contains(lift.id) { self.lift = nil }
    }

    // MARK: Keys

    private func press(_ key: PadKitKeys.Key) {
        switch key {
        case .escape:
            if place.menuIndex != nil { place.menuIndex = nil }
            else if place.pendingDrop != nil { place.pendingDrop = nil }
            else if place.rubbingLamp != nil { if !stageIsBusy { place.rubbingLamp = nil } }
            else if place.showsStall { place.showsStall = false }
            else if place.showsWhetstone { if !stageIsBusy { place.showsWhetstone = false } }
            else { place.mixingFrom = nil }
        case .firstVerb:
            guard place.menuIndex == nil, place.pendingDrop == nil, place.mixingFrom == nil,
                  let verb = PadKitSubject(bag: bag, lampSpends: lampSpends).verbs(bag).first, verb.isEnabled else { return }
            verb.act()
        case .step(let step):
            guard place.mixingFrom == nil else { return }
            let index: Int? = if case .held(let id)? = place.choice { arrangement.slots.firstIndex(of: id) } else { nil }
            guard let next = KitSelection.step(step, from: index, in: arrangement.slots, canChoose: { id in
                bag.availableIDs.contains(id) && (KitSelection.opensByItself(id) || bag.clue(id)?.kind == .scroll)
            }), let id = arrangement.slots[next] else { return }
            choose(.held(id))
        }
    }

    #if DEBUG
    private var reviewIsReady: Bool {
        isActive && !arrangement.slots.allSatisfy { $0 == nil } && !(ItemMixingReview.requested && bag.bagItems.isEmpty)
    }

    private func review(_ layout: KitPageLayout) async {
        guard reviewIsReady else { return }
        // The bag settles into its slots before anything in it is picked up.
        try? await Task.sleep(for: .milliseconds(400))
        await PadKitReview.open(place.takeReviewWords(), on: .init(
            bag: bag, arrangement: arrangement, choose: choose, tap: tap, openMenu: openMenu
        ) { id, slot in
            guard let index = arrangement.slots.firstIndex(of: id) else { return }
            var lift = PadKitLift(id: id, origin: .bag(index), scope: bag.scope, home: layout.slotFrame(index),
                                  start: CGPoint(x: layout.slotFrame(index).midX, y: layout.slotFrame(index).midY))
            let socket = sockets[slot] ?? layout.figure
            lift.move(to: CGPoint(x: layout.figure.minX + 56, y: socket.minY - layout.cell * 1.4))
            lift.target = .worn(slot)
            self.lift = lift
        })
    }
    #endif
}

/// A piece in the player's hand, on its way between the bag and the body.
struct PadKitLift: Equatable {
    enum Origin: Equatable { case bag(Int), worn(WornSlot) }
    enum Target: Equatable { case bag(Int), worn(WornSlot) }

    let id: String
    let origin: Origin
    let scope: String
    let home: CGRect
    private let start: CGPoint
    private(set) var centre: CGPoint
    private(set) var isGoingBack = false
    var target: Target?

    init(id: String, origin: Origin, scope: String, home: CGRect, start: CGPoint) {
        self.id = id
        self.origin = origin
        self.scope = scope
        self.home = home
        self.start = start
        centre = CGPoint(x: home.midX, y: home.midY)
    }

    /// It stays under the finger where the finger took hold of it.
    mutating func move(to point: CGPoint) {
        centre = CGPoint(x: home.midX + point.x - start.x, y: home.midY + point.y - start.y)
    }

    mutating func goBack() {
        centre = CGPoint(x: home.midX, y: home.midY)
        isGoingBack = true
    }
}

private struct PadKitLifted: View {
    let bag: InventoryBag
    let lift: PadKitLift
    let side: CGFloat

    var body: some View {
        PadKitArt(bag: bag, id: lift.id)
            .frame(width: side, height: side)
            .shadow(color: .black.opacity(0.7), radius: 6, y: 5)
            .position(lift.centre)
            .allowsHitTesting(false)
    }
}

/// A piece by the name it has in the bag, whether it is there or on the body.
struct PadKitArt: View {
    let bag: InventoryBag
    let id: String
    var countSize: CGFloat?

    var body: some View {
        if bag.availableIDs.contains(id) {
            InventoryBagArt(bag: bag, id: id, countSize: countSize)
        } else if id.hasPrefix("bag:") {
            ItemArtwork(itemID: ItemID(rawValue: String(id.dropFirst(4))), fit: .slot)
        } else if let item = bag.viewModel.item(copyID: id) {
            ItemSlotArtwork(assetName: item.item.assetName, interpolation: .none)
        }
    }
}

/// The two panes the parts stand in: bronze round what was opened, and a
/// quieter edge round the figure where it stands apart.
private struct PadKitPanes: View {
    let layout: KitPageLayout

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !layout.isThreeAcross {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(red: 0.063, green: 0.071, blue: 0.051).opacity(0.42))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(IronroadStyle.muted.opacity(0.32), lineWidth: 1))
                    .placed(layout.figure)
            }
            Color.clear.padWorkPane(padding: 0).placed(layout.work)
        }
        .allowsHitTesting(false)
    }
}

extension View {
    /// Puts a part of the kit page where `KitPageLayout` says it goes.
    func placed(_ frame: CGRect) -> some View {
        self.frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
    }
}

/// The page's keys.
private struct PadKitKeys: View {
    enum Key { case escape, firstVerb, step(KitSelection.Step) }
    /// A chest has keys of its own. Escape puts a lamp, the stall or a Whetstone away; an arrow must not.
    let chestIsUp: Bool
    let lampIsUp: Bool
    let press: (Key) -> Void

    var body: some View {
        if !chestIsUp { key(.escape, .escape) }
        if !chestIsUp, !lampIsUp {
            key(.firstVerb, .return)
            key(.step(.left), .leftArrow)
            key(.step(.right), .rightArrow)
            key(.step(.up), .upArrow)
            key(.step(.down), .downArrow)
        }
    }

    private func key(_ key: Key, _ equivalent: KeyEquivalent) -> some View {
        Button { press(key) } label: { Color.clear }.keyboardShortcut(equivalent, modifiers: [])
    }
}

/// Where the sockets of the body stand on the page.
struct PadKitSocketFrames: PreferenceKey {
    static let defaultValue: [WornSlot: CGRect] = [:]
    static func reduce(value: inout [WornSlot: CGRect], nextValue: () -> [WornSlot: CGRect]) {
        value.merge(nextValue()) { _, next in next }
    }
}
