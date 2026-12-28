import IronroadCore
import SwiftUI

/// The ten exercises there are to record by themselves, the guided stretches, and the way to every other.
struct ExercisesList: View {
    /// The one that is open beside it, on an iPad.
    var chosen: WorkoutRecordingKind?
    var isStretching = false
    /// False where this device cannot record one, and then there are only the others.
    var records = true
    let open: (WorkoutRecordingKind) -> Void
    /// Nil where it is not switched on, and then there is no such row.
    var stretch: (() -> Void)?
    /// Nil until the list of every exercise has been read.
    let openAll: (() -> Void)?

    static let rowHeight: CGFloat = 66
    private static let words: CGFloat = 23

    var body: some View {
        VStack(spacing: 8) {
            if records {
                ForEach(WorkoutRecordingKind.exercises, id: \.self) { kinds in row(kinds) }
            }
            if let stretch {
                alone(StretchCopy.stretch, id: "train.exercises.stretch", isChosen: isStretching, open: stretch) {
                    TrainExerciseArt(templateID: Stretch.hamstring.pictureTemplateID, staysInside: true).padding(2)
                }
            }
            if let openAll { alone(WorkoutLogCopy.allExercises, id: "train.exercises.all", open: openAll) { ListMark() } }
        }
        .containerIdentifier("train.exercises")
    }

    private func row(_ kinds: [WorkoutRecordingKind]) -> some View {
        HStack(spacing: 8) {
            // A row is drawn as the machine, which says more at this size than the boat.
            picture(kinds[0].activity == .rowing ? kinds[1] : kinds[0])
            Text(kinds[0].family).font(IronroadStyle.gameFont(size: Self.words)).foregroundStyle(IronroadStyle.cream)
                .lineLimit(1).fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(kinds, id: \.self) { kind in
                Button(kind.choice) { open(kind) }
                    .buttonStyle(ExerciseKindButtonStyle(isChosen: kind == chosen))
                    .accessibilityIdentifier("train.exercises.\(kind.activity.rawValue).\(kind.isIndoor ? "indoor" : "outdoor")")
            }
        }
        .modifier(ExerciseRowCard())
    }

    /// A row with no two kinds to choose from: all of it opens.
    private func alone<Picture: View>(_ name: String, id: String, isChosen: Bool = false, open: @escaping () -> Void,
                                      @ViewBuilder picture: () -> Picture) -> some View {
        let well = picture()
        return Button(action: open) {
            HStack(spacing: 8) {
                ExerciseWell { well }
                Text(name).font(IronroadStyle.gameFont(size: Self.words)).foregroundStyle(isChosen ? IronroadStyle.figure : IronroadStyle.cream)
                    .lineLimit(1)
                Spacer(minLength: 0)
                TrainChevron().stroke(IronroadStyle.muted, lineWidth: 2.5).frame(width: 14, height: 7).rotationEffect(.degrees(-90))
                    .padding(.trailing, 6)
            }
            .modifier(ExerciseRowCard(isChosen: isChosen))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func picture(_ kind: WorkoutRecordingKind) -> some View {
        ExerciseWell { TrainExerciseArt(templateID: kind.pictureTemplateID, staysInside: true).padding(2) }
    }
}

/// Three lines of a list, each with its square.
private struct ListMark: View {
    var body: some View {
        Canvas { context, _ in
            for y in [0.0, 6, 12] {
                context.fill(Path(CGRect(x: 0, y: y, width: 2, height: 2)), with: .color(IronroadStyle.muted))
                context.fill(Path(CGRect(x: 5, y: y, width: 15, height: 2)), with: .color(IronroadStyle.muted))
            }
        }
        .frame(width: 20, height: 14)
    }
}

/// The dark square an exercise stands in at the head of its row.
private struct ExerciseWell<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: 48, height: 48)
            .background { Rectangle().fill(TrainPalette.row).overlay { Rectangle().strokeBorder(TrainPalette.edge) } }
    }
}

private struct ExerciseRowCard: ViewModifier {
    var isChosen = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        content
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: ExercisesList.rowHeight, maxHeight: ExercisesList.rowHeight)
            .background {
                shape.fill(isChosen ? TrainPalette.chosenRow : TrainPalette.card)
                    .overlay { shape.strokeBorder(isChosen ? IronroadStyle.figure : TrainPalette.edge, lineWidth: 2) }
            }
    }
}

private struct ExerciseKindButtonStyle: ButtonStyle {
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8), isLit = isChosen || configuration.isPressed
        configuration.label
            .font(IronroadStyle.gameFont(size: 19))
            .lineLimit(1)
            .foregroundStyle(isLit ? IronroadStyle.figure : IronroadStyle.cream)
            .frame(width: 103, height: 48)
            .background {
                shape.fill(isChosen ? TrainPalette.chosenRow : TrainPalette.quiet)
                    .overlay { shape.strokeBorder(isChosen ? IronroadStyle.figure : TrainPalette.quietEdge, lineWidth: isChosen ? 2 : 1) }
            }
            .contentShape(shape)
    }
}

/// The way in, on TRAIN.
struct TrainExercisesTile: View {
    let isPad: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(spacing: 4) {
                ExercisePictureImage(assetName: "ExerciseRunner").frame(width: isPad ? 76 : 58, height: isPad ? 76 : 58)
                Text(WorkoutLogCopy.exercisesHead).font(IronroadStyle.gameFont(size: isPad ? 24 : 20)).foregroundStyle(IronroadStyle.cream)
            }
            .frame(maxWidth: .infinity)
            .frame(height: isPad ? 140 : 112)
            .background {
                let shape = RoundedRectangle(cornerRadius: 8)
                shape.fill(TrainPalette.card.opacity(0.93)).overlay { shape.strokeBorder(TrainPalette.edge) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.exercises.open")
    }
}
