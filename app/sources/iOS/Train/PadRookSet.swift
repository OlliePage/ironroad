import IronroadCore
import SwiftUI

private let plum = Color(hex: 0xF1CBFA)

extension RookScore {
    /// Share a single XP scale, including a rival who has beaten the forecast.
    /// If the player's log includes unpaired work, both bars count pairs instead.
    func sharedXPEnd(workout: LiveWorkout, road: LiveWorkoutScorer.Road?) -> Double? {
        guard let road, road.end > 0, workout.lastXP != nil,
              workout.shownXP.rounded(.toNearestOrEven) == Double(you),
              workout.blocks.reduce(0, { $0 + $1.loggedCount }) == count else { return nil }
        return max(road.end, Double(rook))
    }
}

struct PadMatchTitle: View {
    let exercise: String
    let score: RookScore
    let sharedXPEnd: Double?
    let workout: LiveWorkout
    let road: LiveWorkoutScorer.Road?
    let sizes: SetTableSizes

    @State private var showsWorkout = false

    private var matchLabel: String {
        let label = workout.rookWagerID == nil ? WorkoutLogCopy.matchXP : "Est. match XP"
        return "\(label) · \(score.count)/\(score.total) sets"
    }

    var body: some View {
        let previous = sharedXPEnd == nil ? nil : workout.lastXP
        Button { showsWorkout = true } label: {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Text("You").font(IronroadStyle.gameFont(size: 29))
                    TrainChevron().stroke(lineWidth: 2).frame(width: 10, height: 5)
                    Spacer(minLength: 0)
                    if previous != nil, workout.rookWagerID != nil {
                        Text("Est.").font(IronroadStyle.gameFont(size: 20))
                            .foregroundStyle(IronroadStyle.muted)
                    }
                    IronroadStyle.numberText("\(XPFormat.whole(score.you)) XP", size: 35)
                        .foregroundStyle(IronroadStyle.figure)
                        .anchorPreference(key: HitPlaceKey.self, value: .bounds) { [.total: $0] }
                }
                .frame(height: 48)
                HStack(spacing: 8) {
                    Text(exercise)
                    Spacer(minLength: 0)
                    Text(previous.map { WorkoutLogCopy.lastTotal(XPFormat.whole($0)) } ?? matchLabel)
                        .foregroundStyle(IronroadStyle.muted)
                        .layoutPriority(1)
                }
                .font(IronroadStyle.gameFont(size: 20))
                .frame(height: 24)
                .offset(y: -5)
                if let previous {
                    // The split column has room for the smaller iPad rings.
                    SessionRoad(total: workout.shownXP, last: previous, road: road, sizes: .upright, comparisonEnd: sharedXPEnd)
                        .padding(.horizontal, SetTableSizes.upright.ringPast)
                } else {
                    MatchProgress(score: score, colour: IronroadStyle.figure)
                }
            }
            .foregroundStyle(IronroadStyle.cream)
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.rook.workout-total")
        .popover(isPresented: $showsWorkout) {
            VStack(alignment: .leading, spacing: 10) {
                Text(matchLabel)
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.muted)
                Text("Workout XP")
                    .font(IronroadStyle.gameFont(size: 26))
                    .foregroundStyle(IronroadStyle.cream)
                WorkoutTotals(workout: workout, road: road, hit: nil, hasLanded: true, sizes: sizes)
                    .padding(.bottom, sizes.marker / 2)
            }
            .padding(20)
            .frame(width: 414)
            .presentationBackground(TrainPalette.foot)
        }
    }
}

struct PadRookHeader: View {
    let store: LiveWorkoutStore
    let score: RookScore
    let sharedXPEnd: Double?
    let exercise: String

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                if let workout = store.workout, workout.rookWagerID != nil || workout.rookGearLocked {
                    RookScoreButton(store: store, workout: workout, score: score, text: 18) { portrait }
                } else {
                    Menu {
                        Button(WorkoutLogCopy.trainSolo) { store.change(isNews: false) { $0.trainSolo() } }
                    } label: {
                        portrait
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("train.rook")
                }
                Spacer(minLength: 0)
                IronroadStyle.numberText("\(XPFormat.whole(score.rook)) XP", size: 30)
                    .foregroundStyle(IronroadStyle.cream)
            }
            .frame(height: 48)
            HStack(spacing: 6) {
                Text(exercise).font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.cream)
                Spacer(minLength: 0)
                IronroadStyle.numberText(WorkoutLogCopy.rookRestMargin(score), size: 20)
                    .foregroundStyle(plum)
                    .layoutPriority(1)
            }
            .frame(height: 24)
            .offset(y: -5)
            MatchProgress(score: score, colour: plum, rivalEnd: sharedXPEnd)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .lineLimit(1).minimumScaleFactor(0.75)
        .accessibilityIdentifier("train.rook.score")
    }

    private var portrait: some View {
        HStack(spacing: 6) {
            RookPortrait(size: 48)
            Text(store.workout?.rookName ?? RowRivalInstant.name).font(IronroadStyle.gameFont(size: 26))
            TrainChevron().stroke(lineWidth: 2).frame(width: 10, height: 5)
        }
        .foregroundStyle(plum)
    }
}

private struct MatchProgress: View {
    let score: RookScore
    let colour: Color
    var rivalEnd: Double? = nil

    var body: some View {
        GeometryReader { proxy in
            let part = rivalEnd.map { CGFloat(Double(score.rook) / $0) }
                ?? CGFloat(score.count) / CGFloat(max(1, score.total))
            Capsule().fill(colour.opacity(0.16))
                .overlay(alignment: .leading) {
                    Capsule().fill(colour).frame(width: proxy.size.width * min(1, part))
                }
        }
        .frame(height: 6)
    }
}

/// One grid for both the headings and the figures. Each rival row sits inside
/// the player's own row so that scrolling and keyboard changes keep them level.
private struct PadRookColumns: View {
    let mark: String
    let weight: String
    let reps: String
    let xp: String
    let size: CGFloat

    var body: some View {
        HStack(spacing: 4) {
            Text(mark).frame(width: 30)
            Text(weight).foregroundStyle(IronroadStyle.cream).frame(maxWidth: .infinity)
            Text(reps).foregroundStyle(IronroadStyle.cream).frame(maxWidth: .infinity)
            IronroadStyle.numberText(xp, size: size).frame(maxWidth: .infinity)
        }
        .font(IronroadStyle.gameFont(size: size))
        .foregroundStyle(plum)
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 7)
    }
}

struct PadRookHeads: View {
    let size: CGFloat

    var body: some View {
        PadRookColumns(mark: WorkoutLogCopy.setHead, weight: WorkoutLogCopy.kilogramsHead,
                       reps: WorkoutLogCopy.repsHead, xp: WorkoutLogCopy.xpHead, size: size)
            .padding(.horizontal, 10)
    }
}

struct PadRookSet: View {
    let lift: RookLift?
    let size: CGFloat
    let number: String
    let current: Bool
    let status: String
    let xp: Int?

    var body: some View {
        if let lift {
            PadRookColumns(mark: number, weight: WorkoutLogCopy.number(lift.kilograms),
                           reps: String(lift.reps), xp: xp.map { XPFormat.whole($0) } ?? (current ? status : "—"), size: size + 5)
                .frame(maxHeight: .infinity)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 6)
                    shape.fill(Color(hex: current ? 0x2B1F28 : 0x3B2637))
                    if current { shape.strokeBorder(Color(hex: 0x8C607E)) }
                }
                .padding(.horizontal, 10)
        } else {
            // Keep the space beside warm-ups, extra sets and unrevealed lifts.
            Color.clear
        }
    }
}

/// Only the two most recently scored lifts under the current set. Unlogged
/// targets can be seen above, but don't contribute until their pair is done.
struct PadRookBreakdown: View {
    let page: LiveWorkoutPresentation
    let score: RookScore

    private struct Lift: Identifiable {
        let id: UUID
        let name: String
        let last: Date
        let xp: Int
    }

    private var lifts: [Lift] {
        let current = page.workout.current?.block
        return page.workout.blocks.compactMap { block -> Lift? in
            let pairs = block.rows.filter { score.rookByRow[$0.id] != nil }
            guard let last = pairs.compactMap(\.loggedAt).max() else { return nil }
            let xp = pairs.compactMap { score.rookByRow[$0.id] }.reduce(0, +)
            return Lift(id: block.id, name: page.name(block), last: last, xp: xp)
        }.sorted { a, b in
            if a.last != b.last { return a.last < b.last }
            // With simultaneous logs, keep the active lift beside its next set.
            return b.id == current && a.id != current
        }
    }

    var body: some View {
        VStack(spacing: 13) {
            ForEach(lifts.suffix(2)) { lift in
                HStack(spacing: 8) {
                    Text(lift.name)
                    Spacer(minLength: 0)
                    IronroadStyle.numberText("\(XPFormat.whole(lift.xp)) XP", size: 21)
                        .foregroundStyle(plum)
                        .layoutPriority(1)
                }
            }
            if let next = page.toDo.first {
                Color(hex: 0x926880).opacity(0.55).frame(height: 1)
                HStack(spacing: 8) {
                    Text(WorkoutLogCopy.nextOnWatch).foregroundStyle(IronroadStyle.muted)
                    Spacer(minLength: 0)
                    Text(page.name(next))
                }
            }
        }
        .font(IronroadStyle.gameFont(size: 21))
        .foregroundStyle(IronroadStyle.cream)
        .lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, 15)
    }
}
