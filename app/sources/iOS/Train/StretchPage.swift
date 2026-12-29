import IronroadCore
import SwiftUI

/// Stretch before it starts: the five there are, and START. On a wide iPad it
/// stands beside the list of exercises, which has the button.
struct StretchPage: View {
    /// What this device was not allowed, one line each.
    let refusals: [String]
    let isPad: Bool
    var isBeside = false
    let start: () -> Void
    let back: () -> Void

    private static let session = StretchSession()

    var body: some View {
        let sizes = isPad ? StretchRowSizes.pad : .phone
        VStack(alignment: .leading, spacing: 0) {
            heading
            IronroadStyle.wordsText(StretchCopy.sum(holds: Self.session.holds.count, seconds: Self.session.plannedSeconds), size: sizes.detail)
                .font(IronroadStyle.gameFont(size: sizes.detail))
                .foregroundStyle(IronroadStyle.muted)
                .lineLimit(1)
                .fixedSize()
                .padding(.top, isPad ? 6 : 10)
                .padding(.bottom, isPad ? 14 : 12)
                .accessibilityIdentifier("train.stretch.sum")
            VStack(spacing: sizes.between) {
                ForEach(StretchListRow.rows(Self.session, isBegun: false)) { StretchRowCard(row: $0, sizes: sizes, isLit: false) }
            }
            // Before the room under them, or it would take half of theirs.
            .layoutPriority(1)
            ForEach(refusals, id: \.self) { line in
                IronroadStyle.wordsText(line, size: isPad ? 22 : 19)
                    .font(IronroadStyle.gameFont(size: isPad ? 22 : 19))
                    .foregroundStyle(IronroadStyle.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
            Spacer(minLength: isBeside ? 16 : 12)
            if !isBeside {
                Button(WorkoutLogCopy.start, action: start)
                    .buttonStyle(TrainStartButtonStyle(height: isPad ? 72 : 60, text: isPad ? 30 : 24))
                    .padding(.bottom, isPad ? 24 : 4)
                    .accessibilityIdentifier("train.run.start")
            }
        }
        .padding(.top, isBeside ? 16 : isPad ? 20 : 2)
        .padding(.horizontal, isBeside ? 24 : 16)
        .frame(maxWidth: isPad && !isBeside ? 652 : .infinity, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .containerIdentifier("train.stretch.setup")
    }

    private var heading: some View {
        HStack(spacing: 6) {
            if !isBeside { RoutineBackButton(action: back, identifier: "train.run.close") }
            VStack(alignment: .leading, spacing: 0) {
                if !isBeside {
                    Text(WorkoutLogCopy.trainNow).font(IronroadStyle.gameFont(size: isPad ? 22 : 18)).foregroundStyle(IronroadStyle.cream)
                }
                Text(StretchCopy.stretching).font(IronroadStyle.gameFont(size: isPad ? 40 : 30)).foregroundStyle(IronroadStyle.figure)
                    .accessibilityIdentifier("train.run.kind")
            }
            .lineLimit(1)
            .fixedSize()
            Spacer(minLength: 0)
        }
        .frame(minHeight: 50)
    }
}

/// A stretch in a list: its picture, its name and how long.
struct StretchRowSizes {
    let height: CGFloat, between: CGFloat, picture: CGFloat, gap: CGFloat, name: CGFloat, detail: CGFloat

    /// A hair under four of the screen's pixels to each that was drawn, which is what it comes to.
    static let phone = StretchRowSizes(height: 108, between: 10, picture: 84, gap: 16, name: 26, detail: 20)
    static let pad = StretchRowSizes(height: 112, between: 8, picture: 96, gap: 16, name: 30, detail: 24)
    /// Beside the ring.
    static let aside = StretchRowSizes(height: 84, between: 8, picture: 64, gap: 14, name: 24, detail: 20)
}

struct StretchRowCard: View {
    let row: StretchListRow
    let sizes: StretchRowSizes
    /// The one in hand, in the list beside the ring.
    let isLit: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        HStack(spacing: sizes.gap) {
            TrainExerciseArt(templateID: row.stretch.pictureTemplateID).frame(width: sizes.picture, height: sizes.picture)
            VStack(alignment: .leading, spacing: 5) {
                Text(row.stretch.name).font(IronroadStyle.gameFont(size: sizes.name)).foregroundStyle(isLit ? IronroadStyle.figure : IronroadStyle.cream)
                Text(row.detail).font(IronroadStyle.gameFont(size: sizes.detail)).foregroundStyle(IronroadStyle.muted)
            }
            .lineLimit(1)
            .fixedSize()
            Spacer(minLength: 0)
            if row.standing == .done {
                TrainCheck().stroke(TrainPalette.good, lineWidth: 4).frame(width: 20, height: 15).padding(.trailing, 6)
            }
        }
        .padding(.horizontal, 10)
        // A window lower than the boards' has them all there, closer together.
        .frame(maxWidth: .infinity, minHeight: min(sizes.height, sizes.picture), maxHeight: sizes.height)
        .background {
            shape.fill(isLit ? TrainPalette.chosenRow : TrainPalette.card.opacity(0.93))
                .overlay { shape.strokeBorder(isLit ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isLit ? 2 : 1) }
        }
        .containerIdentifier("train.stretch.\(row.stretch.rawValue)")
    }
}
