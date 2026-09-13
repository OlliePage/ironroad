import IronroadCore
import SwiftUI

struct PhoneInventoryScreen: View {
    @ObservedObject var viewModel: PhoneEquipmentViewModel
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var settings: ConnectionSettings
    var isActive = true
    @State private var arrangement = InventoryArrangement()
    @State private var arrangementScope: String?
    @State private var slotFrames: [Int: CGRect] = [:]
    @State private var drag: InventoryFingerDrag?
    @GestureState private var fingerIsDown = false
    @State private var targetedSlot: Int?
    @State private var showingItem = false
    @State private var accessibleMoveID: String?

    private var balance: Int64 { skills.kinetics?.balance ?? 0 }
    private var items: [OwnedEquipmentItemPayload] { viewModel.inventoryReady ? viewModel.state.items.filter { !$0.isEquipped } : [] }
    private var availableIDs: [String] {
        (balance > 0 ? [InventoryArrangement.currencyID] : []) + items.map { $0.id.rawValue }
    }
    private var scope: String { "\(ReadRequestIdentity.current(settings).scope):\(settings.configurationVersion)" }
    private var sampleIDs: [String] { PhoneInventoryReviewSamples.isEnabled ? PhoneInventoryReviewSamples.ids : [] }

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
        .onChange(of: availableIDs, initial: true) { _, _ in reconcile() }
        .onChange(of: viewModel.hasLoadedOnce) { _, _ in reconcile() }
        .onChange(of: viewModel.isLoading) { _, loading in if !loading { reconcile() } }
        .onChange(of: fingerIsDown) { _, down in if !down { cancelDrag() } }
        .onChange(of: isActive) { _, active in if !active { cancelDrag(); accessibleMoveID = nil } }
        .onChange(of: settings.configurationVersion) { _, _ in
            showingItem = false
            accessibleMoveID = nil
            cancelDrag()
            reconcile()
        }
        .navigationDestination(isPresented: $showingItem) { PhoneInventoryItemDetail(viewModel: viewModel) }
        .background { PhoneDestinationBackground() }
        .containerBackground(.clear, for: .navigation)
        .accessibilityIdentifier("phone.inventory.screen")
    }

    @ViewBuilder
    private func artwork(for id: String?) -> some View {
        if id == InventoryArrangement.currencyID {
            KineticsInventoryIcon(balance: balance, artScale: 1.3)
        } else if let sample = PhoneInventoryReviewSamples.balance(for: id), sampleIDs.contains(id ?? "") {
            KineticsInventoryIcon(balance: sample, artScale: 1.3)
        } else if let item = items.first(where: { $0.id.rawValue == id }) {
            Image(item.item.assetName).resizable().interpolation(.none).scaledToFit().padding(7)
        }
    }

    @ViewBuilder
    private func slot(index: Int, height: CGFloat) -> some View {
        let id = arrangement.slots[index]
        let item = items.first { $0.id.rawValue == id }
        let sample = PhoneInventoryReviewSamples.balance(for: id)
        let label = id == InventoryArrangement.currencyID ? "\(balance) Kinetics"
            : sample.map { "\($0) Kinetics, artwork sample" } ?? item?.item.name ?? "Empty"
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
            else if item != nil { showingItem = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Slot \(index + 1), \(label)")
        .accessibilityHint(id == nil ? "Drop an item here" : "Drag to arrange")
        .accessibilityIdentifier("phone.inventory.slot.\(index)")
        .accessibilityAction(named: "Place selected item here") {
            if let moving = accessibleMoveID { move(moving, to: index); accessibleMoveID = nil }
        }
        if let id {
            cell.highPriorityGesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named("phone.inventory.grid"))
                    .updating($fingerIsDown) { _, down, _ in down = true }
                    .onChanged { value in
                        guard isActive, (availableIDs + sampleIDs).contains(id), let frame = slotFrames[index] else { return }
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
        } else { cell }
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
        if skills.kinetics != nil, viewModel.inventoryReady, !viewModel.isLoading {
            canonical.reconcile(availableIDs: availableIDs)
            settings.saveInventoryArrangement(canonical)
        }
        arrangement = PhoneInventoryReviewSamples.project(canonical,
            preserving: sameScope ? arrangement : nil, enabled: PhoneInventoryReviewSamples.isEnabled)
        arrangementScope = scope
        if let drag, !arrangement.slots.contains(drag.id) { cancelDrag() }
    }

    @discardableResult
    private func move(_ id: String, to index: Int) -> Bool {
        guard (availableIDs + sampleIDs).contains(id), arrangementScope == scope else { return false }
        var next = arrangement
        guard next.move(id, to: index) else { return false }
        arrangement = next
        // Review stacks never enter the saved inventory or WatchConnectivity payload.
        settings.saveInventoryArrangement(PhoneInventoryReviewSamples.removingSamples(from: next))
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

/// Temporary on-device art review requested by Ollie. Disable this one switch after review.
enum PhoneInventoryReviewSamples {
    static var isEnabled: Bool {
        #if DEBUG
        return !CommandLine.arguments.contains("--ironroad-hide-coin-samples")
        #else
        return false
        #endif
    }
    static let balances: [Int64] = [1, 3, 8, 16, 60, 250]
    static var ids: [String] { balances.map { "coin-art-sample:\($0)" } }
    static func balance(for id: String?) -> Int64? {
        guard let id, let index = ids.firstIndex(of: id) else { return nil }
        return balances[index]
    }
    static func removingSamples(from displayed: InventoryArrangement) -> InventoryArrangement {
        var canonical = displayed
        canonical.reconcile(availableIDs: displayed.slots.compactMap { $0 }.filter { !ids.contains($0) })
        return canonical
    }
    static func project(_ canonical: InventoryArrangement, preserving previous: InventoryArrangement?, enabled: Bool) -> InventoryArrangement {
        guard enabled else { return canonical }
        var display = canonical
        display.reconcile(availableIDs: canonical.slots.compactMap { $0 } + ids)
        if let previous {
            for (index, id) in previous.slots.enumerated() {
                guard let id, ids.contains(id), canonical.slots[index] == nil else { continue }
                display.move(id, to: index)
            }
        }
        return display
    }
}
