import IronroadCore
import SwiftUI

struct PhoneInventoryScreen: View {
    let bag: InventoryBag
    @ObservedObject private var viewModel: PhoneEquipmentViewModel
    @ObservedObject private var skills: SkillGridViewModel
    @ObservedObject private var settings: ConnectionSettings
    @ObservedObject private var lampSpends: PhoneLampSpendBook
    @ObservedObject private var clueScrolls: PhoneClueScrollStore
    /// Marks first finds in an opened casket; refreshed after each opening.
    private let itemLog: PhoneItemLogStore?
    private let isActive: Bool
    @KitKept(\.mixingFrom) private var mixingFrom
    @KitKept(\.selectedBagItem) private var selectedBagItem
    @KitKept(sheet: \.rubbingLamp) private var rubbingLamp
    @KitKept(sheet: \.showsOverflow) private var showsOverflow
    @KitKept(sheet: \.showsLampRecovery) private var showsLampRecovery
    @KitKept(\.showsStall) private var showsStall
    @KitKept(\.showsWhetstone) private var showsWhetstone
    @KitKept(\.examinedCopyID) private var examinedCopyID
    @KitKept(\.menuIndex) private var menuIndex
    @KitKept(\.pendingDrop) private var pendingDrop
    @KitKept(\.readingClueID) private var readingClueID
    @KitKept(\.casket) private var casket
    @KitKept(\.wearNotice) private var wearNotice
    @Environment(\.pageIsInFront) private var isInFront
    @State private var arrangement = InventoryArrangement()
    @State private var arrangementScope: String?
    @State private var slotFrames: [Int: CGRect] = [:]
    @State private var drag: InventoryFingerDrag?
    @GestureState private var fingerIsDown = false
    @State private var targetedSlot: Int?

    init(bag: InventoryBag, itemLog: PhoneItemLogStore? = nil, isActive: Bool = true) {
        self.bag = bag
        viewModel = bag.viewModel
        skills = bag.skills
        settings = bag.settings
        lampSpends = bag.lampSpends
        clueScrolls = bag.clueScrolls
        self.itemLog = itemLog
        self.isActive = isActive
    }

    private var bagItems: [ItemStack] { bag.bagItems }
    private var outfitsCount: Bool { bag.outfitsCount }
    private var mixingAvailable: Bool { bag.mixingAvailable }

    var body: some View {
        GeometryReader { proxy in
            let mixFooterHeight: CGFloat = mixingFrom != nil || bag.footerNotice != nil ? 52 : 0
            let rowHeight = max(30, (proxy.size.height - 40 - 36 - mixFooterHeight) / 7)
            VStack(spacing: 8) {
                // All 28 slots fit the panel. No scroll or refresh recognizer competes with a finger move.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(0..<InventoryArrangement.capacity, id: \.self) { index in
                        slot(index: index, height: rowHeight)
                    }
                }
                .accessibilityIdentifier("phone.inventory.grid")
                if let mixingFrom {
                    HStack {
                        Text(InventoryCopy.mixing(mixingFrom))
                            .ironroadText(.body, size: 14).foregroundStyle(IronroadStyle.cream)
                            .lineLimit(2).minimumScaleFactor(0.8)
                            .accessibilityIdentifier("phone.inventory.mix.selection")
                        Spacer(minLength: 4)
                        Button { self.mixingFrom = nil } label: {
                            Text("Cancel").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                            .ironroadText(.link, size: 15).foregroundStyle(IronroadStyle.figure)
                            .accessibilityIdentifier("phone.inventory.mix.cancel")
                    }.frame(height: 44)
                } else if let notice = bag.footerNotice {
                    Text(notice).ironroadText(.body, size: 14).foregroundStyle(IronroadStyle.cream)
                        .lineLimit(2).minimumScaleFactor(0.8)
                        .accessibilityIdentifier("phone.inventory.mix.result")
                        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44, alignment: .leading)
                }
                Text(InventoryCopy.slotsUsed(arrangement))
                    .ironroadText(.number).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier("phone.inventory.summary")
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1) }
                if SkillsAPIError.isNotConfiguredMessage(viewModel.errorMessage) {
                    PhoneConnectPrompt()
                } else if let error = viewModel.errorMessage {
                    Text(error).ironroadText(.body, size: 14).foregroundStyle(IronroadStyle.cream)
                }
            }
            // A refusal comes in the server's words and would be lost on the next
            // read, so it is held here until dismissed.
            .alert(InventoryCopy.kitNotChanged, isPresented: Binding(
                get: { wearNotice != nil },
                set: { if !$0 { $wearNotice.wrappedValue = nil } })) {
                    Button("OK", role: .cancel) { wearNotice = nil }
                } message: { Text(wearNotice ?? "") }
            // The whole bag, summary line included, is one coordinate space so
            // the menu can open over the summary when an item sits low.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .coordinateSpace(name: "phone.inventory.bag")
            .onPreferenceChange(InventorySlotFrames.self) { slotFrames = $0 }
            .overlay(alignment: .topLeading) {
                if let drag, let frame = slotFrames[drag.source] {
                    InventoryBagArt(bag: bag, id: drag.id)
                        .frame(width: frame.width, height: frame.height)
                        .shadow(color: .black.opacity(0.6), radius: 5, y: 3)
                        .position(x: drag.location.x + drag.offset.width, y: drag.location.y + drag.offset.height)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                if let menuIndex, let menu = bag.menuContent(for: arrangement.slots[menuIndex]), let frame = slotFrames[menuIndex] {
                    let placement = PhoneBagItemMenu.placement(for: frame, in: proxy.size, rowCount: menu.rows.count)
                    ZStack(alignment: .topLeading) {
                        Color.black.opacity(0.001)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture { self.menuIndex = nil }
                        BagItemContextMenuView(
                            title: menu.title,
                            rows: menu.rows,
                            onAction: { bag.perform($0, on: arrangement.slots[menuIndex], examine: examine) }
                        )
                        .frame(width: placement.frame.width, height: placement.frame.height)
                        .position(x: placement.frame.midX, y: placement.frame.midY)
                        BagMenuPointer(edge: placement.pointerEdge)
                            .frame(width: placement.pointer.width, height: placement.pointer.height)
                            .position(x: placement.pointer.midX, y: placement.pointer.midY)
                            .allowsHitTesting(false)
                    }
                }
            }
            .overlay {
                if let readingClueID, let entry = clueScrolls.bag.entry(for: readingClueID), entry.kind == .scroll {
                    PhoneClueScrollParchment(scroll: entry.scroll) { self.readingClueID = nil }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                if bag.mixNeedsRecovery {
                    Button { bag.finishMix(first: nil, second: nil) } label: {
                        Text(InventoryCopy.retryMix).frame(minHeight: 44).contentShape(Rectangle())
                    }
                        .ironroadText(.link, size: 17).foregroundStyle(IronroadStyle.figure)
                        .disabled(bag.place.mixIsUpdating || bag.wearIsUpdating)
                        .accessibilityIdentifier("phone.inventory.mix.retry")
                }
                if lampSpends.needsRecovery {
                    Button { showsLampRecovery = true } label: {
                        Text(InventoryCopy.finishLamp).frame(minHeight: 44).padding(.horizontal, 12).contentShape(Rectangle())
                    }
                        .ironroadText(.link, size: 17).foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("phone.inventory.lamp-recovery")
                }
                if bag.overflowCount > 0 {
                    Button { menuIndex = nil; showsOverflow = true } label: {
                        Text(InventoryCopy.moreItems(bag.overflowCount))
                            .frame(minHeight: 44).padding(.horizontal, 12).contentShape(Rectangle())
                    }
                        .ironroadText(.link, size: 17).foregroundStyle(IronroadStyle.cream)
                }
            }
        }
        // Over the buttons above too: the whole panel is the casket's.
        .sealedRewardDetail($casket, identifier: "phone.inventory.casket", isActive: isActive,
                            settings: settings, itemLog: itemLog)
        .inFrameDetail(item: Binding(get: { showsStall ? bag.stall : nil }, set: { showsStall = $0 != nil }),
                       identifier: "phone.inventory.stall", title: { _ in ShopCopy.title }, hasOwnBack: true) { stall in
            PhoneShopScreen(stall: stall, outfitsCount: outfitsCount, onTraded: bag.onRefresh) { showsStall = false }
        }
        .inFrameDetail(item: Binding(get: { showsWhetstone ? bag.whetstones : nil }, set: { showsWhetstone = $0 != nil }),
                       identifier: "phone.inventory.whetstone", title: { _ in ItemCatalog.name(of: Whetstone.itemID) }, hasOwnBack: true) { book in
            PhoneWhetstoneSheet(book: book, skills: skills, onUsed: bag.whetstoneWasUsed) { showsWhetstone = false }
        }
        // As a piece that can be worn is shown: Back, and then the page with its own name on it.
        .inFrameDetail(item: $selectedBagItem, identifier: "phone.inventory.item",
                       title: { ItemCatalog.name(of: $0.stack.itemID) }, hasOwnBack: true) { selection in
            VStack(spacing: 0) {
                PhonePanelBackRow { selectedBagItem = nil }
                PhoneBagItemDetail(stack: selection.stack, outfitsCount: outfitsCount, mixingAvailable: mixingAvailable, bag: bag)
            }
        }
        .sheet(isPresented: $showsLampRecovery) {
            NavigationStack {
                ScrollView { PhoneLampRecoveryPanel(book: lampSpends, onRecovered: bag.onBagChanged).padding() }
                    .background(IronroadStyle.background).navigationTitle(InventoryCopy.interruptedLamp)
                    .toolbar {
                        Button { showsLampRecovery = false } label: { Text("Done").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                    }
            }
        }
        .fullScreenCover(item: $rubbingLamp) { selection in
            if let grade = LampGrade(itemID: selection.stack.itemID) {
                PhoneLampRitualScreen(grade: grade,
                                      held: bagItems.first { $0.itemID == grade.itemID }?.quantity ?? 0,
                                      skills: skills, settings: settings, book: lampSpends, bagReadStartedAt: bag.bagReadStartedAt,
                                      onSpent: bag.onBagChanged, session: bag.place.ritual)
            }
        }
        .sheet(isPresented: $showsOverflow) {
            NavigationStack {
                List {
                    ForEach(bag.items, id: \.id) { item in
                        NavigationLink {
                            PhoneInventoryItemDetail(viewModel: viewModel, copyID: item.id, bag: bag)
                                .onAppear { bag.place.overflowChoice = item.id }
                        } label: {
                            HStack {
                                ItemSlotArtwork(assetName: item.item.assetName).frame(width: 48, height: 48)
                                Text(item.item.name)
                                Spacer(minLength: 8)
                                PhoneLinkChevron().foregroundStyle(.secondary)
                            }.frame(minHeight: 44)
                        }
                        .phoneLinkIndicatorHidden()
                    }
                    ForEach(bagItems, id: \.itemID) { stack in
                        NavigationLink {
                            PhoneBagItemDetail(stack: stack, outfitsCount: outfitsCount, mixingAvailable: mixingAvailable, drawsGround: true, bag: bag)
                                .onAppear { bag.place.overflowChoice = "bag:\(stack.itemID.rawValue)" }
                        } label: {
                            HStack {
                                PhoneBagItemArt(stack: stack, fit: .slot).frame(width: 48, height: 48)
                                Text(InventoryCopy.row(stack))
                                Spacer(minLength: 8)
                                PhoneLinkChevron().foregroundStyle(.secondary)
                            }.frame(minHeight: 44)
                        }
                        .phoneLinkIndicatorHidden()
                    }
                    // Listed so it is never invisible; it is read or opened from its slot.
                    ForEach(clueScrolls.bag.entries) { entry in
                        HStack {
                            PhoneClueScrollArt(entry: entry, fit: .slot).frame(width: 48, height: 48)
                            Text(PhoneClueScrollArt.label(for: entry))
                        }.frame(minHeight: 44)
                    }
                }.navigationTitle("Inventory")
                    .onAppear { bag.place.overflowChoice = nil }
                    .toolbar {
                        Button { showsOverflow = false } label: { Text("Done").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                    }
            }
        }
        .keepsInventory(bag, isActive: isActive, cancelDrag: cancelDrag, adopt: {
            arrangement = $0
            arrangementScope = bag.scope
        }, reconcile: reconcile)
        .onChange(of: fingerIsDown) { _, down in if !down { cancelDrag() } }
        .onAppear { bag.opensOnPhone(isActive: isActive) }
        .navigationDestination(item: $examinedCopyID) { copyID in
            PhoneInventoryItemDetail(viewModel: viewModel, copyID: copyID, bag: bag)
        }
        .confirmationDialog(
            pendingDrop.map(InventoryCopy.dropQuestion) ?? "Drop this item?",
            isPresented: Binding(
                get: { isInFront && pendingDrop != nil },
                set: { isPresented in if !isPresented, isInFront { $pendingDrop.wrappedValue = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pendingDrop {
                Button(InventoryCopy.drop, role: .destructive) { bag.drop(pendingDrop) }
            }
            Button(InventoryCopy.keep, role: .cancel) {}
        } message: {
            Text(InventoryCopy.dropWarning)
        }
        .background { PhoneDestinationBackground() }
        .containerBackground(.clear, for: .navigation)
        .containerIdentifier("phone.inventory.screen")
    }

    @ViewBuilder
    private func slot(index: Int, height: CGFloat) -> some View {
        let id = arrangement.slots[index]
        let hasMenuOpen = menuIndex == index
        let isMixSource = mixingFrom != nil && bag.stack(id)?.itemID == mixingFrom
        let cell = ZStack {
            RoundedRectangle(cornerRadius: 6).fill(IronroadStyle.figure.opacity(hasMenuOpen || isMixSource ? 0.16 : 0))
            InventoryBagArt(bag: bag, id: id).opacity(drag?.id == id && id != nil ? 0.2 : 1)
                .accessibilityIdentifier("phone.inventory.slot.\(index).content.\(bag.contentTag(for: id))")
        }
        .frame(height: height).frame(maxWidth: .infinity)
        .clipped()
        .modifier(PhonePanelCell())
        .overlay { RoundedRectangle(cornerRadius: 5).stroke(IronroadStyle.figure,
            lineWidth: targetedSlot == index || hasMenuOpen || isMixSource ? 2 : 0).allowsHitTesting(false) }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: InventorySlotFrames.self,
                    value: [index: proxy.frame(in: .named("phone.inventory.bag"))])
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !bag.place.mixIsUpdating, !bag.wearIsUpdating, !bag.finishesMix(with: id) else { return }
            if id == InventoryArrangement.currencyID { showsStall = bag.stallIsReachable }
            else if let clue = bag.clue(id) { use(clue) }
            else if bag.menuContent(for: id) != nil { menuIndex = index }
            else if let stack = bag.stack(id) { selectedBagItem = .init(stack: stack) }
        }
        .containerIdentifier("phone.inventory.slot.\(index)")
        if let id {
            let draggable = cell.highPriorityGesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named("phone.inventory.bag"))
                    .updating($fingerIsDown) { _, down, _ in down = true }
                    .onChanged { value in
                        guard !bag.place.mixIsUpdating, mixingFrom == nil, isActive, bag.availableIDs.contains(id), let frame = slotFrames[index] else { return }
                        if drag == nil {
                            drag = InventoryFingerDrag(id: id, scope: bag.scope, source: index, location: value.location,
                                offset: CGSize(width: frame.midX - value.startLocation.x, height: frame.midY - value.startLocation.y))
                        }
                        guard drag?.id == id, drag?.scope == bag.scope else { cancelDrag(); return }
                        drag?.location = value.location
                        targetedSlot = slot(at: value.location)
                    }
                    .onEnded { value in
                        if isActive, drag?.scope == bag.scope, let destination = slot(at: value.location) {
                            move(id, to: destination)
                        }
                        cancelDrag()
                    }
            )
            draggable
        } else { cell }
    }

    /// A scroll is laid open to read; a casket is shown sealed, and opens on
    /// the next tap.
    private func use(_ clue: ClueScrollBag.Entry) {
        switch clue.kind {
        case .scroll: readingClueID = clue.id
        case .casket: bag.showCasket(clue)
        }
    }

    private func examine(_ id: String) {
        if let item = bag.equipment(id) { examinedCopyID = item.id }
        else if let stack = bag.stack(id) { selectedBagItem = .init(stack: stack) }
    }

    private func slot(at point: CGPoint) -> Int? {
        slotFrames.first { $0.value.contains(point) }?.key
    }

    private func cancelDrag() { drag = nil; targetedSlot = nil }

    private func reconcile() {
        let sameScope = arrangementScope == bag.scope
        if !sameScope { cancelDrag() }
        arrangement = bag.reconciledArrangement()
        arrangementScope = bag.scope
        if let drag, !arrangement.slots.contains(drag.id) { cancelDrag() }
    }

    private func move(_ id: String, to index: Int) {
        guard arrangementScope == bag.scope, let next = bag.moved(id, to: index, in: arrangement) else { return }
        arrangement = next
    }
}

struct InventoryFingerDrag {
    let id: String
    let scope: String
    let source: Int
    var location: CGPoint
    let offset: CGSize
}

private struct InventorySlotFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

/// The bag equipment item menu: the item's name once as a heading, then one
/// row per verb (Ollie, 2026-09-23). Kept pure and separate from the view so
/// the row order, wording, identifiers and placement are unit-testable
/// without SwiftUI.
enum PhoneBagItemMenu {
    struct Row: Identifiable {
        let action: Action
        let verb: String
        let itemName: String?
        let isEnabled: Bool
        let accessibilityIdentifier: String

        var id: Action { action }
    }

    enum Action: Hashable, CaseIterable {
        case use
        case drink
        case equip
        case wear
        case repair
        case drop
        case rub
        case whetstone
        case examine
        case cancel
    }

    /// `equipVerb` is how the piece is put on in the traveller's words: Wield
    /// for a weapon, Equip where the catalogue does not say. A broken piece
    /// offers its repair there instead, and nothing while repairs are stopped.
    static func rows(itemName: String, equipVerb: String, isUpdating: Bool, isBroken: Bool = false, canRepair: Bool = true) -> [Row] {
        let first = isBroken ? repairRow(itemName) : Row(action: .equip, verb: equipVerb, itemName: itemName, isEnabled: !isUpdating,
            accessibilityIdentifier: "phone.inventory.menu.equip")
        return (isBroken && !canRepair ? [] : [first]) + [
            Row(action: .drop, verb: "Drop", itemName: itemName, isEnabled: !isUpdating,
                accessibilityIdentifier: "phone.inventory.menu.drop"),
            Row(action: .examine, verb: "Examine", itemName: itemName, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.examine"),
            Row(action: .cancel, verb: "Cancel", itemName: nil, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.cancel")
        ]
    }

    private static func repairRow(_ itemName: String?) -> Row {
        Row(action: .repair, verb: GearWearCopy.repairWord, itemName: itemName, isEnabled: true,
            accessibilityIdentifier: "phone.inventory.menu.repair")
    }

    /// An ingredient's or a drink's menu: what `BagDrinkPresentation` offers it,
    /// then Examine. Nil for anything else.
    static func mixRows(for itemID: ItemID, isUpdating: Bool) -> [Row]? {
        let actions = BagDrinkPresentation.actions(for: itemID, mixingAvailable: true)
        guard !actions.isEmpty else { return nil }
        let name = ItemCatalog.item(itemID)?.name
        let offered = actions.map { action -> Row in
            switch action {
            case .drink:
                return Row(action: .drink, verb: action.verb, itemName: name, isEnabled: !isUpdating,
                           accessibilityIdentifier: "phone.inventory.menu.drink")
            case .use:
                return Row(action: .use, verb: action.verb, itemName: name, isEnabled: !isUpdating,
                           accessibilityIdentifier: "phone.inventory.menu.use")
            }
        }
        return offered + [
            Row(action: .examine, verb: "Examine", itemName: name, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.examine"),
            Row(action: .cancel, verb: "Cancel", itemName: nil, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.cancel")
        ]
    }

    /// A bag stack's menu when it has a worn slot (`it-wear-armour`): Wear or
    /// Wield, then Examine. Nil for an item with no slot, which keeps opening
    /// its detail sheet on a tap. Keeps the equipment menu's `equip` identifier
    /// so a test that taps the first row finds it on either menu.
    static func wearRows(for itemID: ItemID, isUpdating: Bool, isBroken: Bool = false, canRepair: Bool = true) -> [Row]? {
        guard let verb = BagWearAction.verb(for: itemID) else { return nil }
        let name = ItemCatalog.item(itemID)?.name
        let first = isBroken ? repairRow(name) : Row(action: .wear, verb: verb, itemName: name, isEnabled: !isUpdating,
            accessibilityIdentifier: "phone.inventory.menu.equip")
        return (isBroken && !canRepair ? [] : [first]) + [
            Row(action: .examine, verb: "Examine", itemName: name, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.examine"),
            Row(action: .cancel, verb: "Cancel", itemName: nil, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.cancel")
        ]
    }

    /// A lamp's menu (`it-lamps`): Rub opens the skill picker, as RuneScape's
    /// lamp does; Examine opens the stack's detail.
    static func lampRows(lampName: String) -> [Row] {
        [
            Row(action: .rub, verb: LampSpendPresentation.menuVerb, itemName: lampName, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.rub"),
            Row(action: .examine, verb: "Examine", itemName: lampName, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.examine"),
            Row(action: .cancel, verb: "Cancel", itemName: nil, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.cancel")
        ]
    }

    /// A Whetstone's (`it-charged-items`): Use opens the skill sheet.
    static func whetstoneRows(name: String) -> [Row] {
        [
            Row(action: .whetstone, verb: Whetstone.verb, itemName: name, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.whetstone"),
            Row(action: .examine, verb: "Examine", itemName: name, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.examine"),
            Row(action: .cancel, verb: "Cancel", itemName: nil, isEnabled: true,
                accessibilityIdentifier: "phone.inventory.menu.cancel")
        ]
    }

    // `BagItemContextMenuView`'s layout: the heading, then a 1pt divider and a
    // 44pt button per row, inside 2pt of padding top and bottom. The height
    // follows the rows actually shown, so the four-row equipment menu keeps
    // its size and the three-row lamp menu is shorter. Kept short enough that
    // every slot on an iPhone 17 Pro bag has room for the menu above or below.
    static let headingHeight: CGFloat = 30
    static let rowHeight: CGFloat = 44
    static let verticalPadding: CGFloat = 2
    static let equipmentRowCount = 4

    static func popupHeight(rowCount: Int) -> CGFloat {
        verticalPadding * 2 + headingHeight + CGFloat(rowCount) * (1 + rowHeight)
    }

    /// Where the menu opens for a tapped slot, in the bag's coordinates: full
    /// width below the item, or above it when the room below runs out, so the
    /// item stays in view. Only when the bag is too short for either does it
    /// open beside the item, on the side with more room.
    struct Placement: Equatable {
        /// The menu edge that faces the item and carries the pointer.
        enum PointerEdge: Equatable { case top, bottom, leading, trailing }

        let frame: CGRect
        /// The notch from the menu towards the item. It reaches
        /// `pointerOverlap` into the menu so its base hides the menu's border.
        let pointer: CGRect
        let pointerEdge: PointerEdge
    }

    static let gap: CGFloat = 8
    static let sideWidth: CGFloat = 200
    static let pointerOverlap: CGFloat = 2
    private static let pointerBreadth: CGFloat = 18
    private static let pointerDepth: CGFloat = 6
    /// Keeps the pointer clear of the menu's rounded corners.
    private static let pointerInset: CGFloat = 14

    /// With a `width`, the menu is no wider than that and starts at the item's own edge.
    static func placement(for slot: CGRect, in container: CGSize, rowCount: Int = equipmentRowCount,
                          width: CGFloat? = nil) -> Placement {
        let height = popupHeight(rowCount: rowCount)
        let belowY = slot.maxY + gap
        let aboveY = slot.minY - gap - height
        let fitsBelow = belowY + height <= container.height
        if fitsBelow || aboveY >= 0 {
            let across = min(container.width, width ?? container.width)
            let frame = CGRect(x: clamp(slot.minX, 0, container.width - across), y: fitsBelow ? belowY : aboveY,
                               width: across, height: height)
            let centre = clamp(slot.midX, frame.minX + pointerInset, frame.maxX - pointerInset)
            let pointer = CGRect(x: centre - pointerBreadth / 2,
                                 y: fitsBelow ? frame.minY - pointerDepth : frame.maxY - pointerOverlap,
                                 width: pointerBreadth, height: pointerDepth + pointerOverlap)
            return Placement(frame: frame, pointer: pointer, pointerEdge: fitsBelow ? .top : .bottom)
        }

        let roomRight = container.width - slot.maxX - gap
        let roomLeft = slot.minX - gap
        let opensRight = roomRight >= roomLeft
        let width = min(sideWidth, opensRight ? roomRight : roomLeft)
        let y = clamp(slot.midY - height / 2, 0, max(0, container.height - height))
        let frame = CGRect(x: opensRight ? slot.maxX + gap : slot.minX - gap - width, y: y, width: width, height: height)
        let centre = clamp(slot.midY, frame.minY + pointerInset, frame.maxY - pointerInset)
        let pointer = CGRect(x: opensRight ? frame.minX - pointerDepth : frame.maxX - pointerOverlap,
                             y: centre - pointerBreadth / 2,
                             width: pointerDepth + pointerOverlap, height: pointerBreadth)
        return Placement(frame: frame, pointer: pointer, pointerEdge: opensRight ? .leading : .trailing)
    }

    private static func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        min(max(value, lower), upper)
    }
}

/// The stone-framed popup itself: the item's name, then `PhoneBagItemMenu.rows`.
/// `PhoneBagItemMenu.placement` decides where it opens; tap-outside dismissal
/// is the transparent catcher in `PhoneInventoryScreen`.
struct BagItemContextMenuView: View {
    let title: String
    let rows: [PhoneBagItemMenu.Row]
    let onAction: (PhoneBagItemMenu.Action) -> Void
    var border = IronroadStyle.phoneBronze

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(IronroadStyle.gameFont(size: 17))
                .foregroundStyle(IronroadStyle.figure)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: PhoneBagItemMenu.headingHeight)
            ForEach(rows) { row in
                Rectangle().fill(IronroadStyle.phoneBevelDark).frame(height: 1).padding(.horizontal, 6)
                menuRow(row)
            }
        }
        .padding(.vertical, PhoneBagItemMenu.verticalPadding)
        .stoneSurface(IronroadStyle.phoneWell, border: border, cornerRadius: 5, seed: 5_180, shadow: true)
    }

    private func menuRow(_ row: PhoneBagItemMenu.Row) -> some View {
        Button(action: { onAction(row.action) }) {
            Text(row.verb)
                .font(IronroadStyle.gameFont(size: 19))
                .foregroundStyle(IronroadStyle.cream)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: PhoneBagItemMenu.rowHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!row.isEnabled)
        .opacity(row.isEnabled ? 1 : 0.45)
        .accessibilityIdentifier(row.accessibilityIdentifier)
    }
}

/// The notch that joins the menu to the tapped item, so the menu reads as
/// coming out of it. Its base lies inside the menu, over the menu's border;
/// only the two sides outside the menu are outlined.
struct BagMenuPointer: View {
    let edge: PhoneBagItemMenu.Placement.PointerEdge
    var border = IronroadStyle.phoneBronze

    var body: some View {
        ZStack {
            BagMenuPointerShape(edge: edge, outlineOnly: false).fill(IronroadStyle.phoneWell)
            BagMenuPointerShape(edge: edge, outlineOnly: true).stroke(border, lineWidth: 1)
        }
    }
}

private struct BagMenuPointerShape: Shape {
    let edge: PhoneBagItemMenu.Placement.PointerEdge
    let outlineOnly: Bool

    func path(in rect: CGRect) -> Path {
        let (baseStart, tip, baseEnd): (CGPoint, CGPoint, CGPoint) = switch edge {
        case .top: (CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY))
        case .bottom: (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.minY))
        case .leading: (CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.maxY))
        case .trailing: (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.midY), CGPoint(x: rect.minX, y: rect.maxY))
        }
        var path = Path()
        if outlineOnly {
            // Start each side where it crosses the menu's edge, not at the base.
            let depth = edge == .top || edge == .bottom ? rect.height : rect.width
            let t = PhoneBagItemMenu.pointerOverlap / depth
            func along(_ from: CGPoint) -> CGPoint {
                CGPoint(x: from.x + (tip.x - from.x) * t, y: from.y + (tip.y - from.y) * t)
            }
            path.move(to: along(baseStart))
            path.addLine(to: tip)
            path.addLine(to: along(baseEnd))
        } else {
            path.move(to: baseStart)
            path.addLine(to: tip)
            path.addLine(to: baseEnd)
            path.closeSubpath()
        }
        return path
    }
}
