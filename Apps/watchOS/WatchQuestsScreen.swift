import IronroadCore
import SwiftUI

struct WatchQuestsScreen: View {
    @ObservedObject var model: WatchScopedRead<QuestsPayload>
    let refresh: () async -> Void
    var body: some View {
        WatchMasterScreen(title: "Notice Board") {
            WatchMasterIcon(name: "NavQuests", size: 56).frame(maxWidth: .infinity).padding(.vertical, 4)
            if let value = model.value {
                if value.active.isEmpty {
                    WatchMasterPanel {
                        Text("No active scroll").font(IronroadStyle.gameFont(size: 20)).foregroundStyle(WatchMasterStyle.gold)
                        Text("Earn a clue on your journey. Your next objective will appear here.")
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
            Button("Refresh") { Task { await refresh() } }.buttonStyle(WatchWorkoutButtonStyle())
        }.refreshable { await refresh() }.accessibilityIdentifier("watch.quests")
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
        ItemCatalog.item(ItemID(rawValue: id))?.name ?? id.replacingOccurrences(of: "_", with: " ")
    }
}
