import Foundation
import IronroadCore
import Testing

@testable import HevyKit

/// The thirteen custom templates on the owner's own account, as captured in
/// `qa/fixtures/exercise-templates.json`, under each scoring version. Seven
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
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("qa/fixtures/exercise-templates.json")

    /// A checkout without `qa/fixtures` (the Dockerfile's build stage) skips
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
        #expect(tagged(isCustom: true) == ["barbell": []])
        #expect(tagged(isCustom: false) == ["barbell": ["mine"]])
    }
}
