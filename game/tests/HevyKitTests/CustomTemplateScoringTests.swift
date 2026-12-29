import Foundation
import IronroadCore
import Testing

@testable import HevyKit

/// The thirteen custom templates on the owner's own account, as captured in
/// `tools/qa/fixtures/exercise-templates.json`, under each scoring version. Seven
/// have authored shares and earn XP from v8; the other six are stretches and
/// warm-ups, whose authored rows deliberately name no skill (yoga and mobility
/// score nothing: `docs/research/2026-10-12-exercise-muscle-attribution/RULINGS.md`).
@Suite("The captured custom templates")
struct CustomTemplateScoringTests {

    /// Main muscles in full, supporting ones at 33 per cent.
    private static let scoring: [String: [Skill: Double]] = [
        "Bent Over Rear Delts": [.shoulders: 1, .back: 0.33],
        "Decline Russian twist (weighted)": [.core: 1],
        "EZ Curl Reverse Grip Pushups": [.chest: 1, .triceps: 1, .shoulders: 0.33],
        "Reverse Skull Crusher": [.triceps: 1],
        "Seated Shrug (Dumbbell)": [.back: 1],
        "Shoulder Barbell Plate Rotation": [.shoulders: 1],
        "Weighted Kneeled Barista": [.core: 1]
    ]
    private static let mobility: Set<String> = [
        "Arm Circles", "Cat-Cow", "Chest Stretch", "Hip Circles", "Leg Swings", "Shoulder Stretch"
    ]

    private static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("tools/qa/fixtures/exercise-templates.json")

    /// A checkout without `tools/qa/fixtures` (the Dockerfile's build stage) skips
    /// these; a missing file inside it still fails.
    static var fixturesDirectoryExists: Bool {
        FileManager.default.fileExists(atPath: fixtureURL.deletingLastPathComponent().path)
    }

    private static func customs() throws -> [HevyExerciseTemplate] {
        try JSONDecoder().decode([HevyExerciseTemplate].self, from: Data(contentsOf: fixtureURL))
            .filter { $0.isCustom == true }
    }

    private static func name(_ template: HevyExerciseTemplate) -> String {
        (template.title ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// One ordinary set of each template: 40 kg where it logs a weight.
    private static func adapted(_ template: HevyExerciseTemplate, under version: ScoringVersion) throws -> AdaptedWorkout {
        let id = try #require(template.id)
        return WorkoutAdapter.adapt(
            workout: HevyWorkout(id: "w", exercises: [HevyExercise(
                title: template.title, exerciseTemplateID: id,
                sets: [HevySet(type: .normal, weightKg: template.type == "weight_reps" ? 40 : nil, reps: 10)])]),
            templates: [id: template],
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            lifting: version.lifting
        )
    }

    @Test("Under v8 seven of them score with exactly their authored shares, and six score nothing",
          .enabled(if: CustomTemplateScoringTests.fixturesDirectoryExists))
    func scoredUnderV8() throws {
        let customs = try Self.customs()
        #expect(customs.count == 13)
        #expect(Set(customs.map(Self.name)) == Set(Self.scoring.keys).union(Self.mobility))
        for template in customs {
            let name = Self.name(template)
            let result = try Self.adapted(template, under: .v8)
            if let expected = Self.scoring[name] {
                let exercise = try #require(result.exercises.first, "\(name)")
                let shares = Dictionary(uniqueKeysWithValues: exercise.attribution.map { ($0.skill, $0.share) })
                #expect(shares == expected, "\(name)")
                #expect(exercise.sets.first?.weightKilograms == (template.type == "weight_reps" ? 40 : 80), "\(name)")
                #expect(result.skipped.isEmpty, "\(name)")
            } else {
                #expect(result.exercises.isEmpty, "\(name)")
                #expect(result.skipped.map(\.reason) == [IngestCopy.noMuscleGroupMapping.message], "\(name)")
            }
        }
    }

    @Test("Under v1 to v7 none of them scores", .enabled(if: CustomTemplateScoringTests.fixturesDirectoryExists))
    func skippedBeforeV8() throws {
        for template in try Self.customs() {
            for version in [ScoringVersion.v1, .v2, .v3, .v4, .v5, .v6, .v7] {
                let result = try Self.adapted(template, under: version)
                #expect(result.exercises.isEmpty, "\(Self.name(template)) under v\(version.id)")
                #expect(result.skipped.map(\.reason) == [IngestCopy.customExerciseNotScored.message])
            }
        }
    }

    @Test("A custom template never carries the Barbell's tag, however it is named")
    func neverTaggedAsEquipment() {
        func tagged(isCustom: Bool) -> [String: Set<String>] {
            EquipmentExerciseTags.taggedExerciseIDs(templatesByID: ["mine": HevyExerciseTemplate(
                id: "mine", title: "Bench Press (Barbell)", type: "weight_reps", primaryMuscleGroup: .chest,
                isCustom: isCustom)])
        }
        #expect(tagged(isCustom: true) == ["barbell": [], "any_barbell": []])
        #expect(tagged(isCustom: false) == ["barbell": ["mine"], "any_barbell": ["mine"]])
    }
}

/// A custom exercise with no row in the authored table: nobody has looked at
/// what it is. Under v8 it scores only as loaded work, which is Hevy's weight
/// and reps or weighted bodyweight type, a main muscle that has a skill, and
/// a weight on the set. Everything else waits for a row.
@Suite("Custom exercises nobody has reviewed")
struct UnreviewedCustomTests {

    private static let notReviewed = IngestCopy.customExerciseNotReviewed.message
    private static let needsWeight = IngestCopy.customExerciseNeedsWeight.message

    private static func template(
        _ type: String, _ main: HevyMuscleGroup?, _ others: [HevyMuscleGroup] = [], isCustom: Bool = true
    ) -> HevyExerciseTemplate {
        HevyExerciseTemplate(id: "no-row", title: "Mine", type: type, primaryMuscleGroup: main,
                             secondaryMuscleGroups: others, isCustom: isCustom)
    }

    private static func adapted(_ template: HevyExerciseTemplate, _ sets: [HevySet]) -> AdaptedWorkout {
        WorkoutAdapter.adapt(
            workout: HevyWorkout(id: "w", exercises: [HevyExercise(title: "Mine", exerciseTemplateID: "no-row", sets: sets)]),
            templates: ["no-row": template],
            configuration: BodyweightConfiguration(bodyMassKilograms: 80),
            lifting: ScoringVersion.v8.lifting
        )
    }

    struct Unloaded: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let type: String
        let main: HevyMuscleGroup
        var others: [HevyMuscleGroup] = []
        let set: HevySet
    }

    @Test("Mobility, home cardio and every other unloaded kind of work score nothing, and say why", arguments: [
        Unloaded(testDescription: "Hamstring stretch", type: "duration", main: .hamstrings,
                 set: HevySet(type: .normal, durationSeconds: 30)),
        Unloaded(testDescription: "Ankle circles", type: "reps_only", main: .calves, set: HevySet(type: .normal, reps: 20)),
        Unloaded(testDescription: "Evening yoga", type: "duration", main: .fullBody, others: [.hamstrings],
                 set: HevySet(type: .normal, durationSeconds: 2_700)),
        Unloaded(testDescription: "Home bike", type: "duration", main: .cardio, others: [.quadriceps],
                 set: HevySet(type: .normal, durationSeconds: 2_700)),
        Unloaded(testDescription: "A timed hold with a weight on it", type: "duration", main: .abdominals,
                 set: HevySet(type: .normal, weightKg: 20, durationSeconds: 60)),
        Unloaded(testDescription: "Reps only with a weight on it", type: "reps_only", main: .chest,
                 set: HevySet(type: .normal, weightKg: 20, reps: 10)),
        Unloaded(testDescription: "Bodyweight reps", type: "bodyweight_reps", main: .chest, set: HevySet(type: .normal, reps: 10)),
        Unloaded(testDescription: "Assisted", type: "bodyweight_assisted", main: .lats,
                 set: HevySet(type: .normal, weightKg: 20, reps: 10)),
        Unloaded(testDescription: "Weight over a distance", type: "short_distance_weight", main: .forearms,
                 set: HevySet(type: .normal, weightKg: 40, reps: 10, distanceMeters: 20)),
        Unloaded(testDescription: "Distance and time", type: "distance_duration", main: .quadriceps,
                 set: HevySet(type: .normal, distanceMeters: 5_000, durationSeconds: 1_500))
    ])
    func unloadedWorkWaits(_ work: Unloaded) {
        let result = Self.adapted(Self.template(work.type, work.main, work.others), [work.set])
        #expect(result.exercises.isEmpty)
        #expect(result.skipped.map(\.reason) == [Self.notReviewed])
        #expect(result.skipped.map(\.sourceSetIndex) == [nil])
    }

    @Test("Loaded work scores from Hevy's own tags: the main muscle in full, the others at 33 per cent")
    func loadedWorkScores() throws {
        for (type, load) in [("weight_reps", 60.0), ("bodyweight_weighted", 140)] {
            let result = Self.adapted(Self.template(type, .upperBack, [.biceps, .neck]), [HevySet(type: .normal, weightKg: 60, reps: 8)])
            let exercise = try #require(result.exercises.first, "\(type)")
            #expect(exercise.attribution == [.init(skill: .back, share: 1), .init(skill: .biceps, share: 0.33)], "\(type)")
            #expect(exercise.sets.map(\.weightKilograms) == [load], "\(type)")
            #expect(result.skipped.isEmpty, "\(type)")
        }
    }

    @Test("Of one exercise's sets, only those with a weight above zero score")
    func onlyWeightedSetsScore() {
        for type in ["weight_reps", "bodyweight_weighted"] {
            let result = Self.adapted(Self.template(type, .chest), [
                HevySet(type: .normal, reps: 8), HevySet(type: .normal, weightKg: 20, reps: 8), HevySet(type: .normal, weightKg: 0, reps: 8)
            ])
            #expect(result.setSourcesByExerciseID == ["no-row": [.init(sourceExerciseIndex: 0, sourceSetIndex: 1)]], "\(type)")
            #expect(result.skipped.map(\.sourceSetIndex) == [0, 2], "\(type)")
            #expect(result.skipped.map(\.reason) == [Self.needsWeight, Self.needsWeight], "\(type)")
        }
    }

    @Test("A main muscle with no skill scores nothing, whatever the others are",
          arguments: [HevyMuscleGroup.cardio, .fullBody, .other, .neck, .abductors, .adductors, .unknown("spleen"), nil])
    func mainMuscleMustScore(_ main: HevyMuscleGroup?) {
        let result = Self.adapted(Self.template("weight_reps", main, [.glutes]), [HevySet(type: .normal, weightKg: 60, reps: 8)])
        #expect(result.exercises.isEmpty)
        #expect(result.skipped.map(\.reason) == [Self.notReviewed])
    }

    @Test("A row in the authored table settles it, whatever Hevy says the exercise is")
    func aRowDecides() {
        let reviewed = ExerciseAttributionTable(document: ContentDocument(attribution: [ExerciseAttributionRow(
            templateID: "no-row", title: "Mine", movementKey: "mine", basis: "anatomy", confidence: "low")]))
        for type in ["duration", "reps_only", "bodyweight_weighted", "weight_reps"] {
            let template = Self.template(type, .fullBody)
            #expect(template.scoring(under: ScoringVersion.v8.lifting, table: reviewed) == .everySet, "\(type)")
            #expect(template.scoring(under: ScoringVersion.v8.lifting) == .nothing(.customExerciseNotReviewed), "\(type)")
            #expect(template.scoring(under: ScoringVersion.v7.lifting, table: reviewed) == .nothing(.customExerciseNotScored), "\(type)")
        }
        let unsaid = HevyExerciseTemplate(id: "no-row", title: "Mine", type: "weight_reps", primaryMuscleGroup: .chest)
        #expect(unsaid.scoring(under: ScoringVersion.v8.lifting, table: reviewed) == .nothing(.customTemplateFlagMissing))
    }

    @Test("Hevy's own exercise with no row still scores from its tags, weighted or not")
    func builtInsKeepTheFallback() {
        let result = Self.adapted(Self.template("reps_only", .fullBody, [.quadriceps], isCustom: false), [HevySet(type: .normal, reps: 8)])
        #expect(result.exercises.map(\.attribution) == [[.init(skill: .quads, share: 0.33)]])
        #expect(result.exercises.first?.sets.map(\.weightKilograms) == [80])
    }
}
