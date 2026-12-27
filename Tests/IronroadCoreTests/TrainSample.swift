import Foundation

@testable import IronroadCore

/// Start payloads for the workout's tests, with only what a test names.
enum TrainSample {
    struct Exercise {
        let id: String, sets: Int, rest: Int?, superset: Int?, kilograms: Double?, metres: Double?, kind: LiftEntryKind
        let last: [LoggedSet]

        init(_ id: String, sets: Int, rest: Int? = nil, superset: Int? = nil, kilograms: Double? = nil,
             metres: Double? = nil, kind: LiftEntryKind = .weighted, last: [LoggedSet] = []) {
            self.id = id
            self.sets = sets
            self.rest = rest
            self.superset = superset
            self.kilograms = kilograms
            self.metres = metres
            self.kind = kind
            self.last = last
        }
    }

    static func workout(_ exercises: [Exercise],
                        at startedAt: Date = Date(timeIntervalSince1970: 1_798_394_400)) -> LiveWorkout {
        LiveWorkout(start(exercises), id: UUID(), at: startedAt)
    }

    static func start(_ exercises: [Exercise]) -> TrainStartPayload {
        var seen: Set<String> = []
        let figures = exercises.filter { seen.insert($0.id).inserted }.map { exercise in
            TrainExerciseFigures(
                templateID: exercise.id, title: exercise.id, shortName: nil, mark: nil, entryKind: exercise.kind,
                activity: nil, needsWeight: exercise.kind == .weighted, equipment: nil, shares: [], rollingBest: nil,
                modifiers: [], lastSets: exercise.last, lastDoneAt: nil, restSeconds: nil, marks: nil)
        }
        let player = TrainPlayerFigures(
            schemaVersion: 1, scoringVersion: 9, instant: Date(timeIntervalSince1970: 1_798_394_400),
            bodyMassKilograms: 82, energyMultiplier: 1, trainingMultiplier: nil, comebackMultiplier: nil,
            drinkMultiplier: nil, totalsBefore: [])
        return TrainStartPayload(
            schemaVersion: 1, routineID: "routine", title: "Push A",
            exercises: exercises.map { exercise in
                .init(templateID: exercise.id, title: exercise.id, notes: nil, supersetID: exercise.superset,
                      restSeconds: exercise.rest,
                      targets: Array(repeating: LoggedSet(kind: "normal", weightKilograms: exercise.kilograms,
                                                          distanceMetres: exercise.metres), count: exercise.sets))
            },
            figures: .init(player: player, exercises: figures), lastXP: nil)
    }
}
