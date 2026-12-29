import Foundation
import Testing
@testable import IronroadCore

@Suite("Strength standards inside diaries")
struct StrengthDiaryIntegrationTests {
    private let taskIDs = [
        "barbell.medium.standard-bench-100pc", "barbell.medium.standard-squat-150pc",
        "barbell.hard.standard-deadlift-200pc", "barbell.elite.standard-overhead-100pc",
        "calisthenics.hard.standard-pull-ups-10"
    ]

    @Test("the five standards are tasks in their selected tiers")
    func standardsAreTasks() throws {
        let tasks = try taskIDs.map { try #require(DiaryCatalogue.builtIn.task($0)) }
        #expect(tasks.map(\.tier) == [.medium, .medium, .hard, .elite, .hard])
        #expect(tasks.map(\.diary.rawValue) == ["barbell", "barbell", "barbell", "barbell", "calisthenics"])
    }

    @Test("strict diary movements accept exactly the standard's captured variants despite renamed titles")
    func capturedVariantParity() throws {
        let library = CanonicalLiftMovements.entries.map {
            (id: $0.templateID, title: "Renamed exercise", type: Optional("weight_reps"), primaryMuscleGroup: Optional("chest"), isCustom: false)
        }
        for standard in StrengthStandardsRegistry.standards {
            let matcher = try #require(DiaryCatalogue.builtIn.movements["standard-\(standard.id)"])
            for type in ["weight_reps", "bodyweight_reps", "reps_only", "bodyweight_assisted"] {
                for muscle in ["chest", "shoulders", "quadriceps", "glutes", "lats", "upper_back"] {
                    let templates = library.map { (id: $0.id, title: $0.title, type: Optional(type), primaryMuscleGroup: Optional(muscle), isCustom: false) }
                    let expected = StrengthStandards.templateIDs(for: standard, templates: templates)
                    let actual = Set(templates.filter {
                        matcher.matches(evidence(templateID: $0.id, title: $0.title, type: type, muscle: muscle))
                    }.map(\.id))
                    #expect(actual == expected, "\(standard.id) \(type) \(muscle)")
                }
            }
        }
    }

    @Test("counts-towards uses the same captured standard identity as completion")
    func advancementUsesCapturedIdentity() throws {
        let task = try #require(DiaryCatalogue.builtIn.task(taskIDs[0]))
        let bench = try #require(CanonicalLiftMovements.entries.first { $0.capturedTitle == "Bench Press (Barbell)" })
        let library = [DiaryLibraryTemplate(id: bench.templateID, title: "Renamed", type: "weight_reps", primaryMuscleGroup: "chest", isCustom: false)]
        let result = DiaryAdvancement.templateIDs(tasks: [task], standings: [.init(taskID: task.id, completion: nil, progress: nil)], struckTaskIDs: [], library: library)
        #expect(result[task.id] == [bench.templateID])
    }

    @Test("a declared estimate rep limit validates and survives JSON roundtrip")
    func declaredEstimateLimit() throws {
        var document = ContentDocument(
            diaries: [DiaryRow(id: "test", position: 1, name: "Test", motto: "Keep moving.", icon: "barbell")],
            movements: [MovementRow(id: "press", types: "weight_reps", allOf: "bench press|barbell")],
            tasks: [DiaryTaskRow(id: "test.medium.press", diaryID: "test", tier: "medium", position: 1,
                                text: "Reach your body mass.", checkKind: "estimated_max_with_rep_limit",
                                movement: "press", repetitions: 10, bodyMassRatio: 1)])
        #expect(ContentChecker.problems(in: document).isEmpty)
        let decoded = try JSONDecoder().decode(ContentDocument.self, from: JSONEncoder().encode(document))
        #expect(decoded == document)
        document.tasks[0].repetitions = 1
        #expect(!ContentChecker.problems(in: document).isEmpty)
        document.tasks[0].repetitions = nil
        #expect(!ContentChecker.problems(in: document).isEmpty)
    }

    private func evidence(templateID: String? = nil, title: String = "Bench Press (Barbell)", type: String = "weight_reps",
                          muscle: String = "chest", kg: Double? = 80, reps: Double = 2, custom: Bool = false,
                          setType: String = "normal") -> DiarySetEvidence {
        DiarySetEvidence(workoutID: "w", startedAt: nil, occurredAt: Date(timeIntervalSince1970: 100),
                         exerciseIndex: 0, setIndex: 0, templateID: templateID, title: title, templateType: type,
                         primaryMuscleGroup: muscle, isCustom: custom, setType: setType, weightKilograms: kg,
                         repetitions: reps, durationSeconds: nil, distanceMetres: nil)
    }

    private func standing(_ task: DiaryTask, _ set: DiarySetEvidence, verified: Bool = true) -> DiaryStanding {
        let mass: BodyMassReading? = verified ? BodyMassReading(kilograms: 80, measuredAt: nil, source: .configured) : nil
        return DiaryJudge.evaluate(DiaryEvidence(sets: [set], bodyMass: { _ in mass }, now: Date(timeIntervalSince1970: 200)), tasks: [task])[0]
    }

    @Test("new estimated standards use 2 through 10 reps while old diary tasks keep 12")
    func estimateWindow() throws {
        let task = try #require(DiaryCatalogue.builtIn.task(taskIDs[0]))
        for reps in [2.0, 10] { #expect(standing(task, evidence(kg: 80, reps: reps)).completion != nil) }
        for reps in [1.0, 11, 12] { #expect(standing(task, evidence(kg: 80, reps: reps)).completion == nil) }
        let old = DiaryTask("old", "barbell", .hard, "Existing estimate", .estimatedMax(try #require(DiaryCatalogue.builtIn.movements["bench"]), bodyMassRatio: 1))
        #expect(standing(old, evidence(kg: 80, reps: 12)).completion != nil)
        #expect(standing(task, evidence(kg: 1, reps: 10)).completion == nil)
        #expect(standing(task, evidence(), verified: false).completion == nil)
        #expect(standing(task, evidence(custom: true)).completion == nil)
        #expect(standing(task, evidence(setType: "warmup")).completion == nil)
    }

    @Test("each new barbell standard uses its selected body-mass ratio")
    func ratioThresholds() throws {
        for (index, title, muscle, ratio) in [
            (0, "Bench Press (Barbell)", "chest", 1.0),
            (1, "Squat (Barbell)", "quadriceps", 1.5),
            (2, "Deadlift (Barbell)", "glutes", 2.0),
            (3, "Overhead Press (Barbell)", "shoulders", 1.0)
        ] {
            let task = try #require(DiaryCatalogue.builtIn.task(taskIDs[index]))
            // Ten reps at 3/4 of the target load have exactly that Epley estimate.
            let boundary = 80 * ratio * 0.75
            #expect(standing(task, evidence(title: title, muscle: muscle, kg: boundary, reps: 10)).completion != nil)
            #expect(standing(task, evidence(title: title, muscle: muscle, kg: boundary - 0.1, reps: 10)).completion == nil)
        }
    }

    @Test("ten strict pull-ups reject loaded, assisted and variant sets")
    func strictPullups() throws {
        let task = try #require(DiaryCatalogue.builtIn.task(taskIDs[4]))
        let good = evidence(title: "Pull Up", type: "bodyweight_reps", muscle: "lats", kg: nil, reps: 10)
        #expect(standing(task, good).completion != nil)
        #expect(standing(task, evidence(title: "Pull Up", type: "bodyweight_reps", muscle: "lats", kg: 0, reps: 10)).completion != nil)
        for weight in [-5.0, Double.nan, Double.infinity] {
            #expect(standing(task, evidence(title: "Pull Up", type: "bodyweight_reps", muscle: "lats", kg: weight, reps: 10)).completion == nil)
        }
        #expect(standing(task, evidence(title: "Pull Up", type: "bodyweight_reps", muscle: "lats", kg: 5, reps: 10)).completion == nil)
        for title in ["Assisted Pull Up", "Weighted Pull Up", "Kipping Pull Up", "Wide Pull Up", "Ring Pull Up", "Sternum Pull Up", "Chin Up"] {
            #expect(standing(task, evidence(title: title, type: "bodyweight_reps", muscle: "lats", kg: nil, reps: 10)).completion == nil)
        }
        #expect(standing(task, evidence(title: "Pull Up", type: "bodyweight_reps", muscle: "lats", kg: nil, reps: 9)).completion == nil)
    }
}
