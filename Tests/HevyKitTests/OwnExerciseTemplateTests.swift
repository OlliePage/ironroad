import IronroadCore
import Testing

@testable import HevyKit

/// An exercise the player made, in the shape scoring reads.
struct OwnExerciseTemplateTests {
    private static func shares(_ main: Skill, _ others: [Skill] = []) -> [Skill: Double] {
        let split = MuscleGroupAttribution.attribution(for: OwnExercise(name: "Mine", main: main, others: others, counted: .time).template)
        #expect(split.unmapped == [])
        return Dictionary(uniqueKeysWithValues: split.shares.map { ($0.skill, $0.share) })
    }

    @Test("Each muscle that can be chosen is paid in full as the main one", arguments: Skill.lifting)
    func everyMuscleComesBack(_ skill: Skill) {
        #expect(Self.shares(skill) == [skill: 1])
    }

    @Test("The others are paid a third each")
    func others() {
        #expect(Self.shares(.core, [.back, .biceps]) == [.core: 1, .back: 0.33, .biceps: 0.33])
    }

    @Test("Every set of it scores, whatever it is counted in", arguments: [
        (.weightAndRepetitions, .weighted), (.repetitions, .bodyweight), (.time, .timed),
    ] as [(OwnExercise.Counted, LiftEntryKind)])
    func everySetScores(counted: OwnExercise.Counted, kind: LiftEntryKind) {
        let template = OwnExercise(name: "Mine", main: .core, counted: counted).template
        #expect(template.scoring(under: ScoringVersion.v9.lifting) == .everySet)
        #expect(HevyExerciseType(rawValue: template.type).entryKind == kind && counted.entryKind == kind)
    }

    @Test("A name is no kit: it takes no Barbell's tag, and offers no plates")
    func noKit() {
        let named = OwnExercise(name: "Bench Press (Barbell)", main: .chest, counted: .weightAndRepetitions)
        #expect(EquipmentExerciseTags.taggedExerciseIDs(templatesByID: [named.id: named.template]) == ["barbell": [], "any_barbell": []])
        #expect(LiftKit.of(templateID: named.id, title: named.name, mark: "BB", entryKind: .weighted) == .clear)
    }
}
