import Testing

@testable import IronroadCore

@Suite("XP forecast set edits")
struct XPForecastSetEditTests {
    private typealias SetInput = XPForecastSetEdit.SetInput

    private func set(_ kilograms: Double, _ repetitions: Double = 8) -> SetInput {
        .init(weightKilograms: kilograms, repetitions: repetitions, kind: "normal")
    }

    /// The change a plan saves for a set of the routine's second exercise.
    private func change(_ set: Int, _ kilograms: Double?, _ repetitions: Double = 8, exercise: Int = 1) -> XPForecastOverridePayload {
        .init(exerciseIndex: exercise, setIndex: set, weightKilograms: kilograms, repetitions: repetitions, kind: "normal")
    }

    /// One visit to the routine's second exercise, or to the one given.
    private func visit(from planned: [SetInput], to edited: [SetInput], usesBodyMass: Bool = false, wasReset: Bool = false,
                       exercise place: Int = 1) -> XPForecastSetEdit {
        let sets = planned.enumerated().map { index, set in
            XPForecastPlannedSetPayload(exerciseIndex: place, setIndex: index, weightKilograms: set.weightKilograms,
                                        repetitions: set.repetitions, kind: set.kind, xp: 100, isScored: true, message: nil)
        }
        var visit = XPForecastSetEdit(.init(exerciseID: "bench", title: "Bench Press", xp: 300, skills: [], sets: sets, previous: nil,
                                            usesBodyMass: usesBodyMass), sets: planned)
        if wasReset { visit.reset() }
        visit.sets = edited
        return visit
    }

    /// Sends what there is to save.
    private func send(_ edit: inout XPForecastSetEdit) throws -> XPForecastSetEdit {
        let sent = edit.sending()
        return try #require(sent)
    }

    /// In order of the set they change.
    private func result(_ edit: XPForecastSetEdit, on saved: [XPForecastOverridePayload]) -> [XPForecastOverridePayload] {
        edit.applied(to: saved).sorted { ($0.exerciseIndex, $0.setIndex) < ($1.exerciseIndex, $1.setIndex) }
    }

    @Test("Only the set that changed is saved")
    func firstChange() {
        let edit = visit(from: [set(60), set(60), set(60)], to: [set(60), set(62.5), set(60)])
        #expect(result(edit, on: []) == [change(1, 62.5)])
    }

    @Test("Changing a second set keeps the change already saved for the first")
    func secondChange() {
        let edit = visit(from: [set(62.5), set(60), set(60)], to: [set(62.5), set(62.5), set(60)])
        #expect(result(edit, on: [change(0, 62.5)]) == [change(0, 62.5), change(1, 62.5)])
    }

    @Test("Changing a set again replaces what was saved for it")
    func sameSetAgain() {
        let edit = visit(from: [set(62.5), set(60)], to: [set(65), set(60)])
        #expect(result(edit, on: [change(0, 62.5)]) == [change(0, 65)])
    }

    @Test("A set added on an earlier visit stays when another is changed or added")
    func addedSet() {
        let edit = visit(from: [set(60), set(60), set(50, 12)], to: [set(62.5), set(60), set(50, 12), set(40, 15)])
        #expect(result(edit, on: [change(2, 50, 12)]) == [change(0, 62.5), change(2, 50, 12), change(3, 40, 15)])
    }

    @Test("Weights given on two visits are both kept")
    func missingWeights() {
        let edit = visit(from: [set(60), set(0), set(0)], to: [set(60), set(60), set(60)])
        #expect(result(edit, on: [change(0, 60)]) == [change(0, 60), change(1, 60), change(2, 60)])
    }

    @Test("Reset takes away every change to the exercise but those made after it")
    func reset() {
        let saved = [change(0, 62.5), change(2, 50, 12)]
        let planned = [set(62.5), set(60), set(50, 12)]
        #expect(result(visit(from: planned, to: planned, wasReset: true), on: saved).isEmpty)
        let changed = visit(from: planned, to: [set(62.5), set(65), set(50, 12)], wasReset: true)
        #expect(result(changed, on: saved) == [change(1, 65)])
    }

    /// An earlier visit gave the first set 62.5 kg and added a third.
    @Test("Reset shows the routine's own sets, whatever an earlier visit saved, and the next change is made to those")
    func resetGoesBackToTheRoutine() {
        let saved = [change(0, 62.5), change(2, 50, 12)]
        let planned = [set(62.5), set(60), set(50, 12)]
        var edit = XPForecastSetEdit(visit(from: planned, to: planned).exercise, sets: planned, routine: [set(60), set(60)])
        edit.reset()
        #expect(edit.sets == [set(60), set(60)])
        #expect(result(edit, on: saved).isEmpty && !edit.isUntouched)
        edit.sets[1] = set(65)
        #expect(result(edit, on: saved) == [change(1, 65)])
        edit.sets.append(set(50, 10))
        #expect(result(edit, on: saved) == [change(1, 65), change(2, 50, 10)])
    }

    @Test("Figures that come in late bring the routine's own sets for Reset too")
    func lateFiguresThenReset() throws {
        let found = visit(from: [set(60)], to: [set(60)])
        var edit = try #require(found.readAgain(found.exercise, sets: [set(62.5)], routine: [set(55)]))
        edit.reset()
        #expect(edit.sets == [set(55)])
    }

    @Test("A visit that changed nothing in the end has nothing to save")
    func untouched() {
        var visit = visit(from: [set(60), set(60)], to: [set(60), set(60)])
        #expect(visit.isUntouched)
        visit.sets[1] = set(62.5)
        #expect(!visit.isUntouched)
        visit.sets[1] = set(60)
        #expect(visit.isUntouched)
        visit.sets.append(set(60))
        #expect(!visit.isUntouched)
        visit.reset()
        #expect(visit.sets == [set(60), set(60)] && !visit.isUntouched)
    }

    /// A hold steps by whole reps from a third of its seconds, so a step up and
    /// one back can land a hair off what was planned.
    @Test("A hold stepped up and back down has nothing to save")
    func holdSteppedBack() throws {
        let planned = 47.0 / 3, back = planned + 1 - 1
        try #require(back != planned)
        #expect(visit(from: [set(0, planned)], to: [set(0, back)]).isUntouched)
    }

    @Test("A change saved while the page stays open can still be taken back")
    func takenBackOnceSaved() {
        var edit = visit(from: [set(60), set(60)], to: [set(62.5), set(60)])
        edit.wasSaved(edit)
        #expect(edit.isUntouched)
        edit.sets[0] = set(60)
        #expect(result(edit, on: [change(0, 62.5)]) == [change(0, 60)])
    }

    @Test("A set added before the visit was saved is found again after it")
    func addedThenSaved() {
        var edit = visit(from: [set(60)], to: [set(60), set(50, 12)])
        edit.wasSaved(edit)
        edit.sets[1] = set(50, 10)
        #expect(result(edit, on: [change(1, 50, 12)]) == [change(1, 50, 10)])
    }

    @Test("What changed while a save was out is still to be saved")
    func changedMeanwhile() {
        var edit = visit(from: [set(60), set(60)], to: [set(62.5), set(60)])
        let sent = edit
        edit.sets[1] = set(65)
        edit.wasSaved(sent)
        #expect(!edit.isUntouched)
        #expect(result(edit, on: [change(0, 62.5)]) == [change(0, 62.5), change(1, 65)])
    }

    @Test("Reset goes back to the routine's own sets, though a change has been saved since")
    func resetOnceSaved() {
        var edit = visit(from: [set(60)], to: [set(62.5)])
        edit.wasSaved(edit)
        edit.reset()
        #expect(edit.sets == [set(60)] && !edit.isUntouched)
        #expect(result(edit, on: [change(0, 62.5)]).isEmpty)
    }

    @Test("What the visit saved comes back as no news, so Reset still goes back to the routine's own sets")
    func resetOnceReadAgain() throws {
        var edit = visit(from: [set(60)], to: [set(62.5)])
        let sent = try send(&edit)
        edit.wasSaved(sent)
        edit = try #require(edit.readAgain(edit.exercise, sets: [set(62.5)]))
        edit.reset()
        #expect(edit.sets == [set(60)])
        #expect(result(edit, on: [change(0, 62.5)]).isEmpty)
    }

    /// A hold is planned by its seconds, three to a rep: 50 seconds less one
    /// rep goes out as 15.666666666666668 and comes back as 47 / 3.
    @Test("A hold's reps come back a hair off, which is no news either")
    func holdReadAgain() throws {
        let found = 50.0 / 3, changed = found - 1, returned = changed * 3 / 3
        try #require(returned != changed)
        var edit = visit(from: [set(0, found)], to: [set(0, changed)])
        let sent = try send(&edit)
        edit.wasSaved(sent)
        edit = try #require(edit.readAgain(edit.exercise, sets: [set(0, returned)]))
        edit.reset()
        #expect(edit.sets == [set(0, found)])
    }

    @Test("A forecast from before the plan's last changes has them laid over its sets")
    func changesNotWorkedOut() {
        let exercise = visit(from: [set(60), set(60)], to: []).exercise
        func planned(_ changes: [XPForecastOverridePayload]) -> [SetInput] {
            XPForecastSetEdit.planned(exercise, sets: [set(60), set(60)], changes: changes)
        }
        #expect(planned([]) == [set(60), set(60)])
        #expect(planned([change(1, 62.5, 6)]) == [set(60), set(62.5, 6)])
        // A bodyweight set's change names no weight. The other is another exercise's.
        #expect(planned([change(0, nil, 10), change(1, 62.5, exercise: 0)]) == [set(60, 10), set(60)])
        // Added sets, listed in any order. One past a gap has no place to go.
        #expect(planned([change(3, 50, 12), change(2, 55)]) == [set(60), set(60), set(55), set(50, 12)])
        #expect(planned([change(3, 50, 12)]) == [set(60), set(60)])
        #expect(planned([change(2, nil, 12)]) == [set(60), set(60), set(60, 12)])
    }

    /// Until the forecast has been read again, only the plan knows what was saved.
    @Test("A visit that opens right after a save, or after a Reset, knows the plan's sets and the routine's own")
    func opensRightAfterASave() {
        let own = [set(60), set(60)], saved = [change(0, 62.5)]
        func opening(lastRead: [SetInput], routine: [SetInput]?, changes: [XPForecastOverridePayload]?) -> [[SetInput]] {
            let read = visit(from: lastRead, to: []).exercise
            let exercise = XPForecastExercisePayload(exerciseID: read.exerciseID, title: read.title, xp: read.xp, skills: [],
                                                     sets: read.sets, previous: nil, routineSets: routine)
            let opening = XPForecastSetEdit.opening(exercise, lastRead: lastRead, changes: changes)
            return [opening.sets, opening.routine]
        }
        #expect(opening(lastRead: own, routine: nil, changes: nil) == [own, own])
        #expect(opening(lastRead: own, routine: nil, changes: saved) == [[set(62.5), set(60)], own])
        #expect(opening(lastRead: [set(62.5), set(60)], routine: own, changes: nil) == [[set(62.5), set(60)], own])
        #expect(opening(lastRead: [set(62.5), set(60)], routine: own, changes: []) == [own, own])
        // A change to the second set was saved since the first set's was worked out.
        #expect(opening(lastRead: [set(62.5), set(60)], routine: own, changes: saved + [change(1, 65)]) == [[set(62.5), set(65)], own])
        // The set that an earlier visit added is taken away with the rest, and can be added again.
        let withAdded = own + [set(50, 12)]
        #expect(opening(lastRead: withAdded, routine: own, changes: []) == [own, own])
        #expect(opening(lastRead: withAdded, routine: own, changes: [change(2, 55)]) == [own + [set(55)], own])
    }

    @Test("What one visit saves is what the next one opens with")
    func nextVisitOpensOnWhatWasSaved() {
        let edit = visit(from: [set(60), set(60), set(50, 12)], to: [set(62.5), set(60), set(50, 12), set(40, 15)])
        let next = XPForecastSetEdit.planned(edit.exercise, sets: edit.opened, changes: edit.applied(to: []))
        #expect(next == edit.sets)
    }

    @Test("A set stepped back to its first weight before the plan was worked out again is saved at that weight")
    func steppedBackBeforeWorkedOut() {
        // The last visit's 62.5 kg is in the plan, and the forecast still says 60.
        let saved = [change(0, 62.5)]
        let exercise = visit(from: [set(60)], to: []).exercise
        var edit = XPForecastSetEdit(exercise, sets: XPForecastSetEdit.planned(exercise, sets: [set(60)], changes: saved))
        edit.sets = [set(60)]
        #expect(result(edit, on: saved) == [change(0, 60)])
    }

    @Test("Figures that come in late are taken over by a visit that changed nothing, and by no other")
    func lateFigures() {
        let found = visit(from: [set(60)], to: [set(60)])
        #expect(found.readAgain(found.exercise, sets: [set(62.5)])?.opened == [set(62.5)])
        let changed = visit(from: [set(60)], to: [set(65)])
        #expect(changed.readAgain(changed.exercise, sets: [set(62.5)]) == changed)
    }

    /// "Update" can take in a routine that has the exercise in another place,
    /// with the sets it had.
    @Test("A visit goes on with its sets where the routine has them now")
    func routineUpdatedMeanwhile() throws {
        let own = [set(60), set(60)]
        let moved = visit(from: own, to: [], exercise: 3).exercise
        var untouched = try #require(visit(from: own, to: own).readAgain(moved, sets: own))
        untouched.sets[0] = set(62.5)
        #expect(result(untouched, on: []) == [change(0, 62.5, exercise: 3)])
        // Nor is a change that was under way saved to the exercise that stands there now.
        let underWay = try #require(visit(from: own, to: [set(60), set(65), set(50, 12)]).readAgain(moved, sets: own))
        #expect(result(underWay, on: []) == [change(1, 65, exercise: 3), change(2, 50, 12, exercise: 3)])
    }

    @Test("A visit to an exercise that the routine no longer has is over, and leaves nothing to save")
    func exerciseIsGone() {
        #expect(visit(from: [set(60)], to: [set(62.5)]).readAgain(nil, sets: []) == nil)
    }

    @Test("A Reset that has been saved is not repeated, and one pressed since still is to be")
    func savedReset() {
        var edit = visit(from: [set(62.5), set(60)], to: [set(65), set(60)], wasReset: true)
        let sent = edit
        edit.wasSaved(sent)
        #expect(edit.isUntouched)
        edit.sets[1] = set(70)
        #expect(result(edit, on: [change(0, 65)]) == [change(0, 65), change(1, 70)])

        var pressedAgain = sent
        pressedAgain.reset()
        pressedAgain.wasSaved(sent)
        #expect(result(pressedAgain, on: [change(0, 65)]).isEmpty && !pressedAgain.isUntouched)
    }

    @Test("A change taken back before the server has answered is taken back there too")
    func takenBackMeanwhile() throws {
        var edit = visit(from: [set(60), set(60)], to: [set(62.5), set(60)])
        let sent = try send(&edit)
        edit.sets[0] = set(60)
        let last = try send(&edit)
        #expect(result(last, on: [change(0, 62.5)]) == [change(0, 60)])
        // The answers come in the order the changes were sent.
        edit.wasSaved(sent)
        #expect(!edit.isUntouched)
        edit.wasSaved(last)
        #expect(edit.isUntouched)
    }

    @Test("A set whose save got no answer goes out with the next one, whatever it is back to")
    func noAnswer() throws {
        var edit = visit(from: [set(60), set(60)], to: [set(62.5), set(60)])
        _ = edit.sending()
        edit.sets = [set(60), set(65)]
        let next = try send(&edit)
        #expect(result(next, on: [change(0, 62.5)]) == [change(0, 60), change(1, 65)])
    }

    @Test("A change the server turned down is still to be saved, and is settled by taking it back")
    func turnedDown() throws {
        var edit = visit(from: [set(60)], to: [set(62.5)])
        let sent = try send(&edit)
        edit.wasRefused(sent)
        #expect(!edit.isUntouched)
        edit.sets[0] = set(60)
        #expect(edit.isUntouched)
    }

    @Test("What was turned down says nothing of an earlier save that got no answer")
    func turnedDownAfterNoAnswer() throws {
        var edit = visit(from: [set(60)], to: [set(62.5)])
        _ = edit.sending()
        let second = try send(&edit)
        edit.wasRefused(second)
        edit.sets[0] = set(60)
        #expect(result(edit, on: [change(0, 62.5)]) == [change(0, 60)])
    }

    @Test("The answer to one save settles nothing while a later one is out")
    func earlierAnswer() throws {
        var edit = visit(from: [set(60)], to: [set(62.5)])
        let first = try send(&edit)
        edit.sets[0] = set(65)
        let second = try send(&edit)
        edit.sets[0] = set(62.5)
        edit.wasSaved(first)
        #expect(!edit.isUntouched)
        edit.wasSaved(second)
        #expect(result(edit, on: [change(0, 65)]) == [change(0, 62.5)])
    }

    @Test("Reset leaves nothing of a change that is still on its way")
    func resetMeanwhile() throws {
        var edit = visit(from: [set(60), set(60)], to: [set(62.5), set(60)])
        let sent = try send(&edit)
        edit.reset()
        let last = try send(&edit)
        #expect(result(last, on: [change(0, 62.5)]).isEmpty)
        edit.wasSaved(sent)
        #expect(!edit.isUntouched)
        edit.wasSaved(last)
        #expect(edit.isUntouched)
    }

    @Test("Another exercise's changes are left alone", arguments: [false, true])
    func otherExercises(wasReset: Bool) {
        let other = change(0, 100, exercise: 0)
        let edit = visit(from: [set(60)], to: [set(62.5)], wasReset: wasReset)
        #expect(result(edit, on: [other]) == [other, change(0, 62.5)])
    }

    @Test("A bodyweight set saves its reps and no weight")
    func bodyweight() {
        let edit = visit(from: [set(80), set(80)], to: [set(80, 10), set(80)], usesBodyMass: true)
        #expect(result(edit, on: [change(1, nil, 9)]) == [change(0, nil, 10), change(1, nil, 9)])
    }
}
