import IronroadCore
import SwiftUI

/// What has just become of a routine, with the way back where there is one, or
/// what an update of them all brought. It goes by itself.
struct UndoStrip: View {
    let store: RoutineStore
    var update: String?

    private var notice: NoticeStrip.Notice? {
        if let notice = store.notice {
            return .init(id: notice.id, words: WorkoutLogCopy.routineNotice(notice.kind), undo: notice.canUndo ? { Task { await store.undo() } } : nil)
        }
        return update.map { NoticeStrip.Notice(id: $0, words: $0, undo: nil, identifier: "train.routines.update") }
    }

    var body: some View { NoticeStrip(notice: notice) }
}

/// The strip itself, for whatever has just been done.
struct NoticeStrip: View {
    struct Notice {
        let id: AnyHashable
        let words: String
        let undo: (() -> Void)?
        var identifier = "train.routine.notice", undoIdentifier = "train.routine.undo"
    }

    let notice: Notice?

    var body: some View {
        ZStack {
            if let notice {
                let shape = RoundedRectangle(cornerRadius: 12)
                HStack(spacing: 10) {
                    IronroadStyle.wordsText(notice.words, size: 20)
                        .foregroundStyle(IronroadStyle.cream)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier(notice.identifier)
                    if let undo = notice.undo {
                        Button(WorkoutLogCopy.undo, action: undo)
                            .buttonStyle(TrainQuietButtonStyle(width: 76, height: 40, text: 20, colour: IronroadStyle.figure))
                            .frame(width: 76)
                            .accessibilityIdentifier(notice.undoIdentifier)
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
        .animation(.easeOut(duration: 0.3), value: notice?.id)
    }
}
