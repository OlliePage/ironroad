import Foundation

/// What would tick an open diary task, for the half-height sheet its row
/// opens: an example the player can step, what counts, and which exercises.
/// Optional and additive on `DiaryTaskPayload`, like `advancingTemplateIDs`.
public struct DiaryGuidePayload: Codable, Sendable, Equatable {
    /// Nil where any set or outing will do, and where a task measured
    /// against body weight has no reading to work from.
    public let example: DiaryExample?
    /// What counts, in record-tier words.
    public let note: String?
    /// Library exercises that count, the player's own most recent first.
    public let exercises: [DiaryGuideExercisePayload]
    /// How many more count beyond `exercises`.
    public let moreExercises: Int

    public init(example: DiaryExample?, note: String?, exercises: [DiaryGuideExercisePayload] = [],
                moreExercises: Int = 0) {
        self.example = example
        self.note = note
        self.exercises = exercises
        self.moreExercises = moreExercises
    }
}

public struct DiaryGuideExercisePayload: Codable, Sendable, Equatable, Identifiable {
    public let templateID: String
    public let title: String

    public init(templateID: String, title: String) {
        self.templateID = templateID
        self.title = title
    }

    public var id: String { templateID }
}

/// Builds each open task's guide from the evidence the judge reads.
public enum DiaryGuides {
    /// The most exercises one task lists before "and N more".
    public static let maximumExercises = 8

    public static func guides(
        tasks: [DiaryTask],
        standings: [DiaryStanding],
        evidence: DiaryEvidence,
        library: [DiaryLibraryTemplate],
        rules: DiaryRules = .default
    ) -> [String: DiaryGuidePayload] {
        [:]
    }
}
