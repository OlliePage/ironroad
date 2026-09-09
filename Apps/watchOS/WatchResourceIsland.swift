import IronroadCore
import SwiftUI

struct WatchResourceFact: Identifiable {
    let id: String
    let title: String
    let icon: String
    let value: String
    let detail: String
}

struct WatchResourceIsland: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var character: WatchScopedRead<WatchCharacterPayload>
    @ObservedObject var journey: WatchScopedRead<JourneyStatePayload>
    var expanded = false
    var linksEnabled = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var facts: [WatchResourceFact] {
        let state = character.value
        let energy = settings.recoveryEnergySnapshot
        let hp = state?.currentHitPoints.map(String.init) ?? "—"
        return [
            .init(id: "hp", title: "Hitpoints", icon: "WatchHitPoints", value: hp,
                  detail: state.map { "\(hp) / \($0.maximumHitPoints)" } ?? "Unavailable"),
            .init(id: "combat", title: "Combat level", icon: "EquipmentWeapon",
                  value: state.map { String($0.combatLevel) } ?? "—",
                  detail: "Derived from your trained levels"),
            .init(id: "energy", title: "Energy", icon: "RecoveryEnergyBoot",
                  value: energy.storeInstanceID == "uninitialised" ? "—" : String(energy.balance),
                  detail: "Latest Energy from iPhone"),
            .init(id: "moves", title: "Move Points", icon: "NavMap",
                  value: journey.value.map { String($0.balance) } ?? "—",
                  detail: "Available journey balance")
        ]
    }

    var body: some View {
        if expanded || typeSize > .xLarge {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(facts) { fact in
                    if linksEnabled || fact.id == "energy" || fact.id == "moves" {
                        NavigationLink(value: destination(fact)) { expandedFact(fact) }
                            .buttonStyle(.plain).accessibilityLabel("\(fact.title), \(fact.value)")
                    } else { expandedFact(fact) }

                }
            }
        } else {
            GeometryReader { proxy in
                ZStack {
                    Capsule().fill(LinearGradient(colors: [WatchMasterStyle.raised, WatchMasterStyle.panel],
                        startPoint: .top, endPoint: .bottom)).frame(height: 30)
                    Capsule().stroke(WatchMasterStyle.bronze, lineWidth: 1).frame(height: 30)
                    if proxy.size.width >= 176 {
                        HStack(spacing: 0) {
                            ForEach(facts) { fact in
                                NavigationLink(value: destination(fact)) { compactFact(fact).frame(minHeight: 44).contentShape(Rectangle()) }
                                    .buttonStyle(.plain).accessibilityLabel("\(fact.title), \(fact.value)")
                            }
                        }
                    } else {
                        NavigationLink(value: WatchOutcomeDestination.resources) {
                            HStack(spacing: 0) { ForEach(facts) { fact in compactFact(fact) } }
                                .frame(height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityElement(children: .ignore)
                            .accessibilityLabel(facts.map { "\($0.title), \($0.value)" }.joined(separator: ". "))
                            .accessibilityHint("Opens resource details")
                    }
                }.accessibilityIdentifier("watch.resources.island")
            }.frame(height: 44)

        }
    }
    private func destination(_ fact: WatchResourceFact) -> WatchOutcomeDestination {
        fact.id == "energy" ? .energy : fact.id == "moves" ? .journey : .resources
    }
    private func expandedFact(_ fact: WatchResourceFact) -> some View {
        WatchMasterPanel {
            HStack(spacing: 4) {
                WatchMasterIcon(name: fact.icon, size: 26)
                Text(fact.value).font(IronroadStyle.gameFont(size: 25))
                    .foregroundStyle(WatchMasterStyle.gold)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            Text(fact.title).font(.caption2)
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
    private func compactFact(_ fact: WatchResourceFact) -> some View {
        HStack(spacing: 2) {
            WatchMasterIcon(name: fact.icon, size: 17)
            Text(fact.value).font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth: .infinity).foregroundStyle(WatchMasterStyle.cream)
    }

}

struct WatchResourcesScreen: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var character: WatchScopedRead<WatchCharacterPayload>
    @ObservedObject var journey: WatchScopedRead<JourneyStatePayload>
    let refresh: () async -> Void
    var body: some View {
        WatchMasterScreen(title: "Resources") {
            WatchResourceIsland(settings: settings, character: character, journey: journey, expanded: true, linksEnabled: false)
            WatchMasterPanel {
                Text("Last known character").foregroundStyle(WatchMasterStyle.gold)
                if let value = character.value {
                    Text("\(value.currentHitPoints.map(String.init) ?? "—") / \(value.maximumHitPoints) HP")
                    Text(value.sampledAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(WatchMasterStyle.muted)
                    if value.currentHitPoints == nil { Text("Current HP is unavailable while a fight is unresolved on iPhone.") }
                } else { Text("Character stats are unavailable on this server.") }
                if let failure = character.failure { Text(failure.message) }
            }
            WatchMasterPanel {
                Text("Journey").foregroundStyle(WatchMasterStyle.gold)
                if let value = journey.value {
                    Text("Leg \(value.position) · \(value.spendable) affordable")
                    Text("Continue your journey on iPhone.")
                } else { Text("Move Points are unavailable.") }
                if let failure = journey.failure { Text(failure.message) }
                if let date = journey.lastSuccessfulUpdate {
                    Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(WatchMasterStyle.muted)
                }
            }
            Button("Refresh") { Task { await refresh() } }.buttonStyle(WatchWorkoutButtonStyle())
        }.refreshable { await refresh() }
    }
}

struct WatchJourneyScreen: View {
    @ObservedObject var journey: WatchScopedRead<JourneyStatePayload>
    var body: some View {
        WatchMasterScreen(title: "Move Points") {
            VStack(spacing: 5) {
                WatchMasterIcon(name: "NavMap", size: 32)
                Text(journey.value.map { String($0.balance) } ?? "—")
                    .font(IronroadStyle.gameFont(size: 38)).foregroundStyle(WatchMasterStyle.gold)
                Text("Move Points").foregroundStyle(WatchMasterStyle.cream)
            }.frame(maxWidth: .infinity).padding(.vertical, 4)
            WatchMasterPanel {
                if let value = journey.value {
                    Text("Journey · leg \(value.position)").foregroundStyle(WatchMasterStyle.gold)
                    Text("\(value.spendable) affordable legs")
                } else { Text("Journey balance unavailable") }
                Text("Continue your journey on iPhone.").foregroundStyle(WatchMasterStyle.muted)
                if let date = journey.lastSuccessfulUpdate {
                    Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption2)
                }
                if let failure = journey.failure { Text(failure.message) }
            }
        }.accessibilityIdentifier("watch.journey")
    }
}
