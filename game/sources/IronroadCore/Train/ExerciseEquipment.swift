import Foundation

/// What an exercise is done with, as the buttons over the list of exercises offer it.
public enum ExerciseEquipment: String, CaseIterable, Sendable {
    case barbell, dumbbell, machine, cable, bodyweight, kettlebell, band, other
}

extension TrainExerciseListing {
    /// Nil for one of the player's own, which does not say, and for a run, a swim
    /// or yoga, which nobody looks for under "Body weight".
    public var equipment: ExerciseEquipment? {
        guard let mark else { return nil }
        switch mark {
        case "BB", "EZ", "TB": return .barbell
        case "DB": return .dumbbell
        case "MC", "SM": return .machine
        case "CB": return .cable
        case "KB": return .kettlebell
        case "BD": return .band
        case "AS": return .bodyweight
        case "BW":
            let isTimedOrRun = entryKind == .timed || entryKind == .distance
            return isTimedOrRun && !mainSkills.contains { $0.isLifting } ? nil : .bodyweight
        // A pull up with a belt is the player's own weight still. A sled, rings, a plate and a sandbag are none of the rest.
        default: return entryKind == .weightedBodyweight ? .bodyweight : .other
        }
    }

    /// What a search finds it by beside its title: its equipment and its main muscles.
    var alsoFoundBy: [String] {
        var words: [String] = switch mark ?? "" {
        case "BB": ["barbells"]
        case "EZ": ["barbells", "ez", "bars"]
        case "TB": ["barbells", "trap", "hex", "bars"]
        case "DB": ["dumbbells"]
        case "MC": ["machines"]
        case "SM": ["smith", "machines"]
        case "CB": ["cables"]
        case "KB": ["kettlebells"]
        case "BD": ["bands"]
        case "SU": ["suspension", "trx", "rings"]
        case "PL": ["plates"]
        case "SB": ["sandbags"]
        case "WT": ["weighted"]
        case "AS": ["assisted"]
        default: []
        }
        // "Body weight" is typed as one word or as two.
        if equipment == .bodyweight { words += ["bodyweight", "weight"] }
        return words + mainSkills.flatMap { $0.searchWords }
    }
}

extension Skill {
    /// What a player may call the muscle.
    fileprivate var searchWords: [String] {
        switch self {
        case .chest: ["chest", "pecs"]
        case .back: ["back", "lats", "traps"]
        case .shoulders: ["shoulders", "delts"]
        case .biceps: ["biceps", "arms"]
        case .triceps: ["triceps", "arms"]
        case .forearms: ["forearms", "arms"]
        case .quads: ["quads", "quadriceps", "legs"]
        case .hamstrings: ["hamstrings", "legs"]
        case .glutes: ["glutes", "legs"]
        case .calves: ["calves", "calf", "legs"]
        case .core: ["core", "abs", "abdominals"]
        case .endurance, .conditioning: ["cardio"]
        case .flexibility, .prayer: []
        }
    }
}
