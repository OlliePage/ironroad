import IronroadCore
import Testing
@testable import IronroadAppOrchestration

/// Which workout the Log has open. An iPhone reads it as a stack and an iPad as
/// columns, so a window made narrower or wider shows the same place.
@Suite("Log selection")
struct LogSelectionTests {
    private func settled(on ids: [String] = ["c", "b", "a"]) -> LogSelection {
        var selection = LogSelection()
        selection.settle(on: ids)
        return selection
    }

    @Test("It opens on the newest workout, which an iPhone does not push")
    func newestFirst() {
        let selection = settled()
        #expect(selection.workoutID == "c")
        #expect(!selection.isOpened)
        #expect(selection.path.isEmpty)
        #expect(selection.exercise(first: 0) == 0)
    }

    @Test("A new workout arriving moves nothing", arguments: [false, true])
    func arrivalMovesNothing(opened: Bool) {
        var selection = settled()
        if opened { selection.open("c") }
        selection.settle(on: ["d", "c", "b", "a"])
        #expect(selection.workoutID == "c")
        #expect(selection.isOpened == opened)
    }

    @Test("A deleted workout gives way to the one below, else the one above, else nothing")
    func deletion() {
        var middle = settled()
        middle.open("b")
        middle.show(.exercise(2))
        middle.settle(on: ["c", "a"])
        #expect(middle.workoutID == "a")
        #expect(!middle.isOpened, "The player did not open it, so an iPhone stays on its list")
        #expect(middle.part == nil)

        var last = settled()
        last.open("a")
        last.settle(on: ["c", "b"])
        #expect(last.workoutID == "b")

        var only = settled(on: ["a"])
        only.settle(on: [])
        #expect(only.workoutID == nil)
        only.settle(on: ["z"])
        #expect(only.workoutID == "z")
    }

    @Test("What an iPad has open is what an iPhone has pushed, and back again")
    func path() {
        var selection = settled()
        selection.open("b")
        #expect(selection.path == [.workout("b")])

        selection.toggle(set: 1, of: 0)
        #expect(selection.path == [.workout("b"), .exercise(workout: "b", 0, under: nil),
                                   .set(workout: "b", exercise: 0, 1, under: nil)])

        selection.show(.skill(.chest))
        selection.showSource(3)
        selection.toggle(set: 0, of: 3)
        let deep = selection.path
        #expect(deep == [.workout("b"), .skill(workout: "b", .chest), .exercise(workout: "b", 3, under: .chest),
                         .set(workout: "b", exercise: 3, 0, under: .chest)])

        var other = settled()
        other.path = deep
        #expect(other == selection)
        other.path.removeLast()
        #expect(other.openSet == nil && other.sourceExercise == 3)
        other.path.removeLast(2)
        #expect(other.part == nil && other.isOpened)
        other.path = []
        #expect(!other.isOpened)
        #expect(other.workoutID == "c", "A wide page opened again starts at the newest")
    }

    @Test("A new best keeps its own card lit, whichever way the page is laid out")
    func best() {
        var selection = settled()
        selection.show(.best(1), set: 2)
        #expect(selection.path == [.workout("c"), .exercise(workout: "c", 1, under: nil),
                                   .set(workout: "c", exercise: 1, 2, under: nil)])
        selection.path.removeLast()
        #expect(selection.part == .best(1))
        #expect(selection.openSet == nil)
        selection.path.removeLast()
        selection.path.append(.exercise(workout: "c", 1, under: nil))
        #expect(selection.part == .exercise(1))
    }

    @Test("In one column a set opens under its row, and stays open while its page does")
    func partRoutes() {
        var selection = settled()
        selection.open("c")
        selection.partRoutes = [.exercise(workout: "c", 4, under: nil)]
        selection.toggle(set: 0, of: 4)
        #expect(selection.partRoutes.count == 1)
        selection.partRoutes = selection.partRoutes
        #expect(selection.openSet == 0)
        selection.partRoutes = []
        #expect(selection.openSet == nil && selection.part == nil && selection.isOpened)
    }

    @Test("One set is open at a time, and a second tap shuts it")
    func sets() {
        var selection = settled()
        selection.toggle(set: 0, of: 0)
        selection.toggle(set: 2, of: 0)
        #expect(selection.openSet == 2)
        selection.toggle(set: 2, of: 0)
        #expect(selection.openSet == nil)
        #expect(selection.part == .exercise(0))
    }

    @Test("Opening the workout already in view keeps what is open inside it")
    func reopening() {
        var selection = settled()
        selection.show(.exercise(2))
        selection.open("c")
        #expect(selection.part == .exercise(2))
        selection.open("b")
        #expect(selection.part == nil)
    }

    @Test("The arrow keys stop at the ends of the list")
    func neighbours() {
        var selection = settled()
        #expect(selection.neighbour(-1, in: ["c", "b", "a"]) == nil)
        #expect(selection.neighbour(1, in: ["c", "b", "a"]) == "b")
        selection.open("a")
        #expect(selection.neighbour(1, in: ["c", "b", "a"]) == nil)
    }
}
