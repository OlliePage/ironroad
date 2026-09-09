import IronroadCore
import SwiftUI

struct WatchInventoryScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    let refresh: () async -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { proxy in
            WatchMasterScreen(title: "Inventory") {
                HStack {
                    Text("Inventory").font(IronroadStyle.gameFont(size: 19))
                        .foregroundStyle(WatchMasterStyle.gold)
                    Spacer()
                    Text("\(model.items.count) / 28").foregroundStyle(WatchMasterStyle.muted)
                }
                if model.hasLoadedOnce {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4),
                                              count: columnCount(width: proxy.size.width)), spacing: 4) {
                        ForEach(0..<max(28, model.items.count), id: \.self) { index in
                            if index < model.items.count {
                                let item = model.items[index]
                                NavigationLink {
                                    WatchEquipmentItemScreen(model: model, itemID: item.id, refresh: refresh)
                                } label: {
                                    WatchInventoryCell(item: item, index: index, large: dynamicTypeSize > .xLarge)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Slot \(index + 1), \(item.item.name), \(item.isEquipped ? "equipped" : "owned")")
                                .accessibilityIdentifier("watch.inventory.slot.\(index)")
                            } else {
                                WatchInventoryCell(item: nil, index: index, large: dynamicTypeSize > .xLarge)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel("Slot \(index + 1), empty")
                                    .accessibilityIdentifier("watch.inventory.slot.\(index)")
                            }
                        }
                    }
                    if model.items.count > 28 {
                        Text("All \(model.items.count) items are shown, including inventory overflow.")
                            .foregroundStyle(WatchMasterStyle.muted)
                    }
                    Text(model.items.isEmpty ? "Your inventory is empty." : "Gold marker · equipped")
                        .font(.caption2).foregroundStyle(WatchMasterStyle.muted)
                    NavigationLink(value: WatchOutcomeDestination.tab(.wornEquipment)) {
                        WatchMasterRow(icon: "NavEquipment", title: "Equipment")
                    }.buttonStyle(.plain)
                }
                WatchEquipmentReadStatus(model: model)
                Button("Refresh") { Task { await refresh() } }
                    .buttonStyle(WatchWorkoutButtonStyle())
                    .accessibilityIdentifier("watch.inventory.refresh")
            }
            .refreshable { await refresh() }
            .task(id: model.requestIdentity) { await refresh() }
            .accessibilityIdentifier("watch.inventory")
        }
    }

    private func columnCount(width: CGFloat) -> Int {
        dynamicTypeSize > .xLarge ? 2 : width < 185 ? 3 : 4
    }
}

private struct WatchInventoryCell: View {
    let item: OwnedEquipmentItemPayload?
    let index: Int
    let large: Bool
    var body: some View {
        VStack(spacing: 3) {
            if let item {
                WatchMasterIcon(name: item.item.assetName, size: large ? 36 : 31)
                if large { Text(item.item.name).font(.caption2).fixedSize(horizontal: false, vertical: true) }
            } else {
                Color.clear.frame(height: large ? 38 : 31)
            }
        }
        .frame(maxWidth: .infinity).frame(minHeight: large ? 64 : 44)
        .padding(.horizontal, 2)
        .background(RoundedRectangle(cornerRadius: 5).fill(LinearGradient(
            colors: [WatchMasterStyle.raised.opacity(item == nil ? 0.5 : 1), WatchMasterStyle.panel],
            startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(
            item?.isEquipped == true ? WatchMasterStyle.gold.opacity(0.8)
                : WatchMasterStyle.bronze.opacity(item == nil ? 0.45 : 0.8), lineWidth: 0.8))
        .overlay(alignment: .topLeading) {
            if item == nil {
                Text("\(index + 1)").font(.system(size: 9))
                    .foregroundStyle(WatchMasterStyle.muted.opacity(0.6)).padding(4)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if item?.isEquipped == true {
                Circle().fill(WatchMasterStyle.gold).frame(width: 4, height: 4).padding(5)
            }
        }
    }
}

enum WatchEquipmentPosition: String, CaseIterable, Identifiable {
    case head, body, legs, feet, cape, hands, weapon, shield
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var asset: String { "Equipment" + title }
}

struct WatchEquipmentScreen: View {
    @ObservedObject var model: WatchEquipmentReadModel
    let refresh: () async -> Void
    @State private var selected: WatchEquipmentPosition = .weapon

    var body: some View {
        WatchMasterScreen(title: "Equipment") {
            HStack(spacing: 0) {
                rail([.head, .body, .legs, .feet])
                WatchCharacterPortrait(artwork: WatchCharacterArtwork.resolve(model.state))
                rail([.cape, .hands, .weapon, .shield])
            }
            if selected == .weapon, let item = model.state?.equippedItem(in: .weapon) {
                NavigationLink {
                    WatchEquipmentItemScreen(model: model, itemID: item.id, refresh: refresh)
                } label: {
                    WatchMasterPanel {
                        HStack(spacing: 6) {
                            WatchMasterIcon(name: item.item.assetName, size: 29)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.item.name).font(IronroadStyle.gameFont(size: 16))
                                    .foregroundStyle(WatchMasterStyle.gold)
                                Text("Weapon · equipped").font(.caption2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption2)
                        }
                    }
                }.buttonStyle(.plain)
                .accessibilityIdentifier("watch.equipment.item.\(item.id.rawValue)")
            } else {
                WatchMasterPanel {
                    Text(selected.title).font(IronroadStyle.gameFont(size: 17))
                        .foregroundStyle(WatchMasterStyle.gold)
                    Text(model.hasLoadedOnce ? "Nothing equipped" : "Equipment not received")
                        .foregroundStyle(WatchMasterStyle.muted)
                }.accessibilityIdentifier("watch.equipment.selected-slot")
            }
            NavigationLink(value: WatchOutcomeDestination.tab(.inventory)) {
                WatchMasterRow(icon: "NavInventory", title: "Inventory",
                               value: model.hasLoadedOnce ? "\(model.items.count) / 28" : "—")
            }.buttonStyle(.plain)
            WatchEquipmentReadStatus(model: model)
            Button("Refresh") { Task { await refresh() } }
                .buttonStyle(WatchWorkoutButtonStyle())
                .accessibilityIdentifier("watch.equipment.refresh")
        }
        .refreshable { await refresh() }
        .task(id: model.requestIdentity) { await refresh() }
        .accessibilityIdentifier("watch.equipment")
    }

    private func rail(_ positions: [WatchEquipmentPosition]) -> some View {
        VStack(spacing: 0) {
            ForEach(positions) { position in
                let item = position == .weapon ? model.state?.equippedItem(in: .weapon) : nil
                Button { selected = position } label: {
                    WatchMasterIcon(name: item?.item.assetName ?? position.asset, size: 25)
                        .opacity(item == nil ? 0.72 : 1)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 4).fill(WatchMasterStyle.panel))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(
                            selected == position || item != nil ? WatchMasterStyle.gold.opacity(0.7)
                                : WatchMasterStyle.bronze.opacity(0.7), lineWidth: 0.8))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(position.title), \(item?.item.name ?? "empty")")
                .accessibilityIdentifier("watch.equipment.slot.\(position.rawValue)")
            }
        }.frame(width: 36)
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

struct WatchEquipmentReadStatus: View {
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
        WatchMasterScreen(title: "Item") {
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
