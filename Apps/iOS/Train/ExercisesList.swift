import IronroadCore
import SwiftUI

/// The ten exercises there are to record by themselves, and the way to every other.
struct ExercisesList: View {
    /// The one that is open beside it, on an iPad.
    var chosen: WorkoutRecordingKind?
    /// Whether one is planned by itself for today.
    var isPlanned: (WorkoutRecordingKind) -> Bool = { _ in false }
    /// False where this device cannot record one, and then there are only the others.
    var records = true
    let open: (WorkoutRecordingKind) -> Void
    /// Nil until the list of every exercise has been read.
    let openAll: (() -> Void)?

    static let rowHeight: CGFloat = 66
    private static let words: CGFloat = 23

    var body: some View {
        VStack(spacing: 8) {
            if records {
                ForEach(WorkoutRecordingKind.exercises, id: \.self) { kinds in row(kinds) }
            }
            if let openAll { every(openAll) }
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

    private func every(_ open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 8) {
                ExerciseWell {
                    ListMark()
                }
                Text(WorkoutLogCopy.allExercises).font(IronroadStyle.gameFont(size: Self.words)).foregroundStyle(IronroadStyle.cream)
                Spacer(minLength: 0)
                TrainChevron().stroke(IronroadStyle.muted, lineWidth: 2.5).frame(width: 14, height: 7).rotationEffect(.degrees(-90))
                    .padding(.trailing, 6)
            }
            .modifier(ExerciseRowCard())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("train.exercises.all")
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
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        content
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: ExercisesList.rowHeight, maxHeight: ExercisesList.rowHeight)
            .background { shape.fill(TrainPalette.card).overlay { shape.strokeBorder(TrainPalette.edge, lineWidth: 2) } }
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
