import IronroadCore
import SwiftUI

/// Under the road: the next exercise, the same framed set as on the table with
/// what to do to the bar in its corner, and what the workout has paid so far.
struct RestSetPanel<Foot: View>: View {
    let store: LiveWorkoutStore
    let place: TrainPlace
    let workout: LiveWorkout
    let isNarrow: Bool
    @ViewBuilder let foot: Foot

    /// The set's own sizes, a little deeper than on the table.
    private static var sizes: SetTableSizes {
        var sizes = SetTableSizes.phone
        sizes.panel = 168
        sizes.panelPadding = EdgeInsets(top: 11, leading: 10, bottom: 19, trailing: 10)
        return sizes
    }

    private var page: LiveWorkoutPresentation { LiveWorkoutPresentation(workout: workout, reading: store.reading, road: nil) }
    private var isTyping: Bool {
        switch place.panel {
        case .weight, .entry: true
        default: false
        }
    }

    var body: some View {
        if let block = (workout.current?.block).flatMap(workout.block),
           let row = page.rows(block).first(where: { $0.state == .current }) {
            VStack(spacing: 0) {
                IronroadStyle.phoneBronze.frame(height: 4)
                heading(block)
                CurrentSetPanel(store: store, place: place, page: page, block: block, row: row, sizes: Self.sizes,
                                advice: workout.nextAdvice.map(WorkoutLogCopy.advice), onRestRoad: true)
                    .padding(.horizontal, 6)
                if isTyping { foot } else { paid }
            }
        }
    }

    private func heading(_ block: LiveWorkout.Block) -> some View {
        HStack(spacing: 10) {
            TrainExerciseArt(templateID: block.templateID).frame(width: 42, height: 42)
            IronroadStyle.wordsText(page.name(block), size: 25)
                .foregroundStyle(IronroadStyle.cream)
                .closeLines(21, size: 25)
                .fixedSize(horizontal: false, vertical: true)
                // A comma makes its line taller, and two lines must not push the road up.
                .padding(.vertical, -3)
                .accessibilityIdentifier("train.road.name")
            Spacer(minLength: 0)
            if let next = page.nextUp?.place {
                Text(next)
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.muted)
                    .fixedSize()
            }
        }
        .frame(minHeight: 42)
        .padding(.horizontal, isNarrow ? 18 : 16)
        .padding(.vertical, 5)
    }

    private var paid: some View {
        HStack {
            IronroadStyle.numberText("\(XPFormat.whole(workout.shownXP)) XP", size: 20)
                .font(IronroadStyle.gameFont(size: 20))
                .foregroundStyle(IronroadStyle.figure)
                .accessibilityIdentifier("train.road.total")
            Spacer(minLength: 0)
            if isLastSet {
                Text(WorkoutLogCopy.lastSet)
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(IronroadStyle.muted)
            }
        }
        .padding(.horizontal, isNarrow ? 24 : 22)
        .frame(height: 22)
        .offset(y: 7)
    }

    /// Of this exercise.
    private var isLastSet: Bool {
        guard let block = (workout.current?.block).flatMap(workout.block) else { return false }
        return block.loggedCount == block.rows.count - 1
    }
}

/// What to do to the bar, in the corner of the set. "each side" and "each hand"
/// have a line of their own, so a long row of plates breaks before them.
struct RestAdvice: View {
    let words: String

    var body: some View {
        Text(words.replacingOccurrences(of: " each ", with: "\neach "))
            .font(IronroadStyle.gameFont(size: 20))
            .foregroundStyle(TrainPalette.advice)
            .multilineTextAlignment(.trailing)
            .closeLines(17, size: 20)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("train.road.advice")
    }
}
