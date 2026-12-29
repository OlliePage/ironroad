import Foundation

/// One thing wrong with a `ContentDocument`, named precisely enough that
/// Ollie can go straight to the row in DataGrip: which table, which row's
/// id, and what is wrong with it in plain words.
public struct ContentProblem: Sendable, Equatable, Codable, CustomStringConvertible {
    public let table: String     // "diary", "movement", "diary_task", "diary_reward", "document"
    public let row: String       // the row's id; rewards: "<diary>.<tier>.<item>"
    public let message: String

    public init(table: String, row: String, message: String) {
        self.table = table
        self.row = row
        self.message = message
    }

    public var description: String {
        row.isEmpty ? "\(table): \(message)" : "\(table) \(row): \(message)"
    }
}

public struct ContentCheckFailure: Error, Sendable, Equatable {
    public let problems: [ContentProblem]

    public init(problems: [ContentProblem]) {
        self.problems = problems
    }
}
