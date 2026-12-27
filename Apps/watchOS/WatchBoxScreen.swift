import IronroadCore
import SwiftUI

/// One loot box or clue casket with the page to itself: a tap on the chest opens it, and the page then
/// lists what was inside. Leaving loses nothing: what the player missed is here on the next visit.
struct WatchBoxScreen: View {
    let hub: WatchWorkoutHub
    /// The entry of History it was offered from, whose next box follows it. Nil from a workout's result.
    private let entryID: String?
    private let haptics: any WatchHapticPlaying
    private let onInventory: () -> Void
    @State private var box: SealedRewardReveal
    @State private var isOnScreen = false
    @Environment(\.scenePhase) private var scenePhase

    init(hub: WatchWorkoutHub, box: SealedRewardReveal, entryID: String? = nil,
         haptics: any WatchHapticPlaying = SystemWatchHaptics(), onInventory: @escaping () -> Void) {
        self.hub = hub
        self.entryID = entryID
        self.haptics = haptics
        self.onInventory = onInventory
        _box = State(initialValue: box)
    }

    private var boxes: WatchResultBoxStore { hub.boxes }

    var body: some View {
        let shown = boxes.current(box)
        WatchMasterScreen(title: SealedRewardRevealCopy.name(shown.casket)) {
            if case .opened(let opened) = shown.state {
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
