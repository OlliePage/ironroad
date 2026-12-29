import Foundation
import GRDB
import IronroadCore

/// Operator-only aggregate counts; no account identifiers leave the reader.
public enum ExerciseArtworkCoverageReport {
    public struct Gap: Sendable, Equatable {
        public let templateID: String?
        public let title: String
        public let loggedCount: Int
    }

    /// Opens an existing file read-only. Deliberately avoids IronroadDatabase:
    /// its normal initializer migrates and enables WAL before serving traffic.
    public static func read(databasePath: String) throws -> [Gap] {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: databasePath, configuration: configuration)
        return try queue.read { db in
            let rows = try Row.fetchAll(db, sql: """
                WITH occurrences AS (
                    SELECT user_id, workout_id, exercise_index, template_id, title
                    FROM workout_exercise
                    UNION ALL
                    SELECT imported.user_id, imported.workout_id, imported.exercise_index,
                           imported.template_id, imported.title
                    FROM lift_history_exercise imported
                    WHERE NOT EXISTS (
                        SELECT 1 FROM workout_exercise live
                        WHERE live.user_id = imported.user_id
                          AND live.workout_id = imported.workout_id
                          AND live.exercise_index = imported.exercise_index
                    )
                )
                SELECT template_id, MIN(title) AS title, COUNT(*) AS logged_count
                FROM occurrences
                GROUP BY template_id, CASE WHEN template_id IS NULL THEN title ELSE '' END
                ORDER BY template_id IS NULL, logged_count DESC, template_id, title
                """)
            return rows.compactMap { row in
                let templateID: String? = row["template_id"]
                guard ExerciseArtworkCoverage.needsArtwork(templateID: templateID) else { return nil }
                return Gap(templateID: templateID, title: row["title"], loggedCount: row["logged_count"])
            }
        }
    }

    /// Deterministic TSV sections; escape stored text before writing a terminal.
    public static func text(_ rows: [Gap]) -> String {
        let header = "template_id\tlogged_count\ttitle"
        func line(_ row: Gap) -> String {
            "\(field(row.templateID ?? "<missing>"))\t\(row.loggedCount)\t\(field(row.title))"
        }
        return (["Unmapped template IDs", header]
            + rows.filter { $0.templateID != nil }.map(line)
            + ["", "Missing template IDs", header]
            + rows.filter { $0.templateID == nil }.map(line)).joined(separator: "\n")
    }

    private static func field(_ value: String) -> String {
        value.unicodeScalars.map { scalar in
            switch scalar.value {
            case 0x5c: return "\\\\"
            case 0x09: return "\\t"
            case 0x0a: return "\\n"
            case 0x0d: return "\\r"
            default:
                if CharacterSet.controlCharacters.contains(scalar) {
                    return "\\u{\(String(scalar.value, radix: 16))}"
                }
                return String(scalar)
            }
        }.joined()
    }
}
