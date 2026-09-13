import IronroadCore
import SwiftUI
import UniformTypeIdentifiers

struct PhoneInventoryScreen: View {
    @ObservedObject var viewModel: PhoneEquipmentViewModel
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    @State private var arrangement = InventoryArrangement()
    @State private var targetedSlot: Int?
    @State private var showingItem = false
    @State private var accessibleMoveID: String?

    private var balance: Int64 { skills.kinetics?.balance ?? 0 }
    private var items: [OwnedEquipmentItemPayload] { viewModel.inventoryReady ? viewModel.state.items.filter { !$0.isEquipped } : [] }
    private var availableIDs: [String] {
        (balance > 0 ? [InventoryArrangement.currencyID] : []) + items.map { $0.id.rawValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let rowHeight = max(44, (proxy.size.height - 40 - 36) / 7)
            ScrollView {
                VStack(spacing: 8) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(0..<InventoryArrangement.capacity, id: \.self) { index in
                            slot(index: index, height: rowHeight)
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
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            .refreshable { await viewModel.refresh() }
        }
        .onChange(of: availableIDs, initial: true) { _, _ in reconcile() }
        .onChange(of: viewModel.hasLoadedOnce) { _, _ in reconcile() }
        .onChange(of: viewModel.isLoading) { _, loading in if !loading { reconcile() } }
        .onChange(of: settings.configurationVersion) { _, _ in
            showingItem = false
            accessibleMoveID = nil
            reconcile()
        }
        .navigationDestination(isPresented: $showingItem) { PhoneInventoryItemDetail(viewModel: viewModel) }
        .background { PhoneDestinationBackground() }
        .containerBackground(.clear, for: .navigation)
        .accessibilityIdentifier("phone.inventory.screen")
    }

    @ViewBuilder
    private func slot(index: Int, height: CGFloat) -> some View {
        let id = arrangement.slots[index]
        let item = items.first { $0.id.rawValue == id }
        let label = id == InventoryArrangement.currencyID ? "\(balance) Kinetics" : item?.item.name ?? "Empty"
        let cell = ZStack {
            Color.clear
            if id == InventoryArrangement.currencyID { KineticsInventoryIcon(balance: balance) }
            else if let item {
                Image(item.item.assetName).resizable().interpolation(.none).scaledToFit().padding(7)
            }
        }
        .frame(height: height).frame(maxWidth: .infinity)
        .modifier(PhonePanelCell())
        .overlay { RoundedRectangle(cornerRadius: 5).stroke(IronroadStyle.figure,
            lineWidth: targetedSlot == index ? 2 : 0) }
        .contentShape(Rectangle())
        .onTapGesture {
            if let moving = accessibleMoveID { move(moving, to: index); accessibleMoveID = nil }
            else if item != nil { showingItem = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Slot \(index + 1), \(label)")
        .accessibilityHint(id == nil ? "Drop an item here" : "Touch and hold, then drag to arrange")
        .accessibilityIdentifier("phone.inventory.slot.\(index)")
        .dropDestination(for: String.self) { values, _ in
            guard values.count == 1, let value = values.first,
                  let id = availableIDs.first(where: { dragToken($0) == value }) else { return false }
            return move(id, to: index)
        } isTargeted: { isTargeted in
            if isTargeted { targetedSlot = index }
            else if targetedSlot == index { targetedSlot = nil }
        }
        .accessibilityAction(named: "Place selected item here") {
            if let moving = accessibleMoveID { move(moving, to: index); accessibleMoveID = nil }
        }
        if let id {
            cell.draggable(dragToken(id)) {
                if id == InventoryArrangement.currencyID {
                    KineticsInventoryIcon(balance: balance).frame(width: 66, height: 66)
                } else if let item {
                    Image(item.item.assetName).resizable().scaledToFit().frame(width: 66, height: 66)
                }
            }
            .accessibilityAction(named: "Pick up to move") { accessibleMoveID = id }
            .accessibilityAction(named: "Cancel move") { accessibleMoveID = nil }
        } else { cell }
    }

    private func dragToken(_ id: String) -> String {
        "ironroad-inventory:\(ReadRequestIdentity.current(settings).scope):\(settings.configurationVersion):\(id)"
    }

    private func reconcile() {
        var next = settings.inventoryArrangement
        // A refresh has not established item absence until both reads succeed.
        guard skills.kinetics != nil, viewModel.inventoryReady, !viewModel.isLoading else { arrangement = next; return }
        next.reconcile(availableIDs: availableIDs)
        arrangement = next
        settings.saveInventoryArrangement(next)
    }

    @discardableResult
    private func move(_ id: String, to index: Int) -> Bool {
        guard availableIDs.contains(id) else { return false }
        var next = arrangement
        guard next.move(id, to: index) else { return false }
        arrangement = next
        settings.saveInventoryArrangement(next)
        return true
    }
}
