import IronroadCore
import SwiftUI

/// The folders that a routine on the list can be dragged into, and what puts it there.
@MainActor
struct ChooserFolders {
    let folders: [RoutineFolder]
    /// The folder a routine is in, by its ID.
    let place: (String) -> Int?
    let move: (String, RoutineMoveRequest.Place) async -> Bool

    /// Nil on a server that cannot move one, or where the routines are not known yet.
    init?(_ store: LiveWorkoutStore?) {
        guard let store, let home = store.home, let folders = home.folders else { return nil }
        self.folders = folders
        place = { id in home.routines.first { $0.routineID == id }?.folderID }
        move = { await store.routines.move($0, to: $1) }
    }
}

/// A routine in the player's hand, on its way to a folder.
struct ChooserCarried: Equatable {
    let row: ChooserModel.Row
    let routineID: String
    /// Where the finger is, on the whole of the chooser.
    var finger: CGPoint
    static func == (one: Self, other: Self) -> Bool { one.routineID == other.routineID && one.finger == other.finger }
}

/// Holds a row, and follows the finger from there. UIKit's own, because the list
/// scrolls under a finger that moves first and has to stand still under one that holds.
struct ChooserHold: UIGestureRecognizerRepresentable {
    static let space = "chooser.carry"
    let isOn: Bool
    let began: (CGPoint) -> Void, moved: (CGPoint) -> Void, ended: (CGPoint?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.4
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) { recognizer.isEnabled = isOn }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let finger = context.converter.location(in: .named(Self.space))
        switch recognizer.state {
        case .began: began(finger)
        case .changed: moved(finger)
        case .ended: ended(finger)
        case .cancelled, .failed: ended(nil)
        default: break
        }
    }
}

/// The folders over the list while a routine is held, and the name of a new one once it is let go there.
struct ChooserShelves: View {
    let folders: [RoutineFolder]
    let layout: ChooserShelfLayout
    /// From the list's top.
    let finger: CGFloat
    /// Where the routine is now, which is no way to go.
    let here: Int?

    var body: some View {
        let lit = layout.shelf(at: finger)
        VStack(spacing: ChooserShelfLayout.gap) {
            ForEach(layout.shelves, id: \.self) { shelf in
                row(shelf, isLit: shelf == lit && !isHere(shelf)).frame(height: layout.rowHeight)
                    .accessibilityIdentifier("chooser.shelf.\(shelf.identifier)")
            }
        }
        .offset(y: -layout.offset(at: finger))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
        .sensoryFeedback(.selection, trigger: lit)
    }

    private func isHere(_ shelf: ChooserShelf) -> Bool { here.map { shelf == .folder($0) } ?? false }

    @ViewBuilder private func row(_ shelf: ChooserShelf, isLit: Bool) -> some View {
        switch shelf {
        case .folder(let id):
            let folder = folders.first { $0.folderID == id }
            RoutineFolderRow(title: folder?.title ?? "", count: folder?.count, isLit: isLit, isTall: false).opacity(isHere(shelf) ? 0.45 : 1)
        case .none: RoutineFolderRow(title: WorkoutLogCopy.noFolder, count: nil, isLit: isLit, isTall: false)
        case .new: NewFolderRow(isLit: isLit)
        }
    }
}
