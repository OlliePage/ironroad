import IronroadCore
import Testing

@testable import HevyKit

private func template(
    primary: HevyMuscleGroup?,
    secondaries: [HevyMuscleGroup] = []
) -> HevyExerciseTemplate {
    HevyExerciseTemplate(
        id: "t",
        title: "Test Exercise",
        primaryMuscleGroup: primary,
        secondaryMuscleGroups: secondaries,
        isCustom: false
    )
}

private func attribute(
    primary: HevyMuscleGroup?,
    secondaries: [HevyMuscleGroup] = []
) -> MuscleGroupAttribution.Attribution {
    MuscleGroupAttribution.attribution(for: template(primary: primary, secondaries: secondaries))
}

@Suite("Muscle group to skill mapping")
struct MappingTests {

    @Test("The ten direct mappings")
    func directMappings() {
        let expected: [(HevyMuscleGroup, Skill)] = [
            (.chest, .chest), (.shoulders, .shoulders), (.biceps, .biceps),
            (.triceps, .triceps), (.forearms, .forearms), (.quadriceps, .quads),
            (.hamstrings, .hamstrings), (.glutes, .glutes), (.calves, .calves),
            (.abdominals, .core)
        ]
        for (group, skill) in expected {
            #expect(MuscleGroupAttribution.skill(for: group) == skill, "\(group.rawValue)")
        }
    }

    @Test("Four Hevy back groups collapse into one skill", arguments: [
        HevyMuscleGroup.lats, .upperBack, .traps, .lowerBack
    ])
    func backCollapses(group: HevyMuscleGroup) {
        #expect(MuscleGroupAttribution.skill(for: group) == .back)
    }

    @Test("Groups with no skill map to nothing rather than being folded", arguments: [
        HevyMuscleGroup.abductors, .adductors, .neck, .fullBody, .other
    ])
    func orphansAreUnmapped(group: HevyMuscleGroup) {
        #expect(MuscleGroupAttribution.skill(for: group) == nil)
    }

    @Test("Hevy's cardio group never feeds the cardio skills")
    func cardioIsHealthKitsAlone() {
        // Endurance and conditioning come from HealthKit heart rate on-device.
        // A cardio-tagged lift must not create lifting-sourced cardio XP.
        #expect(MuscleGroupAttribution.skill(for: .cardio) == nil)
    }

    @Test("An unrecognised group maps to nothing rather than crashing")
    func unknownIsUnmapped() {
        #expect(MuscleGroupAttribution.skill(for: .unknown("rotator_cuff")) == nil)
    }

    @Test("Every documented Hevy group is either mapped or explicitly unmapped")
    func exhaustive() {
        // Guards against a new case being added to HevyMuscleGroup without a
        // mapping decision being taken for it.
        let mapped = HevyMuscleGroup.documented.filter {
            MuscleGroupAttribution.skill(for: $0) != nil
        }
        #expect(mapped.count == 14, "10 direct + 4 collapsing into back")
        #expect(HevyMuscleGroup.documented.count - mapped.count == 6,
                "abductors, adductors, neck, full_body, other, cardio")
    }
}

@Suite("Set attribution")
struct AttributionTests {

    @Test("Primary pays full share, each secondary pays its own")
    func benchPress() {
        // Chest primary, triceps and shoulders secondary: 1.0 + 0.33 + 0.33.
        let result = attribute(primary: .chest, secondaries: [.triceps, .shoulders])

        #expect(result.shares.count == 3)
        #expect(result.unmapped.isEmpty)
        #expect(result.shares.first { $0.skill == .chest }?.share == 1.0)
        #expect(result.shares.first { $0.skill == .triceps }?.share == 0.33)
        #expect(result.shares.first { $0.skill == .shoulders }?.share == 0.33)

        let total = result.shares.reduce(0) { $0 + $1.share }
        #expect(abs(total - 1.66) < 1e-9, "Secondaries pay each, not shared")
    }

    @Test("Hevy's tags count a skill once, at its largest share, when several collapse onto it")
    func backRow() throws {
        // Lats primary with upper_back and traps secondary all become `back`.
        let result = attribute(primary: .lats, secondaries: [.upperBack, .traps])

        #expect(result.shares.count == 1)
        let back = try #require(result.shares.first)
        #expect(back.skill == .back)
        #expect(back.share == 1.0, "primary beats secondary; never 1.0 + 0.33 + 0.33")
    }

    @Test("Two secondaries that collapse onto one skill pay one supporting share")
    func backSecondariesOnly() throws {
        let result = attribute(primary: .quadriceps, secondaries: [.lowerBack, .upperBack])
        #expect(result.shares.first { $0.skill == .back }?.share == 0.33)
    }

    @Test("The authored table decides when it has a row for the template")
    func tableWins() {
        // Deadlift (Barbell): Hevy tags hamstrings primary, but the table says
        // back, glutes and hamstrings are all main and quads supporting.
        let deadlift = HevyExerciseTemplate(
            id: "C6272009", title: "Deadlift (Barbell)", primaryMuscleGroup: .hamstrings,
            secondaryMuscleGroups: [.glutes, .lowerBack], isCustom: false)
        let result = MuscleGroupAttribution.attribution(for: deadlift)
        #expect(result.shares == [
            .init(skill: .back, share: 1.0), .init(skill: .quads, share: 0.33),
            .init(skill: .hamstrings, share: 1.0), .init(skill: .glutes, share: 1.0),
        ])
        #expect(result.unmapped.isEmpty)
    }

    @Test("Bench press: chest main, triceps and shoulders supporting")
    func tableBench() {
        let bench = HevyExerciseTemplate(
            id: "79D0BB3A", title: "Bench Press (Barbell)", primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [.triceps, .shoulders], isCustom: false)
        let result = MuscleGroupAttribution.attribution(for: bench)
        #expect(result.shares == [
            .init(skill: .chest, share: 1.0), .init(skill: .shoulders, share: 0.33), .init(skill: .triceps, share: 0.33),
        ])
    }

    @Test("A table row with no skills scores nothing, whatever Hevy tags")
    func tableScoresNothing() throws {
        let document = ContentDocument(
            attribution: [ExerciseAttributionRow(
                templateID: "STRETCH1", title: "Hamstring Stretch", movementKey: "hamstring-stretch",
                basis: "anatomy", confidence: "low")])
        let table = ExerciseAttributionTable(document: document)
        let stretch = HevyExerciseTemplate(
            id: "STRETCH1", title: "Hamstring Stretch", primaryMuscleGroup: .hamstrings, isCustom: false)
        let result = MuscleGroupAttribution.attribution(for: stretch, table: table)
        #expect(result.isEmpty)
        #expect(result.unmapped.isEmpty)
    }

    @Test("A template missing from the table falls back to Hevy's tags")
    func fallsBackWithoutRow() {
        let unknown = HevyExerciseTemplate(
            id: "NOTINTABLE", title: "New Exercise", primaryMuscleGroup: .chest, secondaryMuscleGroups: [.triceps],
            isCustom: false)
        let result = MuscleGroupAttribution.attribution(for: unknown)
        #expect(result.shares == [.init(skill: .chest, share: 1.0), .init(skill: .triceps, share: 0.33)])
    }

    @Test("An unmapped primary does not void its mapped secondaries")
    func unmappedPrimary() {
        // Losing real work because Hevy tagged the primary full_body would be
        // unrecoverable: XP is append-only.
        let result = attribute(primary: .fullBody, secondaries: [.chest, .quadriceps])

        #expect(result.unmapped == [.fullBody])
        #expect(result.shares.count == 2)
        let allSecondaryShare = result.shares.allSatisfy { $0.share == 0.33 }
        #expect(allSecondaryShare)
    }

    @Test("An entirely unmapped exercise scores nothing but reports why")
    func fullyUnmapped() {
        let result = attribute(primary: .neck, secondaries: [.other])

        #expect(result.isEmpty)
        #expect(result.unmapped == [.neck, .other])
    }

    @Test("Forearms scores as a skill in its own right")
    func forearmsIsASkill() {
        let result = attribute(primary: .forearms)
        #expect(result.shares == [.init(skill: .forearms, share: 1.0)])
        #expect(result.unmapped.isEmpty)
    }

    @Test("A template with no muscle groups at all is handled")
    func empty() {
        let result = attribute(primary: nil)
        #expect(result.isEmpty)
        #expect(result.unmapped.isEmpty)
    }

    @Test("Output order follows the fixed skill grid order")
    func stableOrder() {
        // Given in reverse grid order; expected back in grid order.
        let result = attribute(primary: .calves, secondaries: [.chest, .quadriceps])
        #expect(result.shares.map(\.skill) == [.chest, .quads, .calves])
    }

    @Test("Shares are configurable rather than inlined")
    func tunableConstants() {
        let constants = MuscleGroupAttribution.Constants(primaryShare: 1.0, secondaryShare: 0.5)
        let result = MuscleGroupAttribution.attribution(
            for: template(primary: .chest, secondaries: [.triceps]),
            constants: constants
        )
        #expect(result.shares.first { $0.skill == .triceps }?.share == 0.5)
    }
}
