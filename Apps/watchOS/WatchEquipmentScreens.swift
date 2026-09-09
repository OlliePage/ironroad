import IronroadCore
import SwiftUI

struct WatchInventoryScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    let refresh: () async -> Void

    var body: some View {
        WatchEquipmentCollectionScreen(model: model, showsWorn: false, refresh: refresh)
    }
}

struct WatchEquipmentScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    let refresh: () async -> Void

    var body: some View {
        WatchEquipmentCollectionScreen(model: model, showsWorn: true, refresh: refresh)
    }
}

private struct WatchEquipmentCollectionScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    let showsWorn: Bool
    let refresh: () async -> Void
    private var destination: ShellDestination { showsWorn ? .wornEquipment : .inventory }

    var body: some View {
        WatchDestinationScaffold(title: destination.title.uppercased(),
            subtitle: showsWorn ? "EQUIPPED ITEMS" : "OWNED ITEMS",
            iconRows: showsWorn ? InterfacePixelArt.wornEquipment : InterfacePixelArt.pack,
            seed: showsWorn ? 3_812 : 3_811, usesNativeList: true, usesWorkoutStyle: true,
            headerAssetName: destination.navigationAssetName) {
                WatchEquipmentCollectionContent(model: model, showsWorn: showsWorn, refresh: refresh)
                Button("Refresh") { Task { await refresh() } }
                    .buttonStyle(WatchWorkoutButtonStyle())
                    .accessibilityIdentifier(showsWorn ? "watch.equipment.refresh" : "watch.inventory.refresh")
            }
            .navigationTitle(destination.title)
            .toolbar(.visible, for: .navigationBar)
            .refreshable { await refresh() }
            .task(id: model.requestIdentity) {
                guard !Task.isCancelled else { return }
                // Arrival and a new iPhone configuration demand this shared
                // read. The hub owns the work even if this waiter disappears.
                await refresh()
            }
            .accessibilityIdentifier(showsWorn ? "watch.equipment" : "watch.inventory")
    }
}

/// The same observed store drives both destinations and any open item detail.
/// A navigation value is an item ID, never a retained account's item snapshot.
struct WatchEquipmentCollectionContent: View {
    @ObservedObject var model: WatchEquipmentReadModel
    let showsWorn: Bool
    let refresh: () async -> Void
    private var visibleItems: [OwnedEquipmentItemPayload] { showsWorn ? model.equippedItems : model.items }

    var body: some View {
        WatchEquipmentReadStatus(model: model)
        if model.hasLoadedOnce {
            if visibleItems.isEmpty {
                WatchWorkoutPanel(title: showsWorn ? "NOTHING EQUIPPED" : "NO ITEMS YET", seed: 3_814) {
                    Text(showsWorn
                         ? "No equipment effects are active. Choose what to wear on iPhone."
                         : "Items you own will appear here after Ironroad records them.")
                }
                .accessibilityIdentifier(showsWorn ? "watch.equipment.empty" : "watch.inventory.empty")
            } else {
                ForEach(visibleItems) { item in
                    NavigationLink {
                        WatchEquipmentItemScreen(model: model, itemID: item.id, refresh: refresh)
                    } label: {
                        WatchWorkoutNavigationLabel(assetName: EquipmentCatalog.item(item.id).assetName,
                                                     title: item.item.name) {
                            Text(item.isEquipped ? "Equipped · Weapon" : "Owned · Not equipped")
                            Text(item.item.rarity.rawValue.capitalized)
                                .foregroundStyle(WatchWorkoutStyle.muted)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch.equipment.item.\(item.id.rawValue)")
                }
                Text("Change equipment in Ironroad on iPhone.")
                    .font(.footnote)
                    .foregroundStyle(WatchWorkoutStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct WatchEquipmentReadStatus: View {
    @ObservedObject var model: WatchEquipmentReadModel

    var body: some View {
        if let error = model.errorMessage {
            WatchWorkoutPanel(title: model.hasLoadedOnce ? "SAVED EQUIPMENT" : "EQUIPMENT UNAVAILABLE", seed: 3_815) {
                Text(error)
            }
        } else if !model.hasLoadedOnce {
            ProgressView("Reading equipment…")
                .font(.footnote)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        } else if model.isLoading {
            ProgressView("Updating equipment…").font(.footnote)
        }
        if let date = model.lastSuccessfulUpdate {
            Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                .font(.footnote)
                .foregroundStyle(WatchWorkoutStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("watch.equipment.updated")
        }
        if let error = model.cacheError {
            Text(error).font(.footnote).foregroundStyle(IronroadStyle.lagging)
        }
    }
}

struct WatchEquipmentItemScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    let itemID: EquipmentItemID
    let refresh: () async -> Void

    var body: some View {
        WatchDestinationScaffold(title: "ITEM", subtitle: "YOUR EQUIPMENT",
            iconRows: InterfacePixelArt.wornEquipment, seed: 3_816,
            usesWorkoutStyle: true, headerAssetName: "NavEquipment", showsHeader: false) {
                WatchEquipmentReadStatus(model: model)
                if let item = model.item(id: itemID) {
                    WatchEquipmentItemFacts(item: item)
                } else if model.hasLoadedOnce {
                    WatchWorkoutPanel(title: "ITEM UNAVAILABLE", seed: 3_817) {
                        Text("This item is not in your current inventory.")
                    }
                }
                Button("Refresh") { Task { await refresh() } }
                    .buttonStyle(WatchWorkoutButtonStyle())
                    .accessibilityIdentifier("watch.equipment.detail.refresh")
            }
            .navigationTitle("Item")
            .toolbar(.visible, for: .navigationBar)
            .task(id: model.requestIdentity) {
                guard !Task.isCancelled else { return }
                await refresh()
            }
            .accessibilityIdentifier("watch.equipment.detail")
    }
}

struct WatchEquipmentItemFacts: View {
    let item: OwnedEquipmentItemPayload

    var body: some View {
        VStack(spacing: 7) {
            WatchWorkoutPanel(title: item.item.name.uppercased(), seed: 3_818) {
                Image(EquipmentCatalog.item(item.id).assetName)
                    .resizable().renderingMode(.original).interpolation(.none).antialiased(false)
                    .scaledToFit().frame(maxWidth: .infinity).frame(height: 76)
                    .accessibilityHidden(true)
                Text(item.isEquipped ? "Equipped · Weapon" : "Owned · Not equipped")
                    .foregroundStyle(WatchWorkoutStyle.gold)
                    .accessibilityIdentifier("watch.equipment.detail.state")
                Text(item.item.rarity.rawValue.capitalized)
                Text(item.item.lore).foregroundStyle(WatchWorkoutStyle.muted)
            }
            WatchWorkoutPanel(title: item.isEquipped ? "ACTIVE EFFECTS" : "EFFECTS WHEN WORN", seed: 3_819) {
                ForEach(Array(item.item.xpBoosts.enumerated()), id: \.offset) { _, boost in
                    Text(WatchEquipmentPresentation.effect(boost))
                        .accessibilityIdentifier("watch.equipment.effect.\(boost.skill.rawValue)")
                }
                if item.item.xpBoosts.isEmpty { Text("No XP effects.") }
            }
            WatchWorkoutPanel(title: "ACQUIRED", seed: 3_820) {
                Text(item.acquiredAt.formatted(date: .abbreviated, time: .shortened))
                Text("Recorded with a completed workout.").foregroundStyle(WatchWorkoutStyle.muted)
            }
            Text("Change equipment in Ironroad on iPhone.")
                .font(.footnote).foregroundStyle(WatchWorkoutStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum WatchEquipmentPresentation {
    static func effect(_ boost: EquipmentXPBoost) -> String {
        let percent = (boost.multiplier - 1) * 100
        let amount = percent.formatted(.number.precision(.fractionLength(0...2)))
        return "\(percent >= 0 ? "+" : "")\(amount)% \(boost.skill.displayName) XP on \(boost.exerciseTag) exercises."
    }
}
