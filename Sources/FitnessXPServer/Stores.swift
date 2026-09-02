import FitnessXPCore
import Foundation
import HevyKit

/// Where a skill's XP came from. Earned and granted remain separate because
/// later mechanics read earned XP, while level calculation uses their sum.
public enum XPKind: String, Sendable, Codable, CaseIterable, Hashable {
    case earned
    case granted
}

public struct SkillTotals: Sendable, Equatable {
    public let skill: Skill
    public let earned: Double
    public let granted: Double

    public var total: Double { earned + granted }

    public var level: Int {
        // Avoid converting an arbitrarily large Double to Int. Levels cap at
        // 99, so values beyond that threshold need no exact conversion.
        let maximumXP = Double(LevelCurve.xp(forLevel: LevelCurve.maximumLevel))
        guard total < maximumXP else { return LevelCurve.maximumLevel }
        return LevelCurve.level(forXP: Int(total.rounded(.down)))
    }

    public init(skill: Skill, earned: Double, granted: Double) {
        self.skill = skill
        self.earned = earned
        self.granted = granted
    }
}

/// Per-exercise rolling e1RM, needed during server-side ingest.
public protocol RollingBestStore: Sendable {
    func bests(forExerciseIDs ids: [String]) async throws -> [String: LiftingXP.RollingBest]
    func save(_ bests: [String: LiftingXP.RollingBest]) async throws
}

/// Append-only XP storage. There is intentionally no update or delete API.
public protocol SkillXPStore: Sendable {
    /// Records one award atomically. A workout and kind may be recorded only
    /// once, even if a later call contains a disjoint set of skills.
    func append(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date
    ) async throws

    /// Every skill in fixed grid order, including untrained skills.
    func totals() async throws -> [SkillTotals]
}

public protocol ExerciseTemplateProviding: Sendable {
    func templates(forIDs ids: [String]) async throws -> [String: HevyExerciseTemplate]
}

/// Read-only workout history exposed to the app. This is intentionally
/// separate from `SkillXPStore`: clients can navigate the Adventure Log, but
/// there is no API for editing immutable awards.
public protocol WorkoutHistoryStore: Sendable {
    func recentWorkouts(limit: Int) async throws -> [WorkoutSummaryPayload]
    func workout(id: String) async throws -> WorkoutDetailPayload?
}

/// Tunable bounds and numeric tolerance at the workout-history boundary.
public struct WorkoutHistoryConstants: Sendable, Equatable {
    public var recentWorkoutLimit: Int
    public var maximumWorkoutIDLength: Int
    public var reconciliationAbsoluteTolerance: Double
    public var reconciliationRelativeTolerance: Double

    public init(
        recentWorkoutLimit: Int = 50,
        maximumWorkoutIDLength: Int = 256,
        reconciliationAbsoluteTolerance: Double = 1e-8,
        reconciliationRelativeTolerance: Double = 1e-12
    ) {
        self.recentWorkoutLimit = recentWorkoutLimit
        self.maximumWorkoutIDLength = maximumWorkoutIDLength
        self.reconciliationAbsoluteTolerance = reconciliationAbsoluteTolerance
        self.reconciliationRelativeTolerance = reconciliationRelativeTolerance
    }

    public static let `default` = WorkoutHistoryConstants()

    public func reconciles(_ first: Double, _ second: Double) -> Bool {
        let permitted = max(
            reconciliationAbsoluteTolerance,
            max(abs(first), abs(second)) * reconciliationRelativeTolerance
        )
        return abs(first - second) <= permitted
    }
}

public struct DuplicateXPAppend: Error, Equatable, CustomStringConvertible {
    public let workoutID: String
    public let kind: XPKind

    public init(workoutID: String, kind: XPKind) {
        self.workoutID = workoutID
        self.kind = kind
    }

    public var description: String {
        "XP for workout \(workoutID) (\(kind.rawValue)) has already been recorded."
    }
}

/// Rejected before any append is recorded. SQLite implementations should call
/// the same validator as the in-memory store so test and production boundaries
/// cannot drift.
public struct InvalidXPAppend: Error, Equatable, CustomStringConvertible {
    public let skill: Skill
    public let xp: Double

    public init(skill: Skill, xp: Double) {
        self.skill = skill
        self.xp = xp
    }

    public var description: String {
        "XP for \(skill.displayName) must be finite and non-negative; received \(xp)."
    }
}

/// Validate values before an append-only boundary is crossed.
public func validateXPForAppend(_ xpBySkill: [Skill: Double]) throws {
    for skill in Skill.allCases {
        guard let xp = xpBySkill[skill] else { continue }
        guard xp.isFinite, xp >= 0 else {
            throw InvalidXPAppend(skill: skill, xp: xp)
        }
    }
}

public actor InMemoryRollingBestStore: RollingBestStore {
    private var storage: [String: LiftingXP.RollingBest] = [:]

    public init() {}

    public func bests(forExerciseIDs ids: [String]) -> [String: LiftingXP.RollingBest] {
        let requested = Set(ids)
        return storage.filter { requested.contains($0.key) }
    }

    public func save(_ bests: [String: LiftingXP.RollingBest]) {
        for (id, best) in bests {
            storage[id] = best
        }
    }
}

public actor InMemorySkillXPStore: SkillXPStore {
    private struct Entry: Sendable {
        let skill: Skill
        let xp: Double
        let kind: XPKind
    }

    private struct AwardKey: Hashable, Sendable {
        let workoutID: String
        let kind: XPKind
    }

    private var entries: [Entry] = []
    private var recordedAwards: Set<AwardKey> = []

    public init() {}

    public func append(
        workoutID: String,
        xpBySkill: [Skill: Double],
        kind: XPKind,
        occurredAt: Date
    ) throws {
        try validateXPForAppend(xpBySkill)

        // Ensure adding individually valid values cannot overflow a total and
        // later make the API's JSON encoding fail.
        for (skill, xp) in xpBySkill {
            let existing = entries.lazy
                .filter { $0.skill == skill }
                .reduce(0.0) { $0 + $1.xp }
            guard (existing + xp).isFinite else {
                throw InvalidXPAppend(skill: skill, xp: xp)
            }
        }

        let key = AwardKey(workoutID: workoutID, kind: kind)
        guard recordedAwards.insert(key).inserted else {
            throw DuplicateXPAppend(workoutID: workoutID, kind: kind)
        }

        for (skill, xp) in xpBySkill {
            entries.append(Entry(skill: skill, xp: xp, kind: kind))
        }
    }

    public func totals() -> [SkillTotals] {
        Skill.allCases.map { skill in
            let skillEntries = entries.filter { $0.skill == skill }
            return SkillTotals(
                skill: skill,
                earned: skillEntries
                    .filter { $0.kind == .earned }
                    .reduce(0) { $0 + $1.xp },
                granted: skillEntries
                    .filter { $0.kind == .granted }
                    .reduce(0) { $0 + $1.xp }
            )
        }
    }
}
