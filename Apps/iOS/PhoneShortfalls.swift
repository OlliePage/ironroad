import IronroadCore
import SwiftUI

/// On a workout's page in the Log, beside its new bests and as large: each set below last time's with both figures, and
/// what was planned and not done.
struct PhoneWorkoutShortfalls: View {
    let detail: WorkoutDetailPayload
    /// Where the pages it opens sit in the shell stack.
    let depth: Int
    @Environment(\.logLook) private var look

    private var noteSize: CGFloat { look.size(15, 16) }

    var body: some View {
        let groups = FinishRecordGroup.shortfalls(detail)
        let short = groups.filter { !$0.worse.isEmpty }, left = groups.compactMap(\.leftOut)
        if !short.isEmpty {
            PhoneLogSectionTitle(title: WorkoutLogCopy.fellShortHead.uppercased(), detail: LiftRecordCopy.newBestHint)
            VStack(alignment: .leading, spacing: 12) { ForEach(short) { opens($0) } }
                .modifier(ShortfallSurface(seed: 3_440))
        }
        if !left.isEmpty {
            PhoneLogSectionTitle(title: WorkoutLogCopy.leftOutHead.uppercased(), detail: "")
            VStack(alignment: .leading, spacing: 8) {
                ForEach(left.indices, id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        name(left[index].title)
                        Spacer(minLength: 0)
                        IronroadStyle.wordsText(WorkoutLogCopy.leftOut(left[index]), size: noteSize)
                            .foregroundStyle(IronroadStyle.lagging)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            .modifier(ShortfallSurface(seed: 3_441))
            .containerIdentifier("phone.workout.left-out")
        }
    }

    @ViewBuilder
    private func opens(_ group: FinishRecordGroup) -> some View {
        if let exercise = detail.exercises.first(where: { $0.index == group.id }) {
            PhoneLogLink(route: .exercise(workout: detail.id, exercise.index, under: nil)) {
                PhoneExerciseDetailScreen(exercise: exercise, activityReceipt: ActivityReceiptLookup.byExerciseIndex(in: detail)[exercise.index],
                                          workout: detail, depth: depth)
                    .phoneShellNavigationDepth(depth)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        name(group.name)
                        Spacer(minLength: 0)
                        PhoneLinkChevron().foregroundStyle(look.isPad ? IronroadStyle.cream : IronroadStyle.header)
                    }
                    ShortfallLines(group: .init(id: group.id, name: group.name, worse: group.worse), noteSize: noteSize, figureSize: noteSize)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("phone.workout.fell-short.\(exercise.index)")
        }
    }

    private func name(_ title: String) -> some View {
        Text(title)
            .font(IronroadStyle.gameFont(size: 19))
            .foregroundStyle(IronroadStyle.cream)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The same of one exercise, on its own page, where its new best would stand.
struct PhoneExerciseShortfall: View {
    let group: FinishRecordGroup
    @Environment(\.logLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(group.worse.isEmpty ? WorkoutLogCopy.leftOutHead : WorkoutLogCopy.fellShortHead)
                .font(IronroadStyle.gameFont(size: 19))
                .foregroundStyle(IronroadStyle.cream)
            ShortfallLines(group: group, noteSize: look.size(15, 16), figureSize: look.size(15, 16))
        }
        .modifier(ShortfallSurface(seed: UInt64(3_442 + max(0, group.id))))
    }
}

/// On the exercise's row, where the words of a new best stand: "2 sets fell short, 1 set left out".
struct PhoneShortfallLine: View {
    let group: FinishRecordGroup
    var size: CGFloat = 14

    var body: some View {
        IronroadStyle.wordsText(WorkoutLogCopy.shortfall(short: group.worse.count, left: group.leftOut?.sets ?? 0), size: size)
            .foregroundStyle(IronroadStyle.lagging)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("phone.exercise.shortfall")
    }
}

private struct ShortfallSurface: ViewModifier {
    let seed: UInt64

    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stoneSurface(IronroadStyle.phoneRail, border: IronroadStyle.phoneBronze, cornerRadius: 5, seed: seed)
    }
}
