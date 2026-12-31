import IronroadCore
import SwiftUI

/// `it-collection-log` (re-briefed 2026-09-22): OSRS-style "what have I
/// obtained?" — every catalogue item and skill pet, grouped by where it came
/// from, missing entries shown as dark silhouettes of their own art.
///
/// The first section of Log > Collections. Inventory is only the inventory
/// grid; discovery records and pets belong to the main Log (owner, 30 Sep 2026).
struct PhoneItemLogSection: View {
    @ObservedObject var store: PhoneItemLogStore
    let open: (ItemLogEntryPayload) -> Void

    var body: some View {
        PhoneCollectionSection(part: .items) {
            if let payload = store.payload {
                summary(payload)
                ForEach(payload.groups, id: \.group) { group in
                    groupSection(group)
                }
            }
            if let note = LogCollectionsPresentation.note(for: .items, reading: store.reading) {
                PhoneCollectionNote(note: note, retry: store.refresh)
                    .containerIdentifier(store.payload == nil ? "phone.item-log.empty" : "phone.item-log.message")
            }
        }
        .containerIdentifier("phone.item-log.screen")
    }

    private func summary(_ payload: ItemLogPayload) -> some View {
        VStack(spacing: 5) {
            Text(payload.collectedText)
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
                    Button { if entry.obtained { open(entry) } } label: { PhoneItemLogCard(entry: entry) }
                        .buttonStyle(.plain)
                        .disabled(!entry.obtained)
                        .accessibilityIdentifier("phone.item-log.\(entry.id)")
                }
            }
        }
        .containerIdentifier("phone.item-log.group.\(group.group.rawValue)")
    }
}

extension ItemLogPayload {
    var collectedText: String { "\(obtainedCount) / \(totalCount) COLLECTED" }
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

/// A found item, under the name the panel gives it.
struct PhoneItemLogDetail: View {
    let entry: ItemLogEntryPayload
    @Environment(\.logLook) private var look

    var body: some View {
        ViewThatFits(in: .vertical) {
            details
            ScrollView { details }
                .scrollIndicators(.hidden)
                .hidingTopScrollEdgeEffect()
        }
    }

    private var details: some View {
        VStack(spacing: 12) {
            PhoneItemLogArt(entry: entry, fit: look.isPad ? .slot : .contained)
                .frame(width: look.size(110, 140), height: look.size(110, 128))
            if entry.obtained, let keepsake = RookKeepsake(rawValue: entry.id) {
                Text(ItemExamine.text(for: keepsake.itemID))
                    .ironroadText(.body, size: look.size(15, 17)).foregroundStyle(IronroadStyle.muted)
                Text(keepsake.benefit)
                    .ironroadText(.body, size: look.size(16, 18)).foregroundStyle(IronroadStyle.figure)
            } else {
                Text("Found \(entry.timesFound) time\(entry.timesFound == 1 ? "" : "s")")
                    .ironroadText(.body, size: look.size(15, 17)).foregroundStyle(IronroadStyle.muted)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 440)
        .padding(look.size(20, 0))
    }
}

#if DEBUG
/// Developer-only proof of Log > Collections on a simulator, with a fixed
/// find-count table and no server. Launched with `--ironroad-demo-item-log`;
/// release builds contain none of it.
struct PhoneItemLogDemoScreen: View {
    @StateObject private var store: PhoneItemLogStore
    @State private var detail: PhoneCollectionDetail?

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
        ScrollView {
            PhoneLogCollections(itemLog: store, pets: nil, open: { detail = $0 }).padding(12)
        }
        .scrollIndicators(.hidden)
        .task { await store.refresh() }
        .collectionDetail($detail, pets: nil)
        .background(IronroadStyle.background)
        .preferredColorScheme(.dark)
    }
}
#endif
