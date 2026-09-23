import IronroadCore
import SwiftUI

struct PhoneInventoryScreen: View {
    @ObservedObject var viewModel: PhoneEquipmentViewModel
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    var isActive = true
    var bagItems: [ItemStack] = []
    var bagReady = true
    var bagIsLoading = false
    @State private var selectedBagItem: EventBagSelection?
    @State private var showsOverflow = false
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

    private var balance: Int64 { skills.kinetics?.balance ?? 0 }
    private var items: [OwnedEquipmentItemPayload] { viewModel.inventoryReady ? viewModel.state.items.filter { !$0.isEquipped } : [] }
    private var availableIDs: [String] {
        (balance > 0 ? [InventoryArrangement.currencyID] : []) + items.map { $0.id } + bagItems.map { "bag:\($0.itemID.rawValue)" }
    }
    private var scope: String { "\(ReadRequestIdentity.current(settings).scope):\(settings.configurationVersion)" }

    private func equipmentItem(at index: Int) -> OwnedEquipmentItemPayload? {
        guard let id = arrangement.slots[index] else { return nil }
        return items.first { $0.id == id }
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
                .coordinateSpace(name: "phone.inventory.grid")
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
                    if let menuIndex, let menuItem = equipmentItem(at: menuIndex), let frame = slotFrames[menuIndex] {
                        let menuSize = CGSize(width: 190, height: PhoneBagItemMenu.popupHeight)
                        let gridHeight = rowHeight * 7 + 6 * 6
                        let anchor = menuAnchor(for: frame, containerSize: CGSize(width: proxy.size.width, height: gridHeight), menuSize: menuSize)
                        ZStack(alignment: .topLeading) {
                            Color.black.opacity(0.001)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                                .onTapGesture { self.menuIndex = nil }
                                .accessibilityHidden(true)
                            BagItemContextMenuView(
                                item: menuItem,
                                isUpdating: viewModel.isUpdating,
                                onEquip: { equipFromMenu(index: menuIndex) },
                                onDrop: { dropFromMenu(index: menuIndex) },
                                onExamine: { examineFromMenu(index: menuIndex) },
                                onCancel: { self.menuIndex = nil }
                            )
                            .frame(width: menuSize.width)
                            .position(anchor)
                        }
                    }
                }
                .accessibilityIdentifier("phone.inventory.grid")
                Text("\(arrangement.slots.compactMap { $0 }.count) OF 28 SLOTS USED")
                    .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .overlay(alignment: .top) { Rectangle().fill(IronroadStyle.muted.opacity(0.45)).frame(height: 1) }
                    .accessibilityIdentifier("phone.inventory.summary")
                if let error = viewModel.errorMessage {
                    Text(error).font(.system(size: 12)).foregroundStyle(IronroadStyle.cream)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if availableIDs.count > InventoryArrangement.capacity {
                Button("More items (\(availableIDs.count - InventoryArrangement.capacity))") { menuIndex = nil; showsOverflow = true }
                    .font(.headline).frame(minHeight: 44).padding(.horizontal, 12)
                    .foregroundStyle(IronroadStyle.cream)
            }
        }
        .sheet(item: $selectedBagItem) { selection in PhoneBagItemDetail(stack: selection.stack) }
        .sheet(isPresented: $showsOverflow) {
            NavigationStack {
                List {
                    ForEach(items, id: \.id) { item in
                        NavigationLink {
                            PhoneInventoryItemDetail(viewModel: viewModel, copyID: item.id)
                        } label: {
                            HStack {
                                Image(item.item.assetName).resizable().scaledToFit().frame(width: 48, height: 48)
                                Text(item.item.name)
                            }.frame(minHeight: 44)
                        }
                    }
                    ForEach(bagItems, id: \.itemID) { stack in
                        NavigationLink {
                            PhoneBagItemDetail(stack: stack, embedded: true)
                        } label: {
                            HStack {
                                PhoneBagItemArt(stack: stack).frame(width: 48, height: 48)
                                Text("\(ItemCatalog.item(stack.itemID)?.name ?? stack.itemID.rawValue) × \(stack.quantity)")
                            }.frame(minHeight: 44)
                        }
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
        .onChange(of: bagIsLoading) { _, loading in if !loading { reconcile() } }
        .onChange(of: availableIDs, initial: true) { _, _ in reconcile() }
        .onChange(of: skills.isLoading) { _, loading in if !loading { reconcile() } }
        .onChange(of: viewModel.hasLoadedOnce) { _, _ in reconcile() }
        .onChange(of: viewModel.isLoading) { _, loading in if !loading { reconcile() } }
        .onChange(of: viewModel.isUpdating) { _, updating in if !updating { reconcile() } }
        .onChange(of: fingerIsDown) { _, down in if !down { cancelDrag() } }
        .onChange(of: isActive) { _, active in if !active { cancelDrag(); accessibleMoveID = nil; menuIndex = nil; pendingDrop = nil } }
        .onChange(of: settings.configurationVersion) { _, _ in
            examinedCopyID = nil
            pendingDrop = nil
            selectedBagItem = nil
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
            PhoneBagItemArt(stack: stack).padding(7)
        } else if let item = items.first(where: { $0.id == id }) {
            Image(item.item.assetName).resizable().interpolation(.none).scaledToFit().padding(7)
        }
    }

    @ViewBuilder
    private func slot(index: Int, height: CGFloat) -> some View {
        let id = arrangement.slots[index]
        let item = equipmentItem(at: index)
        let bagItem = bagItems.first { "bag:\($0.itemID.rawValue)" == id }
        let label = id == InventoryArrangement.currencyID ? "\(balance) Kinetics"
            : item?.item.name ?? bagItem.map { "\(ItemCatalog.item($0.itemID)?.name ?? $0.itemID.rawValue), \($0.quantity)" } ?? "Empty"
        let cell = ZStack {
            Color.clear
            artwork(for: id).opacity(drag?.id == id && id != nil ? 0.2 : 1)
        }
        .frame(height: height).frame(maxWidth: .infinity)
        .clipped()
        .modifier(PhonePanelCell())
        .overlay { RoundedRectangle(cornerRadius: 5).stroke(IronroadStyle.figure,
            lineWidth: targetedSlot == index ? 2 : 0).allowsHitTesting(false) }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: InventorySlotFrames.self,
                    value: [index: proxy.frame(in: .named("phone.inventory.grid"))])
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let moving = accessibleMoveID { move(moving, to: index); accessibleMoveID = nil }
            else if let bagItem { selectedBagItem = .init(stack: bagItem) }
            else if item != nil { menuIndex = index }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Slot \(index + 1), \(label)")
        .accessibilityHint(id == nil ? "Drop an item here" : "Drag to arrange")
        .accessibilityIdentifier("phone.inventory.slot.\(index)")
        .accessibilityAction(named: "Place selected item here") {
            if let moving = accessibleMoveID { move(moving, to: index); accessibleMoveID = nil }
        }
        if let id {
            let draggable = cell.highPriorityGesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named("phone.inventory.grid"))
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
            } else {
                draggable
            }
        } else { cell }
    }

    private func equipFromMenu(index: Int) {
        guard let item = equipmentItem(at: index), !viewModel.isUpdating else { return }
        menuIndex = nil
        Task { await viewModel.equip(copyID: item.copyID) }
    }

    private func dropFromMenu(index: Int) {
        guard let item = equipmentItem(at: index), !viewModel.isUpdating else { return }
        menuIndex = nil
        pendingDrop = item
    }

    private func examineFromMenu(index: Int) {
        guard let item = equipmentItem(at: index) else { return }
        menuIndex = nil
        examinedCopyID = item.id
    }

    private func menuAnchor(for frame: CGRect, containerSize: CGSize, menuSize: CGSize) -> CGPoint {
        let halfWidth = menuSize.width / 2
        let halfHeight = menuSize.height / 2
        var x = frame.maxX + 8 + halfWidth
        if x + halfWidth > containerSize.width {
            x = frame.minX - 8 - halfWidth
        }
        x = min(max(x, halfWidth), max(halfWidth, containerSize.width - halfWidth))
        let y = min(max(frame.minY + halfHeight, halfHeight), max(halfHeight, containerSize.height - halfHeight))
        return CGPoint(x: x, y: y)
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
            canonical.reconcile(availableIDs: availableIDs)
            settings.saveInventoryArrangement(canonical)
        }
        arrangement = canonical
        if let menuIndex, equipmentItem(at: menuIndex) == nil { self.menuIndex = nil }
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

/// RuneScape-style right-click menu rows for a bag equipment item: the verb
/// first, the item name second. Kept pure and separate from the view so the
/// row order, wording and identifiers are unit-testable without SwiftUI.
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

    /// `BagItemContextMenuView`'s own layout constants: each row is a 44pt
    /// button (`menuRow`'s `minHeight: 44`), separated by a 1pt divider
    /// between rows, inside 4pt of vertical padding top and bottom. Derived
    /// from `Action.allCases.count` so a future row moves the popup's height
    /// with it instead of silently clipping against a hand-picked constant.
    static var popupHeight: CGFloat {
        let rowHeight: CGFloat = 44
        let dividerHeight: CGFloat = 1
        let verticalPadding: CGFloat = 4
        let rowCount = CGFloat(Action.allCases.count)
        let dividerCount = max(0, rowCount - 1)
        return rowCount * rowHeight + dividerCount * dividerHeight + verticalPadding * 2
    }
}

/// The stone-framed popup itself: renders `PhoneBagItemMenu.rows` next to the
/// tapped slot. Tap-outside dismissal is handled by the transparent catcher
/// in `PhoneInventoryScreen`, not by this view.
private struct BagItemContextMenuView: View {
    let item: OwnedEquipmentItemPayload
    let isUpdating: Bool
    let onEquip: () -> Void
    let onDrop: () -> Void
    let onExamine: () -> Void
    let onCancel: () -> Void

    private var rows: [PhoneBagItemMenu.Row] {
        PhoneBagItemMenu.rows(itemName: item.item.name, isUpdating: isUpdating)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Rectangle().fill(IronroadStyle.phoneBevelDark).frame(height: 1).padding(.horizontal, 6)
                }
                menuRow(row)
            }
        }
        .padding(.vertical, 4)
        .stoneSurface(IronroadStyle.phoneWell, border: IronroadStyle.phoneBronze, cornerRadius: 5, seed: 5_180, shadow: true)
        .accessibilityElement(children: .contain)
    }

    private func handler(for action: PhoneBagItemMenu.Action) -> () -> Void {
        switch action {
        case .equip: onEquip
        case .drop: onDrop
        case .examine: onExamine
        case .cancel: onCancel
        }
    }

    private func menuRow(_ row: PhoneBagItemMenu.Row) -> some View {
        Button(action: handler(for: row.action)) {
            HStack(spacing: 4) {
                Text(row.verb).foregroundStyle(IronroadStyle.cream)
                if let itemName = row.itemName {
                    Text(itemName).foregroundStyle(IronroadStyle.figure)
                }
                Spacer(minLength: 0)
            }
            .font(IronroadStyle.gameFont(size: 13))
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!row.isEnabled)
        .opacity(row.isEnabled ? 1 : 0.45)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityIdentifier(row.accessibilityIdentifier)
    }
}
