import IronroadCore
import SwiftUI

struct PhoneEquipmentDiscoveryScreen: View {
    @ObservedObject var store: EquipmentDiscoveryStore
    let workoutID: String?
    var initialID: String? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.celebrationFeedback) private var feedback
    @State private var revealed = false
    private var stillReveal: Bool {
        #if DEBUG
        return reduceMotion || ProcessInfo.processInfo.arguments.contains("--ironroad-equipment-discovery-reduce-motion")
        #else
        return reduceMotion
        #endif
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 15) {
                    if let find = store.selected {
                        detail(find)
                    } else {
                        list
                    }
                    if store.isLoading { ProgressView().tint(IronroadStyle.figure) }
                    if let message = store.errorMessage {
                        Text(message).font(.callout).foregroundStyle(IronroadStyle.decayText)
                            .multilineTextAlignment(.center).accessibilityIdentifier("equipment.discovery.error")
                    }
                }
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .padding(18)
            }
            .background(IronroadStyle.background.ignoresSafeArea())
            .foregroundStyle(IronroadStyle.cream)
            .navigationTitle(store.selected == nil ? "Found equipment" : "Item found")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if store.selected != nil {
                        Button("All finds") { store.showList() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .task(id: "\(workoutID ?? "all"):\(initialID ?? "list")") {
            await store.refresh(workoutID: workoutID)
            if let initialID { await store.open(id: initialID) }
        }
        .task(id: store.selected?.id) {
            guard let find = store.selected else { revealed = false; return }
            // A find already chosen on, or already revealed this run, is not
            // celebrated again.
            let isNewFind = find.seenAt == nil && store.claimFirstReveal(of: find.id)
            if stillReveal {
                revealed = true
                if isNewFind { feedback.celebrate(.medium) }
                return
            }
            revealed = false
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.38)) { revealed = true }
            if isNewFind { feedback.celebrate(.medium) }
        }
        .accessibilityIdentifier("equipment.discovery.phone")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(workoutID == nil ? "Saved finds" : "Found in this workout")
                .font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.figure)
                .accessibilityAddTraits(.isHeader)
            if store.items.isEmpty && !store.isLoading {
                Text("No equipment finds here yet.").foregroundStyle(IronroadStyle.muted)
            }
            ForEach(store.items) { find in
                Button { Task { await store.open(id: find.id) } } label: {
                    HStack(spacing: 14) {
                        ItemArtwork(itemID: find.item.id).frame(width: 58, height: 58)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(find.item.name).font(.headline)
                            Text("\(EquipmentDiscoveryPresentation.rarity(find.rarity)) · \(EquipmentDiscoveryPresentation.ownership(find))")
                                .font(.subheadline).foregroundStyle(IronroadStyle.muted)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").accessibilityHidden(true)
                    }.padding(12).background(IronroadStyle.inset, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("equipment.discovery.row.\(find.item.id.rawValue)")
            }
            Button("Refresh finds") { Task { await store.refresh(workoutID: workoutID) } }
                .foregroundStyle(IronroadStyle.figure)
        }
    }

    private func detail(_ find: EquipmentDiscoveryPayload) -> some View {
        VStack(spacing: 16) {
            Text("EQUIPMENT FOUND").font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(IronroadStyle.figure)
            ItemArtwork(itemID: find.item.id).frame(width: 210, height: 210)
                .opacity(stillReveal || revealed ? 1 : 0)
                .accessibilityIdentifier("equipment.discovery.art")
            Text(EquipmentDiscoveryPresentation.rarity(find.rarity).uppercased())
                .font(.caption.bold()).tracking(2).foregroundStyle(IronroadStyle.figure)
            Text(find.item.name).font(.system(.title, design: .serif).bold())
                .multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            ForEach(EquipmentDiscoveryPresentation.benefits(find.item), id: \.self) { fact in
                Text(fact).font(.body).frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(EquipmentDiscoveryPresentation.ownership(find))
                .font(.subheadline).foregroundStyle(IronroadStyle.muted)
            if let warning = EquipmentDiscoveryPresentation.replacementWarning(find) {
                Text(warning).font(.callout).foregroundStyle(IronroadStyle.figure)
                    .multilineTextAlignment(.center)
            }
            if (find.quantityOwned > 0 && !find.isEquipped) || find.seenAt == nil {
                HStack(spacing: 12) {
                    if find.quantityOwned > 0 && !find.isEquipped {
                        Button("Equip") { Task { await store.choose(.equip) } }
                            .disabled(store.isActing)
                            .buttonStyle(.borderedProminent)
                            .tint(IronroadStyle.figure)
                            .foregroundStyle(IronroadStyle.darkLabel)
                            .accessibilityIdentifier("equipment.discovery.equip")
                    }
                    if find.seenAt == nil {
                        Button("Keep in inventory") { Task { await store.choose(.keep) } }
                            .disabled(store.isActing)
                            .buttonStyle(.bordered)
                            .tint(IronroadStyle.figure)
                            .accessibilityIdentifier("equipment.discovery.keep")
                    }
                }
            }
            if find.seenAt != nil {
                Text("Saved in your finds").font(.subheadline).foregroundStyle(IronroadStyle.figure)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(IronroadStyle.inset, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("equipment.discovery.detail.\(find.item.id.rawValue)")
    }

}

#if DEBUG
struct PhoneEquipmentDiscoveryProof: View {
    @StateObject private var store: EquipmentDiscoveryStore

    init() {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://equipment-proof.invalid"
        settings.readKey = "proof-only"
        settings.appWriteKey = "proof-write-only"
        _store = StateObject(wrappedValue: EquipmentDiscoveryProof.store(settings: settings))
    }

    var body: some View {
        PhoneEquipmentDiscoveryScreen(store: store, workoutID: nil)
            .accessibilityIdentifier("equipment.discovery.proof")
    }
}
#endif

/// Independent door from Bag or a workout result; canonical server history
/// remains available even when a copy has since been sold.
struct PhoneEquipmentDiscoveryDestination: View {
    @StateObject private var store: EquipmentDiscoveryStore
    let workoutID: String?
    let initialID: String?

    init(settings: ConnectionSettings, workoutID: String? = nil, initialID: String? = nil) {
        self.workoutID = workoutID
        self.initialID = initialID
        _store = StateObject(wrappedValue: EquipmentDiscoveryStore(settings: settings))
    }

    var body: some View { PhoneEquipmentDiscoveryScreen(store: store, workoutID: workoutID, initialID: initialID) }
}

struct PhoneDiscoveryNoticeModifier: ViewModifier {
    @ObservedObject var settings: ConnectionSettings
    var dismissRevision: Int = 0
    @ObservedObject private var selection = EquipmentDiscoveryNotificationSelection.shared
    @State private var presents = false
    @State private var findID: String?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $presents) {
                PhoneEquipmentDiscoveryDestination(settings: settings, initialID: findID)
            }
            .onChange(of: selection.findID) { _, id in present(id) }
            .onChange(of: dismissRevision) { _, _ in presents = false }
            .task { present(selection.findID) }
            .onChange(of: settings.configurationVersion) { _, _ in
                presents = false
                findID = nil
            }
    }

    private func present(_ id: String?) {
        guard let id else { return }
        findID = id
        presents = true
        selection.clear()
    }
}
