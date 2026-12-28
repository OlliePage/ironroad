import IronroadCore
import SwiftUI

/// What has just become of a routine, with the way back where there is one, or
/// what an update of them all brought. It goes by itself.
struct UndoStrip: View {
    let store: RoutineStore
    var update: String?

    var body: some View {
        ZStack {
            if let notice = store.notice {
                strip(WorkoutLogCopy.routineNotice(notice.kind), "train.routine.notice", canUndo: notice.canUndo).id(notice.id)
            } else if let update {
                strip(update, "train.routines.update", canUndo: false).id(update)
            }
        }
        .frame(maxWidth: 530)
        .animation(.easeOut(duration: 0.3), value: store.notice)
        .animation(.easeOut(duration: 0.3), value: update)
    }

    private func strip(_ words: String, _ identifier: String, canUndo: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        return HStack(spacing: 10) {
            IronroadStyle.wordsText(words, size: 20)
                .foregroundStyle(IronroadStyle.cream)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(identifier)
            if canUndo {
                Button(WorkoutLogCopy.undo) { Task { await store.undo() } }
                    .buttonStyle(TrainQuietButtonStyle(width: 76, height: 40, text: 20, colour: IronroadStyle.figure))
                    .frame(width: 76)
                    .accessibilityIdentifier("train.routine.undo")
            }
        }
        .padding(EdgeInsets(top: 8, leading: 18, bottom: 8, trailing: 8))
        .frame(minHeight: 54)
        .background(TrainPalette.notice, in: shape)
        .overlay { shape.strokeBorder(TrainPalette.currentEdge) }
        .shadow(color: .black.opacity(0.8), radius: 12, y: 8)
        .transition(.opacity.combined(with: .offset(y: 14)))
    }
}
