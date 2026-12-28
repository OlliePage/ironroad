import IronroadCore
import SwiftUI

/// What has just become of a routine, with the way back where there is one. It
/// goes by itself.
struct UndoStrip: View {
    let store: RoutineStore

    var body: some View {
        ZStack {
            if let notice = store.notice {
                let shape = RoundedRectangle(cornerRadius: 12)
                HStack(spacing: 10) {
                    IronroadStyle.wordsText(WorkoutLogCopy.routineNotice(notice.kind), size: 20)
                        .foregroundStyle(IronroadStyle.cream)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("train.routine.notice")
                    if notice.canUndo {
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
                .id(notice.id)
            }
        }
        .frame(maxWidth: 530)
        .animation(.easeOut(duration: 0.3), value: store.notice)
    }
}
