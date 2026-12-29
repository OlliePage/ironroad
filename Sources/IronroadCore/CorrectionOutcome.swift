import Foundation

public enum CorrectionCause: String, Codable, CaseIterable, Sendable {
    case hevyEdit = "hevy_edit"
    case hevyDelete = "hevy_delete"
    case weighIn = "weigh_in"
    case rescore
}

public enum ProgressionInboxKind: String, Codable, Sendable { case outcome, correction, decayDigest }

/// A correction records current Stats changes caused by an explicit source
/// change. It is separate from immutable workout-earned XP and loot receipts.
public struct CorrectionOutcomePayload: Codable, Equatable, Sendable, Identifiable {
    public let schemaVersion: Int
    public let kind: ProgressionInboxKind
    public let id: String
    public let cause: CorrectionCause
    public let sourceWorkoutID: String?
    public let occurredAt: Date
    public let finalizedAt: Date
    public let skills: [WorkoutOutcomeSkillProgression]
    public let presentation: WorkoutOutcomePresentationPayload
    public let seenAt: Date?

    public init(schemaVersion: Int = 1, id: String, cause: CorrectionCause, sourceWorkoutID: String?,
                occurredAt: Date, finalizedAt: Date, skills: [WorkoutOutcomeSkillProgression],
                presentation: WorkoutOutcomePresentationPayload, seenAt: Date?) {
        self.schemaVersion = schemaVersion
        self.kind = .correction
        self.id = id
        self.cause = cause
        self.sourceWorkoutID = sourceWorkoutID
        self.occurredAt = occurredAt
        self.finalizedAt = finalizedAt
        self.skills = skills
        self.presentation = presentation
        self.seenAt = seenAt
    }

    @discardableResult
    public func validated() throws -> Self {
        guard schemaVersion == 1, kind == .correction else { throw WorkoutOutcomeValidationError.unsupportedSchemaVersion(schemaVersion) }
        guard WorkoutOutcomeIdentifiers.isValidEventID(id) else { throw WorkoutOutcomeValidationError.invalidEventID }
        guard occurredAt.timeIntervalSince1970.isFinite, finalizedAt.timeIntervalSince1970.isFinite,
              finalizedAt >= occurredAt, seenAt.map({ $0.timeIntervalSince1970.isFinite && $0 >= finalizedAt }) ?? true else {
            throw WorkoutOutcomeValidationError.invalidTimestamp
        }
        if let sourceWorkoutID {
            guard !sourceWorkoutID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  sourceWorkoutID.utf8.count <= 256 else { throw WorkoutOutcomeValidationError.invalidSourceIdentifier }
        }
        if cause == .hevyEdit || cause == .hevyDelete {
            guard sourceWorkoutID != nil else { throw WorkoutOutcomeValidationError.invalidSourceIdentifier }
        }
        guard !skills.isEmpty, skills.count <= Skill.allCases.count,
              skills.map(\.skill) == Skill.allCases.filter({ skill in skills.contains { $0.skill == skill } }) else {
            throw WorkoutOutcomeValidationError.invalidSkillOrder
        }
        for row in skills {
            guard row.totalXPBefore.isFinite, row.totalXPBefore >= 0, row.totalXPBefore < Double(Int.max),
                  row.totalXPAfter.isFinite, row.totalXPAfter >= 0, row.totalXPAfter < Double(Int.max),
                  row.levelBefore == LevelCurve.level(forXP: Int(row.totalXPBefore.rounded(.down))),
                  row.levelAfter == LevelCurve.level(forXP: Int(row.totalXPAfter.rounded(.down))), row.levelChange != 0 else {
                throw WorkoutOutcomeValidationError.inconsistentSkillAward
            }
        }
        try presentation.validated()
        guard presentation.category == .correction else { throw WorkoutOutcomeValidationError.inconsistentPresentation }
        return self
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, kind, id, cause, sourceWorkoutID, occurredAt, finalizedAt, skills, presentation, seenAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        kind = try c.decode(ProgressionInboxKind.self, forKey: .kind)
        id = try c.decode(String.self, forKey: .id)
        cause = try c.decode(CorrectionCause.self, forKey: .cause)
        sourceWorkoutID = try c.decodeIfPresent(String.self, forKey: .sourceWorkoutID)
        occurredAt = try c.decode(Date.self, forKey: .occurredAt)
        finalizedAt = try c.decode(Date.self, forKey: .finalizedAt)
        skills = try c.decode([WorkoutOutcomeSkillProgression].self, forKey: .skills)
        presentation = try c.decode(WorkoutOutcomePresentationPayload.self, forKey: .presentation)
        seenAt = try c.decodeIfPresent(Date.self, forKey: .seenAt)
        try validated()
    }

    public func encode(to encoder: Encoder) throws {
        try validated()
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(kind, forKey: .kind)
        try c.encode(id, forKey: .id)
        try c.encode(cause, forKey: .cause)
        try c.encode(sourceWorkoutID, forKey: .sourceWorkoutID)
        try c.encode(occurredAt, forKey: .occurredAt)
        try c.encode(finalizedAt, forKey: .finalizedAt)
        try c.encode(skills, forKey: .skills)
        try c.encode(presentation, forKey: .presentation)
        try c.encode(seenAt, forKey: .seenAt)
    }
}

public enum ProgressionInboxItem: Codable, Equatable, Sendable, Identifiable {
    case outcome(WorkoutOutcomePayload)
    case correction(CorrectionOutcomePayload)
    case decayDigest(DecayDigestOutcomePayload)

    public var id: String { switch self { case .outcome(let value): value.id; case .correction(let value): value.id; case .decayDigest(let value): value.id } }
    public var finalizedAt: Date { switch self { case .outcome(let value): value.finalizedAt; case .correction(let value): value.finalizedAt; case .decayDigest(let value): value.finalizedAt } }
    /// The moment it is listed under. A workout's is its own, as on its page:
    /// its result can arrive days later.
    public var listedAt: Date { workoutOutcome?.occurredAt ?? finalizedAt }
    public var occurredAt: Date { switch self { case .outcome(let value): value.occurredAt; case .correction(let value): value.occurredAt; case .decayDigest(let value): value.occurredAt } }
    /// The order results come in: the one finished first, then what happened
    /// first, for a server may finish several at one moment. The id is random.
    public func finishedBefore(_ other: ProgressionInboxItem) -> Bool {
        (finalizedAt, occurredAt, id) < (other.finalizedAt, other.occurredAt, other.id)
    }
    public var seenAt: Date? { switch self { case .outcome(let value): value.seenAt; case .correction(let value): value.seenAt; case .decayDigest(let value): value.seenAt } }
    public var presentation: WorkoutOutcomePresentationPayload { switch self { case .outcome(let value): value.presentation; case .correction(let value): value.presentation; case .decayDigest(let value): value.presentation } }
    public var workoutOutcome: WorkoutOutcomePayload? { if case .outcome(let value) = self { value } else { nil } }
    public func restoringProgressionBeforeAward() -> ProgressionInboxItem {
        guard case .outcome(let outcome) = self else { return self }
        return .outcome(outcome.restoringProgressionBeforeAward())
    }

    private enum CodingKeys: String, CodingKey { case kind, outcome, correction, decayDigest }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(ProgressionInboxKind.self, forKey: .kind) {
        case .outcome:
            guard !c.contains(.correction), !c.contains(.decayDigest) else { throw WorkoutOutcomeValidationError.inconsistentTotals }
            self = .outcome(try c.decode(WorkoutOutcomePayload.self, forKey: .outcome))
        case .correction:
            guard !c.contains(.outcome), !c.contains(.decayDigest) else { throw WorkoutOutcomeValidationError.inconsistentTotals }
            self = .correction(try c.decode(CorrectionOutcomePayload.self, forKey: .correction))
        case .decayDigest:
            guard !c.contains(.outcome), !c.contains(.correction) else { throw WorkoutOutcomeValidationError.inconsistentTotals }
            self = .decayDigest(try c.decode(DecayDigestOutcomePayload.self, forKey: .decayDigest))
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .outcome(let value):
            try c.encode(ProgressionInboxKind.outcome, forKey: .kind)
            try c.encode(value, forKey: .outcome)
        case .correction(let value):
            try c.encode(ProgressionInboxKind.correction, forKey: .kind)
            try c.encode(value, forKey: .correction)
        case .decayDigest(let value):
            try c.encode(ProgressionInboxKind.decayDigest, forKey: .kind)
            try c.encode(value, forKey: .decayDigest)
        }
    }
}

extension Sequence where Element == ProgressionInboxItem {
    /// Without the result of any workout that one of these says was deleted, or
    /// that is among `others`, deleted on this device: it is off the Log, so
    /// its result has nothing left to open on.
    public func withoutDeletedWorkouts(and others: Set<String> = []) -> [ProgressionInboxItem] {
        let deleted = Set(compactMap { item -> String? in
            guard case .correction(let value) = item, value.cause == .hevyDelete else { return nil }
            return value.sourceWorkoutID
        }).union(others)
        return filter { item in item.workoutOutcome?.workoutID.map(deleted.contains) != true }
    }
}

public enum CorrectionContentV1 {
    public static func make(cause: CorrectionCause, skills: [WorkoutOutcomeSkillProgression]) throws -> WorkoutOutcomePresentationPayload {
        guard !skills.isEmpty else { throw WorkoutOutcomeContentError.invalidFacts }
        let explanation: String
        switch cause {
        case .hevyEdit: explanation = "A log entry was edited."
        case .hevyDelete: explanation = "A log entry was removed."
        case .weighIn: explanation = "Your recorded weight changed."
        case .rescore: explanation = "Scoring was re-run."
        }
        let current = skills.map { row in
            "\(row.skill.displayName) " + (row.levelChange < 0 ? "fell from level \(row.levelBefore) to \(row.levelAfter)" : "is now level \(row.levelAfter)")
        }.joined(separator: "; ")
        return try WorkoutOutcomePresentationPayload(contentVersion: 1, category: .correction,
            categoryIdentifier: .correction, title: "Stats updated", body: explanation + " " + current + ".",
            iconToken: .adventureLog, actionIdentifier: .viewLevels, actionTitle: "View levels", route: .workoutOutcome).validated()
    }
}
