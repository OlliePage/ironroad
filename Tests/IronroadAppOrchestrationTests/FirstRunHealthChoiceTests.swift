import Testing
@testable import IronroadAppOrchestration

@Suite("First-run Health choice")
struct FirstRunHealthChoiceTests {
    @Test("With a full code, all four start on, in the order they are enabled")
    func full() {
        let choice = FirstRunHealthChoice(canWrite: true)
        #expect(choice.orderedChosen == [.activity, .mindful, .sleep, .weighIns])
    }

    @Test("A read-only code offers only sleep, which needs no write")
    func readOnly() {
        var choice = FirstRunHealthChoice(canWrite: false)
        #expect(choice.orderedChosen == [.sleep])
        #expect(!choice.isAvailable(.activity))
        choice.set(.activity, on: true)
        #expect(choice.orderedChosen == [.sleep])
    }

    @Test("Switching one off removes only that one")
    func toggle() {
        var choice = FirstRunHealthChoice(canWrite: true)
        choice.set(.mindful, on: false)
        #expect(choice.orderedChosen == [.activity, .sleep, .weighIns])
    }
}
