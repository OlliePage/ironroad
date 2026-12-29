import Foundation
import IronroadCore
import Testing

@testable import IronroadCalibration

@Suite("Calibration fixtures")
struct CalibrationFixtureTests {
    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    @Test("Raw fixtures adapt through the shared adapter at the declared synthetic mass")
    func rawFixturesAdaptAtSyntheticMass() throws {
        let fixture = try CalibrationFixtures.load(named: "full-body-a", repositoryRoot: repositoryRoot)

        #expect(fixture.bodyMassKilograms == 80)
        #expect(fixture.exercises.map(\.id) == ["3D0C7C75", "3601968B", "6A6C31A5", "72CFFAD5", "F1D60854"])
        #expect(fixture.coordinatesByExerciseID["3601968B"] == [
            .init(exerciseIndex: 1, setIndex: 0),
            .init(exerciseIndex: 1, setIndex: 1),
            .init(exerciseIndex: 1, setIndex: 2),
            .init(exerciseIndex: 1, setIndex: 3),
            .init(exerciseIndex: 1, setIndex: 4)
        ])
        #expect(fixture.hevyMetadata["3601968B"]?.title == "Bench Press (Dumbbell)")
        #expect(fixture.provenance.kind == "raw-hevy-fixture")
        #expect(fixture.originalDuration > 0)
        #expect(fixture.report.conversionProvenance.allSatisfy { $0.adapterUsed })
        #expect(fixture.report.skippedExercises.contains {
            $0.exerciseIndex == 5 && $0.exerciseID == "C6C9B8A0" && !$0.reason.isEmpty
        })
    }

    @Test("Both committed raw workouts use the shared adapter at synthetic mass")
    func fullBodyBAdaptsAtSyntheticMass() throws {
        let fixture = try CalibrationFixtures.load(named: "full-body-b", repositoryRoot: repositoryRoot)

        #expect(fixture.bodyMassKilograms == 80)
        #expect(fixture.exercises.map(\.id) == ["6FCD7755", "56808FD2", "C6272009", "50DFDFAB", "2982AA23"])
        #expect(fixture.report.conversionProvenance.allSatisfy { $0.adapterUsed })
    }

    @Test("Database reconstruction preserves frozen effective loads and stored attribution")
    func databaseReconstructionPreservesFrozenScoringInputs() throws {
        let fixture = try CalibrationFixtures.load(
            named: "2026-09-09-deleted-test-workout", repositoryRoot: repositoryRoot
        )

        let pullover = try #require(fixture.exercises.first(where: { $0.id == "67280085" }))
        #expect(pullover.sets.isEmpty)
        #expect(fixture.report.skippedSets.map(\.coordinate) == [
            .init(exerciseIndex: 0, setIndex: 0),
            .init(exerciseIndex: 0, setIndex: 1)
        ])

        let row = try #require(fixture.exercises.first(where: { $0.id == "914F3A96" }))
        #expect(row.sets.map(\.weightKilograms) == [32, 32])
        #expect(row.attribution.first(where: { $0.skill == .back })?.share == 1.33)

        let scapular = try #require(fixture.exercises.first(where: { $0.id == "C7AE420A" }))
        #expect(scapular.sets.map(\.weightKilograms) == [109, 109])
        #expect(fixture.report.conversionProvenance.contains {
            $0.coordinate == .init(exerciseIndex: 2, setIndex: 0)
                && $0.effectiveLoadKilograms == 109
                && $0.adapterUsed
                && $0.adapterMatchedStoredLoad
        })
    }

    @Test("Fixture report archives an independently decodable adaptation decomposition")
    func reportRoundTrips() throws {
        let fixture = try CalibrationFixtures.load(
            named: "2026-09-04-verified-workout", repositoryRoot: repositoryRoot
        )

        let data = try JSONEncoder().encode(fixture.report)
        let decoded = try JSONDecoder().decode(CalibrationAdaptationReport.self, from: data)

        #expect(decoded.sourceIDs == fixture.report.sourceIDs)
        #expect(decoded.effectiveLoads.contains {
            $0.coordinate == .init(exerciseIndex: 0, setIndex: 0) && $0.kilograms == 109
        })
        #expect(decoded.attribution.contains {
            $0.exerciseID == "6FCD7755" && $0.skill == "chest" && $0.share == 1
        })
    }

    @Test("Missing fixtures fail explicitly instead of selecting a fallback")
    func missingFixtureFailsExplicitly() {
        #expect(throws: CalibrationFixtureError.self) {
            try CalibrationFixtures.load(named: "not-a-fixture", repositoryRoot: repositoryRoot)
        }
    }

    @Test("September fourth uses the production scorer to reproduce its neutral v2 baseline")
    func septemberFourthBaseline() throws {
        let fixture = try CalibrationFixtures.load(
            named: "2026-09-04-verified-workout", repositoryRoot: repositoryRoot
        )

        let result = try WorkoutScoring.calculate(
            exercises: fixture.exercises,
            at: fixture.occurredAt,
            version: .v2,
            totalsBefore: fixture.totalsBefore,
            bodyMassKilograms: fixture.bodyMassKilograms
        )

        #expect(abs(result.progressionBeforeEnergy.xpBySkill.values.reduce(0, +) - 26032.29738911912) < 1e-8)
        #expect(totalLevel(after: [:], from: fixture.totalsBefore) == 15)
        #expect(totalLevel(after: result.progressionBeforeEnergy.xpBySkill, from: fixture.totalsBefore) == 126)
    }

    @Test("September ninth uses the production scorer to reproduce its Back award")
    func septemberNinthBaseline() throws {
        let fixture = try CalibrationFixtures.load(
            named: "2026-09-09-deleted-test-workout", repositoryRoot: repositoryRoot
        )

        let result = try WorkoutScoring.calculate(
            exercises: fixture.exercises,
            at: fixture.occurredAt,
            version: .v2,
            totalsBefore: fixture.totalsBefore,
            bodyMassKilograms: fixture.bodyMassKilograms
        )

        #expect(abs(result.progressionBeforeEnergy.xpBySkill.values.reduce(0, +) - 12533.342458229146) < 1e-8)
        #expect(abs((result.progressionBeforeEnergy.xpBySkill[.back] ?? 0) - 10129.883181055025) < 1e-8)
        #expect(fixture.totalsBefore[.back]?.level == 22)
        #expect(SkillTotals(
            skill: .back,
            earned: (fixture.totalsBefore[.back]?.earned ?? 0) + (result.progressionBeforeEnergy.xpBySkill[.back] ?? 0),
            granted: fixture.totalsBefore[.back]?.granted ?? 0
        ).level == 31)
        #expect(totalLevel(after: result.progressionBeforeEnergy.xpBySkill, from: fixture.totalsBefore) == 150)
    }

    @Test("Synthetic Chest reference reproduces v2 and the P-zero base panel")
    func syntheticChestReferenceBaselines() throws {
        let fixture = try CalibrationFixtures.load(named: "synthetic-chest-only", repositoryRoot: repositoryRoot)
        #expect(fixture.bodyMassKilograms == 80)
        #expect(fixture.exercises.first?.sets.map(\.weightKilograms) == [32, 32, 32])
        #expect(fixture.exercises.first?.sets.map(\.repetitions) == [8, 8, 8])

        let v2 = try WorkoutScoring.calculate(
            exercises: fixture.exercises,
            at: fixture.occurredAt,
            version: .v2,
            totalsBefore: fixture.totalsBefore,
            bodyMassKilograms: fixture.bodyMassKilograms
        )
        #expect(abs(v2.progressionBeforeEnergy.xpBySkill[.chest, default: 0] - 2367.3102604681) < 1e-8)

        let expected: [(Double, Double)] = [
            (5, 47.30276832384833),
            (10, 94.60553664769667),
            (25, 236.5138416192417),
            (50, 473.0276832384834),
            (250, 2365.1384161924166)
        ]
        for (base, award) in expected {
            let result = try WorkoutScoring.calculate(
                exercises: fixture.exercises,
                at: fixture.occurredAt,
                version: pZeroVersion(base: base),
                totalsBefore: fixture.totalsBefore,
                bodyMassKilograms: fixture.bodyMassKilograms
            )
            #expect(abs(result.progressionBeforeEnergy.xpBySkill[.chest, default: 0] - award) < 1e-8)
        }
    }

    @Test("Archived semantic corruption fails explicitly")
    func archivedSemanticCorruptionFailsExplicitly() throws {
        let mutations: [(String, (inout [String: Any]) -> Void)] = [
            ("unknown skill", { document in
                var context = document["contextBeforeWorkout"] as! [String: Any]
                var skills = context["skills"] as! [[String: Any]]
                skills[0]["skill"] = "not-a-skill"
                context["skills"] = skills
                document["contextBeforeWorkout"] = context
            }),
            ("negative total", { document in
                var context = document["contextBeforeWorkout"] as! [String: Any]
                var skills = context["skills"] as! [[String: Any]]
                skills[0]["earned"] = -1
                context["skills"] = skills
                document["contextBeforeWorkout"] = context
            }),
            ("non-finite total", { document in
                var context = document["contextBeforeWorkout"] as! [String: Any]
                var skills = context["skills"] as! [[String: Any]]
                skills[0]["earned"] = "NaN"
                context["skills"] = skills
                document["contextBeforeWorkout"] = context
            }),
            ("duplicate template identity", { document in
                var templates = document["referencedTemplateCache"] as! [[String: Any]]
                templates.append(templates[0])
                document["referencedTemplateCache"] = templates
            })
        ]
        for (_, mutate) in mutations {
            let root = try mutatedArchiveRoot(mutate)
            defer { try? FileManager.default.removeItem(at: root) }
            #expect(throws: CalibrationFixtureError.self) {
                try CalibrationFixtures.load(named: "2026-09-04-verified-workout", repositoryRoot: root)
            }
        }
    }

    private func totalLevel(
        after awards: [Skill: Double], from totals: [Skill: SkillTotals]
    ) -> Int {
        Skill.allCases.reduce(0) { partial, skill in
            let before = totals[skill] ?? .init(skill: skill, earned: 0, granted: 0)
            return partial + SkillTotals(
                skill: skill,
                earned: before.earned + (awards[skill] ?? 0),
                granted: before.granted,
                decayed: before.decayed,
                muscleMemory: before.muscleMemory
            ).level
        }
    }

    private func pZeroVersion(base: Double) -> ScoringVersion {
        var lifting = ScoringVersion.v2.lifting
        lifting.workingSetScale = base
        return .init(
            id: 9_000 + Int(base),
            lifting: lifting,
            levelMultiplierCoefficient: 0,
            strengthExponent: ScoringVersion.v2.strengthExponent,
            skillsTakingLevelMultiplier: ScoringVersion.v2.skillsTakingLevelMultiplier,
            muscleMemory: ScoringVersion.v2.muscleMemory,
            decay: ScoringVersion.v2.decay,
            cardio: ScoringVersion.v2.cardio
        )
    }

    private func mutatedArchiveRoot(_ mutate: (inout [String: Any]) -> Void) throws -> URL {
        let source = repositoryRoot.appending(path: "tools/qa/calibration/fixtures/2026-09-04-verified-workout.json")
        guard var document = try JSONSerialization.jsonObject(with: Data(contentsOf: source)) as? [String: Any] else {
            throw CalibrationFixtureError.invalidFixture(source.path, "fixture root is not a JSON object")
        }
        mutate(&document)
        let root = FileManager.default.temporaryDirectory.appending(path: "ironroad-calibration-\(UUID().uuidString)")
        let destination = root.appending(path: "tools/qa/calibration/fixtures/2026-09-04-verified-workout.json")
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: document).write(to: destination)
        return root
    }
}
