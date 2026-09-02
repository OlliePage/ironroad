import Testing

@testable import HevyKit

private let bodyweightConfiguration = BodyweightConfiguration(bodyMassKilograms: 80)

@Suite("Hevy exercise types")
struct HevyExerciseTypeTests {

    @Test("Known type strings map to their semantic case", arguments: [
        ("weight_reps", HevyExerciseType.weightAndReps),
        ("short_distance_weight", .weightAndReps),
        ("reps_only", .bodyweightReps),
        ("bodyweight_reps", .bodyweightReps),
        ("bodyweight_weighted", .weightedBodyweight),
        ("bodyweight_assisted", .assistedBodyweight),
        ("duration", .timeOrDistance),
        ("distance_duration", .timeOrDistance),
        ("steps_duration", .timeOrDistance),
        ("floors_duration", .timeOrDistance)
    ])
    func knownTypes(raw: String, expected: HevyExerciseType) {
        #expect(HevyExerciseType(rawValue: raw) == expected)
    }

    @Test("An unfamiliar type keeps its raw string rather than defaulting")
    func unknownType() {
        #expect(HevyExerciseType(rawValue: "isometric_hold") == .unrecognised("isometric_hold"))
        #expect(HevyExerciseType(rawValue: nil) == .unrecognised(""))
    }

    @Test("Unobserved reversed bodyweight aliases are not guessed at")
    func unobservedBodyweightAliases() {
        #expect(
            HevyExerciseType(rawValue: "weighted_bodyweight")
                == .unrecognised("weighted_bodyweight")
        )
        #expect(
            HevyExerciseType(rawValue: "assisted_bodyweight")
                == .unrecognised("assisted_bodyweight")
        )
    }

    @Test("A loaded exercise uses the logged weight")
    func loadedExercise() {
        #expect(
            resolveLoad(
                type: .weightAndReps,
                setWeightKilograms: 100,
                configuration: bodyweightConfiguration
            ) == .load(100)
        )
    }

    @Test("A loaded exercise with no weight cannot be scored")
    func loadedExerciseMissingWeight() {
        guard case .unscorable = resolveLoad(
            type: .weightAndReps,
            setWeightKilograms: nil,
            configuration: bodyweightConfiguration
        ) else {
            Issue.record("Expected .unscorable")
            return
        }
    }

    @Test("A bodyweight exercise is scored against configured body mass")
    func bodyweightExercise() {
        #expect(
            resolveLoad(
                type: .bodyweightReps,
                setWeightKilograms: nil,
                configuration: bodyweightConfiguration
            ) == .load(80)
        )
    }

    @Test("Added weight is added to body mass")
    func weightedBodyweight() {
        #expect(
            resolveLoad(
                type: .weightedBodyweight,
                setWeightKilograms: 20,
                configuration: bodyweightConfiguration
            ) == .load(100)
        )
        #expect(
            resolveLoad(
                type: .weightedBodyweight,
                setWeightKilograms: nil,
                configuration: bodyweightConfiguration
            ) == .load(80)
        )
    }

    @Test("Assistance is subtracted from body mass")
    func assistedBodyweight() {
        #expect(
            resolveLoad(
                type: .assistedBodyweight,
                setWeightKilograms: 30,
                configuration: bodyweightConfiguration
            ) == .load(50)
        )
    }

    @Test("Assistance at or beyond body mass is unscorable, not zero or negative")
    func overAssisted() {
        for assistance in [80.0, 90.0] {
            guard case .unscorable = resolveLoad(
                type: .assistedBodyweight,
                setWeightKilograms: assistance,
                configuration: bodyweightConfiguration
            ) else {
                Issue.record("Expected .unscorable for \(assistance) kg assistance")
                continue
            }
        }
    }

    @Test("Invalid body or added weights never produce a load")
    func invalidWeights() {
        let invalidBodyMass = BodyweightConfiguration(bodyMassKilograms: .nan)
        guard case .unscorable = resolveLoad(
            type: .bodyweightReps,
            setWeightKilograms: nil,
            configuration: invalidBodyMass
        ) else {
            Issue.record("Expected an invalid body mass to be unscorable")
            return
        }

        guard case .unscorable = resolveLoad(
            type: .weightedBodyweight,
            setWeightKilograms: -5,
            configuration: bodyweightConfiguration
        ) else {
            Issue.record("Expected a negative added weight to be unscorable")
            return
        }
    }

    @Test("Time and distance work is not lifting")
    func timeOrDistance() {
        #expect(
            resolveLoad(
                type: .timeOrDistance,
                setWeightKilograms: nil,
                configuration: bodyweightConfiguration
            ) == .notLifting
        )
    }

    @Test("An unrecognised type is unscorable and names itself")
    func unrecognisedIsUnscorable() {
        guard case .unscorable(let reason) = resolveLoad(
            type: .unrecognised("isometric_hold"),
            setWeightKilograms: 50,
            configuration: bodyweightConfiguration
        ) else {
            Issue.record("Expected .unscorable")
            return
        }
        #expect(reason.contains("isometric_hold"))
    }
}
