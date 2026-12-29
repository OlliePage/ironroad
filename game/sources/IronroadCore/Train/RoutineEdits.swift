import Foundation

/// What a change on a routine's page does, and what the page works out from the
/// routine itself.
public enum RoutineEdits {
    public enum Field: Sendable, Equatable {
        case weight(Double), repetitions(Int), seconds(Double), metres(Double), kind(String)
    }

    public static let newSets = 3
    public static let newRepetitions = 10
    /// Seconds.
    public static let newHold = 30.0
    public static let newRest = 120
    /// The design's measure of one set, in seconds, for a routine never done.
    static let secondsPerSet = 54.0

    /// A new weight, repetitions or time goes on to every later set of the same
    /// kind that still held the old one, so four equal sets are changed once. A
    /// new kind is that set's alone.
    public static func change(_ field: Field, set id: UUID, in exercise: RoutineDocument.Exercise, at date: Date)
        -> RoutineDocument.Exercise {
        guard let changed = exercise.sets.firstIndex(where: { $0.id == id }) else { return exercise }
        var exercise = exercise
        let before = exercise.sets[changed].set
        for index in exercise.sets.indices[changed...] {
            let set = exercise.sets[index].set
            switch field {
            case .kind(let kind):
                guard index == changed else { continue }
                exercise.sets[index].set = set.with(kind: kind)
            case .weight(let kilograms):
                guard index == changed || (set.kind == before.kind && set.weightKilograms == before.weightKilograms) else { continue }
                exercise.sets[index].set = set.with(weightKilograms: kilograms)
                exercise.sets[index].weightTypedAt = date
            case .repetitions(let count):
                guard index == changed || (set.kind == before.kind && set.repetitions == before.repetitions) else { continue }
                exercise.sets[index].set = set.with(repetitions: count)
            case .seconds(let seconds):
                guard index == changed || (set.kind == before.kind && set.durationSeconds == before.durationSeconds) else { continue }
                exercise.sets[index].set = set.with(durationSeconds: seconds)
            case .metres(let metres):
                guard index == changed || (set.kind == before.kind && set.distanceMetres == before.distanceMetres) else { continue }
                exercise.sets[index].set = set.with(distanceMetres: metres)
            }
        }
        return exercise
    }

    /// An exercise just chosen: as it was last time, or three sets to begin with.
    public static func filledIn(templateID: String, title: String, entry: LiftEntryKind, last: [LoggedSet], rest: Int?)
        -> RoutineDocument.Exercise {
        let sets: [LoggedSet]
        if !last.isEmpty {
            sets = Array(last.prefix(LoggedWorkoutLimits.setsPerExercise))
        } else {
            switch entry {
            case .timed: sets = Array(repeating: LoggedSet(kind: "normal", durationSeconds: newHold), count: newSets)
            case .distance: sets = [LoggedSet(kind: "normal")]
            case .weighted, .bodyweight, .weightedBodyweight, .assisted:
                sets = Array(repeating: LoggedSet(kind: "normal", repetitions: newRepetitions), count: newSets)
            }
        }
        return RoutineDocument.Exercise(
            templateID: templateID, title: title,
            restSeconds: min(max(rest ?? newRest, RoutineDocument.rests.lowerBound), RoutineDocument.rests.upperBound),
            sets: sets.map { RoutineDocument.PlannedSet(set: $0) })
    }

    /// The name of a routine nobody has named, from the skill each exercise
    /// trains most: the commonest first, then the earliest.
    public static func name(mainSkills: [Skill?]) -> String {
        var order: [Skill] = [], counts: [Skill: Int] = [:]
        for case let skill? in mainSkills {
            if counts[skill] == nil { order.append(skill) }
            counts[skill, default: 0] += 1
        }
        let names = order.enumerated().sorted { (-counts[$0.element]!, $0.offset) < (-counts[$1.element]!, $1.offset) }
            .map(\.element.displayName)
        switch names.count {
        case 0: return "New routine"
        case 1: return names[0]
        case 2, 3: return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        default: return "Full Body"
        }
    }

    /// The weight each set is offered: one typed on the routine's own page until
    /// the exercise has been done since, and otherwise `LastTime`'s.
    public static func offered(_ sets: [RoutineDocument.PlannedSet], last: [LoggedSet], lastDoneAt: Date?) -> [Double?] {
        zip(sets, LastTime.offeredWeights(sets.map(\.set), last: last)).map { planned, lastTime in
            guard let typed = planned.weightTypedAt, typed > lastDoneAt ?? .distantPast else { return lastTime }
            return planned.set.weightKilograms
        }
    }

    /// About how long it takes: the middle one of the last three times, or
    /// nearly a minute a set with the rest after each. Nil while a distance has
    /// no time beside it.
    public static func minutes(_ exercises: [RoutineDocument.Exercise], recentSeconds: [TimeInterval]) -> Int? {
        let recent = recentSeconds.prefix(3).sorted()
        if !recent.isEmpty {
            return Int(((recent[(recent.count - 1) / 2] + recent[recent.count / 2]) / 120).rounded())
        }
        var total = 0.0
        for exercise in exercises {
            for set in exercise.sets.map(\.set) {
                guard let length = set.durationSeconds ?? (set.repetitions == nil ? nil : secondsPerSet) else { return nil }
                total += length + Double(exercise.restSeconds)
            }
        }
        return total > 0 ? Int((total / 60).rounded()) : nil
    }
}

extension LoggedSet {
    /// The same set with some of its figures changed.
    public func with(kind: String? = nil, weightKilograms: Double? = nil, repetitions: Int? = nil, durationSeconds: Double? = nil,
                     distanceMetres: Double? = nil) -> LoggedSet {
        LoggedSet(kind: kind ?? self.kind, weightKilograms: weightKilograms ?? self.weightKilograms,
                  repetitions: repetitions ?? self.repetitions, durationSeconds: durationSeconds ?? self.durationSeconds,
                  distanceMetres: distanceMetres ?? self.distanceMetres)
    }
}
