import Foundation

/// Which skills an exercise trains and at which of the two levels, read from
/// the `exercise_attribution` tables in the compiled content copy. Holds roles
/// only; the share a role pays is `MuscleGroupAttribution.Constants`' decision.
public struct ExerciseAttributionTable: Sendable, Equatable {
    public enum Role: String, Sendable {
        case main
        case supporting
    }

    private let rolesByTemplate: [String: [Skill: Role]]

    public init(document: ContentDocument) {
        var byTemplate: [String: [Skill: Role]] = [:]
        // A row with no skill rows is a deliberate "scores nothing", so it
        // must exist in the dictionary as an empty entry.
        for row in document.attribution { byTemplate[row.templateID] = [:] }
        for row in document.attributionSkills {
            guard let skill = Skill(rawValue: row.skill), let role = Role(rawValue: row.role) else { continue }
            byTemplate[row.templateID, default: [:]][skill] = role
        }
        rolesByTemplate = byTemplate
    }

    /// `nil` when the table has no row for the template (fall back to Hevy's
    /// tags); an empty dictionary when the row exists and scores nothing.
    public func roles(for templateID: String) -> [Skill: Role]? {
        rolesByTemplate[templateID]
    }

    public var templateCount: Int { rolesByTemplate.count }

    /// The table the server and app ship inside their binary.
    public static let builtIn: ExerciseAttributionTable = {
        guard let data = BuiltInContent.json.data(using: .utf8) else {
            preconditionFailure("ExerciseAttributionTable.builtIn: BuiltInContent.json is not valid UTF-8")
        }
        do {
            return ExerciseAttributionTable(document: try JSONDecoder().decode(ContentDocument.self, from: data))
        } catch {
            preconditionFailure("ExerciseAttributionTable.builtIn: BuiltInContent.json failed to decode: \(error)")
        }
    }()
}
