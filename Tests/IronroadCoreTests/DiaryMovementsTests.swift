import Foundation
import Testing

@testable import IronroadCore

/// Every diary movement pinned against the captured Hevy library, so a
/// matcher that looks right in isolation cannot silently match nothing (the
/// strength standards' deadlift expected a lower-back primary muscle while
/// Hevy files "Deadlift (Barbell)" under glutes).
@Suite("Diary movements")
struct DiaryMovementsTests {

    private struct Template: Decodable {
        let title: String
        let type: String
        let primaryMuscleGroup: String
        let isCustom: Bool

        enum CodingKeys: String, CodingKey {
            case title, type
            case primaryMuscleGroup = "primary_muscle_group"
            case isCustom = "is_custom"
        }
    }

    private static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // IronroadCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repository root
        .appendingPathComponent("qa/fixtures/exercise-templates.json", isDirectory: false)

    private func library() throws -> [Template] {
        try #require(FileManager.default.fileExists(atPath: Self.fixtureURL.path),
                     "qa/fixtures/exercise-templates.json is not present in this checkout")
        return try JSONDecoder().decode([Template].self, from: Data(contentsOf: Self.fixtureURL))
    }

    private func accepted(by matcher: DiaryLiftMatcher, in templates: [Template]) -> Set<String> {
        Set(templates.filter {
            matcher.matches(title: $0.title, type: $0.type,
                            primaryMuscleGroup: $0.primaryMuscleGroup, isCustom: $0.isCustom)
        }.map(\.title))
    }

    @Test("The captured library is the 451 built-in templates plus custom ones")
    func libraryShape() throws {
        let templates = try library()
        #expect(templates.filter { !$0.isCustom }.count == 451)
    }

    @Test("Each named movement accepts exactly its real Hevy titles", arguments: [
        (DiaryMovements.bench, ["Bench Press (Barbell)", "Bench Press - Wide Grip (Barbell)",
                                "Feet Up Bench Press (Barbell)"]),
        (DiaryMovements.squat, ["Squat (Barbell)", "Sumo Squat (Barbell)"]),
        (DiaryMovements.deadlift, ["Deadlift (Barbell)"]),
        (DiaryMovements.overheadPress, ["Overhead Press (Barbell)", "Standing Military Press (Barbell)"]),
        (DiaryMovements.dumbbellBench, ["Bench Press (Dumbbell)"]),
        (DiaryMovements.dumbbellPress, ["Arnold Press (Dumbbell)", "Overhead Press (Dumbbell)",
                                        "Seated Overhead Press (Dumbbell)", "Shoulder Press (Dumbbell)"]),
        (DiaryMovements.dumbbellRow, ["Bent Over Row (Dumbbell)", "Chest Supported Incline Row (Dumbbell)",
                                      "Dumbbell Row", "Seal Row (Dumbbell)"]),
        (DiaryMovements.singleLegLoaded, ["Bulgarian Split Squat (Dumbbell)", "Curtsy Lunge (Dumbbell)",
                                          "Dumbbell Step Up", "Lunge (Dumbbell)", "Reverse Lunge (Dumbbell)",
                                          "Split Squat (Dumbbell)"]),
        (DiaryMovements.pullUpStrict, ["Pull Up", "Ring Pull Up", "Sternum Pull up (Gironda)", "Wide Pull Up"]),
        (DiaryMovements.pullOrChinStrict, ["Chin Up", "Pull Up", "Ring Pull Up", "Sternum Pull up (Gironda)",
                                           "Wide Pull Up"]),
        (DiaryMovements.pushUp, ["Clap Push Ups", "Decline Push Up", "Diamond Push Up", "One Arm Push Up",
                                 "Push Up", "Push Up - Close Grip", "Ring Push Up"]),
        (DiaryMovements.dip, ["Chest Dip", "Ring Dips", "Triceps Dip"]),
        (DiaryMovements.weightedPullOrChin, ["Chin Up (Weighted)", "Pull Up (Weighted)"]),
        (DiaryMovements.weightedDip, ["Chest Dip (Weighted)", "Triceps Dip (Weighted)"]),
        (DiaryMovements.pistol, ["Pistol Squat"]),
        (DiaryMovements.muscleUp, ["Muscle Up"]),
        (DiaryMovements.handstandHold, ["Handstand Hold"]),
        (DiaryMovements.lSit, ["L-Sit Hold"]),
        (DiaryMovements.frontLever, ["Front Lever Hold"]),
        (DiaryMovements.deadHang, ["Dead Hang"])
    ])
    func exactMembers(matcher: DiaryLiftMatcher, expected: [String]) throws {
        #expect(accepted(by: matcher, in: try library()) == Set(expected), "\(matcher.id)")
    }

    @Test("The broad movements are broad, and keep their edges")
    func broadMovements() throws {
        let templates = try library()
        let barbell = accepted(by: DiaryMovements.barbellAny, in: templates)
        #expect(barbell.count >= 40)
        #expect(barbell.contains("Bench Press (Barbell)"))
        #expect(barbell.contains("Front Squat"))
        #expect(barbell.contains("Power Clean"))
        #expect(barbell.contains("Rack Pull"))
        #expect(!barbell.contains("Bench Press (Dumbbell)"))
        #expect(!barbell.contains("Bench Press (Smith Machine)"))

        let dumbbell = accepted(by: DiaryMovements.dumbbellAny, in: templates)
        #expect(dumbbell.count >= 50)
        #expect(dumbbell.contains("Dumbbell Row"))
        #expect(dumbbell.contains("Curtsy Lunge (Dumbbell)"))
        // F3 ruling: "Goblet Squat" carries no "(Dumbbell)" tag but is the
        // dumbbell version; "Kettlebell Goblet Squat" is a separate title.
        #expect(dumbbell.contains("Goblet Squat"))
        #expect(!dumbbell.contains("Kettlebell Goblet Squat"))
        #expect(!dumbbell.contains("Bench Press (Barbell)"))

        let unilateral = accepted(by: DiaryMovements.unilateral, in: templates)
        #expect(unilateral.count >= 25)
        #expect(unilateral.contains("Walking Lunge"))
        #expect(unilateral.contains("Single Arm Cable Row"))
        #expect(unilateral.contains("Pistol Squat"))
        #expect(!unilateral.contains("Assisted Pistol Squats"))
        #expect(!unilateral.contains("Bench Press (Dumbbell)"))

        let bodyweight = accepted(by: DiaryMovements.bodyweightAny, in: templates)
        #expect(bodyweight.count >= 60)
        #expect(bodyweight.contains("Push Up"))
        #expect(bodyweight.contains("Burpee"))
        #expect(bodyweight.contains("Pull Up (Weighted)"))
        #expect(!bodyweight.contains("Plank"))
        #expect(!bodyweight.contains("Pull Up (Assisted)"))
        // F8 ruling (product record, *Calisthenics*): assisted, band,
        // negative and kipping versions never count, and neither do bench
        // dips or kneeling push-ups.
        #expect(!bodyweight.contains("Assisted Pistol Squats"))
        #expect(!bodyweight.contains("Kipping Pull Up"))
        #expect(!bodyweight.contains("Negative Pull Up"))
        #expect(!bodyweight.contains("Bench Dip"))
        #expect(!bodyweight.contains("Kneeling Push Up"))
        #expect(!bodyweight.contains("Band Pullaparts"))
    }

    @Test("Every fixture title any matcher accepts gives a summary that passes the diaries record tier")
    func everyAcceptedTitlePassesRecordTier() throws {
        // F2: an evidence summary quotes the library title verbatim, so a
        // title such as "Bulgarian Split Squat (Dumbbell)" must not leave a
        // banned word (the tokeniser reads "split" as a schedule word)
        // baked into a permanently stored string.
        for template in try library() {
            let isAccepted = DiaryMovements.all.contains {
                $0.matches(title: template.title, type: template.type,
                          primaryMuscleGroup: template.primaryMuscleGroup, isCustom: template.isCustom)
            }
            guard isAccepted else { continue }

            let set: DiarySetEvidence
            switch template.type {
            case "duration":
                set = representativeSet(template, seconds: 30)
            case "reps_only", "bodyweight_reps":
                set = representativeSet(template, reps: 8)
            default:
                set = representativeSet(template, kg: 20, reps: 8)
            }
            let summary = DiaryJudge.summary(of: set)
            #expect(DisplayCopyPolicy.violations(in: summary, context: "diaries").isEmpty,
                   "\(template.title) (\(template.type)): \(summary)")
        }
    }

    private func representativeSet(
        _ template: Template, kg: Double? = nil, reps: Double? = nil, seconds: Double? = nil
    ) -> DiarySetEvidence {
        DiarySetEvidence(
            workoutID: "w", startedAt: nil, occurredAt: Date(timeIntervalSince1970: 0),
            exerciseIndex: 0, setIndex: 0, templateID: nil, title: template.title,
            templateType: template.type, primaryMuscleGroup: template.primaryMuscleGroup,
            isCustom: false, setType: "normal", weightKilograms: kg, repetitions: reps,
            durationSeconds: seconds, distanceMetres: nil)
    }

    @Test("Custom templates never match, whatever their title")
    func customNeverMatches() {
        for matcher in DiaryMovements.all {
            #expect(!matcher.matches(title: "Bench Press (Barbell)", type: "weight_reps",
                                     primaryMuscleGroup: "chest", isCustom: true))
        }
    }

    @Test("A set whose template is missing from the cache matches nothing")
    func missingTemplateType() {
        for matcher in DiaryMovements.all {
            #expect(!matcher.matches(title: "Push Up", type: nil, primaryMuscleGroup: nil, isCustom: false))
        }
    }

    @Test("Every movement id is unique")
    func uniqueIDs() {
        #expect(Set(DiaryMovements.all.map(\.id)).count == DiaryMovements.all.count)
    }
}
