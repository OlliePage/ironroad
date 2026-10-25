#if DEBUG
import Foundation
import IronroadCore

/// Exact owner-selected inputs for the installed app's existing review routes.
/// All figures are sample data. No account, reward or artwork selection is written.
enum ApprovedLiftArtworkProof {
    struct Entry: Sendable {
        let templateID: String
        let name: String
        let type: String
        let skill: Skill?
    }

    static let entries: [Entry] = [
        .init(templateID: "BB792A36", name: "Burpee", type: "reps_only", skill: nil),
        .init(templateID: "115CC72C", name: "Burpee Broad Jumps", type: "distance_duration", skill: nil),
        .init(templateID: "86B00DDE", name: "Burpee Over the Bar", type: "reps_only", skill: nil),
        .init(templateID: "D3095577", name: "Clean and Press", type: "weight_reps", skill: nil),
        .init(templateID: "0E4523F4", name: "Wrist Roller", type: "weight_reps", skill: .forearms),
        .init(templateID: "F51D9080", name: "Ball Slams", type: "weight_reps", skill: nil),
        .init(templateID: "B3B1D947", name: "Bear Crawl", type: "distance_duration", skill: nil),
        .init(templateID: "062AB91A", name: "Seated Calf Raise", type: "weight_reps", skill: .calves),
        .init(templateID: "7DA843A3", name: "Downward Dog", type: "reps_only", skill: nil),
        .init(templateID: "50C613D0", name: "Farmers Walk", type: "short_distance_weight", skill: nil),
        .init(templateID: "BE3615CF", name: "Handstand Hold", type: "duration", skill: nil),
        .init(templateID: "F3717B0E", name: "Dumbbell Snatch", type: "weight_reps", skill: nil)
    ]

    static let approved19OctoberEntries: [Entry] = [
        .init(templateID: "91237BDD", name: "Calf Press", type: "weight_reps", skill: .calves),
        .init(templateID: "FA5D0DE1", name: "Deadlift High Pull", type: "weight_reps", skill: nil)
    ]

    static let launchArgument = "--ironroad-selected-art"
    static let date = Date(timeIntervalSince1970: 1_792_137_600)

    static var selected: Entry? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: launchArgument) else { return nil }
        guard args.indices.contains(index + 1),
              let entry = (entries + approved19OctoberEntries).first(where: { $0.templateID == args[index + 1] }) else {
            preconditionFailure("Selected-art proof requires an explicitly approved template ID")
        }
        return entry
    }

    static var surface: String {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--ironroad-selected-art-surface") else { return "workout" }
        guard args.indices.contains(index + 1), ["workout", "log", "skill"].contains(args[index + 1]) else {
            preconditionFailure("Unknown selected-art proof surface")
        }
        return args[index + 1]
    }

    static func exercise(_ entry: Entry) -> WorkoutExercisePayload {
        let weighted = ["weight_reps", "short_distance_weight"].contains(entry.type)
        let timed = ["duration", "distance_duration"].contains(entry.type)
        let distance = ["distance_duration", "short_distance_weight"].contains(entry.type)
        let set = WorkoutSetPayload(index: 0, type: "normal",
            weightKilograms: weighted ? 12 : nil,
            repetitions: !timed && !distance ? 8 : nil,
            distanceMetres: distance ? 20 : nil,
            durationSeconds: timed ? 30 : nil, rpe: nil,
            attributions: [], isScored: false, message: "Sample set for artwork review.")
        return WorkoutExercisePayload(index: 0, title: entry.name, templateID: entry.templateID,
            sets: [set], primarySkill: entry.skill, isWeightAndReps: entry.type == "weight_reps")
    }

    static func workout(_ entry: Entry) -> WorkoutDetailPayload {
        .init(id: "selected-art-\(entry.templateID)", title: "Artwork review · sample workout",
            startedAt: date.addingTimeInterval(-300), endedAt: date,
            attributions: [], exercises: [exercise(entry)], detailsAvailable: true, detailMessage: nil)
    }

    static func summary(_ entry: Entry) -> WorkoutSummaryPayload {
        .init(id: "selected-art-\(entry.templateID)", title: "Artwork review · sample workout",
            startedAt: date.addingTimeInterval(-300), endedAt: date, exerciseCount: 1,
            attributions: [], detailsAvailable: true)
    }

    static func lifts(_ entry: Entry) -> SkillLiftsPayload {
        guard let skill = entry.skill else {
            preconditionFailure("Full-body templates have no lifting-list skill; use the real workout route")
        }
        let template = LiftTemplate(id: entry.templateID, title: entry.name, type: entry.type, skill: skill)
        let observation = LiftObservation(workoutID: "selected-art-\(entry.templateID)", endedAt: date,
            exerciseIndex: 0, setIndex: 0, templateID: entry.templateID, exerciseTitle: entry.name,
            setType: "normal", weightKilograms: 12, repetitions: 8)
        return LiftRecords.skillLifts(skill: skill, templates: [template], observations: [observation],
            history: .init(state: .complete, workoutsCounted: 1, countedFrom: date))
    }

    static func sessions(_ entry: Entry) -> LiftSessionsPayload? {
        guard let skill = entry.skill, let record = lifts(entry).lifts.first else { return nil }
        return .init(skill: skill, key: record.key, name: record.name,
            sessions: [.init(workoutID: "selected-art-\(entry.templateID)", endedAt: date,
                sets: [.init(mark: nil, loadKind: .load, weightKilograms: 12, repetitions: 8)])])
    }
}
#endif
