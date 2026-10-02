import Foundation

/// Parsed before configuration, database access or any service starts.
public enum ServerCommand: Sendable, Equatable {
    case serve
    case printMigrations
    case rescore(version: Int, operationID: String)
    // Task 5 (stage 5 plan): the one previewed, digest-checked correction
    // for the 19 September incident row. No batch form — exactly one
    // workout and one exercise, always.
    case activityCorrectionPreview(workoutID: String, exerciseIndex: Int)
    case activityCorrectionApply(workoutID: String, exerciseIndex: Int, digest: String, operationID: String)
    case help
}

public enum ServerCommandLine {
    public static let usage = """
    Usage:
      ironroad-server
      ironroad-server --print-migrations
      ironroad-server rescore --to <version> --operation <stable-name>
      ironroad-server activity-correction preview --workout <hevy-workout-id> --exercise <index>
      ironroad-server activity-correction apply --workout <hevy-workout-id> --exercise <index> --digest <64 hex> --operation <stable-name>
      ironroad-server --help
    """

    public enum ParseError: Error, Sendable, Equatable {
        case invalidArguments
    }

    public static func parse(_ arguments: [String]) throws -> ServerCommand {
        if arguments.isEmpty { return .serve }
        if arguments == ["--print-migrations"] { return .printMigrations }
        if arguments == ["--help"] || arguments == ["help"] { return .help }
        if arguments.first == "activity-correction" {
            return try parseActivityCorrection(Array(arguments.dropFirst()))
        }
        guard arguments.first == "rescore", arguments.count == 5 else {
            throw ParseError.invalidArguments
        }
        var version: Int?
        var operation: String?
        for index in stride(from: 1, to: arguments.count, by: 2) {
            let value = arguments[index + 1]
            switch arguments[index] {
            case "--to" where version == nil:
                guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }),
                      let parsed = Int(value) else { throw ParseError.invalidArguments }
                version = parsed
            case "--operation" where operation == nil:
                operation = value
            default: throw ParseError.invalidArguments
            }
        }
        guard let version, let operation else { throw ParseError.invalidArguments }
        do {
            try ProjectionOperations.validateRescore(toScoringVersion: version, operationID: operation)
        } catch { throw ParseError.invalidArguments }
        return .rescore(version: version, operationID: operation)
    }

    /// `preview --workout <id> --exercise <index>` (5 tokens) or
    /// `apply --workout <id> --exercise <index> --digest <64 hex> --operation <name>`
    /// (9 tokens) — exact flag sets only, so a batch form (repeated
    /// `--workout`/`--exercise`) or a missing `--digest` on apply cannot
    /// silently parse as something else; either is rejected here, never
    /// reaching the store.
    private static func parseActivityCorrection(_ arguments: [String]) throws -> ServerCommand {
        guard let mode = arguments.first else { throw ParseError.invalidArguments }
        let flags = Array(arguments.dropFirst())
        var values: [String: String] = [:]
        guard flags.count.isMultiple(of: 2) else { throw ParseError.invalidArguments }
        for index in stride(from: 0, to: flags.count, by: 2) {
            let key = flags[index]
            guard values[key] == nil else { throw ParseError.invalidArguments } // no repeated flag: no batch form
            values[key] = flags[index + 1]
        }
        guard let workoutID = values["--workout"], !workoutID.isEmpty,
              let exerciseString = values["--exercise"], let exerciseIndex = Int(exerciseString), exerciseIndex >= 0
        else { throw ParseError.invalidArguments }

        switch mode {
        case "preview":
            guard values.count == 2 else { throw ParseError.invalidArguments }
            return .activityCorrectionPreview(workoutID: workoutID, exerciseIndex: exerciseIndex)
        case "apply":
            guard values.count == 4,
                  let digest = values["--digest"], isSixtyFourHex(digest),
                  let operationID = values["--operation"], !operationID.isEmpty
            else { throw ParseError.invalidArguments }
            return .activityCorrectionApply(workoutID: workoutID, exerciseIndex: exerciseIndex,
                                            digest: digest, operationID: operationID)
        default:
            throw ParseError.invalidArguments
        }
    }

    private static func isSixtyFourHex(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
