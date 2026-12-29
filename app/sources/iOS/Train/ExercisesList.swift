import IronroadCore
import SwiftUI

/// The ten exercises there are to record by themselves, the guided stretches, and the way to every other.
struct ExercisesList: View {
    /// The one that is open beside it, on an iPad.
    var chosen: WorkoutRecordingKind?
    /// Whether one is planned by itself for today.
    var isPlanned: (WorkoutRecordingKind) -> Bool = { _ in false }
    /// Stretch is what is open beside it.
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
    /// Round a picture in its square. With any more, an iPad would draw it at half the size of the board's.
    private static let air: CGFloat = 1

    var body: some View {
        VStack(spacing: 8) {
            if records {
                ForEach(WorkoutRecordingKind.exercises, id: \.self) { kinds in row(kinds) }
            }
            if let stretch {
                alone(StretchCopy.stretch, id: "train.exercises.stretch", isChosen: isStretching, open: stretch) {
                    TrainExerciseArt(templateID: Stretch.hamstring.pictureTemplateID, staysInside: true).padding(Self.air)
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
                Button { open(kind) } label: {
                    VStack(spacing: 0) {
                        Text(kind.choice)
                        if isPlanned(kind) {
                            Text(ChooserCopy.plannedToday).font(IronroadStyle.gameFont(size: 13)).foregroundStyle(IronroadStyle.figure)
                                .accessibilityIdentifier("train.exercises.planned")
                        }
                    }
                }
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
        ExerciseWell { TrainExerciseArt(templateID: kind.pictureTemplateID, staysInside: true).padding(Self.air) }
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
