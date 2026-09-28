import IronroadCore
import SwiftUI

struct WatchEquipmentDiscoveryScreen: View {
    @StateObject private var store: EquipmentDiscoveryStore
    let workoutID: String?
    let initialID: String?

    init(settings: ConnectionSettings, workoutID: String? = nil, initialID: String? = nil) {
        self.workoutID = workoutID
        self.initialID = initialID
        #if DEBUG
        if EquipmentDiscoveryProof.isRequested {
            _store = StateObject(wrappedValue: EquipmentDiscoveryProof.store(settings: settings))
        } else {
            _store = StateObject(wrappedValue: EquipmentDiscoveryStore(settings: settings))
        }
        #else
        _store = StateObject(wrappedValue: EquipmentDiscoveryStore(settings: settings))
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 9) {
                if let find = store.selected {
                    detail(find)
                } else {
                    Text("Found equipment").font(IronroadStyle.gameFont(size: 18))
                        .foregroundStyle(WatchMasterStyle.gold)
                    if store.items.isEmpty && !store.isLoading { Text("No saved finds here yet.").font(.caption) }
                    ForEach(store.items) { find in
                        Button { Task { await store.open(id: find.id) } } label: {
                            HStack(spacing: 7) {
                                ItemArtwork(itemID: find.item.id).frame(width: 42, height: 42)
                                VStack(alignment: .leading) {
                                    Text(find.item.name).font(.caption.bold())
                                    Text(EquipmentDiscoveryPresentation.rarity(find.rarity))
                                        .font(.caption2).foregroundStyle(WatchMasterStyle.muted)
                                }
                                Spacer(minLength: 0)
                            }
                        }.buttonStyle(WatchWorkoutButtonStyle())
                            .accessibilityIdentifier("watch.discovery.row.\(find.item.id.rawValue)")
                    }
                    Button("Refresh") { Task { await store.refresh(workoutID: workoutID) } }
                        .buttonStyle(WatchWorkoutButtonStyle())
                }
                if store.isLoading || store.isActing { ProgressView() }
                if let error = store.errorMessage {
                    Text(error).font(.caption2).foregroundStyle(WatchMasterStyle.gold)
                        .accessibilityIdentifier("watch.discovery.error")
                }
            }.padding(8)
        }
        .background(WatchWorkoutStyle.background)
        .navigationTitle("Finds")
        .task(id: initialID) {
            await store.refresh(workoutID: workoutID)
            if let initialID { await store.open(id: initialID) }
        }
        .accessibilityIdentifier("watch.discovery.screen")
    }

    private func detail(_ find: EquipmentDiscoveryPayload) -> some View {
        VStack(spacing: 7) {
            Text("ITEM FOUND").font(IronroadStyle.gameFont(size: 16))
                .foregroundStyle(WatchMasterStyle.gold)
            ItemArtwork(itemID: find.item.id).frame(width: 86, height: 86)
                .accessibilityIdentifier("watch.discovery.art")
            Text(EquipmentDiscoveryPresentation.rarity(find.rarity).uppercased())
                .font(.caption2.bold()).foregroundStyle(WatchMasterStyle.gold)
            Text(find.item.name).font(.headline).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            ForEach(EquipmentDiscoveryPresentation.benefits(find.item), id: \.self) { fact in
                Text(fact).font(.caption2).frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(EquipmentDiscoveryPresentation.ownership(find)).font(.caption2)
                .foregroundStyle(WatchMasterStyle.muted)
            if let warning = EquipmentDiscoveryPresentation.replacementWarning(find) {
                Text(warning).font(.caption2).foregroundStyle(WatchMasterStyle.gold)
            }
            if find.quantityOwned > 0 && !find.isEquipped {
                Button("Equip") { Task { await store.choose(.equip) } }
                    .disabled(store.isActing)
                    .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
                    .accessibilityIdentifier("watch.discovery.equip")
            }
            if find.seenAt == nil {
                Button("Keep in inventory") { Task { await store.choose(.keep) } }
                    .disabled(store.isActing)
                    .buttonStyle(WatchWorkoutButtonStyle())
                    .accessibilityIdentifier("watch.discovery.keep")
            }
            if find.seenAt != nil {
                Text("Saved in your finds").font(.caption2)
            }
            Button("All finds") { store.showList() }
                .buttonStyle(WatchWorkoutButtonStyle())
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch.discovery.detail.\(find.item.id.rawValue)")
    }
}
