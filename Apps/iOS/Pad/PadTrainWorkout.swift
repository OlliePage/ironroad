import IronroadCore
import SwiftUI

/// iPad: the workout's exercises, with what each has paid or would pay. A tap
/// brings one to the front, a finished one too.
struct PadWorkoutList: View {
    enum Arrangement {
        /// Down the left, every exercise.
        case column
        /// Two by two under the sets, only those still to come.
        case pairs
    }

    let page: LiveWorkoutPresentation
    let arrangement: Arrangement
    let isUpright: Bool
    let open: (UUID) -> Void

    var body: some View {
        switch arrangement {
        case .column:
            VStack(spacing: 8) { ForEach(page.workout.blocks) { row($0) } }
        case .pairs:
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(page.stillToCome) { row($0) }
            }
        }
    }

    private func row(_ block: LiveWorkout.Block) -> some View {
        let isInHand = arrangement == .column && block.id == page.workout.inHand
        return Button { open(block.id) } label: {
            PadExerciseRow(templateID: block.templateID, name: page.name(block), facts: IronroadStyle.wordsText(page.facts(block), size: 17),
                           xp: arrangement == .column ? page.paidOrToCome(block) : page.toCome(block),
                           isInFront: isInHand, isUpright: isUpright && arrangement == .column, height: arrangement == .pairs ? 74 : 76)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.exercise")
    }
}

/// An exercise in a list on iPad: in a workout, and on a routine's own page.
struct PadExerciseRow: View {
    let templateID: String
    let name: String
    let facts: Text
    let xp: String?
    let isInFront: Bool
    var isUpright = false
    var height: CGFloat = 76
    var xpColour = TrainPalette.heads

    var body: some View {
        HStack(spacing: isUpright ? 4 : 8) {
            // An iPad shows every drawn pixel as two by two at 64.
            TrainExerciseArt(templateID: templateID).frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 2) {
                IronroadStyle.wordsText(name, size: isUpright ? 19 : 21)
                    .foregroundStyle(isInFront ? IronroadStyle.figure : IronroadStyle.cream)
                facts
                    .font(IronroadStyle.gameFont(size: 17))
                    .foregroundStyle(IronroadStyle.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let xp {
                IronroadStyle.numberText(xp, size: 20)
                    .font(IronroadStyle.gameFont(size: 20))
                    .foregroundStyle(isInFront ? IronroadStyle.figure : xpColour)
                    .fixedSize()
            }
        }
        .padding(EdgeInsets(top: 5, leading: isUpright ? 2 : 4, bottom: 5, trailing: 12))
        .frame(minHeight: isUpright ? 84 : height)
        .background {
            let shape = RoundedRectangle(cornerRadius: 8)
            shape.fill(isInFront ? TrainPalette.chosenRow : TrainPalette.row)
                .overlay { shape.strokeBorder(isInFront ? IronroadStyle.figure : TrainPalette.edge, lineWidth: isInFront ? 2 : 1) }
        }
        .contentShape(Rectangle())
    }
}

/// iPad: a panel as a card over, beside or some way under the button it belongs
/// to, with a notch that points at it.
struct PadPanelCard<Content: View>: View {
    enum Side {
        case above, beside
        /// Under what ends at this height, with the button somewhere over it.
        case under(CGFloat)
    }

    let anchor: CGRect
    let page: CGSize
    let size: CGSize
    let side: Side
    /// From the card to its button, where it is above and there is room.
    var gap: CGFloat = 24
    @ViewBuilder let content: Content

    var body: some View {
        let (frame, notch, edge) = placed
        let shape = RoundedRectangle(cornerRadius: 16)
        content
            .frame(width: size.width, height: size.height, alignment: .top)
            .background(TrainPalette.foot, in: shape)
            .overlay { shape.strokeBorder(IronroadStyle.phoneBronze, lineWidth: 2) }
            .overlay(alignment: .topLeading) {
                Notch()
                    .fill(TrainPalette.foot)
                    .stroke(IronroadStyle.phoneBronze, lineWidth: 2)
                    // It hides the card's edge where it joins.
                    .frame(width: 20, height: 12)
                    .rotationEffect(edge)
                    .position(notch)
            }
            .contentShape(shape)
            .shadow(color: .black.opacity(0.8), radius: 20, y: 14)
            .position(x: frame.midX, y: frame.midY)
    }

    /// Where the card is, where its notch is within it, and which way that points.
    private var placed: (frame: CGRect, notch: CGPoint, edge: Angle) {
        // On whole points, or the drawn bar's pixels come out uneven.
        let x = min(max(8, anchor.midX - size.width / 2), max(8, page.width - size.width - 8)).rounded()
        switch side {
        case .above:
            // Closer to its button where a keyboard leaves little room, because below it would hide the strip.
            let room = anchor.minY - size.height, isAbove = room >= 0
            let frame = CGRect(x: x, y: (isAbove ? room - min(gap, max(12, room)) : anchor.maxY + 16).rounded(), width: size.width, height: size.height)
            return (frame, CGPoint(x: anchor.midX - x, y: isAbove ? size.height + 4 : -4), .degrees(isAbove ? 0 : 180))
        case .under(let foot):
            let frame = CGRect(x: x, y: (foot + WeightCardPlace.gap).rounded(), width: size.width, height: size.height)
            return (frame, CGPoint(x: anchor.midX - x, y: -4), .degrees(180))
        case .beside:
            let (frame, isRight) = LogPageLayout.floating(size, beside: anchor, gap: 14, in: page)
            return (frame, CGPoint(x: isRight ? -4 : size.width + 4, y: min(max(24, anchor.midY - frame.minY), size.height - 24)),
                    .degrees(isRight ? 90 : -90))
        }
    }

    /// Pointing down, open where it joins the card.
    private struct Notch: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            }
        }
    }
}
