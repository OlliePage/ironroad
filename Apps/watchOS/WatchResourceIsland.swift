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
    @ObservedObject var skills: SkillGridViewModel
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
            .init(id: "combat", title: "Power level", icon: "EquipmentWeapon",
                  value: skills.hasLoadedOnce ? CountFormat.whole(skills.fitnessLevel) : "—",
                  detail: "70% primary skills and 30% ancillary skills"),
            .init(id: "energy", title: "Energy", icon: "RecoveryEnergyBoot",
                  value: energy.storeInstanceID == "uninitialised" ? "—" : CountFormat.whole(energy.balance),
                  detail: "Latest Energy from iPhone"),
            .init(id: "moves", title: "Kinetics", icon: "KineticCoin",
                  value: skills.kinetics.map { CountFormat.whole($0.balance) } ?? "—",
                  detail: "Energy forged from workout XP")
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
    @ObservedObject var skills: SkillGridViewModel
    let refresh: () async -> Void
    var body: some View {
        WatchMasterScreen(title: "Resources") {
            WatchResourceIsland(settings: settings, character: character, skills: skills, expanded: true, linksEnabled: false)
            WatchMasterPanel {
                Text("Last known character").foregroundStyle(WatchMasterStyle.gold)
                if let value = character.value {
                    Text("\(value.currentHitPoints.map(String.init) ?? "—") / \(value.maximumHitPoints) HP")
                    Text(value.sampledAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(WatchMasterStyle.muted)
                    if value.currentHitPoints == nil { Text("Current HP is unavailable while a fight is unresolved on iPhone.") }
                } else { Text("Character stats are unavailable on this server.") }
                if let failure = character.failure { Text(failure.message) }
            }
            if let wallet = skills.kinetics { KineticsWalletView(wallet: wallet) }
            if let message = skills.errorMessage { Text(message) }
            Button("Refresh") { Task { await refresh() } }.buttonStyle(WatchWorkoutButtonStyle())
        }.refreshable { await refresh() }
    }
}

struct WatchJourneyScreen: View {
    @ObservedObject var skills: SkillGridViewModel
    var body: some View {
        WatchMasterScreen(title: "Kinetics") {
            VStack(spacing: 3) {
                KineticCoin().frame(width: 52, height: 52)
                    .shadow(color: .orange.opacity(0.5), radius: 8)
                if let wallet = skills.kinetics {
                    Text(wallet.balance.formatted())
                        .font(IronroadStyle.gameFont(size: 32)).foregroundStyle(WatchMasterStyle.gold)
                    Text("Stored effort").font(.system(size: 12)).foregroundStyle(WatchMasterStyle.cream)
                    ProgressView(value: wallet.progress).tint(WatchMasterStyle.gold)
                    Text("\(XPFormat.whole(wallet.progressXP)) / 4,000 XP")
                        .font(.system(size: 10)).foregroundStyle(WatchMasterStyle.cream)
                } else { Text("Kinetics balance unavailable") }
            }.frame(maxWidth: .infinity)
            if let date = skills.lastSuccessfulUpdate {
                Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2).foregroundStyle(WatchMasterStyle.muted)
            }
            if let message = skills.errorMessage { Text(message) }
            Button("Refresh") { Task { await skills.refresh() } }.buttonStyle(WatchWorkoutButtonStyle())
        }.accessibilityIdentifier("watch.kinetics")
            .refreshable { await skills.refresh() }
    }
}
