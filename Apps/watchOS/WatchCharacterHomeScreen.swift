import IronroadCore
import SwiftUI

struct WatchCharacterHomeScreen: View {
    @ObservedObject var skills: SkillGridViewModel
    @ObservedObject var history: WatchWorkoutListViewModel
    @ObservedObject var equipment: WatchEquipmentReadModel
    @ObservedObject var settings: ConnectionSettings
    let hub: WatchWorkoutHub
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack(alignment: .bottom) {
        WatchMasterScreen(title: "Home", bottomInset: typeSize <= .xLarge ? 54 : 0) {
            let heroLayout = typeSize > .xLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 0))
            heroLayout {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TOTAL LEVEL").font(IronroadStyle.gameFont(size: 15))
                        .foregroundStyle(WatchMasterStyle.muted)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(skills.hasLoadedOnce ? String(skills.totalLevel) : "—")
                            .font(IronroadStyle.gameFont(size: 37)).foregroundStyle(WatchMasterStyle.gold)
                            .fixedSize(horizontal: true, vertical: false)
                        Text("/ \(Skill.allCases.count * LevelCurve.maximumLevel)")
                            .font(.system(size: 9)).foregroundStyle(WatchMasterStyle.muted)
                    }
                    Text("Combat \(skills.hasLoadedOnce ? String(skills.fitnessLevel) : "—")")
                        .font(.footnote).foregroundStyle(WatchMasterStyle.cream)
                }.frame(maxWidth: .infinity, alignment: .leading)
                NavigationLink(value: WatchOutcomeDestination.tab(.wornEquipment)) {
                    WatchCharacterPortrait(artwork: WatchCharacterArtwork.resolve(equipment.state), height: 86)
                        .frame(maxWidth: 65)
                }.buttonStyle(.plain).accessibilityLabel("View equipped character")
            }
            .padding(.horizontal, 4)
            if !skills.snapshots.isEmpty {
                Text("YOUR SKILLS").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(WatchMasterStyle.gold)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeSize > .xLarge ? 1 : 2), spacing: 6) {
                    ForEach(skills.snapshots.filter { $0.level > 1 }.prefix(4)) { snapshot in
                        NavigationLink { WatchSkillDetailScreen(snapshot: snapshot) } label: {
                            WatchMasterPanel {
                                HStack(spacing: 4) {
                                    SkillIcon(skill: snapshot.skill).frame(width: 29, height: 29)
                                    Text(String(snapshot.level)).font(IronroadStyle.gameFont(size: 23)).foregroundStyle(WatchMasterStyle.gold)
                                }
                                if typeSize > .xLarge { Text(snapshot.skill.displayName) }
                            }
                        }.buttonStyle(.plain).accessibilityLabel("\(snapshot.skill.displayName), level \(snapshot.level)")
                    }
                }
                NavigationLink(value: WatchOutcomeDestination.tab(.skills)) {
                    WatchMasterRow(icon: "NavSkills", title: "All skills")
                }.buttonStyle(.plain)
            }
            if let workout = history.workouts.first {
                Text("LATEST WORKOUT").font(IronroadStyle.gameFont(size: 14)).foregroundStyle(WatchMasterStyle.gold)
                NavigationLink(value: WatchOutcomeDestination.workout(workout.id)) {
                    WatchMasterPanel {
                        HStack { WatchMasterIcon(name: "NavLog"); Text(workout.title) }
                        Text("\(WatchSkillXPFormat.text(workout.totalXP)) workout XP").foregroundStyle(WatchMasterStyle.gold)
                        Text(workout.endedAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(WatchMasterStyle.muted)
                    }
                }.buttonStyle(.plain).accessibilityIdentifier("watch.home.latest-workout")
            } else {
                Text(history.isLoading ? "Loading workouts…" : "Your next workout starts the story.")
                    .foregroundStyle(WatchMasterStyle.muted)
            }
            NavigationLink(value: WatchOutcomeDestination.results) {
                WatchMasterRow(icon: "NavQuests", title: "Workout results")
            }.buttonStyle(.plain)
            if typeSize > .xLarge {
                WatchResourceIsland(settings: settings, character: hub.character, journey: hub.journey, expanded: true)
            }
            if let message = skills.errorMessage { Text(message) }
            if let message = history.errorMessage { Text(message) }
            if let date = skills.lastSuccessfulUpdate {
                Text("Levels updated \(date.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(WatchMasterStyle.muted)
            }
        }

            if typeSize <= .xLarge {
                WatchResourceIsland(settings: settings, character: hub.character, journey: hub.journey)
                    .padding(.horizontal, 4).padding(.bottom, 7)
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .refreshable { await hub.refresh() }
        .task(id: equipment.requestIdentity) { await hub.refreshEquipment() }
        .accessibilityIdentifier("watch.home")
    }
}
