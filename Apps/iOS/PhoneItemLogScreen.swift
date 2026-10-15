import IronroadCore
import SwiftUI

/// `it-collection-log` (re-briefed 2026-09-22): OSRS-style "what have I
/// obtained?" — every catalogue item and skill pet, grouped by where it came
/// from, missing entries shown as dark silhouettes of their own art.
///
/// Reached from Log > Collections. Inventory is only the inventory grid;
/// discovery records and pets belong to the main Log (owner, 30 Sep 2026).
struct PhoneItemLogScreen: View {
    @ObservedObject var store: PhoneItemLogStore
    @State private var detail: ItemLogEntryPayload?

    var body: some View {
        Group {
            if let payload = store.payload {
                ScrollView {
                    VStack(spacing: 14) {
                        summary(payload)
                        ForEach(payload.groups, id: \.group) { group in
                            groupSection(group)
                        }
                        if let message = store.errorMessage {
                            Text(message).ironroadText(.body, size: 15).foregroundStyle(IronroadStyle.cream)
                        }
                    }
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.hidden)
                .refreshable { await store.refresh() }
            } else {
                emptyState
            }
        }
        .task { await store.refresh() }
        .sheet(item: $detail) { entry in
            PhoneItemLogDetail(entry: entry)
                .presentationDetents([.medium])
        }
        .accessibilityIdentifier("phone.item-log.screen")
    }

    private func summary(_ payload: ItemLogPayload) -> some View {
        VStack(spacing: 5) {
            Text("\(payload.obtainedCount) / \(payload.totalCount) COLLECTED")
                .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
            ProgressView(value: Double(payload.obtainedCount), total: Double(max(payload.totalCount, 1)))
                .tint(IronroadStyle.levelUp)
        }
        .accessibilityIdentifier("phone.item-log.summary")
    }

    private func groupSection(_ group: ItemLogGroupPayload) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(group.name.uppercased())
                    .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(2)
                Spacer()
                Text("\(group.obtainedCount)/\(group.totalCount)")
                    .ironroadText(.body, size: 15).foregroundStyle(IronroadStyle.muted)
            }
            .padding(.horizontal, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(group.entries) { entry in
                    Button { if entry.obtained { detail = entry } } label: { PhoneItemLogCard(entry: entry) }
                        .buttonStyle(.plain)
                        .disabled(!entry.obtained)
                        .accessibilityIdentifier("phone.item-log.\(entry.id)")
                }
            }
        }
        .accessibilityIdentifier("phone.item-log.group.\(group.group.rawValue)")
    }

    @ViewBuilder private var emptyState: some View {
        VStack(spacing: 10) {
            if !store.isConfigured {
                Text("Connect to your server to see your item log.")
            } else if !store.isAvailable {
                // The server hasn't been updated to serve `GET /item-log`
                // yet: a definite answer, not a connectivity failure, so
                // this shows quietly with no "Try again" loop back into the
                // same 404.
                Text("Your item log isn't available yet.")
            } else if store.isLoading {
                ProgressView().tint(IronroadStyle.cream)
                Text("Reading your item log…")
            } else {
                Text(store.errorMessage ?? "Your item log couldn't be loaded. Check the connection and try again.")
                Button("Try again") { Task { await store.refresh() } }
                    .ironroadText(.link, size: 18).frame(minHeight: 44)
            }
        }
        .ironroadText(.body, size: 16).foregroundStyle(IronroadStyle.cream)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("phone.item-log.empty")
    }
}

/// One catalogue slot's art: its own asset for an item, the skill's icon for
/// a pet slot, darkened to a silhouette for anything not yet obtained.
/// Reuses `PhonePetArt`'s exact darkening treatment
/// (`.colorMultiply(.black).opacity(0.55)`) rather than drawing new art for
/// a locked slot.
struct PhoneItemLogArt: View {
    let entry: ItemLogEntryPayload
    var fit: ItemArtwork.Fit = .contained

    /// The item whose picture a slot draws, or nil for a pet slot. The view and
    /// its test share this, so the Log can never go back to guessing an asset
    /// name that `ItemArtwork` does not know (the Barbell and the lamps).
    static func artworkItemID(forSlotID id: String) -> ItemID? {
        ItemLogCatalogue.slot(withID: id)?.itemID
    }

    var body: some View {
        Group {
            if let petSkill = ItemLogCatalogue.slot(withID: entry.id)?.petSkill {
                SkillIcon(skill: petSkill)
            } else if let itemID = Self.artworkItemID(forSlotID: entry.id) {
                ItemArtwork(itemID: itemID, fit: fit)
            }
        }
        .colorMultiply(entry.obtained ? .white : .black)
        .opacity(entry.obtained ? 1 : 0.55)
    }
}

struct PhoneItemLogCard: View {
    let entry: ItemLogEntryPayload

    var body: some View {
        VStack(spacing: 3) {
            PhoneItemLogArt(entry: entry, fit: .slot)
                .frame(height: 52)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(IronroadStyle.inset.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
            Text(entry.obtained ? entry.name : "??")
                .font(IronroadStyle.gameFont(size: 13))
                .foregroundStyle(entry.obtained ? IronroadStyle.figure : IronroadStyle.muted)
                .lineLimit(1).minimumScaleFactor(0.7)
            if entry.obtained {
                Text("×\(entry.timesFound)")
                    .font(IronroadStyle.font(.number, size: 12))
                    .foregroundStyle(IronroadStyle.darkLabel)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(IronroadStyle.levelUp, in: Capsule())
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .background(IronroadStyle.phoneRail.opacity(entry.obtained ? 0.95 : 0.6), in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(entry.obtained ? IronroadStyle.levelUp : IronroadStyle.subdued, lineWidth: entry.obtained ? 1.5 : 1)
        }
    }
}

private struct PhoneItemLogDetail: View {
    let entry: ItemLogEntryPayload
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            PhoneItemLogArt(entry: entry).frame(width: 110, height: 110)
            Text(entry.name).font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.figure)
            Text("Found \(entry.timesFound) time\(entry.timesFound == 1 ? "" : "s")")
                .ironroadText(.body, size: 15).foregroundStyle(IronroadStyle.muted)
            Button("Close") { dismiss() }
                .ironroadText(.link, size: 18).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(IronroadStyle.darkLabel)
                .background(IronroadStyle.levelUp, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("phone.item-log.detail.close")
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IronroadStyle.background)
        .preferredColorScheme(.dark)
    }
}

#if DEBUG
/// Developer-only proof of Log > Collections on a simulator, with a fixed
/// find-count table and no server. Launched with `--ironroad-demo-item-log`;
/// release builds contain none of it.
struct PhoneItemLogDemoScreen: View {
    @StateObject private var store: PhoneItemLogStore

    init() {
        let settings = ConnectionSettings.preview()
        settings.serverURLString = "https://item-log-demo.invalid"
        settings.readKey = "demo-read"
        let payload = ItemLogBook.payload(counts: [
            "ironbound_barbell": 1, "lamp_lesser": 4, "wood_axe": 1, "moor_cudgel": 2, "fragment_iron_frame": 3
        ])
        _store = StateObject(wrappedValue: PhoneItemLogStore(settings: settings, fetchItemLog: { _, _ in payload }))
    }

    var body: some View {
        PhoneItemLogScreen(store: store).preferredColorScheme(.dark)
    }
}
#endif
