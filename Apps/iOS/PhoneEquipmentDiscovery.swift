import IronroadCore
import SwiftUI

struct PhoneEquipmentDiscoveryScreen: View {
    @ObservedObject var store: EquipmentDiscoveryStore
    let initialID: String
    /// The iPad's card, with the picture beside the words. Nil is the iPhone's column.
    var card: CGSize?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.celebrationFeedback) private var feedback
    @State private var revealed = false
    /// "Equipped: ...", for two seconds, as in the bag.
    @State private var worn: SmallCelebrationNotice?

    var body: some View {
        Group {
            if let card {
                PadItemFound(store: store, size: card, revealed: revealed, worn: worn, equip: equip, done: { dismiss() })
            } else {
                column
            }
        }
        .task(id: initialID) {
            await store.open(id: initialID)
        }
        .task(id: store.selected?.id) {
            guard let find = store.selected else { revealed = false; return }
            // A find already chosen on, or already revealed this run, is not
            // celebrated again.
            let isNewFind = find.seenAt == nil && store.claimFirstReveal(of: find.id)
            revealed = false
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.38)) { revealed = true }
            if isNewFind { feedback.celebrate(.medium) }
        }
        .task(id: worn?.id) {
            guard worn != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            worn = nil
        }
        .animation(.easeOut(duration: 0.2), value: worn?.id)
        .accessibilityIdentifier("equipment.discovery.phone")
    }

    private func equip() {
        Task {
            guard let notice = await store.equip() else { return }
            feedback.celebrate(.small)
            worn = notice
        }
    }

    private var column: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 15) {
                    if let find = store.selected {
                        detail(find)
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
            .overlay(alignment: .top) {
                if let worn {
                    PhoneSmallCelebrationToast(notice: worn)
                        .padding(.horizontal, 25).padding(.top, 8)
                        .transition(.opacity)
                }
            }
            .navigationTitle("Item found")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
    }

    private func detail(_ find: EquipmentDiscoveryPayload) -> some View {
        VStack(spacing: 16) {
            Text("EQUIPMENT FOUND").font(IronroadStyle.gameFont(size: 21))
                .foregroundStyle(IronroadStyle.figure)
            ItemArtwork(itemID: find.item.id).frame(width: 210, height: 210)
                .opacity(revealed ? 1 : 0)
                .accessibilityIdentifier("equipment.discovery.art")
            Text(EquipmentDiscoveryPresentation.rarity(find.rarity).uppercased())
                .font(.caption.bold()).tracking(2).foregroundStyle(IronroadStyle.figure)
            Text(find.item.name).font(.system(.title, design: .serif).bold())
                .multilineTextAlignment(.center)
            ForEach(EquipmentBoostSummary.facts(find.item, liftingXPMultiplier: find.liftingXPMultiplier), id: \.self) { fact in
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
                        Button("Equip", action: equip)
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
                Text("Reward recorded").font(IronroadStyle.font(.body)).foregroundStyle(IronroadStyle.figure)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(IronroadStyle.inset, in: RoundedRectangle(cornerRadius: 12))
        .containerIdentifier("equipment.discovery.detail.\(find.item.id.rawValue)")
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
        PhoneEquipmentDiscoveryScreen(store: store, initialID: ProcessInfo.processInfo.environment["IRONROAD_FIND_ID"] ?? EquipmentDiscoveryProof.finds[0].id)
            .accessibilityIdentifier("equipment.discovery.proof")
            // As in the app, where the root behind this page sets it.
            .preferredColorScheme(.dark)
    }
}
#endif

/// A notification opens its individual reward; the removed finds catalogue has no route.
struct PhoneEquipmentDiscoveryDestination: View {
    @StateObject private var store: EquipmentDiscoveryStore
    let initialID: String
    var card: CGSize?

    init(settings: ConnectionSettings, initialID: String, card: CGSize? = nil) {
        self.initialID = initialID
        self.card = card
        #if DEBUG
        if PadItemFound.reviewID != nil {
            _store = StateObject(wrappedValue: PadItemFound.reviewStore())
            return
        }
        #endif
        _store = StateObject(wrappedValue: EquipmentDiscoveryStore(settings: settings))
    }

    var body: some View { PhoneEquipmentDiscoveryScreen(store: store, initialID: initialID, card: card) }
}

struct PhoneDiscoveryNoticeModifier: ViewModifier {
    @ObservedObject var settings: ConnectionSettings
    var dismissRevision: Int = 0
    /// The shell's frame, which says whether this is an iPad's window.
    let layout: ShellLayout
    /// False while a workout is on screen: a find that comes by itself waits.
    let mayPresent: Bool
    /// A find the player tapped is worth leaving the workout for.
    let leaveWorkout: () -> Void
    @Binding var presents: Bool
    @ObservedObject var selection = EquipmentDiscoveryNotificationSelection.shared
    @State private var findID: String?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $presents) {
                if let findID {
                    PhoneEquipmentDiscoveryDestination(settings: settings, initialID: findID, card: PadItemFound.card(in: layout))
                        .modifier(PadItemFoundSheet(card: PadItemFound.card(in: layout)))
                }
            }
            .onChange(of: selection.findID) { _, id in present(id) }
            // The find that is waiting has now been tapped, which changes no ID.
            .onChange(of: selection.isTapped) { _, isTapped in if isTapped { present(selection.findID) } }
            .onChange(of: mayPresent) { _, may in if may { present(selection.findID) } }
            .onChange(of: dismissRevision) { _, _ in presents = false }
            .task {
                present(selection.findID)
                #if DEBUG
                if let id = PadItemFound.reviewID { present(id) }
                #endif
            }
            .onChange(of: settings.configurationVersion) { _, _ in
                presents = false
                findID = nil
            }
    }

    private func present(_ id: String?) {
        guard let id else { return }
        if selection.isTapped { leaveWorkout() } else if !mayPresent { return }
        findID = id
        presents = true
        selection.clear()
    }
}

extension EquipmentDiscoveryStore {
    typealias Action = @Sendable (URL, String, String?, String, EquipmentDiscoveryActionRequest) async throws -> EquipmentDiscoveryPayload

    /// The iPhone sends a choice with the player's own write key, and only to the server it reads from.
    convenience init(settings: ConnectionSettings, list: List? = nil, detail: Detail? = nil, action: Action? = nil,
                     operationPersistence: EquipmentDiscoveryOperationPersistence = .standard) {
        let action = action ?? {
            try await EquipmentDiscoveryClient(baseURL: $0, readKey: $1, appWriteKey: $2).action(id: $3, request: $4)
        }
        let writeKey: @MainActor () -> String? = { [settings] in
            settings.writeConfiguration.flatMap { $0.url == settings.configuration?.url ? $0.key : nil }
        }
        self.init(settings: settings, list: list, detail: detail, operationPersistence: operationPersistence,
                  whyNot: { writeKey() == nil ? .writeNotConfigured : nil }) { [settings] id, request in
            guard let configuration = settings.configuration else { throw EquipmentDiscoveryClientError.notConfigured }
            return try await action(configuration.url, configuration.key, writeKey(), id, request)
        }
    }
}
