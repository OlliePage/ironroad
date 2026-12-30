import IronroadCore
import SwiftUI

private let plum = Color(hex: 0xF1CBFA)

/// The match excludes warm-ups and unpaired sets. Keep the ordinary workout
/// total and its road below this line, even when the two scores coincide.
struct PadMatchTitle: View {
    let exercise: String
    let score: RookScore

    var body: some View {
        HStack(spacing: 8) {
            Text("You").font(IronroadStyle.gameFont(size: 26))
            Text(exercise).font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.muted)
            Spacer(minLength: 0)
            IronroadStyle.numberText("\(XPFormat.whole(score.you)) match XP", size: 24)
                .layoutPriority(1)
        }
        .foregroundStyle(IronroadStyle.cream)
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(height: 46)
    }
}

struct PadRookHeader: View {
    let store: LiveWorkoutStore
    let score: RookScore

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                Menu {
                    Button(WorkoutLogCopy.trainSolo) { store.change(isNews: false) { $0.trainSolo() } }
                } label: {
                    HStack(spacing: 6) {
                        RookPortrait(size: 44)
                        Text(RowRivalInstant.name).font(IronroadStyle.gameFont(size: 25))
                        TrainChevron().stroke(lineWidth: 2).frame(width: 10, height: 5)
                    }
                    .foregroundStyle(plum)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("train.rook")
                Spacer(minLength: 0)
                IronroadStyle.numberText("\(XPFormat.whole(score.rook)) XP", size: 27)
                    .foregroundStyle(IronroadStyle.cream)
            }
            HStack(spacing: 6) {
                IronroadStyle.numberText(WorkoutLogCopy.rookMargin(score), size: 20)
                Spacer(minLength: 0)
                Text("\(score.count)/\(score.total) sets")
                    .font(IronroadStyle.gameFont(size: 18))
                    .foregroundStyle(IronroadStyle.cream)
            }
            .foregroundStyle(plum)
            GeometryReader { proxy in
                let part = CGFloat(score.count) / CGFloat(max(1, score.total))
                Capsule().fill(Color(hex: 0x48313F))
                    .overlay(alignment: .leading) {
                        Capsule().fill(plum).frame(width: proxy.size.width * min(1, part))
                    }
            }
            .frame(height: 6)
        }
        .padding(.horizontal, 14)
        .lineLimit(1).minimumScaleFactor(0.75)
        .accessibilityIdentifier("train.rook.score")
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
    let xp: Int?

    var body: some View {
        if let lift {
            PadRookColumns(mark: number, weight: WorkoutLogCopy.number(lift.kilograms),
                           reps: String(lift.reps), xp: xp.map { XPFormat.whole($0) } ?? "—", size: size + 5)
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
        page.workout.blocks.compactMap { block -> Lift? in
            let pairs = block.rows.filter { score.rookByRow[$0.id] != nil }
            guard let last = pairs.compactMap(\.loggedAt).max() else { return nil }
            let xp = pairs.compactMap { score.rookByRow[$0.id] }.reduce(0, +)
            return Lift(id: block.id, name: page.name(block), last: last, xp: xp)
        }.sorted { $0.last < $1.last }
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(lifts.suffix(2)) { lift in
                HStack(spacing: 8) {
                    Text(lift.name)
                    Spacer(minLength: 0)
                    IronroadStyle.numberText("\(XPFormat.whole(lift.xp)) XP", size: 19)
                        .foregroundStyle(plum)
                        .layoutPriority(1)
                }
            }
            if page.workout.current?.block == page.workout.inHand, let count = score.leadAt {
                Text(WorkoutLogCopy.repsForLead(count)).foregroundStyle(IronroadStyle.figure)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let next = page.toDo.first {
                HStack(spacing: 8) {
                    Text(WorkoutLogCopy.nextOnWatch).foregroundStyle(IronroadStyle.muted)
                    Spacer(minLength: 0)
                    Text(page.name(next))
                }
            }
        }
        .font(IronroadStyle.gameFont(size: 19))
        .foregroundStyle(IronroadStyle.cream)
        .lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, 15)
        .frame(maxHeight: 100)
    }
}
