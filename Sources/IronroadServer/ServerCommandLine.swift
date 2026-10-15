import Foundation
import IronroadCore

/// Parsed before configuration, database access or any service starts.
public enum ServerCommand: Sendable, Equatable {
    case serve
    case printMigrations
    case rescore(version: Int, operationID: String)
    // Owner ruling 12 Oct 2026: re-split every past lifting workout's XP
    // across muscle skills from the cached Hevy templates.
    case reattribute(operationID: String, dryRun: Bool)
    // Owner ruling 14 Oct 2026: rules v2 is withdrawn; re-price its debits at
    // the v1 duration cost and rescore the workouts those prices fed.
    case energyReprice(operationID: String, dryRun: Bool)
    // Task 5 (stage 5 plan): the one previewed, digest-checked correction
    // for the 19 September incident row. No batch form — exactly one
    // workout and one exercise, always.
    case activityCorrectionPreview(workoutID: String, exerciseIndex: Int)
    case activityCorrectionApply(workoutID: String, exerciseIndex: Int, digest: String, operationID: String)
    // `pl-grant-item`: the operator's developer tool. A repeat grants again;
    // the operation name only labels the audit row.
    case grantItem(userID: String, itemID: String, quantity: Int, operationID: String)
    case listUsers
    case listItems(filter: String?)
    case listExercisesWithoutArt
    case help
}

public enum ServerCommandLine {
    public static let usage = """
    Usage:
      ironroad-server
      ironroad-server --print-migrations
      ironroad-server rescore --to <version> --operation <stable-name>
      ironroad-server reattribute --operation <stable-name> [--dry-run]
      ironroad-server energy-reprice --operation <stable-name> [--dry-run]
      ironroad-server activity-correction preview --workout <hevy-workout-id> --exercise <index>
      ironroad-server activity-correction apply --workout <hevy-workout-id> --exercise <index> --digest <64 hex> --operation <stable-name>
      ironroad-server grant-item --user <user-id> --item <item-id> --quantity <1-1000> --operation <stable-name>
      ironroad-server list-users
      ironroad-server list-items [filter]
      ironroad-server list-exercises-without-art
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
        if arguments == ["list-users"] { return .listUsers }
        if arguments == ["list-exercises-without-art"] { return .listExercisesWithoutArt }
        if arguments.first == "list-items", arguments.count <= 2 {
            guard let filter = arguments.dropFirst().first else { return .listItems(filter: nil) }
            guard !filter.isEmpty, !filter.hasPrefix("-") else { throw ParseError.invalidArguments }
            return .listItems(filter: filter)
        }
        if arguments.first == "grant-item" {
            return try parseGrantItem(Array(arguments.dropFirst()))
        }
        if arguments.first == "reattribute" {
            let (operation, dryRun) = try parseOperationAndDryRun(Array(arguments.dropFirst()))
            return .reattribute(operationID: operation, dryRun: dryRun)
        }
        if arguments.first == "energy-reprice" {
            let (operation, dryRun) = try parseOperationAndDryRun(Array(arguments.dropFirst()))
            return .energyReprice(operationID: operation, dryRun: dryRun)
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

    /// Exactly the four flags, once each, in any order. The item is checked
    /// against the catalogue later, where close matches can be named; the
    /// shape of every value is checked here, before any database opens.
    private static func parseGrantItem(_ flags: [String]) throws -> ServerCommand {
        guard flags.count == 8 else { throw ParseError.invalidArguments }
        var values: [String: String] = [:]
        for index in stride(from: 0, to: flags.count, by: 2) {
            let key = flags[index]
            guard ["--user", "--item", "--quantity", "--operation"].contains(key), values[key] == nil
            else { throw ParseError.invalidArguments }
            values[key] = flags[index + 1]
        }
        guard let user = values["--user"], (try? UserID(user)) != nil,
              let item = values["--item"], !item.isEmpty, !item.hasPrefix("-"),
              let quantityString = values["--quantity"], !quantityString.isEmpty,
              quantityString.utf8.allSatisfy({ (48...57).contains($0) }),
              let quantity = Int(quantityString), (1...1_000).contains(quantity),
              let operation = values["--operation"], ProjectionOperations.isValidOperationID(operation)
        else { throw ParseError.invalidArguments }
        return .grantItem(userID: user, itemID: item, quantity: quantity, operationID: operation)
    }

    /// `--operation <name>` exactly once, `--dry-run` at most once, any order.
    private static func parseOperationAndDryRun(_ flags: [String]) throws -> (String, Bool) {
        var operation: String?
        var dryRun = false
        var index = 0
        while index < flags.count {
            switch flags[index] {
            case "--dry-run" where !dryRun:
                dryRun = true
                index += 1
            case "--operation" where operation == nil && index + 1 < flags.count:
                operation = flags[index + 1]
                index += 2
            default: throw ParseError.invalidArguments
            }
        }
        // A name that looks like a flag would turn a mistyped rehearsal
        // (`--operation --dry-run`) into a real run.
        guard let operation, !operation.hasPrefix("-"), ProjectionOperations.isValidOperationID(operation)
        else { throw ParseError.invalidArguments }
        return (operation, dryRun)
    }

    private static func isSixtyFourHex(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
