import IronroadCore
import SwiftUI

/// One loot box or clue casket with the page to itself: a tap on the chest opens it, and the page then
/// lists what was inside. Leaving loses nothing: what the player missed is here on the next visit.
struct WatchBoxScreen: View {
    let hub: WatchWorkoutHub
    /// The entry of History it was offered from, whose next box follows it. Nil from a workout's result.
    private let entryID: String?
    private let haptics: any WatchHapticPlaying
    /// History and result lookups can lead to the bag. A fresh Train finish closes to Routines.
    private let onInventory: (() -> Void)?
    @State private var box: SealedRewardReveal
    @State private var isOnScreen = false
    @Environment(\.scenePhase) private var scenePhase

    init(hub: WatchWorkoutHub, box: SealedRewardReveal, entryID: String? = nil,
         haptics: any WatchHapticPlaying = SystemWatchHaptics(), onInventory: (() -> Void)? = nil) {
        self.hub = hub
        self.entryID = entryID
        self.haptics = haptics
        self.onInventory = onInventory
        _box = State(initialValue: box)
    }

    private var boxes: WatchResultBoxStore { hub.boxes }

    var body: some View {
        let shown = boxes.current(box)
        Group {
            if case .opened(let opened) = shown.state, onInventory == nil {
                WatchTrainReward(opened: opened, isFresh: boxes.isFresh(box.dropID))
                    .id(opened.items)
                    .toolbar(.hidden, for: .navigationBar)
            } else {
                review(shown)
            }
        }
        .onAppear { isOnScreen = true }
        .onDisappear {
            isOnScreen = false
            boxes.close(box.dropID)
        }
        // Each raise of the wrist asks again: it may have been opened on the iPhone.
        .task(id: scenePhase) {
            guard scenePhase == .active else {
                boxes.leave(box.dropID)
                return
            }
            await boxes.refresh()
        }
    }

    private func review(_ shown: SealedRewardReveal) -> some View {
        WatchMasterScreen(title: SealedRewardRevealCopy.name(shown.casket)) {
            if case .opened(let opened) = shown.state, let onInventory {
                WatchBoxContents(opened: opened, casket: shown.casket, newItemIDs: boxes.newItemIDs(in: box.dropID)) { itemID in
                    WatchBagItemScreen(bag: hub.bag, itemID: itemID, gear: hub.gear, refresh: { await hub.refreshEquipment() })
                }
                if let next = entryID.flatMap(boxes.next) {
                    Button(SealedRewardRevealCopy.openNext) { turn(to: next) }
                        .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
                        .accessibilityIdentifier("watch.box.next")
                }
                Button(SealedRewardRevealCopy.viewInventory, action: onInventory)
                    .buttonStyle(WatchWorkoutButtonStyle(emphasized: entryID.flatMap(boxes.next) == nil))
                    .accessibilityIdentifier("watch.box.inventory")
            } else {
                WatchBoxChest(reveal: shown, isKnownShut: boxes.isKnownShut(box.dropID), open: open)
            }
        }
    }

    private func open() {
        boxes.open(box, isOnScreen: { isOnScreen }, play: haptics.play)
    }

    private func turn(to dropID: String) {
        boxes.close(box.dropID)
        box = hub.box(dropID)
    }
}

/// A chest that is not open yet. The whole of it is the button.
struct WatchBoxChest: View {
    let reveal: SealedRewardReveal
    /// False when the list of boxes could not be read. The page then makes no claim about this one.
    let isKnownShut: Bool
    let open: () -> Void

    var line: String {
        switch reveal.state {
        case .opening: SealedRewardRevealCopy.opening
        case .failed(let message): message
        case .sealed, .opened: isKnownShut ? SealedRewardRevealCopy.sealed : SealedRewardRevealCopy.tapToOpen
        }
    }

    var body: some View {
        Button(action: open) {
            VStack(spacing: 6) {
                Image("RoadwardenCasketClosed").resizable().scaledToFit().frame(height: 96)
                    .opacity(reveal.state == .opening ? 0.55 : 1)
                Text(line)
                    .ironroadText(.body, size: 14)
                    .foregroundStyle(WatchMasterStyle.cream)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("watch.box.chest")
    }
}

/// What came out of a box. A piece of gear leads to its own page, where it can be worn.
struct WatchBoxContents<GearPage: View>: View {
    let opened: OpenedWorkoutDrop
    let casket: SealedRewardReveal.Casket
    let newItemIDs: Set<String>
    @ViewBuilder let gearPage: (ItemID) -> GearPage

    /// Everyday items are listed without a chest, as on the iPhone.
    var showsChest: Bool { OpenedDropCelebration.size(for: opened, casket: casket) != .small }

    static func isGear(_ itemID: ItemID) -> Bool { ItemCatalog.item(itemID)?.slot != nil }

    var body: some View {
        VStack(spacing: 6) {
            if showsChest {
                Image("RoadwardenCasketOpenLit").resizable().scaledToFit().frame(height: 84)
            }
            ForEach(Array(opened.items.enumerated()), id: \.offset) { _, stack in
                if Self.isGear(stack.itemID) {
                    NavigationLink { gearPage(stack.itemID) } label: { row(stack, leadsOn: true) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("watch.box.gear.\(stack.itemID.rawValue)")
                } else {
                    row(stack, leadsOn: false)
                }
            }
            Text(SealedRewardRevealCopy.result(for: opened))
                .ironroadText(.body, size: 13)
                .foregroundStyle(WatchMasterStyle.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("watch.box.result")
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ stack: ItemStack, leadsOn: Bool) -> some View {
        let name = ItemCatalog.name(of: stack.itemID)
        return WatchMasterPanel {
            HStack(spacing: 7) {
                WatchBagItemArt(entry: WatchBagArt.entry(for: stack.itemID)).frame(width: 29, height: 29)
                VStack(alignment: .leading, spacing: 2) {
                    if newItemIDs.contains(stack.itemID.rawValue) {
                        Text(SealedRewardRevealCopy.newFind).ironroadText(.label, size: 12)
                            .foregroundStyle(IronroadStyle.levelUp)
                    }
                    Text(stack.quantity > 1 ? "\(name) ×\(stack.quantity)" : name).ironroadText(.body, size: 14)
                        .foregroundStyle(WatchMasterStyle.gold)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if leadsOn { Image(systemName: "chevron.right").ironroadText(.label, size: 11) }
            }
        }
        .contentShape(Rectangle())
    }
}

/// Leads from an entry of History to the next box that waits on it.
struct WatchBoxOffer: View {
    let box: SealedRewardReveal
    let entryID: String

    var body: some View {
        NavigationLink(value: WatchOutcomeDestination.box(dropID: box.dropID, entryID: entryID)) {
            HStack(spacing: 7) {
                Image("RoadwardenCasketClosed").resizable().scaledToFit().frame(width: 32, height: 32)
                Text(SealedRewardRevealCopy.openTitle(box.casket))
            }
        }
        .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
        .accessibilityIdentifier("watch.workout.box")
    }
}

/// Train has already left its saved result. The only thing under this page is Routines.
struct WatchTrainReward: View {
    let opened: OpenedWorkoutDrop
    let isFresh: Bool
    @Environment(\.dismiss) private var dismiss
    /// First is the centre, then the right and left neighbours. Only a tap changes this order.
    @State private var order: [Int]
    @State private var raised = false

    init(opened: OpenedWorkoutDrop, isFresh: Bool) {
        self.isFresh = isFresh
        self.opened = opened
        _order = State(initialValue: Array(opened.items.indices))
    }

    var body: some View {
        WatchTrainPage(hasStone: false) { scale in
            Image("LampRitualStone").resizable().scaledToFill()
                .frame(width: scale.size.width, height: scale.size.height)
                .overlay(Color.black.opacity(0.42))
            Image("LampRitualRewardLight").resizable()
                .opacity(raised ? 0.58 : 0)
                .placed(scale, -4, 24, 216, 184)
            Image("RoadwardenCasketOpenLit").resizable().scaledToFit()
                .placed(scale, 71, 135, 65, 65)
            if let selected = order.first {
                shelf(opened.items[selected], scale)
                    .opacity(raised ? 1 : 0)
                    .offset(y: raised ? 0 : scale(50))
            } else {
                Text(SealedRewardRevealCopy.empty)
                    .font(IronroadStyle.gameFont(size: scale(20)))
                    .foregroundStyle(WatchTrainColour.cream)
                    .placed(scale, 8, 62, 192, 58)
            }
            Button(WorkoutLogCopy.done) { dismiss() }
                .buttonStyle(WatchTrainButtonStyle(look: .gold, scale: scale, width: 146, height: 34, corner: 17, text: 19))
                .placed(scale, 31, 204, 146, 34)
                .accessibilityIdentifier("watch.box.done")
        }
        .onAppear {
            if !isFresh { raised = true }
            else { withAnimation(.easeOut(duration: 0.48)) { raised = true } }
        }
    }

    private func shelf(_ stack: ItemStack, _ scale: WatchBoardScale) -> some View {
        let item = ItemCatalog.name(of: stack.itemID)
        let name = stack.quantity > 1 ? "\(item) ×\(stack.quantity)" : item
        return ZStack(alignment: .topLeading) {
            Text(name)
                .font(IronroadStyle.gameFont(size: scale(22)))
                .lineLimit(1).minimumScaleFactor(0.55)
                .foregroundStyle(WatchTrainColour.figure).outlined(scale(1))
                .placed(scale, 10, 34, 188, 26)
                .accessibilityIdentifier("watch.box.result")
            art(stack.itemID)
                .shadow(color: .black.opacity(0.65), radius: scale(3), y: scale(2))
                .placed(scale, 51, 63, 106, 70)
            if order.count > 1 { neighbours(start: 1, scale: scale).placed(scale, 156, 56, 52, 84) }
            if order.count > 2 { neighbours(start: 2, scale: scale).placed(scale, 0, 56, 52, 84) }
        }
        .frame(width: scale.size.width, height: scale.size.height, alignment: .topLeading)
    }

    /// Extra stacks stay on the same side, where the crown can reach them in a very large payout.
    private func neighbours(start: Int, scale: WatchBoardScale) -> some View {
        let slots = Array(stride(from: start, to: order.count, by: 2))
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(slots, id: \.self) { slot in
                    let id = opened.items[order[slot]].itemID
                    Button {
                        order.swapAt(0, slot)
                    } label: {
                        art(id)
                            .frame(width: scale(37), height: scale(35))
                            .frame(width: scale(52), height: scale(42))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(WatchCardButtonStyle())
                    .accessibilityIdentifier("watch.box.select.\(id.rawValue)")
                }
            }
            .frame(minHeight: scale(84))
        }
        .scrollIndicators(.hidden)
        .scrollDisabled(slots.count <= 2)
    }

    @ViewBuilder private func art(_ id: ItemID) -> some View {
        let entry = WatchBagArt.entry(for: id)
        if entry.isSystemImage {
            WatchBagItemArt(entry: entry)
        } else {
            ItemTrimmedArtwork(assetName: entry.assetName)
        }
    }
}
