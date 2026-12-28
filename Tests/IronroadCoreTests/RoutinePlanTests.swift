import Foundation
import Testing

@testable import IronroadCore

@Suite("What a routine's page says it would pay")
struct RoutinePlanTests {
    private static let now = Date(timeIntervalSince1970: 1_798_394_400)

    private static func set(_ kilograms: Double?, _ count: Int = 8, kind: String = "normal") -> LoggedSet {
        LoggedSet(kind: kind, weightKilograms: kilograms, repetitions: count)
    }

    /// A press done before at 80 kg, and a curl that never was.
    private static func start(_ press: [LoggedSet], curl: [LoggedSet] = [], document: RoutineDocument? = nil,
                              lastDoneAt: Date? = now.addingTimeInterval(-86_400)) -> TrainStartPayload {
        func figures(_ id: String, _ skill: Skill, best: Double?) -> TrainExerciseFigures {
            TrainExerciseFigures(templateID: id, title: id, entryKind: .weighted, needsWeight: true, shares: [.init(skill: skill.rawValue, share: 1)],
                                 rollingBest: best.map { .init(exerciseID: id, peak: $0, referenceValue: $0, lastObservation: now.addingTimeInterval(-86_400)) },
                                 lastSets: best == nil ? [] : [set(80), set(80)], lastDoneAt: best == nil ? nil : lastDoneAt)
        }
        func exercise(_ id: String, _ sets: [LoggedSet]) -> TrainStartPayload.Exercise {
            .init(templateID: id, title: id, notes: nil, supersetID: nil, restSeconds: 90, targets: sets)
        }
        return TrainStartPayload(
            schemaVersion: 1, routineID: "hevys", title: "Push", exercises: [exercise("press", press)] + (curl.isEmpty ? [] : [exercise("curl", curl)]),
            figures: .init(player: TrainPlayerFigures(schemaVersion: 1, scoringVersion: 9, instant: now, bodyMassKilograms: 80, energyMultiplier: 1,
                                                      trainingMultiplier: nil, comebackMultiplier: nil, drinkMultiplier: nil, totalsBefore: []),
                           exercises: [figures("press", .chest, best: 100), figures("curl", .biceps, best: nil)]),
            lastXP: nil, document: document)
    }

    private static func plan(_ start: TrainStartPayload) -> (RoutinePlan, RoutineDocument) {
        let document = start.routine
        return (RoutinePlan(start.carrying(document), document: document, at: now), document)
    }

    @Test("The figures are the ones the workout pays when it is done as planned")
    func agreesWithTheWorkout() throws {
        let start = Self.start([Self.set(80), Self.set(80)])
        let (plan, document) = Self.plan(start)
        var workout = LiveWorkout(start, id: UUID(), at: Self.now)
        while workout.current != nil { try workout.log(.repetitions(8), at: Self.now) }
        let paid = try #require(try LiveWorkoutScorer(start.figures)?.read(workout, at: Self.now, isFinishing: true))
        #expect(plan.total > 0 && abs(plan.total - paid.total) < 0.001)
        #expect(!plan.isPartial && plan.skills.map(\.skill) == [.chest])
        let exercise = document.exercises[0]
        #expect(plan.xp(exercise: exercise.id) == exercise.sets.compactMap { plan.xp(set: $0.id) }.reduce(0, +))
    }

    @Test("The strip has at the set's own count what the set pays")
    func strip() throws {
        let (plan, document) = Self.plan(Self.start([Self.set(80), Self.set(80)]))
        let exercise = document.exercises[0], set = exercise.sets[0].id
        let strip = plan.strip(set: set, of: exercise.id)
        guard case .xp(let atEight) = strip[7], case .xp(let atNine) = strip[8] else { return #expect(Bool(false), "\(strip)") }
        #expect(abs(atEight - (plan.xp(set: set) ?? 0)) < 0.001 && atNine > atEight)
    }

    @Test("A set with no weight leaves the total short, and with none at all there is no total")
    func partial() {
        let some = Self.plan(Self.start([Self.set(80)], curl: [Self.set(nil)])).0
        #expect(some.total > 0 && some.isPartial)
        var figures = Self.start([], curl: [Self.set(nil), Self.set(nil)])
        figures = TrainStartPayload(schemaVersion: 1, routineID: "hevys", title: "Arms", exercises: figures.exercises.filter { $0.templateID == "curl" },
                                    figures: figures.figures, lastXP: nil)
        let none = Self.plan(figures).0
        #expect(none.total == 0 && none.skills.map(\.skill) == [.biceps] && none.skills.allSatisfy { $0.xp == 0 })
    }

    @Test("A weight typed on the page is what START has, until the exercise is done again")
    func typedWeight() {
        let typed = RoutineDocument(id: RoutineDocument.newID(), sourceRoutineID: "hevys", title: "Mine", createdAt: Self.now, exercises: [
            .init(templateID: "press", title: "press", restSeconds: 90, sets: [.init(set: Self.set(85), weightTypedAt: Self.now), .init(set: Self.set(60))]),
        ])
        let start = Self.start([Self.set(80), Self.set(80)]).carrying(typed)
        #expect(start.routineID == typed.id && start.title == "Mine")
        #expect(start.exercises[0].targets.map(\.weightKilograms) == [85, 80])
        let after = Self.start([], lastDoneAt: Self.now.addingTimeInterval(60)).carrying(typed)
        #expect(after.exercises[0].targets.map(\.weightKilograms) == [80, 80])
    }
}
