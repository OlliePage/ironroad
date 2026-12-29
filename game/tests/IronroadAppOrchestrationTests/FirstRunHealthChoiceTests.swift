import Testing
@testable import IronroadAppOrchestration

@Suite("First-run Health choice")
struct FirstRunHealthChoiceTests {
    @Test("Nothing is chosen for the player: all four start off", arguments: [true, false])
    func startsOff(canWrite: Bool) {
        #expect(FirstRunHealthChoice(canWrite: canWrite).orderedChosen.isEmpty)
    }

    @Test("What the player switches on comes in the order it is enabled")
    func full() {
        var choice = FirstRunHealthChoice(canWrite: true)
        for source in FirstRunHealthSource.allCases.reversed() { choice.set(source, on: true) }
        #expect(choice.orderedChosen == [.activity, .mindful, .sleep, .weighIns])
    }

    @Test("A read-only code offers only sleep, which needs no write")
    func readOnly() {
        var choice = FirstRunHealthChoice(canWrite: false)
        #expect(FirstRunHealthSource.allCases.filter(choice.isAvailable) == [.sleep])
        for source in FirstRunHealthSource.allCases { choice.set(source, on: true) }
        #expect(choice.orderedChosen == [.sleep])
    }

    @Test("Switching one off removes only that one")
    func toggle() {
        var choice = FirstRunHealthChoice(canWrite: true)
        for source in FirstRunHealthSource.allCases { choice.set(source, on: true) }
        choice.set(.mindful, on: false)
        #expect(choice.orderedChosen == [.activity, .sleep, .weighIns])
    }
}
