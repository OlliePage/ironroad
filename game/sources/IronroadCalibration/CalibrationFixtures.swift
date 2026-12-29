import Foundation
import HevyKit
import IronroadCore

/// Offline calibration inputs. This deliberately has no transport dependency:
/// callers must name a repository root explicitly rather than rely on a source
/// location or an ambient working directory.
public enum CalibrationFixtures {
    public static let syntheticBodyMassKilograms = 80.0

    public static func load(named name: String, repositoryRoot: URL) throws -> CalibrationFixture {
        switch name {
        case "full-body-a", "full-body-b":
            return try loadRaw(named: name, repositoryRoot: repositoryRoot)
        case "synthetic-chest-only":
            return syntheticChestOnly()
        case "2026-09-04-verified-workout", "2026-09-09-deleted-test-workout":
            return try loadArchived(named: name, repositoryRoot: repositoryRoot)
        default:
            throw CalibrationFixtureError.unsupportedFixture(name)
        }
    }

    private static func loadRaw(named name: String, repositoryRoot: URL) throws -> CalibrationFixture {
        let workoutURL = repositoryRoot.appending(path: "tools/qa/fixtures/\(name).json")
        let templatesURL = repositoryRoot.appending(path: "tools/qa/fixtures/exercise-templates.json")
        let workout: HevyWorkout = try decode(HevyWorkout.self, from: workoutURL)
        let templates: [HevyExerciseTemplate] = try decode([HevyExerciseTemplate].self, from: templatesURL)
        let templatesByID = try templateIndex(templates, source: templatesURL)
        let adapted = WorkoutAdapter.adapt(
            workout: workout,
            templates: templatesByID,
            configuration: .init(bodyMassKilograms: syntheticBodyMassKilograms)
        )
        let metadata = metadata(for: workout, templates: templatesByID)
        let sourceIDs = [workout.id ?? name]
        let report = report(
            sourceIDs: sourceIDs,
            adapted: adapted,
            metadata: metadata,
            provenance: [
                .init(kind: "workout-adapter", detail: "WorkoutAdapter.adapt with synthetic 80 kg body mass", adapterUsed: true, adapterMatchedStoredLoad: true)
            ]
        )
        return CalibrationFixture(
            name: name,
            sourceIDs: sourceIDs,
            rawInputSHA256: try hash(of: workoutURL),
            bodyMassKilograms: syntheticBodyMassKilograms,
            occurredAt: try occurredAt(workout, source: workoutURL),
            totalsBefore: zeroTotals(),
            exercises: adapted.exercises,
            coordinatesByExerciseID: coordinates(from: adapted),
            hevyMetadata: metadata,
            provenance: .init(kind: "raw-hevy-fixture", detail: "Committed offline Hevy fixture"),
            originalDuration: duration(for: workout),
            report: report
        )
    }

    private static func loadArchived(named name: String, repositoryRoot: URL) throws -> CalibrationFixture {
        let url = repositoryRoot.appending(path: "tools/qa/calibration/fixtures/\(name).json")
        let archive: ArchivedFixture = try decode(ArchivedFixture.self, from: url)
        guard archive.fixtureID == name else {
            throw CalibrationFixtureError.invalidFixture(url.path, "fixture ID does not match its requested name")
        }
        try validate(archive, source: url)

        let templatesByID = try templateIndex(archive.referencedTemplateCache, source: url)
        guard archive.workout.exercises.allSatisfy({ templatesByID[$0.templateID] != nil }) else {
            throw CalibrationFixtureError.invalidFixture(url.path, "workout references a missing template")
        }
        let rawWorkout = archive.hevyWorkout
        let adapterResult = WorkoutAdapter.adapt(
            workout: rawWorkout,
            templates: templatesByID,
            configuration: .init(bodyMassKilograms: archive.scoring.frozenInput.bodyMassAtIngestKilograms)
        )
        let adapterLoads = adaptedLoads(from: adapterResult)
        let metadata = metadata(for: rawWorkout, templates: templatesByID)
        let construction = try reconstruct(archive, adapterLoads: adapterLoads)
        let sourceIDs = [archive.fixtureID, archive.workout.id, archive.provenance.sourceDatabaseSHA256]

        let report = CalibrationAdaptationReport(
            sourceIDs: sourceIDs,
            skippedSets: construction.skipped,
            skippedExercises: [],
            effectiveLoads: construction.effectiveLoads,
            attribution: construction.attribution,
            conversionProvenance: construction.conversions
        )
        return CalibrationFixture(
            name: name,
            sourceIDs: sourceIDs,
            rawInputSHA256: try hash(of: url),
            bodyMassKilograms: archive.scoring.frozenInput.bodyMassAtIngestKilograms,
            occurredAt: Date(timeIntervalSince1970: archive.workout.endedAtUnixSeconds),
            totalsBefore: try totals(from: archive.contextBeforeWorkout.skills, source: url),
            exercises: construction.exercises,
            coordinatesByExerciseID: construction.coordinates,
            hevyMetadata: metadata,
            provenance: .init(kind: archive.provenance.kind, detail: archive.provenance.sourceDatabaseState),
            originalDuration: archive.workout.endedAtUnixSeconds - archive.workout.startedAtUnixSeconds,
            report: report
        )
    }

    private static func reconstruct(
        _ archive: ArchivedFixture,
        adapterLoads: [WorkoutSetCoordinate: Double]
    ) throws -> Reconstruction {
        var exercises: [LiftingXP.Exercise] = []
        var coordinates: [String: [WorkoutSetCoordinate]] = [:]
        var skipped: [CalibrationSkippedSet] = []
        var effectiveLoads: [CalibrationEffectiveLoad] = []
        var attributions: [CalibrationAttribution] = []
        var conversions: [CalibrationConversionProvenance] = []

        for exercise in archive.workout.exercises.sorted(by: { $0.exerciseIndex < $1.exerciseIndex }) {
            let exerciseID = exercise.templateID
            let attribution = try exercise.attribution.map { row -> LiftingXP.Attribution in
                guard let skill = Skill(rawValue: row.skill) else {
                    throw CalibrationFixtureError.invalidFixture(archive.fixtureID, "unknown attribution skill \(row.skill)")
                }
                return .init(skill: skill, share: row.share)
            }
            attributions.append(contentsOf: attribution.map {
                .init(exerciseID: exerciseID, skill: $0.skill.rawValue, share: $0.share)
            })

            var sets: [LiftingXP.Set] = []
            var setCoordinates: [WorkoutSetCoordinate] = []
            for set in exercise.sets.sorted(by: { $0.setIndex < $1.setIndex }) {
                let coordinate = WorkoutSetCoordinate(exerciseIndex: exercise.exerciseIndex, setIndex: set.setIndex)
                let adapterLoad = adapterLoads[coordinate]
                let hasStoredLoad = set.effectiveLoadAtIngestKilograms != nil
                let matched = hasStoredLoad && adapterLoad == set.effectiveLoadAtIngestKilograms
                conversions.append(.init(
                    coordinate: coordinate,
                    effectiveLoadKilograms: set.effectiveLoadAtIngestKilograms,
                    adapterLoadKilograms: adapterLoad,
                    adapterUsed: true,
                    adapterMatchedStoredLoad: matched,
                    reason: matched ? "recorded raw fields reproduce frozen effective load" : "frozen effective load remains authoritative"
                ))

                guard set.isScored,
                      let load = set.effectiveLoadAtIngestKilograms,
                      let kind = liftingKind(rawValue: set.setType),
                      let repetitions = set.repetitions
                else {
                    skipped.append(.init(
                        coordinate: coordinate,
                        exerciseID: exerciseID,
                        reason: set.message ?? "No frozen effective load was recorded"
                    ))
                    continue
                }
                sets.append(.init(weightKilograms: load, repetitions: repetitions, kind: kind))
                setCoordinates.append(coordinate)
                effectiveLoads.append(.init(coordinate: coordinate, exerciseID: exerciseID, kilograms: load))
            }

            exercises.append(.init(id: exerciseID, sets: sets, attribution: attribution))
            coordinates[exerciseID] = setCoordinates
        }
        return Reconstruction(
            exercises: exercises,
            coordinates: coordinates,
            skipped: skipped,
            effectiveLoads: effectiveLoads,
            attribution: attributions,
            conversions: conversions
        )
    }

    private static func syntheticChestOnly() -> CalibrationFixture {
        let fixtureID = "synthetic-chest-only"
        let template = HevyExerciseTemplate(
            id: fixtureID,
            title: "Synthetic Chest",
            type: "weight_reps",
            primaryMuscleGroup: .chest,
            secondaryMuscleGroups: [],
            isCustom: false
        )
        let workout = HevyWorkout(
            id: fixtureID,
            exercises: [
                .init(
                    title: "Synthetic Chest",
                    exerciseTemplateID: fixtureID,
                    sets: Array(repeating: HevySet(type: .normal, weightKg: 32, reps: 8), count: 3)
                )
            ]
        )
        let adapted = WorkoutAdapter.adapt(
            workout: workout,
            templates: [fixtureID: template],
            configuration: .init(bodyMassKilograms: syntheticBodyMassKilograms)
        )
        let sourceIDs = [fixtureID]
        return CalibrationFixture(
            name: fixtureID,
            sourceIDs: sourceIDs,
            rawInputSHA256: SHA256.hexDigest(Array("synthetic-chest-only:3x8x32kg:80kg".utf8)),
            bodyMassKilograms: syntheticBodyMassKilograms,
            occurredAt: Date(timeIntervalSince1970: 0),
            totalsBefore: zeroTotals(),
            exercises: adapted.exercises,
            coordinatesByExerciseID: coordinates(from: adapted),
            hevyMetadata: [fixtureID: .init(template: template)],
            provenance: .init(kind: "synthetic-reference", detail: "3 normal Chest sets of 8 x 32 kg at 80 kg body mass"),
            originalDuration: 0,
            report: report(
                sourceIDs: sourceIDs,
                adapted: adapted,
                metadata: [fixtureID: .init(template: template)],
                provenance: [.init(
                    kind: "workout-adapter",
                    detail: "WorkoutAdapter.adapt with synthetic 80 kg body mass",
                    adapterUsed: true,
                    adapterMatchedStoredLoad: true
                )]
            )
        )
    }

    private static func liftingKind(rawValue: String) -> LiftingXP.SetKind? {
        switch rawValue {
        case "normal": .normal
        case "warmup": .warmup
        case "dropset": .dropSet
        case "failure": .failure
        default: nil
        }
    }

    private static func report(
        sourceIDs: [String],
        adapted: AdaptedWorkout,
        metadata: [String: CalibrationHevyMetadata],
        provenance: [CalibrationConversionProvenance]
    ) -> CalibrationAdaptationReport {
        let loads = adapted.exercises.flatMap { exercise in
            exercise.sets.enumerated().compactMap { index, set in
                let source = adapted.setSourcesByExerciseID[exercise.id]?[index]
                return source.map {
                    CalibrationEffectiveLoad(
                        coordinate: WorkoutSetCoordinate(exerciseIndex: $0.sourceExerciseIndex, setIndex: $0.sourceSetIndex),
                        exerciseID: exercise.id,
                        kilograms: set.weightKilograms
                    )
                }
            }
        }
        let attribution: [CalibrationAttribution] = adapted.exercises.flatMap { exercise in
            exercise.attribution.map {
                CalibrationAttribution(exerciseID: exercise.id, skill: $0.skill.rawValue, share: $0.share)
            }
        }
        let skippedSets = adapted.skipped.compactMap { row -> CalibrationSkippedSet? in
            guard let exerciseIndex = row.sourceExerciseIndex, let setIndex = row.sourceSetIndex else { return nil }
            return .init(
                coordinate: .init(exerciseIndex: exerciseIndex, setIndex: setIndex),
                exerciseID: row.templateID ?? row.exerciseTitle,
                reason: row.reason
            )
        }
        let skippedExercises = adapted.skipped.compactMap { row -> CalibrationSkippedExercise? in
            guard let exerciseIndex = row.sourceExerciseIndex, row.sourceSetIndex == nil else { return nil }
            return .init(
                exerciseIndex: exerciseIndex,
                exerciseID: row.templateID ?? row.exerciseTitle,
                reason: row.reason
            )
        }
        return .init(
            sourceIDs: sourceIDs,
            skippedSets: skippedSets,
            skippedExercises: skippedExercises,
            effectiveLoads: loads,
            attribution: attribution,
            conversionProvenance: provenance + loads.map {
                CalibrationConversionProvenance(
                    coordinate: $0.coordinate,
                    effectiveLoadKilograms: $0.kilograms,
                    adapterLoadKilograms: $0.kilograms,
                    adapterUsed: true,
                    adapterMatchedStoredLoad: true,
                    reason: "WorkoutAdapter.adapt resolved raw fixture load"
                )
            }
        )
    }

    private static func metadata(
        for workout: HevyWorkout, templates: [String: HevyExerciseTemplate]
    ) -> [String: CalibrationHevyMetadata] {
        var result: [String: CalibrationHevyMetadata] = [:]
        for exercise in workout.exercises ?? [] {
            guard let id = exercise.exerciseTemplateID, let template = templates[id] else { continue }
            result[id] = .init(template: template)
        }
        return result
    }

    private static func coordinates(from adapted: AdaptedWorkout) -> [String: [WorkoutSetCoordinate]] {
        adapted.setSourcesByExerciseID.mapValues { sources in
            sources.map { .init(exerciseIndex: $0.sourceExerciseIndex, setIndex: $0.sourceSetIndex) }
        }
    }

    private static func adaptedLoads(from adapted: AdaptedWorkout) -> [WorkoutSetCoordinate: Double] {
        var result: [WorkoutSetCoordinate: Double] = [:]
        for exercise in adapted.exercises {
            for (index, set) in exercise.sets.enumerated() {
                guard let source = adapted.setSourcesByExerciseID[exercise.id]?[index] else { continue }
                result[.init(exerciseIndex: source.sourceExerciseIndex, setIndex: source.sourceSetIndex)] = set.weightKilograms
            }
        }
        return result
    }

    private static func totals(from rows: [ArchivedSkillTotal], source: URL) throws -> [Skill: SkillTotals] {
        var result: [Skill: SkillTotals] = [:]
        for row in rows {
            guard let skill = Skill(rawValue: row.skill) else {
                throw CalibrationFixtureError.invalidFixture(source.path, "unknown skill \(row.skill)")
            }
            guard result[skill] == nil else {
                throw CalibrationFixtureError.invalidFixture(source.path, "duplicate skill total \(row.skill)")
            }
            guard [row.earned, row.granted, row.decayed, row.muscleMemory].allSatisfy({ $0.isFinite && $0 >= 0 }) else {
                throw CalibrationFixtureError.invalidFixture(source.path, "non-finite or negative total for \(row.skill)")
            }
            result[skill] = .init(
                skill: skill,
                earned: row.earned,
                granted: row.granted,
                decayed: row.decayed,
                muscleMemory: row.muscleMemory
            )
        }
        guard result.count == Skill.allCases.count else {
            throw CalibrationFixtureError.invalidFixture(source.path, "missing skill totals")
        }
        return result
    }

    private static func templateIndex(
        _ templates: [HevyExerciseTemplate], source: URL
    ) throws -> [String: HevyExerciseTemplate] {
        var result: [String: HevyExerciseTemplate] = [:]
        for template in templates {
            guard let id = template.id, !id.isEmpty else {
                throw CalibrationFixtureError.invalidFixture(source.path, "template ID is missing")
            }
            guard result[id] == nil else {
                throw CalibrationFixtureError.invalidFixture(source.path, "duplicate template ID \(id)")
            }
            result[id] = template
        }
        return result
    }

    private static func validate(_ archive: ArchivedFixture, source: URL) throws {
        guard !archive.fixtureID.isEmpty,
              !archive.workout.id.isEmpty,
              !archive.provenance.sourceDatabaseSHA256.isEmpty,
              archive.workout.startedAtUnixSeconds.isFinite,
              archive.workout.endedAtUnixSeconds.isFinite,
              archive.workout.endedAtUnixSeconds >= archive.workout.startedAtUnixSeconds,
              archive.scoring.frozenInput.bodyMassAtIngestKilograms.isFinite,
              archive.scoring.frozenInput.bodyMassAtIngestKilograms > 0
        else {
            throw CalibrationFixtureError.invalidFixture(source.path, "invalid occurrence time or body mass")
        }

        var exerciseIndexes = Set<Int>()
        var templateIDs = Set<String>()
        for exercise in archive.workout.exercises {
            guard exerciseIndexes.insert(exercise.exerciseIndex).inserted,
                  templateIDs.insert(exercise.templateID).inserted,
                  !exercise.templateID.isEmpty
            else {
                throw CalibrationFixtureError.invalidFixture(source.path, "duplicate or missing exercise identity")
            }
            var setIndexes = Set<Int>()
            var skills = Set<String>()
            for attribution in exercise.attribution {
                guard Skill(rawValue: attribution.skill) != nil,
                      skills.insert(attribution.skill).inserted,
                      attribution.share.isFinite,
                      attribution.share >= 0
                else {
                    throw CalibrationFixtureError.invalidFixture(source.path, "invalid attribution for \(exercise.templateID)")
                }
            }
            for set in exercise.sets {
                guard setIndexes.insert(set.setIndex).inserted,
                      set.weightKilograms.map({ $0.isFinite && $0 >= 0 }) ?? true,
                      set.repetitions.map({ $0.isFinite && $0 > 0 }) ?? true,
                      set.distanceMetres.map({ $0.isFinite }) ?? true,
                      set.durationSeconds.map({ $0.isFinite }) ?? true,
                      set.rpe.map({ $0.isFinite }) ?? true,
                      set.effectiveLoadAtIngestKilograms.map({ $0.isFinite && $0 > 0 }) ?? true
                else {
                    throw CalibrationFixtureError.invalidFixture(source.path, "invalid set input for \(exercise.templateID)")
                }
                if set.isScored, set.effectiveLoadAtIngestKilograms == nil {
                    throw CalibrationFixtureError.invalidFixture(source.path, "scored set is missing frozen effective load")
                }
                if set.isScored, liftingKind(rawValue: set.setType) == nil {
                    throw CalibrationFixtureError.invalidFixture(source.path, "scored set has an unrecognised set type")
                }
            }
        }
        _ = try totals(from: archive.contextBeforeWorkout.skills, source: source)
    }

    private static func zeroTotals() -> [Skill: SkillTotals] {
        Dictionary(uniqueKeysWithValues: Skill.allCases.map { ($0, .init(skill: $0, earned: 0, granted: 0)) })
    }

    private static func duration(for workout: HevyWorkout) -> TimeInterval {
        guard let start = workout.startDate, let end = workout.endDate else { return 0 }
        return end.timeIntervalSince(start)
    }

    private static func occurredAt(_ workout: HevyWorkout, source: URL) throws -> Date {
        guard let date = workout.endDate ?? workout.startDate else {
            throw CalibrationFixtureError.invalidFixture(source.path, "workout has no parseable occurrence time")
        }
        return date
    }

    private static func hash(of url: URL) throws -> String {
        try SHA256.hexDigest(Array(readData(from: url)))
    }

    private static func decode<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: readData(from: url))
        } catch {
            throw CalibrationFixtureError.invalidFixture(url.path, String(describing: error))
        }
    }

    private static func readData(from url: URL) throws -> Data {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw CalibrationFixtureError.missingFixture(url.path)
        }
        do {
            return try Data(contentsOf: url)
        } catch {
            throw CalibrationFixtureError.invalidFixture(url.path, String(describing: error))
        }
    }
}

public struct CalibrationFixture: Sendable {
    public let name: String
    public let sourceIDs: [String]
    public let rawInputSHA256: String
    public let bodyMassKilograms: Double
    public let occurredAt: Date
    public let totalsBefore: [Skill: SkillTotals]
    public let exercises: [LiftingXP.Exercise]
    public let coordinatesByExerciseID: [String: [WorkoutSetCoordinate]]
    public let hevyMetadata: [String: CalibrationHevyMetadata]
    public let provenance: CalibrationFixtureProvenance
    public let originalDuration: TimeInterval
    public let report: CalibrationAdaptationReport
}

public enum CalibrationFixtureError: Error, Sendable, CustomStringConvertible {
    case unsupportedFixture(String)
    case missingFixture(String)
    case invalidFixture(String, String)

    public var description: String {
        switch self {
        case .unsupportedFixture(let name): "Unsupported calibration fixture: \(name)"
        case .missingFixture(let path): "Calibration fixture is missing: \(path)"
        case .invalidFixture(let path, let reason): "Invalid calibration fixture \(path): \(reason)"
        }
    }
}

public struct CalibrationFixtureProvenance: Codable, Sendable, Equatable {
    public let kind: String
    public let detail: String
}

public struct CalibrationHevyMetadata: Codable, Sendable, Equatable {
    public let id: String
    public let title: String?
    public let type: String?
    public let primaryMuscleGroup: String?
    public let secondaryMuscleGroups: [String]
    public let isCustom: Bool?

    fileprivate init(template: HevyExerciseTemplate) {
        id = template.id ?? ""
        title = template.title
        type = template.type
        primaryMuscleGroup = template.primaryMuscleGroup?.rawValue
        secondaryMuscleGroups = (template.secondaryMuscleGroups ?? []).map(\.rawValue)
        isCustom = template.isCustom
    }
}

public struct CalibrationAdaptationReport: Codable, Sendable, Equatable {
    public let sourceIDs: [String]
    public let skippedSets: [CalibrationSkippedSet]
    public let skippedExercises: [CalibrationSkippedExercise]
    public let effectiveLoads: [CalibrationEffectiveLoad]
    public let attribution: [CalibrationAttribution]
    public let conversionProvenance: [CalibrationConversionProvenance]
}

public struct CalibrationSkippedSet: Codable, Sendable, Equatable {
    public let coordinate: WorkoutSetCoordinate
    public let exerciseID: String
    public let reason: String
}

/// An adapter rejection before a source set could be selected, such as a
/// timed exercise or missing template. Retaining this separately prevents the
/// decomposition archive from silently losing an entire source exercise.
public struct CalibrationSkippedExercise: Codable, Sendable, Equatable {
    public let exerciseIndex: Int
    public let exerciseID: String
    public let reason: String
}

public struct CalibrationEffectiveLoad: Codable, Sendable, Equatable {
    public let coordinate: WorkoutSetCoordinate
    public let exerciseID: String
    public let kilograms: Double
}

public struct CalibrationAttribution: Codable, Sendable, Equatable {
    public let exerciseID: String
    public let skill: String
    public let share: Double
}

public struct CalibrationConversionProvenance: Codable, Sendable, Equatable {
    public let coordinate: WorkoutSetCoordinate?
    public let effectiveLoadKilograms: Double?
    public let adapterLoadKilograms: Double?
    public let adapterUsed: Bool
    public let adapterMatchedStoredLoad: Bool
    public let reason: String

    fileprivate init(
        coordinate: WorkoutSetCoordinate? = nil,
        effectiveLoadKilograms: Double? = nil,
        adapterLoadKilograms: Double? = nil,
        kind: String? = nil,
        detail: String? = nil,
        adapterUsed: Bool,
        adapterMatchedStoredLoad: Bool,
        reason: String? = nil
    ) {
        self.coordinate = coordinate
        self.effectiveLoadKilograms = effectiveLoadKilograms
        self.adapterLoadKilograms = adapterLoadKilograms
        self.adapterUsed = adapterUsed
        self.adapterMatchedStoredLoad = adapterMatchedStoredLoad
        self.reason = reason ?? [kind, detail].compactMap { $0 }.joined(separator: ": ")
    }
}

private struct Reconstruction {
    let exercises: [LiftingXP.Exercise]
    let coordinates: [String: [WorkoutSetCoordinate]]
    let skipped: [CalibrationSkippedSet]
    let effectiveLoads: [CalibrationEffectiveLoad]
    let attribution: [CalibrationAttribution]
    let conversions: [CalibrationConversionProvenance]
}

private struct ArchivedFixture: Decodable {
    let fixtureID: String
    let provenance: ArchivedProvenance
    let workout: ArchivedWorkout
    let referencedTemplateCache: [HevyExerciseTemplate]
    let scoring: ArchivedScoring
    let contextBeforeWorkout: ArchivedContext

    var hevyWorkout: HevyWorkout {
        .init(
            id: workout.id,
            title: workout.title,
            startTime: workout.startedAtUTC,
            endTime: workout.endedAtUTC,
            exercises: workout.exercises.map { exercise in
                .init(
                    index: Double(exercise.exerciseIndex),
                    title: exercise.title,
                    exerciseTemplateID: exercise.templateID,
                    sets: exercise.sets.map { set in
                        .init(
                            index: Double(set.setIndex),
                            type: .init(rawValue: set.setType),
                            weightKg: set.weightKilograms,
                            reps: set.repetitions,
                            distanceMeters: set.distanceMetres,
                            durationSeconds: set.durationSeconds,
                            rpe: set.rpe
                        )
                    }
                )
            }
        )
    }
}

private struct ArchivedProvenance: Decodable {
    let kind: String
    let sourceDatabaseSHA256: String
    let sourceDatabaseState: String
}

private struct ArchivedWorkout: Decodable {
    let id: String
    let title: String
    let startedAtUnixSeconds: Double
    let endedAtUnixSeconds: Double
    let startedAtUTC: String
    let endedAtUTC: String
    let exercises: [ArchivedExercise]
}

private struct ArchivedExercise: Decodable {
    let exerciseIndex: Int
    let title: String
    let templateID: String
    let typeAtIngest: String
    let attribution: [ArchivedAttribution]
    let sets: [ArchivedSet]

    enum CodingKeys: String, CodingKey {
        case exerciseIndex = "exercise_index"
        case title
        case templateID = "template_id"
        case typeAtIngest = "type_at_ingest"
        case attribution, sets
    }
}

private struct ArchivedAttribution: Decodable {
    let skill: String
    let share: Double
}

private struct ArchivedSet: Decodable {
    let setIndex: Int
    let setType: String
    let weightKilograms: Double?
    let repetitions: Double?
    let distanceMetres: Double?
    let durationSeconds: Double?
    let rpe: Double?
    let isScored: Bool
    let message: String?
    let effectiveLoadAtIngestKilograms: Double?

    enum CodingKeys: String, CodingKey {
        case setIndex = "set_index"
        case setType = "set_type"
        case weightKilograms = "weight_kg"
        case repetitions
        case distanceMetres = "distance_metres"
        case durationSeconds = "duration_seconds"
        case rpe
        case isScored = "is_scored"
        case message
        case effectiveLoadAtIngestKilograms = "effective_load_at_ingest_kg"
    }
}

private struct ArchivedScoring: Decodable {
    let frozenInput: ArchivedFrozenInput

    enum CodingKeys: String, CodingKey { case frozenInput = "frozenInput" }
}

private struct ArchivedFrozenInput: Decodable {
    let bodyMassAtIngestKilograms: Double
}

private struct ArchivedContext: Decodable {
    let skills: [ArchivedSkillTotal]
}

private struct ArchivedSkillTotal: Decodable {
    let skill: String
    let earned: Double
    let granted: Double
    let decayed: Double
    let muscleMemory: Double
}
