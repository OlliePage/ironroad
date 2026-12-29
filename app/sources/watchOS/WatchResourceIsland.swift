import IronroadCore
import SwiftUI

struct WatchResourceFact: Identifiable {
    let id: String
    let title: String
    let icon: String
    let value: String
    let detail: String
    var debt = false
}

struct WatchResourceIsland: View {
    @ObservedObject var settings: ConnectionSettings
    @ObservedObject var character: WatchScopedRead<WatchCharacterPayload>
    @ObservedObject var skills: SkillGridViewModel
    var expanded = false
    var linksEnabled = true
    /// On the launcher, which has it over the cells: small, and clear of the screen's round corners.
    var screenWidth: CGFloat?

    var facts: [WatchResourceFact] {
        let state = character.value
        let energy = settings.recoveryEnergySnapshot
        let hp = state?.currentHitPoints.map(CountFormat.whole) ?? "—"
        return [
            .init(id: "hp", title: "Hitpoints", icon: "WatchHitPoints", value: hp,
                  detail: state.map { "\(hp) / \($0.maximumHitPoints)" } ?? "Unavailable"),
            .init(id: "combat", title: "Power level", icon: "EquipmentWeapon",
                  value: skills.hasLoadedOnce ? CountFormat.whole(skills.fitnessLevel) : "—",
                  detail: "70% primary skills and 30% ancillary skills"),
            .init(id: "energy", title: "Energy", icon: "RecoveryEnergyBoot",
                  value: energy.storeInstanceID == "uninitialised" ? "—" : RecoveryEnergyBalanceDisplay.text(energy.balance),
                  detail: "Latest Energy from iPhone",
                  debt: energy.storeInstanceID != "uninitialised" && RecoveryEnergyBalanceDisplay.isDebt(energy.balance)),
            .init(id: "moves", title: "Kinetics", icon: "KineticCoin",
                  value: ShellChrome.reading(.kinetics, hitPoints: nil, powerLevel: 0, energyBalance: nil, kinetics: skills.kinetics?.standing),
                  detail: "Energy forged from workout XP", debt: skills.kinetics?.shortThousandths != nil)
        ]
    }

    var body: some View {
        if settings.configuration == nil {
            NavigationLink {
                WatchConnectionScreen(settings: settings)
            } label: {
                Text(ConnectionCopy.promptTitle)
                    .font(IronroadStyle.gameFont(size: 13))
                    .foregroundStyle(WatchMasterStyle.cream)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(WatchMasterStyle.panel))
                    .overlay { Capsule().stroke(WatchMasterStyle.bronze, lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("watch.resources.connect")
        } else if expanded {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(facts) { fact in
                    if linksEnabled || fact.id == "energy" || fact.id == "moves" {
                        NavigationLink(value: destination(fact)) { expandedFact(fact) }
                            .buttonStyle(.plain)
                    } else { expandedFact(fact) }

                }
            }
        } else if let screenWidth {
            strip(screenWidth, share: max(0.85, screenWidth / 208))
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
                                    .buttonStyle(.plain)
                            }
                        }
                    } else {
                        NavigationLink(value: WatchOutcomeDestination.resources) {
                            HStack(spacing: 0) { ForEach(facts) { fact in compactFact(fact) } }
                                .frame(height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain)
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
                IronroadStyle.numberText(fact.value, size: 25)
                    .foregroundStyle(fact.debt ? IronroadStyle.decay : WatchMasterStyle.gold)
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
            Text(fact.title).ironroadText(.body, size: 14)
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// As wide as its figures need. The board has it on a screen 208 points across.
    private func strip(_ screenWidth: CGFloat, share: CGFloat) -> some View {
        ViewThatFits(in: .horizontal) {
            row(screenWidth, share).fixedSize().padding(.horizontal, 5 * share).frame(minWidth: 156 * share)
            row(screenWidth, share).padding(.horizontal, 5 * share)
        }
        .background {
            Capsule().fill(Color(hex: 0x1F2118)).overlay { Capsule().strokeBorder(Color(hex: 0x6D5628)) }.frame(height: 23 * share)
        }
        .frame(maxWidth: screenWidth - 32 * share)
        .accessibilityIdentifier("watch.resources.island")
    }

    @ViewBuilder
    private func row(_ screenWidth: CGFloat, _ share: CGFloat) -> some View {
        // A finger needs more than the strip's own height, and on a small Watch the whole of it.
        if screenWidth >= 194 {
            HStack(spacing: 0) {
                ForEach(facts) { fact in
                    NavigationLink(value: destination(fact)) { small(fact, share).padding(.horizontal, 3).frame(height: 34).contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                }
            }
        } else {
            NavigationLink(value: WatchOutcomeDestination.resources) {
                HStack(spacing: 6) { ForEach(facts) { small($0, share) } }.frame(height: 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func small(_ fact: WatchResourceFact, _ share: CGFloat) -> some View {
        HStack(spacing: 3) {
            WatchMasterIcon(name: fact.icon, size: 12 * share)
            IronroadStyle.numberText(fact.value, size: 13 * share).lineLimit(1).minimumScaleFactor(0.65)
        }
        .foregroundStyle(fact.debt ? IronroadStyle.decay : WatchMasterStyle.cream)
    }

    private func compactFact(_ fact: WatchResourceFact) -> some View {
        HStack(spacing: 2) {
            WatchMasterIcon(name: fact.icon, size: 17)
            // The house face, with grouping commas drawn as the pixel comma
            // so "2,547" never reads as "2.547" (owner review, 4 Oct 2026).
            IronroadStyle.numberText(fact.value, size: 13)
                .lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth: .infinity).foregroundStyle(fact.debt ? IronroadStyle.decay : WatchMasterStyle.cream)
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
                } else { Text("Character stats are unavailable.") }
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
                    IronroadStyle.numberText((wallet.standing < 0 ? "-" : "") + CountFormat.whole(wallet.standing), size: 32)
                        .foregroundStyle(wallet.standing < 0 ? IronroadStyle.decay : WatchMasterStyle.gold)
                    Text("Stored effort").ironroadText(.body, size: 14).foregroundStyle(WatchMasterStyle.cream)
                    ProgressView(value: wallet.progress).tint(WatchMasterStyle.gold)
                    IronroadStyle.numberText("\(XPFormat.whole(wallet.wholeXP)) / 4,000 XP", size: 13)
                        .foregroundStyle(WatchMasterStyle.cream)
                } else { Text("Kinetics balance unavailable") }
            }.frame(maxWidth: .infinity)
            if let date = skills.lastSuccessfulUpdate {
                Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                    .ironroadText(.body, size: 13).foregroundStyle(WatchMasterStyle.muted)
            }
            if let message = skills.errorMessage { Text(message) }
            Button("Refresh") { Task { await skills.refresh() } }.buttonStyle(WatchWorkoutButtonStyle())
        }.accessibilityIdentifier("watch.kinetics")
            .refreshable { await skills.refresh() }
    }
}
