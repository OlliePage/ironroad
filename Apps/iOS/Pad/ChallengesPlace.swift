import IronroadCore
import Observation
import SwiftUI

/// Which diary and task are open.
@MainActor @Observable
final class ChallengesPlace {
    private(set) var shelf = DiaryShelf()
    /// The open task: the iPhone's half-height sheet, the iPad's card.
    var task: DiaryTaskSheet? {
        didSet {
            // Kept when the task closes: the iPhone's sheet still shows it on the way down.
            if let task, task.id != oldValue?.id { example = task.example }
        }
    }
    /// The open task's example, as far as the player has stepped it.
    var example: DiaryExample?
    /// A task or reward to bring into view once, in the diary just opened.
    var goal: String?

    /// The iPhone's stack: the diary the player opened over the list, or the list alone.
    var path: Binding<[DiaryID]> {
        // Read here as well as in the binding, so the view that asks is
        // redrawn when a diary is opened from elsewhere.
        _ = shelf
        return Binding(get: { self.shelf.chosen.map { [$0] } ?? [] },
                       set: { if let id = $0.last { self.open(id) } else { self.close() } })
    }

    func open(_ id: DiaryID, at goal: String? = nil) {
        if shelf.chosen != id {
            shelf.open(id)
            task = nil
            self.goal = nil
        }
        if goal != nil { self.goal = goal }
    }

    /// Opens a task of `diary`, or closes it where it is already open.
    /// Reading a task on the page an iPad opened by itself makes that page the
    /// player's, so a window narrowed now still shows it.
    func toggle(_ taskID: String, in diary: DiaryPayload) {
        open(diary.id)
        task = task?.id == taskID ? nil : DiariesPresentation.taskSheet(for: taskID, in: diary)
    }

    /// The open task as the server now has it: further along, or done and closed.
    func update(from diary: DiaryPayload) {
        guard shelf.chosen == diary.id, let task else { return }
        let latest = DiariesPresentation.taskSheet(for: task.id, in: diary)
        if latest != task { self.task = latest }
    }

    /// A tapped notification names the diary to open; it is asked for once.
    func land(on id: Binding<DiaryID?>, in presentation: Binding<ChallengesPresentation>) {
        guard let diary = id.wrappedValue else { return }
        presentation.wrappedValue.select(.achievements)
        open(diary)
        id.wrappedValue = nil
    }

    func close() {
        shelf.close()
        task = nil
        goal = nil
    }

    func settle(in rows: [DiaryListRow]) {
        var settled = shelf
        settled.settle(in: rows)
        if settled != shelf { shelf = settled }
    }

    func clear() {
        shelf = DiaryShelf()
        task = nil
        example = nil
        goal = nil
    }

    #if DEBUG
    /// What a picture starts with that only the page can look up.
    private var startingTaskID: String?
    private var startsWithVisitors = false
    private(set) var startingState: String?

    /// The words after the page's name in `--ironroad-open=`, for a picture or
    /// a screen test that starts with something already open: `visitors`; one of
    /// `loading`, `disconnected`, `off` and `failed`; or a diary, then `task` or
    /// `at` with a task's id.
    func open(_ words: [String]) {
        guard let first = words.first else { return }
        switch first {
        case "visitors": startsWithVisitors = true
        case "loading", "disconnected", "off", "failed": startingState = first
        default:
            guard let id = DiaryID(rawValue: first) else { return }
            open(id, at: words.count > 2 ? words[2] : nil)
            if words.count > 2, words[1] == "task" { startingTaskID = words[2] }
        }
    }

    func start(in book: DiariesPayload?, showing presentation: Binding<ChallengesPresentation>) async {
        if let book, let id = startingTaskID, let diary = book.diaries.first(where: { $0.id == shelf.chosen }) {
            startingTaskID = nil
            task = DiariesPresentation.taskSheet(for: id, in: diary)
        }
        guard startsWithVisitors else { return }
        startsWithVisitors = false
        // A visitor who arrives puts the page back on Achievements.
        try? await Task.sleep(for: .seconds(1))
        presentation.wrappedValue.select(.visitor)
    }
    #endif
}
