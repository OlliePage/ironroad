import IronroadCore
import SwiftUI
import WatchKit

struct WatchEquipmentDiscoveryScreen: View {
    @StateObject private var store: EquipmentDiscoveryStore
    let workoutID: String?
    let initialID: String?
    /// What is held and worn, once a choice may have changed it.
    let reread: () async -> Void

    init(settings: ConnectionSettings, actions: WatchActions, workoutID: String? = nil, initialID: String? = nil,
         reread: @escaping () async -> Void) {
        self.workoutID = workoutID
        self.initialID = initialID
        self.reread = reread
        #if DEBUG
        if EquipmentDiscoveryProof.isRequested {
            _store = StateObject(wrappedValue: EquipmentDiscoveryProof.store(settings: settings))
        } else {
            _store = StateObject(wrappedValue: EquipmentDiscoveryStore(settings: settings, actions: actions))
        }
        #else
        _store = StateObject(wrappedValue: EquipmentDiscoveryStore(settings: settings, actions: actions))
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
                    if store.listCouldNotBeRead {
                        Text(WatchGearCopy.findsNotRead).ironroadText(.body, size: 13)
                            .foregroundStyle(WatchMasterStyle.gold).multilineTextAlignment(.center)
                            .accessibilityIdentifier("watch.discovery.not-read")
                    } else if store.items.isEmpty && !store.isLoading {
                        Text(WatchGearCopy.noFinds).ironroadText(.body, size: 13)
                    }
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
                // About a list that could not be read, the line above has said it all.
                if let error = store.errorMessage, store.selected != nil || !store.listCouldNotBeRead {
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
        .task(id: store.selected?.id) {
            // As on the iPhone: once, and not for one already chosen on.
            guard let find = store.selected, find.seenAt == nil, store.claimFirstReveal(of: find.id) else { return }
            SystemWatchHaptics().play(WatchOutcomeHaptic(.medium))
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
            ForEach(EquipmentBoostSummary.facts(find.item, liftingXPMultiplier: find.liftingXPMultiplier), id: \.self) { fact in
                Text(fact).font(.caption2).frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(EquipmentDiscoveryPresentation.ownership(find)).font(.caption2)
                .foregroundStyle(WatchMasterStyle.muted)
            if let warning = EquipmentDiscoveryPresentation.replacementWarning(find) {
                Text(warning).font(.caption2).foregroundStyle(WatchMasterStyle.gold)
            }
            if find.quantityOwned > 0 && !find.isEquipped {
                Button("Equip") { choose(.equip) }
                    .disabled(store.isActing)
                    .buttonStyle(WatchWorkoutButtonStyle(emphasized: true))
                    .accessibilityIdentifier("watch.discovery.equip")
            }
            if find.seenAt == nil {
                Button("Keep in inventory") { choose(.keep) }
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
        .containerIdentifier("watch.discovery.detail.\(find.item.id.rawValue)")
    }

    private func choose(_ choice: EquipmentDiscoveryChoice) {
        Task {
            let isDone = await store.choose(choice)
            if isDone || store.errorMessage != nil { WKInterfaceDevice.current().play(isDone ? .success : .failure) }
            // Also after no answer: it may have been done.
            await reread()
        }
    }
}

extension EquipmentDiscoveryStore {
    /// The Watch sends a choice itself, with the key the iPhone gave it.
    convenience init(settings: ConnectionSettings, actions: WatchActions, list: List? = nil, detail: Detail? = nil,
                     operationPersistence: EquipmentDiscoveryOperationPersistence = .standard) {
        self.init(settings: settings, list: list, detail: detail, operationPersistence: operationPersistence) { id, request in
            switch await actions.actOnFind(id: id, request: request) {
            case .done(let find): return find
            case .refused(let refusal): throw refusal
            case .notSent(let reason): throw EquipmentDiscoveryUnsettled.notSent(reason)
            // The store drops an answer for another account before reading it,
            // and the choice waits on disk for its own.
            case .unanswered, .superseded: throw EquipmentDiscoveryUnsettled.unanswered
            }
        }
    }
}
