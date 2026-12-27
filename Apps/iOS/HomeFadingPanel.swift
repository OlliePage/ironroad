import IronroadCore
import SwiftUI

/// What is fading, and which of the player's own workouts would hold it.
/// With nothing fading it says so, and names what fades first.
struct HomeFadingPanel: View {
    @ObservedObject var grid: SkillGridViewModel
    let forecast: XPForecastPhoneStore?
    /// Changes when a workout has been scored, so its skills are read again.
    let revision: Int
    var columns = 5
    /// Which workout the player tapped. The one that holds most until then.
    @State private var pickedID: String?

    private struct ReadKey: Equatable {
        let scope: String?
        let revision: Int
        let isFading: Bool
    }

    private var fading: [SkillSnapshot] { grid.snapshots.filter { $0.fading != nil } }
    private var fadingBySkill: [Skill: SkillFading] {
        Dictionary(grid.snapshots.compactMap { snapshot in snapshot.fading.map { (snapshot.skill, $0) } }, uniquingKeysWith: { first, _ in first })
    }
    private var workouts: [HoldingWorkout] {
        Array(HoldingWorkout.ranked(forecast?.holding ?? [], fading: fadingBySkill).prefix(4))
    }

    var body: some View {
        Group {
            if !fading.isEmpty {
                fadingCard
            } else if !firstToFade.isEmpty {
                holdingCard
            }
        }
        .task(id: ReadKey(scope: forecast?.connection?.scope, revision: revision, isFading: !fading.isEmpty)) {
            if !fading.isEmpty { await forecast?.readHolding() }
        }
    }

    // MARK: Fading

    private var fadingCard: some View {
        let workouts = workouts
        let picked = workouts.first { $0.id == pickedID } ?? workouts.first
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("FADING").font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.fadedLevel)
                Spacer(minLength: 4)
                if let line = nextDrop {
                    FadingArrow(size: 11)
                    Text(line).font(IronroadStyle.gameFont(size: 16)).foregroundStyle(IronroadStyle.cream)
                }
            }
            .lineLimit(1)
            tiles {
                ForEach(fading) { snapshot in
                    HomeFadingTile(snapshot: snapshot, isHeld: picked?.skills.contains(snapshot.skill) == true)
                }
            }
            if !workouts.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: columns > 5 ? 4 : min(4, max(2, workouts.count))),
                          spacing: 5) {
                    ForEach(workouts) { workout in button(for: workout, isPicked: workout.id == picked?.id) }
                }
            }
        }
        .padding(11)
        .background(Color(hex: 0x251410), in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0xA4553F), lineWidth: 1).allowsHitTesting(false) }
        .containerIdentifier("phone.home.fading")
    }

    private var nextDrop: String? {
        fading.compactMap { snapshot in snapshot.fading?.dropsAt.map { (snapshot.skill, $0) } }.min { $0.1 < $1.1 }
            .map { "\($0.0.displayName) drops \(FadingDay.name(of: $0.1, now: Date()))" }
    }

    private func button(for workout: HoldingWorkout, isPicked: Bool) -> some View {
        Button { pickedID = workout.id } label: {
            VStack(spacing: 1) {
                Text(workout.title).font(IronroadStyle.gameFont(size: 17)).foregroundStyle(isPicked ? IronroadStyle.figure : IronroadStyle.cream)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Text("holds \(workout.holds(fadingBySkill).count)").font(IronroadStyle.gameFont(size: 15))
                    .foregroundStyle(isPicked ? IronroadStyle.progress : IronroadStyle.muted)
            }
            .lineLimit(1)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(isPicked ? IronroadStyle.phoneSelectedTile : Color(hex: 0x33291C), in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isPicked ? IronroadStyle.figure : IronroadStyle.phoneBronze.opacity(0.6), lineWidth: isPicked ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padHover(cornerRadius: 6)
        .accessibilityIdentifier("phone.home.fading.workout.\(workout.id)")
    }

    // MARK: Holding

    /// The three whose wait ends soonest.
    private var firstToFade: [(snapshot: SkillSnapshot, date: Date)] {
        let waiting = grid.snapshots.compactMap { snapshot in snapshot.decayStartsAt.map { (snapshot: snapshot, date: $0) } }
            .filter { $0.date > Date() }
        return Array(waiting.sorted { $0.date < $1.date }.prefix(3))
    }

    private var holdingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("ALL HOLDING").font(IronroadStyle.gameFont(size: 22)).foregroundStyle(IronroadStyle.figure)
                Spacer(minLength: 4)
                Text("\(grid.snapshots.count) of \(grid.snapshots.count)").font(IronroadStyle.gameFont(size: 18)).foregroundStyle(IronroadStyle.progress)
            }
            .lineLimit(1)
            tiles {
                ForEach(grid.snapshots) { snapshot in
                    SkillIcon(skill: snapshot.skill).frame(width: 30, height: 30)
                        .frame(maxWidth: .infinity, minHeight: HomeFadingTile.height)
                        .background(IronroadStyle.skillStone, in: RoundedRectangle(cornerRadius: 3))
                }
            }
            Text("FIRST TO FADE").font(IronroadStyle.gameFont(size: 15)).foregroundStyle(IronroadStyle.muted)
            HStack(spacing: 6) {
                ForEach(firstToFade, id: \.snapshot.skill) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.snapshot.skill.displayName).foregroundStyle(IronroadStyle.figure).minimumScaleFactor(0.75)
                        HStack(spacing: 4) {
                            SkillIcon(skill: item.snapshot.skill).frame(width: 36, height: 36)
                            Spacer(minLength: 0)
                            Text("\(item.snapshot.level)").font(IronroadStyle.gameFont(size: 24)).foregroundStyle(IronroadStyle.figure)
                        }
                        Text(FadingDay.wait(until: item.date, now: Date())).foregroundStyle(IronroadStyle.cream)
                    }
                    .font(IronroadStyle.gameFont(size: 15)).lineLimit(1)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(IronroadStyle.skillStone, in: RoundedRectangle(cornerRadius: 3))
                }
            }
        }
        .padding(11)
        .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 5, seed: 4_105)
        .containerIdentifier("phone.home.holding")
    }

    private func tiles<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 4, content: content)
    }
}

/// One fading skill. It turns to sound stone, edged in green, when the workout
/// that is picked would hold it.
private struct HomeFadingTile: View {
    static let height: CGFloat = 44
    let snapshot: SkillSnapshot
    let isHeld: Bool

    var body: some View {
        HStack(spacing: 0) {
            SkillIcon(skill: snapshot.skill).frame(width: 26, height: 26)
            Spacer(minLength: 0)
            Text("\(snapshot.level)").font(IronroadStyle.gameFont(size: 19)).lineLimit(1).fixedSize()
                .foregroundStyle(isHeld ? IronroadStyle.progress : snapshot.levelsLost > 0 ? IronroadStyle.fadedLevel : IronroadStyle.figure)
                .shadow(color: .black, radius: 0, x: 1, y: 1)
        }
        .padding(.leading, 4).padding(.trailing, 5).padding(.bottom, 4)
        .frame(maxWidth: .infinity, minHeight: Self.height)
        .background {
            if isHeld { IronroadStyle.skillStone } else if let fading = snapshot.fading { FadingStone(skill: snapshot.skill, wear: fading.wear) }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(isHeld ? IronroadStyle.progress : IronroadStyle.rustBar).frame(height: 3)
                .padding(.horizontal, 4).padding(.bottom, 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay { if isHeld { RoundedRectangle(cornerRadius: 3).strokeBorder(IronroadStyle.progress, lineWidth: 2) } }
        .animation(.easeOut(duration: 0.18), value: isHeld)
    }
}
