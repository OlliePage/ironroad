import IronroadCore
import SwiftUI

/// The player's own workouts and the fading skills each would hold.
struct WatchFadingScreen: View {
    let workouts: [HoldingWorkout]
    let fading: [Skill: SkillFading]
    let snapshots: [SkillSnapshot]

    var body: some View {
        ScrollView {
            VStack(spacing: 7) {
                ForEach(workouts) { workout in card(workout) }
            }
            .padding(.horizontal, 2)
        }
        .scrollIndicators(.hidden)
        .background(WatchMasterStyle.background.ignoresSafeArea())
        .navigationTitle("Atrophy")
        .containerBackground(WatchMasterStyle.background.gradient, for: .navigation)
        .accessibilityIdentifier("watch.fading.screen")
    }

    private func card(_ workout: HoldingWorkout) -> some View {
        let held = workout.holds(fading)
        return VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(workout.title).font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.figure)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Text("holds \(held.count)").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.progress)
                    .lineLimit(1).fixedSize()
            }
            ForEach(snapshots.filter { held.contains($0.skill) }) { snapshot in
                HStack(spacing: 7) {
                    SkillIcon(skill: snapshot.skill).frame(width: 24, height: 24)
                    Text(snapshot.skill.displayName).font(IronroadStyle.gameFont(size: 18)).foregroundStyle(WatchMasterStyle.cream)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    Text("\(snapshot.level)").font(IronroadStyle.gameFont(size: 20))
                        .foregroundStyle(snapshot.fadedLevelColour ?? IronroadStyle.figure).lineLimit(1)
                }
                .shadow(color: .black, radius: 0, x: 1, y: 1)
                .padding(.horizontal, 8).frame(height: 31)
                .skillGround(snapshot, resting: EmptyModifier())
            }
        }
        .padding(8)
        .background(Color(hex: 0x251410), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0xA4553F), lineWidth: 1).allowsHitTesting(false) }
    }
}

/// How many skills are fading and the workout that holds most of them, above
/// the skills. It leads to the others.
struct WatchFadingRow: View {
    let snapshots: [SkillSnapshot]
    let settings: ConnectionSettings
    @State private var holding: [HoldingWorkout] = []

    private var fading: [Skill: SkillFading] {
        Dictionary(snapshots.compactMap { snapshot in snapshot.fading.map { (snapshot.skill, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        let fading = fading
        let workouts = HoldingWorkout.ranked(holding, fading: fading)
        // A stack, not a group: an empty group never runs its task.
        ZStack {
            if let best = workouts.first {
                NavigationLink {
                    WatchFadingScreen(workouts: Array(workouts.prefix(4)), fading: fading, snapshots: snapshots)
                } label: { face(count: fading.count, best: best, holds: best.holds(fading).count) }
                    .buttonStyle(.plain)
                    .padding(.bottom, 6)
                    .accessibilityIdentifier("watch.skills.fading")
            }
        }
        .task(id: Key(version: settings.configurationVersion, isFading: !fading.isEmpty)) { await read(isFading: !fading.isEmpty) }
    }

    private struct Key: Equatable {
        let version: Int
        let isFading: Bool
    }

    private func read(isFading: Bool) async {
        #if DEBUG
            if WatchMasterProof.showsFading {
                holding = WatchMasterProof.holding
                return
            }
        #endif
        guard isFading, let configuration = settings.configuration else { return holding = [] }
        // One that cannot be read leaves the row out: the skills still show their rust.
        guard let answer = try? await SkillsAPIClient(baseURL: configuration.url, readKey: configuration.key).holdingWorkouts(),
              !Task.isCancelled else { return }
        holding = answer.workouts
    }

    private func face(count: Int, best: HoldingWorkout, holds: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(count) IN ATROPHY").font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.fadedLevel).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(best.title).foregroundStyle(IronroadStyle.figure).minimumScaleFactor(0.6)
                Text("holds \(holds)").foregroundStyle(IronroadStyle.progress).fixedSize()
                Spacer(minLength: 0)
            }
            .font(IronroadStyle.gameFont(size: 19)).lineLimit(1)
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x251410), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: 0xA4553F), lineWidth: 1).allowsHitTesting(false) }
        .contentShape(Rectangle())
    }
}
