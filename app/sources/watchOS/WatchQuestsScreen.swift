import IronroadCore
import SwiftUI

struct WatchQuestsScreen: View {
    @ObservedObject var model: WatchScopedRead<QuestsPayload>
    @ObservedObject var visits: WatchScopedRead<RandomEventsPayload>
    let refresh: () async -> Void
    var body: some View {
        WatchMasterScreen(title: "Challenges") {
            let visitor = visits.value.flatMap { RandomEventGlance($0, at: Date()) }
            if visitor?.rook == nil {
                WatchMasterIcon(name: "NavQuests", size: 56).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            if let payload = visits.value {
                if let visitor { notice(visitor, rivalBody: payload.rivalBody) }
                if let state = payload.plumKnot {
                    knotStatus(state, rival: payload.active?.rook?.name ?? "Your rival")
                }
                // Seen on another screen still means collected. Avoid repeating
                // the item already shown on the current result.
                let owned = Set(payload.completed.compactMap(\.earnedRookKeepsake))
                let earlier = RookKeepsake.allCases.filter { owned.contains($0) && $0 != visitor?.keepsake }
                if !earlier.isEmpty {
                    WatchMasterPanel {
                        Text("Keepsakes found").font(IronroadStyle.gameFont(size: 19)).foregroundStyle(WatchMasterStyle.gold)
                        ForEach(earlier, id: \.self) { keepsake($0) }
                    }
                }
            }
            if let value = model.value {
                if value.active.isEmpty {
                    WatchMasterPanel {
                        Text("No active scroll").font(IronroadStyle.gameFont(size: 20)).foregroundStyle(WatchMasterStyle.gold)
                        Text("Clue scrolls come in reward drops. Your next one will appear here.")
                    }
                }
                ForEach(value.active) { clue in card(clue) }
                if !value.completed.isEmpty {
                    Text("COMPLETED").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(WatchMasterStyle.gold)
                    ForEach(value.completed) { clue in card(clue) }
                }
            } else {
                Text(model.isLoading ? "Reading your scroll…" : "Clue scrolls are unavailable.")
                    .foregroundStyle(WatchMasterStyle.muted)
            }
            if let failure = model.failure {
                Text(failure.message)
                if model.value != nil { Text("Showing saved scrolls.").foregroundStyle(WatchMasterStyle.muted) }
            }
            if let date = model.lastSuccessfulUpdate {
                Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(WatchMasterStyle.muted)
            }
            Button("Refresh") { Task { await refreshAll() } }.buttonStyle(WatchWorkoutButtonStyle())
        }.refreshable { await refreshAll() }.accessibilityIdentifier("watch.quests")
            .task { await visits.refresh() }
    }
    private func refreshAll() async {
        await refresh()
        await visits.refresh()
    }
    private func notice(_ visitor: RandomEventGlance, rivalBody: OwnBody?) -> some View {
        WatchMasterPanel {
            if let rival = visitor.rook {
                // The scene takes the scroll icon's place. The whole rival
                // fits between the navigation bar and title at both sizes.
                RookStoryScene(moment: .visit(rival.scene), rival: rivalBody)
                    .aspectRatio(4 / 3.0, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                Text(rival.title).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(WatchMasterStyle.gold)
                Text(rival.visitTerms).foregroundStyle(WatchMasterStyle.muted)
            }
            Text(visitor.name).font(IronroadStyle.gameFont(size: 19)).foregroundStyle(WatchMasterStyle.gold)
                .fixedSize(horizontal: false, vertical: true)
            Text(visitor.words).fixedSize(horizontal: false, vertical: true)
            if let rival = visitor.rook {
                Text(rival.resultLine).fixedSize(horizontal: false, vertical: true)
                ForEach(Array(rival.roundLines.enumerated()), id: \.offset) { _, line in
                    Text(line).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let progress = visitor.progress {
                WatchMasterProgress(fraction: progress.fraction)
                Text(progress.label).frame(maxWidth: .infinity, alignment: .trailing)
            }
            if let lamp = visitor.lamp {
                Text("Reward · \(ItemCatalog.name(of: lamp))").foregroundStyle(WatchMasterStyle.gold)
            }
            if let item = visitor.keepsake { keepsake(item) }
            Text(visitor.status).foregroundStyle(WatchMasterStyle.muted).fixedSize(horizontal: false, vertical: true)
        }.accessibilityIdentifier("watch.visitor")
    }
    private func knotStatus(_ state: PlumKnotState, rival: String) -> some View {
        WatchMasterPanel {
            if state == .rival {
                ItemArtwork(itemID: RookKeepsake.plumKnot.itemID)
                    .frame(width: 100, height: 100)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .frame(maxWidth: .infinity)
            }
            Text(state.message(rival: rival))
                .foregroundStyle(WatchMasterStyle.gold)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
    private func keepsake(_ item: RookKeepsake) -> some View {
        HStack(spacing: 5) {
            WatchBagItemArt(entry: WatchBagArt.entry(for: item.itemID)).frame(width: 32, height: 32)
                .opacity(item == .plumKnot && visits.value?.plumKnot == .rival ? 0.45 : 1)
            Text(ItemCatalog.name(of: item.itemID))
                .foregroundStyle(WatchMasterStyle.gold).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func card(_ clue: ClueScrollPayload) -> some View {
        WatchMasterPanel {
            Text(clue.completedAt == nil ? "Active clue" : "Scroll complete")
                .font(IronroadStyle.gameFont(size: 19)).foregroundStyle(WatchMasterStyle.gold)
            Text(clue.conditionText).fixedSize(horizontal: false, vertical: true)
            WatchMasterProgress(fraction: Double(clue.progress) / Double(clue.target))
            Text("\(clue.progress) / \(clue.target)").frame(maxWidth: .infinity, alignment: .trailing)
            if let skills = clue.skills, !skills.isEmpty {
                Text(skills.joined(separator: ", ")).font(.caption2).foregroundStyle(WatchMasterStyle.muted)
            }
            ForEach(Array(clue.reward.enumerated()), id: \.offset) { _, item in
                Text("Reward · \(item.quantity) × \(rewardName(item.itemID))").foregroundStyle(WatchMasterStyle.gold)
            }
        }
    }
    private func rewardName(_ id: String) -> String {
        ItemCatalog.name(of: ItemID(rawValue: id))
    }
}
