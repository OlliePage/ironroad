import Foundation
import Testing
@testable import IronroadCore

@Suite("Lift movement grouping")
struct LiftMovementTests {
    @Test("A known equipment suffix is stripped and becomes the mark")
    func equipmentSuffix() {
        let barbell = LiftMovement.parse(title: "Bench Press (Barbell)", templateType: "weight_reps")
        let dumbbell = LiftMovement.parse(title: "Bench Press (Dumbbell)", templateType: "weight_reps")
        let smith = LiftMovement.parse(title: "Bench Press (Smith Machine)", templateType: "weight_reps")
        #expect(barbell == LiftMovement(name: "Bench Press", key: "bench press", mark: "BB"))
        #expect(dumbbell.key == barbell.key)
        #expect(dumbbell.mark == "DB")
        #expect(smith.mark == "SM")
    }

    @Test("A parenthetical that is not equipment stays in the name")
    func nonEquipmentSuffix() {
        let svend = LiftMovement.parse(title: "Plate Squeeze (Svend Press)", templateType: "weight_reps")
        #expect(svend.name == "Plate Squeeze (Svend Press)")
        #expect(svend.mark == nil)
    }

    @Test("A bodyweight template with no suffix is marked BW; a loaded one has no mark")
    func noSuffix() {
        #expect(LiftMovement.parse(title: "Push Up", templateType: "bodyweight_reps").mark == "BW")
        #expect(LiftMovement.parse(title: "Push Up", templateType: "bodyweight_assisted_reps").mark == "BW")
        #expect(LiftMovement.parse(title: "Deadlift", templateType: "weight_reps").mark == nil)
    }

    @Test("Case and spacing differences share a key")
    func keyNormalisation() {
        let a = LiftMovement.parse(title: "Lat  Pulldown (cable)", templateType: nil)
        let b = LiftMovement.parse(title: "Lat Pulldown (Cable)", templateType: nil)
        #expect(a.key == b.key)
        #expect(a.mark == "CB")
    }

    @Test("Every fixture template parses to a non-empty name and key")
    func fixtureCoverage() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tools/qa/fixtures/exercise-templates.json")
        struct Template: Decodable { let title: String; let type: String? }
        let templates = try JSONDecoder().decode([Template].self, from: Data(contentsOf: url))
        #expect(templates.count >= 400)
        for template in templates {
            let movement = LiftMovement.parse(title: template.title, templateType: template.type)
            #expect(!movement.name.isEmpty, "\(template.title)")
            #expect(!movement.key.isEmpty, "\(template.title)")
        }
    }
}
