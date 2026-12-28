import Foundation
import IronroadCore
import Testing

@testable import IronroadAppOrchestration

@Suite("The page for an exercise of the player's own")
struct OwnExerciseFormTests {
    private static func form(_ muscles: [Skill], name: String = "Zercher Carry") -> OwnExerciseForm {
        var form = OwnExerciseForm(search: name)
        muscles.forEach { form.tap($0) }
        return form
    }

    @Test("The first muscle tapped is the main one, and when it goes the next in order takes its place")
    func order() {
        var form = Self.form([.core, .back, .biceps])
        #expect(form.exercise?.main == .core && form.exercise?.others == [.back, .biceps])
        form.tap(.core)
        #expect(form.exercise?.main == .back && form.exercise?.others == [.biceps])
        form.tap(.core)
        #expect(form.exercise?.others == [.biceps, .core])
    }

    @Test("Five others are the most, until one of them goes")
    func full() {
        var form = Self.form([.core, .back, .biceps, .chest, .calves])
        #expect(!form.isFull)
        form.tap(.glutes)
        #expect(form.isFull)
        form.tap(.quads)
        #expect(!form.muscles.contains(.quads) && form.exercise?.others.count == 5)
        form.tap(.back)
        form.tap(.quads)
        #expect(form.muscles.last == .quads)
    }

    @Test("ADD waits for a name and a muscle", arguments: [("", [.core], false), ("   ", [.core], false), ("Zercher", [], false), ("Zercher", [.core], true)]
        as [(String, [Skill], Bool)])
    func ready(name: String, muscles: [Skill], isReady: Bool) {
        var form = Self.form(muscles, name: "")
        form.name = name
        #expect((form.exercise != nil) == isReady)
    }

    @Test("What was searched for is its name, with a capital to each word and those the player typed, and the lit muscle is its main one")
    func fromTheList() {
        let form = OwnExerciseForm(search: "  zercher  RDL carry ", skill: .core)
        #expect(form.name == "Zercher RDL Carry" && form.muscles == [.core] && form.counted == .weightAndRepetitions)
        #expect(OwnExerciseForm().name.isEmpty && OwnExerciseForm().muscles.isEmpty)
    }

    @Test("A name stops at sixty letters")
    func long() {
        var form = Self.form([.core])
        form.name = String(repeating: "a", count: 70)
        #expect(form.name.count == 60 && form.exercise != nil)
    }

    @Test("A problem stays with all that was typed until something is changed")
    func problem() {
        var form = Self.form([.core])
        let before = form.exercise
        form.problem = .noSignal
        #expect(form.exercise == before)
        form.name = "Zercher Carry"
        #expect(form.problem == .noSignal)
        form.name = "Zercher"
        #expect(form.problem == nil)
        form.problem = .noSignal
        form.tap(.back)
        #expect(form.problem == nil)
    }

    @Test("One that is corrected keeps its ID and what it counts")
    func correcting() {
        let kept = OwnExercise(name: "Dragon flag", main: .core, others: [.back], counted: .time)
        var form = OwnExerciseForm(correcting: kept)
        #expect(form.exercise == kept)
        form.count(.repetitions)
        form.name = "Dragon Flag"
        #expect(form.exercise == OwnExercise(id: kept.id, name: "Dragon Flag", main: .core, others: [.back], counted: .time))
        var new = OwnExerciseForm()
        new.count(.time)
        #expect(new.counted == .time)
    }
}
