import IronroadCore
import SwiftUI

struct WatchQuestsScreen: View {
    @ObservedObject var model: WatchScopedRead<QuestsPayload>
    @ObservedObject var visits: WatchScopedRead<RandomEventsPayload>
    let refresh: () async -> Void
    var body: some View {
        WatchMasterScreen(title: "Challenges") {
            WatchMasterIcon(name: "NavQuests", size: 56).frame(maxWidth: .infinity).padding(.vertical, 4)
            if let visitor = visits.value.flatMap({ RandomEventGlance($0, at: Date()) }) { notice(visitor) }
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
        async let visitors: Void = visits.refresh()
        await refresh()
        await visitors
    }
    private func notice(_ visitor: RandomEventGlance) -> some View {
        WatchMasterPanel {
            Text(visitor.name).font(IronroadStyle.gameFont(size: 19)).foregroundStyle(WatchMasterStyle.gold)
                .fixedSize(horizontal: false, vertical: true)
            Text(visitor.words).fixedSize(horizontal: false, vertical: true)
            if let progress = visitor.progress {
                WatchMasterProgress(fraction: progress.fraction)
                Text(progress.label).frame(maxWidth: .infinity, alignment: .trailing)
            }
            if let lamp = visitor.lamp {
                Text("Reward · \(ItemCatalog.name(of: lamp))").foregroundStyle(WatchMasterStyle.gold)
            }
            Text(visitor.status).foregroundStyle(WatchMasterStyle.muted).fixedSize(horizontal: false, vertical: true)
        }.accessibilityIdentifier("watch.visitor")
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
