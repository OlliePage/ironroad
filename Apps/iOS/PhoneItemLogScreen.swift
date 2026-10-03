import IronroadCore
import SwiftUI

/// `it-collection-log` (re-briefed 2026-09-22): OSRS-style "what have I
/// obtained?" — every catalogue item and skill pet, grouped by where it came
/// from, missing entries shown as dark silhouettes of their own art.
///
/// The first section of Log > Collections (audit 3 Oct 2026, F45): the tab
/// opens straight onto it, with Pets below, inside the Log's own scrolling
/// list and pull-to-refresh. An obtained entry opens in the panel
/// (`InFrameDetail`) through `open`. Inventory is only the inventory grid;
/// discovery records and pets belong to the main Log (owner, 30 Sep 2026).
struct PhoneItemLogSection: View {
    @ObservedObject var store: PhoneItemLogStore
    let open: (ItemLogEntryPayload) -> Void

    var body: some View {
        VStack(spacing: 14) {
            PhoneCollectionHeading(title: "Item collection")
            if let payload = store.payload {
                summary(payload)
                ForEach(payload.groups, id: \.group) { group in
                    groupSection(group)
                }
                if let message = store.errorMessage {
                    PhoneCollectionNote(text: message)
                }
            } else {
                emptyState
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("phone.item-log.section")
    }

    private func summary(_ payload: ItemLogPayload) -> some View {
        VStack(spacing: 5) {
            Text("\(payload.obtainedCount) / \(payload.totalCount) COLLECTED")
                .font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.figure)
            ProgressView(value: Double(payload.obtainedCount), total: Double(max(payload.totalCount, 1)))
                .tint(IronroadStyle.levelUp)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("phone.item-log.summary")
    }

    private func groupSection(_ group: ItemLogGroupPayload) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(group.name.uppercased())
                    .font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.figure)
                Spacer()
                Text("\(group.obtainedCount)/\(group.totalCount)")
                    .font(IronroadStyle.gameFont(size: 13)).foregroundStyle(IronroadStyle.muted)
            }
            .padding(.horizontal, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(group.entries) { entry in
                    Button { if entry.obtained { open(entry) } } label: { PhoneItemLogCard(entry: entry) }
                        .buttonStyle(.plain)
                        .disabled(!entry.obtained)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(entry.obtained
                            ? "\(entry.name), obtained \(entry.timesFound) time\(entry.timesFound == 1 ? "" : "s")"
                            : "\(entry.name), not yet obtained")
                        .accessibilityIdentifier("phone.item-log.\(entry.id)")
                }
            }
        }
        .accessibilityIdentifier("phone.item-log.group.\(group.group.rawValue)")
    }

    @ViewBuilder private var emptyState: some View {
        if !store.isConfigured {
            PhoneCollectionNote(text: "Connect to your server to see your item log.")
        } else if !store.isAvailable {
            // The server hasn't been updated to serve `GET /item-log`
            // yet: a definite answer, not a connectivity failure, so
            // this shows quietly with no "Try again" loop back into the
            // same 404.
            PhoneCollectionNote(text: "Your item log isn't available on this server yet.")
        } else if store.isLoading {
            PhoneCollectionNote(text: "Reading your item log…")
        } else {
            PhoneCollectionNote(
                text: store.errorMessage ?? "Your item log couldn't be loaded. Check the connection and try again.",
                actionTitle: "Try again"
            ) { Task { await store.refresh() } }
        }
    }
}

/// A Collections section's own title, in the game face.
struct PhoneCollectionHeading: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(IronroadStyle.gameFont(size: 17))
            .foregroundStyle(IronroadStyle.figure)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A plain line in a panel cell: a section's loading, empty or error state,
/// or a Collections part this build cannot show. Never a blank space.
struct PhoneCollectionNote: View {
    let text: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 8) {
            Text(text)
                .font(IronroadStyle.gameFont(size: 14))
                .foregroundStyle(IronroadStyle.cream)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(IronroadStyle.gameFont(size: 16))
                        .foregroundStyle(IronroadStyle.figure)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .modifier(PhonePanelCell())
    }
}

/// One catalogue slot's art: the item's picture through the one lookup,
/// `ItemArtwork(itemID:)` (never the payload's `assetName`, audit F46), the
/// skill's icon for a pet slot, darkened to a silhouette for anything not yet
/// obtained.
/// Reuses `PhonePetArt`'s exact darkening treatment
/// (`.colorMultiply(.black).opacity(0.55)`) rather than drawing new art for
/// a locked slot.
struct PhoneItemLogArt: View {
    let entry: ItemLogEntryPayload

    var body: some View {
        Group {
            if let petSkill = ItemLogCatalogue.slot(withID: entry.id)?.petSkill {
                SkillIcon(skill: petSkill)
            } else {
                ItemArtwork(itemID: ItemID(rawValue: entry.id)).padding(6)
            }
        }
        .colorMultiply(entry.obtained ? .white : .black)
        .opacity(entry.obtained ? 1 : 0.55)
        .accessibilityHidden(true)
    }
}

struct PhoneItemLogCard: View {
    let entry: ItemLogEntryPayload

    var body: some View {
        VStack(spacing: 3) {
            PhoneItemLogArt(entry: entry)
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

/// An obtained entry, opened inside the panel; `InFrameDetail` carries its
/// name as the title and the panel's Back control.
struct PhoneItemLogDetail: View {
    let entry: ItemLogEntryPayload

    var body: some View {
        VStack(spacing: 12) {
            PhoneItemLogArt(entry: entry).frame(width: 110, height: 110)
            Text("Found \(entry.timesFound) time\(entry.timesFound == 1 ? "" : "s")")
                .font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("phone.item-log.detail.body")
    }
}
