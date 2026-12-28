import IronroadCore
import SwiftUI

struct WatchQuestsScreen: View {
    @ObservedObject var model: WatchScopedRead<QuestsPayload>
    let refresh: () async -> Void
    var body: some View {
        WatchMasterScreen(title: "Challenges") {
            WatchMasterIcon(name: "NavQuests", size: 56).frame(maxWidth: .infinity).padding(.vertical, 4)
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
            NavigationLink(value: WatchOutcomeDestination.visitor) {
                WatchMasterRow(icon: "NavQuests", title: RandomEventPresentationCopy.visitorsTab)
            }.buttonStyle(.plain).accessibilityIdentifier("watch.quests.visitors")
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
        ItemCatalog.name(of: ItemID(rawValue: id))
    }
}

/// Who is on the road and what they ask, opened by tapping a visitor's notice
/// or from Challenges. The visit itself, and its rewards, are the iPhone's.
struct WatchVisitorScreen: View {
    private enum Answer: Equatable {
        case asking, unavailable, quiet
        case here(RandomEventVisitSummary)
    }

    @ObservedObject var settings: ConnectionSettings
    @State private var answer = Answer.asking

    var body: some View {
        WatchMasterScreen(title: "Visitor") {
            switch answer {
            case .asking:
                Text(RandomEventPresentationCopy.askingWhoIsHere).foregroundStyle(WatchMasterStyle.muted)
            case .unavailable:
                Text(RandomEventPresentationCopy.unavailable).foregroundStyle(WatchMasterStyle.muted)
                Button("Try again") { Task { await load() } }.buttonStyle(WatchWorkoutButtonStyle())
            case .quiet:
                WatchMasterPanel {
                    Text(RandomEventPresentationCopy.quiet)
                        .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(WatchMasterStyle.gold)
                    Text(RandomEventPresentationCopy.quietDetail).fixedSize(horizontal: false, vertical: true)
                }
            case .here(let visit):
                visitor(visit)
                rewards(visit)
            }
        }
        .task(id: ReadRequestIdentity.current(settings).scope) {
            answer = .asking
            await load()
        }
        .refreshable { await load() }
        .accessibilityIdentifier("watch.visitor")
    }

    private func visitor(_ visit: RandomEventVisitSummary) -> some View {
        WatchMasterPanel {
            Text(visit.name)
                .font(IronroadStyle.gameFont(size: 20)).foregroundStyle(WatchMasterStyle.gold)
                .fixedSize(horizontal: false, vertical: true)
            Text(visit.arrivalLine).foregroundStyle(WatchMasterStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text(visit.challenge).fixedSize(horizontal: false, vertical: true)
            if let progress = visit.progress {
                WatchMasterProgress(fraction: visit.fraction)
                Text(progress).frame(maxWidth: .infinity, alignment: .trailing)
            }
            Text(visit.remaining).foregroundStyle(WatchMasterStyle.muted)
        }
        .accessibilityIdentifier("watch.visitor.asks")
    }

    private func rewards(_ visit: RandomEventVisitSummary) -> some View {
        WatchMasterPanel {
            Text(visit.lamp).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(WatchMasterStyle.gold)
            Text(RandomEventPresentationCopy.guaranteedReward).foregroundStyle(WatchMasterStyle.muted)
            if let keepsake = visit.keepsake {
                Text(keepsake).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(WatchMasterStyle.gold)
                Text(RandomEventPresentationCopy.possibleKeepsake).foregroundStyle(WatchMasterStyle.muted)
            }
            Text(RandomEventPresentationCopy.boardOnPhone).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("watch.visitor.rewards")
    }

    private func load() async {
        guard let configuration = settings.configuration else {
            answer = .unavailable
            return
        }
        // An answer for one player is never shown to another who signed in meanwhile.
        let scope = ReadRequestIdentity.current(settings).scope
        var isCurrent: Bool { !Task.isCancelled && ReadRequestIdentity.current(settings).scope == scope }
        do {
            let payload = try await SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key).randomEvents()
            guard isCurrent else { return }
            answer = RandomEventVisitSummary(payload, at: payload.serverNow ?? Date()).map(Answer.here) ?? .quiet
        } catch {
            // A page that has already said who is here goes on saying it.
            if isCurrent, answer == .asking { answer = .unavailable }
        }
    }
}
