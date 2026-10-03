import IronroadCore
import SwiftUI

struct PhoneInventoryScreen: View {
    @ObservedObject var viewModel: PhoneEquipmentViewModel
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var lampSpends: PhoneLampSpendBook
    @ObservedObject var clueScrolls: PhoneClueScrollStore
    var isActive = true
    var bagItems: [ItemStack] = []
    var bagReady = true
    var bagIsLoading = false
    /// What the bag reports worn, slot by slot (`PhoneBagStore.worn`).
    var bagWorn: [WornSlot: ItemID] = [:]
    var bagIsUpdating = false
    var wearErrorMessage: String?
    /// Re-reads the bag (and the skills) after lamps are rubbed or a clue
    /// casket is opened.
    var onBagChanged: @MainActor () async -> Void = {}
    /// Wears a bag item in its slot, or takes the slot's item off when the
    /// item is nil (audit F34: owned armour had no way to be worn).
    var onWear: @MainActor (ItemID?, WornSlot) async -> Void = { _, _ in }
    @State private var selectedBagItem: EventBagSelection?
    @State private var rubbingLamp: EventBagSelection?
    @State private var showsOverflow = false
    @State private var showsFinds = false
    @State private var showsLampRecovery = false
    @State private var arrangement = InventoryArrangement()
    @State private var arrangementScope: String?
    @State private var slotFrames: [Int: CGRect] = [:]
    @State private var drag: InventoryFingerDrag?
    @GestureState private var fingerIsDown = false
    @State private var targetedSlot: Int?
    @State private var examinedCopyID: String?
    @State private var accessibleMoveID: String?
    @State private var menuIndex: Int?
    @State private var pendingDrop: OwnedEquipmentItemPayload?
    @State private var readingClueID: String?

    private var balance: Int64 { skills.kinetics?.balance ?? 0 }
    private var items: [OwnedEquipmentItemPayload] { viewModel.inventoryReady ? viewModel.state.items.filter { !$0.isEquipped } : [] }
    private var availableIDs: [String] {
        (balance > 0 ? [InventoryArrangement.currencyID] : []) + items.map { $0.id } + bagItems.map { "bag:\($0.itemID.rawValue)" }
            + clueScrolls.bag.entries.map(\.id)
    }
    private var scope: String { "\(ReadRequestIdentity.current(settings).scope):\(settings.configurationVersion)" }

    private func equipmentItem(at index: Int) -> OwnedEquipmentItemPayload? {
        guard let id = arrangement.slots[index] else { return nil }
        return items.first { $0.id == id }
    }

    private func lampStack(at index: Int) -> ItemStack? {
        guard let id = arrangement.slots[index] else { return nil }
        return bagItems.first { "bag:\($0.itemID.rawValue)" == id && LampGrade(itemID: $0.itemID) != nil }
    }

    private func bagStack(at index: Int) -> ItemStack? {
        guard let id = arrangement.slots[index] else { return nil }
        return bagItems.first { "bag:\($0.itemID.rawValue)" == id }
    }

    /// The menu a tapped slot opens: equipment gets Equip/Drop/Examine, a
    /// lamp gets Rub/Examine, an item with a worn slot gets Wear (or Remove)
    /// and Examine. Other bag stacks open their detail directly.
    private func menuContent(at index: Int) -> (title: String, rows: [PhoneBagItemMenu.Row])? {
        if let item = equipmentItem(at: index) {
            return (item.item.name, PhoneBagItemMenu.rows(itemName: item.item.name, isUpdating: viewModel.isUpdating))
        }
        if let stack = bagStack(at: index) {
            return PhoneBagItemMenu.stackMenu(for: stack, worn: bagWorn, isUpdating: bagIsUpdating)
        }
        return nil
    }

    var body: some View {
        GeometryReader { proxy in
            let rowHeight = max(30, (proxy.size.height - 40 - 36) / 7)
            VStack(spacing: 8) {
                // All 28 slots fit the panel. No scroll or refresh recognizer competes with a finger move.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(0..<InventoryArrangement.capacity, id: \.self) { index in
                        slot(index: index, height: rowHeight)
                    }
                }
                .accessibilityIdentifier("phone.inventory.grid")
                // The summary and the link to what workouts have found share
                // the line under the grid; the link names what it opens (F28).
                HStack(spacing: 8) {
                    Text("\(arrangement.slots.compactMap { $0 }.count) OF 28 SLOTS USED")
                        .ironroadText(.number).foregroundStyle(IronroadStyle.figure)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityIdentifier("phone.inventory.summary")
                    Spacer(minLength: 4)
                    Button { showsFinds = true } label: {
                        HStack(spacing: 4) {
                            Text("Found equipment").ironroadText(.link).lineLimit(1).minimumScaleFactor(0.8)
                            PhoneLinkChevron()
                        }
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IronroadStyle.cream)
                    .accessibilityIdentifier("phone.inventory.finds")
                }
                .padding(.horizontal, 5)
                .frame(maxWidth: .infinity, minHeight: 32)
                .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1) }
                if let error = viewModel.errorMessage ?? wearErrorMessage {
                    Text(error).ironroadText(.body, size: 14).foregroundStyle(IronroadStyle.cream)
                }
            }
            // The whole bag, summary line included, is one coordinate space so
            // the menu can open over the summary when an item sits low.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .coordinateSpace(name: "phone.inventory.bag")
            .onPreferenceChange(InventorySlotFrames.self) { slotFrames = $0 }
            .overlay(alignment: .topLeading) {
                if let drag, let frame = slotFrames[drag.source] {
                    artwork(for: drag.id)
                        .frame(width: frame.width, height: frame.height)
                        .shadow(color: .black.opacity(0.6), radius: 5, y: 3)
                        .position(x: drag.location.x + drag.offset.width, y: drag.location.y + drag.offset.height)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topLeading) {
                if let menuIndex, let menu = menuContent(at: menuIndex), let frame = slotFrames[menuIndex] {
                    let placement = PhoneBagItemMenu.placement(for: frame, in: proxy.size, rowCount: menu.rows.count)
                    ZStack(alignment: .topLeading) {
                        Color.black.opacity(0.001)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture { self.menuIndex = nil }
                            .accessibilityHidden(true)
                        BagItemContextMenuView(
                            title: menu.title,
                            rows: menu.rows,
                            onAction: { perform($0, at: menuIndex) }
                        )
                        .frame(width: placement.frame.width, height: placement.frame.height)
                        .position(x: placement.frame.midX, y: placement.frame.midY)
                        BagMenuPointer(edge: placement.pointerEdge)
                            .frame(width: placement.pointer.width, height: placement.pointer.height)
                            .position(x: placement.pointer.midX, y: placement.pointer.midY)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            .overlay {
                if let readingClueID, let entry = clueScrolls.bag.entry(for: readingClueID), entry.kind == .scroll {
                    PhoneClueScrollParchment(scroll: entry.scroll) { self.readingClueID = nil }
                }
            }
            // Kept off the outer view, which already carries two sheets.
            .sheet(item: $clueScrolls.openedCasket) { opened in
                PhoneWorkoutDropResultSheet(opened: opened, workoutTitle: "Clue scroll", eyebrow: "CLUE CASKET")
            }
            .alert("Casket not opened", isPresented: Binding(
                get: { clueScrolls.casketErrorMessage != nil },
                set: { if !$0 { clueScrolls.casketErrorMessage = nil } })) {
                    Button("OK", role: .cancel) { clueScrolls.casketErrorMessage = nil }
                } message: { Text(clueScrolls.casketErrorMessage ?? "") }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                if lampSpends.needsRecovery {
                    Button("Check unfinished lamp spend") { showsLampRecovery = true }
                        .ironroadText(.link, size: 17).frame(minHeight: 44).padding(.horizontal, 12)
                        .foregroundStyle(IronroadStyle.figure)
                        .accessibilityIdentifier("phone.inventory.lamp-recovery")
                }
                if availableIDs.count > InventoryArrangement.capacity {
                    Button("More items (\(availableIDs.count - InventoryArrangement.capacity))") { menuIndex = nil; showsOverflow = true }
                        .ironroadText(.link, size: 17).frame(minHeight: 44).padding(.horizontal, 12)
                        .foregroundStyle(IronroadStyle.cream)
                }
            }
        }
        .sheet(isPresented: $showsLampRecovery) {
            NavigationStack {
                ScrollView { PhoneLampRecoveryPanel(book: lampSpends, onRecovered: onBagChanged).padding() }
                    .background(IronroadStyle.background).navigationTitle("Lamp recovery")
                    .toolbar { Button("Done") { showsLampRecovery = false }.frame(minWidth: 44, minHeight: 44) }
            }
        }
        .sheet(item: $selectedBagItem) { selection in PhoneBagItemDetail(stack: selection.stack) }
        .sheet(isPresented: $showsFinds) {
            PhoneEquipmentDiscoveryDestination(settings: settings)
        }
        .sheet(item: $rubbingLamp) { selection in
            if let grade = LampGrade(itemID: selection.stack.itemID) {
                PhoneLampSpendSheet(grade: grade,
                                    held: bagItems.first { $0.itemID == grade.itemID }?.quantity ?? 0,
                                    skills: skills, settings: settings, book: lampSpends, onSpent: onBagChanged)
            }
        }
        .sheet(isPresented: $showsOverflow) {
            NavigationStack {
                List {
                    ForEach(items, id: \.id) { item in
                        NavigationLink {
                            PhoneInventoryItemDetail(viewModel: viewModel, copyID: item.id)
                        } label: {
                            HStack {
                                ItemArtwork(itemID: item.item.id.itemID, fit: .slot).frame(width: 48, height: 48)
                                Text(item.item.name)
                                Spacer(minLength: 8)
                                PhoneLinkChevron().foregroundStyle(.secondary)
                            }.frame(minHeight: 44)
                        }
                        .phoneLinkIndicatorHidden()
                    }
                    ForEach(bagItems, id: \.itemID) { stack in
                        NavigationLink {
                            PhoneBagItemDetail(stack: stack, embedded: true)
                        } label: {
                            HStack {
                                PhoneBagItemArt(stack: stack, fit: .slot).frame(width: 48, height: 48)
                                Text("\(ItemCatalog.item(stack.itemID)?.name ?? stack.itemID.rawValue) × \(stack.quantity)")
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
                }.navigationTitle("Bag")
                    .toolbar { Button("Done") { showsOverflow = false }.frame(minWidth: 44, minHeight: 44) }
            }
        }
        .onChange(of: settings.inventoryArrangementRevision) { _, _ in
            cancelDrag()
            accessibleMoveID = nil
            // Companion order can be newer than this screen's last item read.
            // Applying it must not infer deletions from older local facts.
            arrangement = settings.inventoryArrangement
            arrangementScope = scope
        }
        .onChange(of: bagReady) { _, _ in reconcile() }
        .onChange(of: clueScrolls.bag) { _, bag in
            if let readingClueID, bag.entry(for: readingClueID)?.kind != .scroll { self.readingClueID = nil }
            reconcile()
        }
        .onChange(of: bagIsLoading) { _, loading in if !loading { reconcile() } }
        .onChange(of: availableIDs, initial: true) { _, _ in reconcile() }
        .onChange(of: skills.isLoading) { _, loading in if !loading { reconcile() } }
        .onChange(of: viewModel.hasLoadedOnce) { _, _ in reconcile() }
        .onChange(of: viewModel.isLoading) { _, loading in if !loading { reconcile() } }
        .onChange(of: viewModel.isUpdating) { _, updating in if !updating { reconcile() } }
        .onChange(of: fingerIsDown) { _, down in if !down { cancelDrag() } }
        .onChange(of: isActive) { _, active in
            if !active { cancelDrag(); accessibleMoveID = nil; menuIndex = nil; pendingDrop = nil; readingClueID = nil }
        }
        .onChange(of: settings.configurationVersion) { _, _ in
            examinedCopyID = nil
            pendingDrop = nil
            selectedBagItem = nil
            rubbingLamp = nil
            readingClueID = nil
            showsOverflow = false
            accessibleMoveID = nil
            menuIndex = nil
            cancelDrag()
            reconcile()
        }
        .navigationDestination(item: $examinedCopyID) { copyID in
            PhoneInventoryItemDetail(viewModel: viewModel, copyID: copyID)
        }
        .confirmationDialog(
            pendingDrop.map { "Drop the \($0.item.name)?" } ?? "Drop this item?",
            isPresented: Binding(
                get: { pendingDrop != nil },
                set: { isPresented in if !isPresented { pendingDrop = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pendingDrop {
                Button("Drop", role: .destructive) {
                    Task { await viewModel.discard(copyID: pendingDrop.copyID) }
                }
            }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("You can find another, but this one is gone.")
        }
        .background { PhoneDestinationBackground() }
        .containerBackground(.clear, for: .navigation)
        .accessibilityIdentifier("phone.inventory.screen")
    }

    @ViewBuilder
    private func artwork(for id: String?) -> some View {
        if id == InventoryArrangement.currencyID {
            KineticsInventoryIcon(balance: balance, artScale: 1.3)
        } else if let stack = bagItems.first(where: { "bag:\($0.itemID.rawValue)" == id }) {
            PhoneBagItemArt(stack: stack, fit: .slot)
        } else if let id, let entry = clueScrolls.bag.entry(for: id) {
            PhoneClueScrollArt(entry: entry, fit: .slot)
                .opacity(clueScrolls.openingIDs.contains(id) ? 0.45 : 1)
        } else if let item = items.first(where: { $0.id == id }) {
            ItemArtwork(itemID: item.item.id.itemID, fit: .slot, interpolation: .none)
        }
    }

    @ViewBuilder
    private func slot(index: Int, height: CGFloat) -> some View {
        let id = arrangement.slots[index]
        let item = equipmentItem(at: index)
        let bagItem = bagItems.first { "bag:\($0.itemID.rawValue)" == id }
        let clue = id.flatMap { clueScrolls.bag.entry(for: $0) }
        let label = id == InventoryArrangement.currencyID ? "\(balance) Kinetics"
            : item?.item.name ?? bagItem.map { "\(ItemCatalog.item($0.itemID)?.name ?? $0.itemID.rawValue), \($0.quantity)" }
            ?? clue.map(PhoneClueScrollArt.label(for:)) ?? "Empty"
        let hasMenuOpen = menuIndex == index
        let cell = ZStack {
            RoundedRectangle(cornerRadius: 6).fill(IronroadStyle.figure.opacity(hasMenuOpen ? 0.16 : 0))
            artwork(for: id).opacity(drag?.id == id && id != nil ? 0.2 : 1)
        }
        .frame(height: height).frame(maxWidth: .infinity)
        .clipped()
        .modifier(PhonePanelCell())
        .overlay { RoundedRectangle(cornerRadius: 5).stroke(IronroadStyle.figure,
            lineWidth: targetedSlot == index || hasMenuOpen ? 2 : 0).allowsHitTesting(false) }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: InventorySlotFrames.self,
                    value: [index: proxy.frame(in: .named("phone.inventory.bag"))])
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let moving = accessibleMoveID { move(moving, to: index); accessibleMoveID = nil }
            else if let clue { use(clue) }
            else if let bagItem {
                if PhoneBagItemMenu.stackMenu(for: bagItem, worn: bagWorn, isUpdating: bagIsUpdating) != nil {
                    menuIndex = index
                } else { selectedBagItem = .init(stack: bagItem) }
            }
            else if item != nil { menuIndex = index }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Slot \(index + 1), \(label)")
        .accessibilityAddTraits(hasMenuOpen ? .isSelected : [])
        .accessibilityHint(id == nil ? "Drop an item here" : "Drag to arrange")
        .accessibilityIdentifier("phone.inventory.slot.\(index)")
        .accessibilityAction(named: "Place selected item here") {
            if let moving = accessibleMoveID { move(moving, to: index); accessibleMoveID = nil }
        }
        if let id {
            let draggable = cell.highPriorityGesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named("phone.inventory.bag"))
                    .updating($fingerIsDown) { _, down, _ in down = true }
                    .onChanged { value in
                        guard isActive, availableIDs.contains(id), let frame = slotFrames[index] else { return }
                        if drag == nil {
                            drag = InventoryFingerDrag(id: id, scope: scope, source: index, location: value.location,
                                offset: CGSize(width: frame.midX - value.startLocation.x, height: frame.midY - value.startLocation.y))
                        }
                        guard drag?.id == id, drag?.scope == scope else { cancelDrag(); return }
                        drag?.location = value.location
                        targetedSlot = slot(at: value.location)
                    }
                    .onEnded { value in
                        if isActive, drag?.scope == scope, let destination = slot(at: value.location) {
                            move(id, to: destination)
                        }
                        cancelDrag()
                    }
            )
            .accessibilityAction(named: "Pick up to move") { accessibleMoveID = id }
            .accessibilityAction(named: "Cancel move") { accessibleMoveID = nil }
            if item != nil {
                draggable
                    .accessibilityAction(named: "Equip") { equipFromMenu(index: index) }
                    .accessibilityAction(named: "Drop") { dropFromMenu(index: index) }
                    .accessibilityAction(named: "Examine") { examineFromMenu(index: index) }
            } else if let clue {
                draggable
                    .accessibilityAction(named: clue.kind == .scroll ? "Read" : "Open") { use(clue) }
            } else if bagItem.flatMap({ LampGrade(itemID: $0.itemID) }) != nil {
                draggable
                    .accessibilityAction(named: "Rub") { rubFromMenu(index: index) }
                    .accessibilityAction(named: "Examine") { examineFromMenu(index: index) }
            } else if let wear = bagItem.flatMap({ BagWearAction.action(for: $0.itemID, worn: bagWorn) }) {
                draggable
                    .accessibilityAction(named: wear == .remove(wear.slot) ? "Remove" : "Wear") {
                        wearFromMenu(index: index)
                    }
                    .accessibilityAction(named: "Examine") { examineFromMenu(index: index) }
            } else {
                draggable
            }
        } else { cell }
    }

    private func equipFromMenu(index: Int) {
        guard let item = equipmentItem(at: index), !viewModel.isUpdating else { return }
        menuIndex = nil
        Task {
            await viewModel.equip(copyID: item.copyID)
            // Equipping the Barbell takes any bag weapon and shield off.
            await onBagChanged()
        }
    }

    private func wearFromMenu(index: Int) {
        guard let stack = bagStack(at: index), !bagIsUpdating,
              let action = BagWearAction.action(for: stack.itemID, worn: bagWorn) else { return }
        menuIndex = nil
        switch action {
        case .wear(let slot): Task { await onWear(stack.itemID, slot) }
        case .remove(let slot): Task { await onWear(nil, slot) }
        }
    }

    private func dropFromMenu(index: Int) {
        guard let item = equipmentItem(at: index), !viewModel.isUpdating else { return }
        menuIndex = nil
        pendingDrop = item
    }

    /// A scroll is laid open to read; a casket is opened straight away, as
    /// OSRS's Open does.
    private func use(_ clue: ClueScrollBag.Entry) {
        switch clue.kind {
        case .scroll: readingClueID = clue.id
        case .casket: Task { if await clueScrolls.openCasket(clue.id) { await onBagChanged() } }
        }
    }

    private func examineFromMenu(index: Int) {
        menuIndex = nil
        if let item = equipmentItem(at: index) { examinedCopyID = item.id }
        else if let stack = bagStack(at: index) { selectedBagItem = .init(stack: stack) }
    }

    private func rubFromMenu(index: Int) {
        guard let stack = lampStack(at: index) else { return }
        menuIndex = nil
        rubbingLamp = .init(stack: stack)
    }

    private func perform(_ action: PhoneBagItemMenu.Action, at index: Int) {
        switch action {
        case .equip: equipFromMenu(index: index)
        case .drop: dropFromMenu(index: index)
        case .examine: examineFromMenu(index: index)
        case .rub: rubFromMenu(index: index)
        case .wear, .remove: wearFromMenu(index: index)
        case .cancel: menuIndex = nil
        }
    }

    private func slot(at point: CGPoint) -> Int? {
        slotFrames.first { $0.value.contains(point) }?.key
    }

    private func cancelDrag() { drag = nil; targetedSlot = nil }

    private func reconcile() {
        let sameScope = arrangementScope == scope
        if !sameScope { cancelDrag() }
        var canonical = settings.inventoryArrangement
        // A refresh has not established item absence until both reads succeed.
        if skills.kinetics != nil, !skills.isLoading, skills.errorMessage == nil,
           viewModel.inventoryReady, !viewModel.isLoading, !viewModel.isUpdating, viewModel.errorMessage == nil,
           bagReady, !bagIsLoading,
           InventoryReadFreshness.canReconcile(companionAcceptedAt: settings.inventoryCompanionAcceptedAt,
               equipmentReadStartedAt: viewModel.lastSuccessfulReadStartedAt,
               skillsReadStartedAt: skills.lastSuccessfulReadStartedAt) {
            canonical = canonical.mappingLegacyEquipmentKeys(to: items)
            canonical.reconcile(availableIDs: clueScrolls.bag.reconcilableIDs(availableIDs, placed: canonical.slots))
            settings.saveInventoryArrangement(canonical)
        }
        arrangement = canonical
        if let menuIndex, menuContent(at: menuIndex) == nil { self.menuIndex = nil }
        arrangementScope = scope
        if let drag, !arrangement.slots.contains(drag.id) { cancelDrag() }
    }

    @discardableResult
    private func move(_ id: String, to index: Int) -> Bool {
        guard availableIDs.contains(id), arrangementScope == scope else { return false }
        var next = arrangement
        guard next.move(id, to: index) else { return false }
        arrangement = next
        settings.saveInventoryArrangement(next)
        return true
    }
}

private struct InventoryFingerDrag {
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
/// row per verb (Ollie, 2026-09-23). Each row's VoiceOver label still names
/// the item. Kept pure and separate from the view so the row order, wording,
/// identifiers and placement are unit-testable without SwiftUI.
enum PhoneBagItemMenu {
    struct Row: Identifiable {
        let action: Action
        let verb: String
        let itemName: String?
        let isEnabled: Bool
        let accessibilityIdentifier: String

        var id: Action { action }
        var accessibilityLabel: String { [verb, itemName].compactMap { $0 }.joined(separator: " ") }
    }

    enum Action: Hashable, CaseIterable {
        case equip
        case drop
        case rub
        case wear
        case remove
        case examine
        case cancel
    }

    static func rows(itemName: String, isUpdating: Bool) -> [Row] {
        [
            Row(action: .equip, verb: "Equip", itemName: itemName, isEnabled: !isUpdating,
                accessibilityIdentifier: "phone.inventory.menu.equip"),
            Row(action: .drop, verb: "Drop", itemName: itemName, isEnabled: !isUpdating,
                accessibilityIdentifier: "phone.inventory.menu.drop"),
            Row(action: .examine, verb: "Examine", itemName: itemName, isEnabled: true,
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

    /// A bag stack's menu: a lamp's rows, or, for any catalogue item with a
    /// worn slot, Wear (Remove when it is the item already worn there) and
    /// Examine (audit F34). Nil for a stack whose tap opens its detail
    /// straight away. The inventory screen opens a menu exactly when this
    /// is non-nil, so an owned item with a slot always has a Wear path.
    static func stackMenu(
        for stack: ItemStack, worn: [WornSlot: ItemID], isUpdating: Bool
    ) -> (title: String, rows: [Row])? {
        if let grade = LampGrade(itemID: stack.itemID) {
            let name = LampSpendPresentation.lampName(grade)
            return (name, lampRows(lampName: name))
        }
        guard let action = BagWearAction.action(for: stack.itemID, worn: worn),
              let name = ItemCatalog.item(stack.itemID)?.name
        else { return nil }
        return (name, wearRows(itemName: name, action: action, isUpdating: isUpdating))
    }

    static func wearRows(itemName: String, action: BagWearAction, isUpdating: Bool) -> [Row] {
        let first = switch action {
        case .wear:
            Row(action: .wear, verb: "Wear", itemName: itemName, isEnabled: !isUpdating,
                accessibilityIdentifier: "phone.inventory.menu.wear")
        case .remove:
            Row(action: .remove, verb: "Remove", itemName: itemName, isEnabled: !isUpdating,
                accessibilityIdentifier: "phone.inventory.menu.remove")
        }
        return [
            first,
            Row(action: .examine, verb: "Examine", itemName: itemName, isEnabled: true,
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

    static func placement(for slot: CGRect, in container: CGSize, rowCount: Int = equipmentRowCount) -> Placement {
        let height = popupHeight(rowCount: rowCount)
        let belowY = slot.maxY + gap
        let aboveY = slot.minY - gap - height
        let fitsBelow = belowY + height <= container.height
        if fitsBelow || aboveY >= 0 {
            let frame = CGRect(x: 0, y: fitsBelow ? belowY : aboveY, width: container.width, height: height)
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
private struct BagItemContextMenuView: View {
    let title: String
    let rows: [PhoneBagItemMenu.Row]
    let onAction: (PhoneBagItemMenu.Action) -> Void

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
                .accessibilityAddTraits(.isHeader)
            ForEach(rows) { row in
                Rectangle().fill(IronroadStyle.phoneBevelDark).frame(height: 1).padding(.horizontal, 6)
                menuRow(row)
            }
        }
        .padding(.vertical, PhoneBagItemMenu.verticalPadding)
        .stoneSurface(IronroadStyle.phoneWell, border: IronroadStyle.phoneBronze, cornerRadius: 5, seed: 5_180, shadow: true)
        .accessibilityElement(children: .contain)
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
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityIdentifier(row.accessibilityIdentifier)
    }
}

/// The notch that joins the menu to the tapped item, so the menu reads as
/// coming out of it. Its base lies inside the menu, over the menu's border;
/// only the two sides outside the menu are outlined.
private struct BagMenuPointer: View {
    let edge: PhoneBagItemMenu.Placement.PointerEdge

    var body: some View {
        ZStack {
            BagMenuPointerShape(edge: edge, outlineOnly: false).fill(IronroadStyle.phoneWell)
            BagMenuPointerShape(edge: edge, outlineOnly: true).stroke(IronroadStyle.phoneBronze, lineWidth: 1)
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
