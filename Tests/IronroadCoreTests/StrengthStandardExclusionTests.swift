import Foundation
import Testing

@testable import IronroadCore

/// Audit F48: a standard with only dumbbell sets says they do not count,
/// instead of the same "No assessed lift yet" as a standard nobody tried.
@Suite("Strength standard exclusions")
struct StrengthStandardExclusionTests {
    private static let day = Date(timeIntervalSince1970: 1_700_000_000)

    private func standard(_ id: String) throws -> StrengthStandardDefinition {
        try #require(StrengthStandardsRegistry.standards.first { $0.id == id })
    }

    private let library: [(id: String, title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool)] = [
        ("t-bb", "Bench Press (Barbell)", "weight_reps", "chest", false),
        ("t-db", "Bench Press (Dumbbell)", "weight_reps", "chest", false),
        ("t-smith", "Bench Press (Smith Machine)", "weight_reps", "chest", false),
        ("t-incline-db", "Incline Bench Press (Dumbbell)", "weight_reps", "chest", false),
        ("t-custom", "Bench Press (Dumbbell)", "weight_reps", "chest", true)
    ]

    private func set(
        _ index: Int, template: String = "t-db", type: String = "normal", repetitions: Double? = 8
    ) -> StrengthStandardObservation {
        StrengthStandardObservation(
            workoutID: "w1", endedAt: Self.day, exerciseIndex: 0, setIndex: index,
            templateID: template, templateTitle: "Bench Press (Dumbbell)",
            weightKilograms: 30, repetitions: repetitions, setType: type
        )
    }

    @Test("The bench's near misses are the same movement on other equipment, never the barbell itself")
    func benchNearMissTemplates() throws {
        let bench = try standard("bench-press")
        let matched = StrengthStandards.templateIDs(for: bench, templates: library)
        #expect(matched == ["t-bb"])
        let nearMiss = StrengthStandards.nearMissTemplateIDs(for: bench, templates: library, excluding: matched)
        // The incline is a different movement and the custom entry is not
        // Hevy's library, so neither is offered as "almost counted".
        #expect(nearMiss == ["t-db", "t-smith"])
    }

    @Test("A barbell variant is never called the wrong equipment, even when the standard leaves it out")
    func barbellVariantsAreNoNearMiss() throws {
        let squat = try standard("squat")
        let templates: [(id: String, title: String, type: String?, primaryMuscleGroup: String?, isCustom: Bool)] = [
            ("s-ohs", "Overhead Squat (Barbell)", "weight_reps", "quadriceps", false),
            ("s-smith", "Squat (Smith Machine)", "weight_reps", "quadriceps", false),
            ("s-db", "Squat (Dumbbell)", "weight_reps", "quadriceps", false)
        ]
        // Nothing excluded up front: the near-miss rule alone keeps the
        // barbell overhead squat out.
        let nearMiss = StrengthStandards.nearMissTemplateIDs(for: squat, templates: templates, excluding: [])
        #expect(nearMiss == ["s-smith", "s-db"])
    }

    @Test("A dumbbell-bench fixture produces exclusion copy")
    func dumbbellBenchProducesExclusionCopy() throws {
        let bench = try standard("bench-press")
        let payload = StrengthStandards.evaluate(
            bench,
            observations: [],
            matchedTemplateIDs: ["t-bb"],
            nearMissObservations: [
                set(0, type: "warmup"), set(1), set(2), set(3, repetitions: nil), set(4)
            ],
            bodyMass: { _ in BodyMassReading(kilograms: 80, measuredAt: nil, source: .configured) }
        )
        #expect(payload.bestLift == nil)
        #expect(!payload.achieved)
        #expect(payload.progress == 0)
        #expect(payload.excludedSetCount == 3)
        #expect(payload.exclusionReason == StrengthStandardExclusionReason.barbellOnly.rawValue)
        let copy = try #require(payload.exclusionText)
        #expect(copy == "3 sets on dumbbells, machines or cables don't count: this standard needs a barbell.")
        #expect(payload.noAssessedLiftText == "No barbell lift yet")
    }

    @Test("With nothing excluded the copy stays as it was")
    func nothingExcluded() throws {
        let payload = StrengthStandards.evaluate(
            try standard("bench-press"), observations: [], matchedTemplateIDs: [],
            bodyMass: { _ in nil }
        )
        #expect(payload.excludedSetCount == 0)
        #expect(payload.exclusionReason == nil)
        #expect(payload.exclusionText == nil)
        #expect(payload.noAssessedLiftText == "No assessed lift yet")
    }

    @Test("The pull-up standard has no equipment exclusion to report")
    func pullUpHasNoNearMiss() throws {
        let payload = StrengthStandards.evaluate(
            try standard("pull-up"), observations: [], bodyMass: { _ in nil }
        )
        #expect(payload.excludedSetCount == nil)
        #expect(payload.exclusionText == nil)
    }

    @Test("Every barbell standard explains excluded equipment")
    func everyBarbellStandardHasANearMiss() {
        for standard in StrengthStandardsRegistry.standards where standard.matcher.allOf.contains("barbell") {
            #expect(standard.nearMiss?.reason == .barbellOnly, "\(standard.id)")
        }
    }

    @Test("An older server's report decodes without the new fields, and the copy is unchanged")
    func olderServerDecodes() throws {
        let json = #"""
        {"id":"bench-press","title":"Bodyweight bench","skill":"chest","requirement":"1.0 × body mass",
         "ratio":1,"achieved":false,"verified":true,"awarded":false,"progress":0,
         "matchedTemplateIDs":[]}
        """#
        let payload = try JSONDecoder().decode(StrengthStandardPayload.self, from: Data(json.utf8))
        #expect(payload.excludedSetCount == nil)
        #expect(payload.exclusionText == nil)
        #expect(payload.noAssessedLiftText == "No assessed lift yet")
    }

    @Test("A reason this build does not know is ignored, not a decode failure")
    func unknownReasonIsIgnored() throws {
        let json = #"""
        {"id":"bench-press","title":"Bodyweight bench","skill":"chest","requirement":"1.0 × body mass",
         "ratio":1,"achieved":false,"verified":true,"awarded":false,"progress":0,
         "matchedTemplateIDs":[],"excludedSetCount":2,"exclusionReason":"somethingNew"}
        """#
        let payload = try JSONDecoder().decode(StrengthStandardPayload.self, from: Data(json.utf8))
        #expect(payload.excludedSetCount == 2)
        #expect(payload.exclusionText == nil)
    }

    @Test("Exclusion copy passes the record vocabulary policy")
    func exclusionCopyPassesPolicy() {
        for reason in StrengthStandardExclusionReason.allCases {
            for count in [1, 2] {
                let text = StrengthStandardPayload.exclusionText(count: count, reason: reason)
                #expect(DisplayCopyPolicy.violations(in: text, context: "strengthStandards").isEmpty, "\(text)")
            }
        }
    }
}
