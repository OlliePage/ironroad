import Foundation
import IronroadCore

/// Parsed before configuration, database access or any service starts.
public enum ServerCommand: Sendable, Equatable {
    case serve
    case printMigrations
    // Each of these works on one player: the owner, unless told whose.
    case rescore(version: Int, operationID: String, userID: String = UserID.owner.rawValue)
    // Owner ruling 12 Oct 2026: re-split every past lifting workout's XP
    // across muscle skills from the cached Hevy templates.
    case reattribute(operationID: String, dryRun: Bool, userID: String = UserID.owner.rawValue)
    // Owner ruling 14 Oct 2026: rules v2 is withdrawn; re-price its debits at
    // the v1 duration cost and rescore the workouts those prices fed. Everybody
    // who was charged one, unless told whose.
    case energyReprice(operationID: String, dryRun: Bool, userID: String? = nil)
    // Task 5 (stage 5 plan): the one previewed, digest-checked correction
    // for the 19 September incident row. No batch form — exactly one
    // workout and one exercise, always.
    case activityCorrectionPreview(workoutID: String, exerciseIndex: Int, userID: String = UserID.owner.rawValue)
    case activityCorrectionApply(
        workoutID: String, exerciseIndex: Int, digest: String, operationID: String, userID: String = UserID.owner.rawValue)
    // `pl-grant-item`: the operator's developer tool. A repeat grants again;
    // the operation name only labels the audit row.
    case grantItem(userID: String, itemID: String, quantity: Int, operationID: String)
    case listUsers
    case listItems(filter: String?)
    case listExercisesWithoutArt
    // `pl-auth`: who plays here, and who is waiting to be let in.
    case accountList
    // Letting people in and out again. `words` are what the person waiting
    // reads out.
    case accountAdmit(words: String, label: String)
    case accountLink(words: String, userID: String, replacing: Bool)
    case accountRefuse(words: String)
    case accountSignOut(userID: String)
    case accountSignOutEveryone(unlinking: Bool)
    case accountClose(userID: String)
    // `pl-account-usage`: what each player made the server do in a month,
    // with a bill shared out by it if there is one.
    case accountUsage(month: String?, bill: Double?)
    // `pl-xp-history`: why one account has the XP it has.
    case accountXP(userID: String, skill: Skill?, since: String?)
    // `pl-data-deletion`: one account's data, copied out or deleted. An erase
    // only looks unless it is told to apply, with the id given twice.
    case accountExport(userID: String, path: String)
    case accountErase(userID: String, apply: Bool, includingOwner: Bool)
    case help
}

public enum ServerCommandLine {
    public static let usage = """
    Usage:
      ironroad-server
      ironroad-server --print-migrations
      ironroad-server rescore --to <version, 8 at most> --operation <stable-name> [--user <user-id>]
      ironroad-server reattribute --operation <stable-name> [--dry-run] [--user <user-id>]
      ironroad-server energy-reprice --operation <stable-name> [--dry-run] [--user <user-id>]
      ironroad-server activity-correction preview --workout <hevy-workout-id> --exercise <index> [--user <user-id>]
      ironroad-server activity-correction apply --workout <hevy-workout-id> --exercise <index> --digest <64 hex> --operation <stable-name> [--user <user-id>]
      ironroad-server grant-item --user <user-id> --item <item-id> --quantity <1-1000> --operation <stable-name>
      ironroad-server list-users
      ironroad-server list-items [filter]
      ironroad-server list-exercises-without-art
      ironroad-server account-list
      ironroad-server account-admit --words <word-word> --label <name>
      ironroad-server account-link --words <word-word> --user <user-id> [--replace]
      ironroad-server account-refuse --words <word-word>
      ironroad-server account-sign-out --user <user-id>
      ironroad-server account-sign-out --all [--unlink]
      ironroad-server account-close --user <user-id>
      ironroad-server account-usage [--month <yyyy-mm>] [--bill <amount>]
      ironroad-server account-xp --user <user-id> [--skill <skill>] [--since <yyyy-mm-dd>]
      ironroad-server account-export --user <user-id> --to <new-file>
      ironroad-server account-erase --user <user-id> [--apply --confirm <same-user-id> [--erase-owner-account]]
      ironroad-server --help
    """

    /// The account commands alone, for the test server's program, which has no others.
    public static func accountUsage(program: String) -> String {
        let commands = usage.split(separator: "\n").filter { $0.contains("ironroad-server account-") }
        return (["Usage:", "  \(program)"] + commands.map { $0.replacingOccurrences(of: "ironroad-server", with: program) })
            .joined(separator: "\n")
    }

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
        if arguments == ["account-list"] { return .accountList }
        if let command = try parseAccountChange(arguments) { return command }
        if arguments.first == "account-usage" {
            let values = try parseFlags(Array(arguments.dropFirst()), withValue: ["--month", "--bill"])
            guard values["--month"]?.wholeMatch(of: #/20[0-9]{2}-(0[1-9]|1[0-2])/#) != nil || values["--month"] == nil,
                  values["--bill"]?.wholeMatch(of: #/[0-9]{1,6}(\.[0-9]{1,2})?/#) != nil || values["--bill"] == nil
            else { throw ParseError.invalidArguments }
            return .accountUsage(month: values["--month"], bill: values["--bill"].flatMap(Double.init))
        }
        if arguments.first == "account-xp" {
            let values = try parseFlags(Array(arguments.dropFirst()), withValue: ["--user", "--skill", "--since"])
            let skill = values["--skill"].flatMap(Skill.init(rawValue:))
            guard let user = values["--user"], isAccountID(user), skill != nil || values["--skill"] == nil,
                  values["--since"]?.wholeMatch(of: #/20[0-9]{2}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])/#) != nil || values["--since"] == nil
            else { throw ParseError.invalidArguments }
            return .accountXP(userID: user, skill: skill, since: values["--since"])
        }
        if arguments.first == "account-export" {
            let values = try parseFlags(Array(arguments.dropFirst()), withValue: ["--user", "--to"])
            guard let user = values["--user"], isAccountID(user), let path = values["--to"], !path.isEmpty, !path.hasPrefix("-")
            else { throw ParseError.invalidArguments }
            return .accountExport(userID: user, path: path)
        }
        if arguments.first == "account-erase" {
            return try parseAccountErase(Array(arguments.dropFirst()))
        }
        if arguments.first == "reattribute" {
            let (operation, dryRun, user) = try parseOperationAndDryRun(Array(arguments.dropFirst()))
            return .reattribute(operationID: operation, dryRun: dryRun, userID: user ?? UserID.owner.rawValue)
        }
        if arguments.first == "energy-reprice" {
            let (operation, dryRun, user) = try parseOperationAndDryRun(Array(arguments.dropFirst()))
            return .energyReprice(operationID: operation, dryRun: dryRun, userID: user)
        }
        guard arguments.first == "rescore" else { throw ParseError.invalidArguments }
        let values = try parseFlags(Array(arguments.dropFirst()), withValue: ["--to", "--operation", "--user"])
        guard let target = values["--to"], !target.isEmpty, target.utf8.allSatisfy({ (48...57).contains($0) }),
              let version = Int(target), let operation = values["--operation"]
        else { throw ParseError.invalidArguments }
        let user = try oneUser(values)
        // Workouts from before outfits have none saved, so rules that pay for
        // outfits would cut each to a quarter of its lifting XP, for good.
        guard ScoringVersion.supported(id: version)?.gearLed == nil else { throw ParseError.invalidArguments }
        do {
            try ProjectionOperations.validateRescore(toScoringVersion: version, operationID: operation)
        } catch { throw ParseError.invalidArguments }
        return .rescore(version: version, operationID: operation, userID: user)
    }

    /// Exact flag sets only, so a batch form (repeated `--workout`/`--exercise`)
    /// or a missing `--digest` on apply cannot silently parse as something
    /// else; either is rejected here, never reaching the store.
    private static func parseActivityCorrection(_ arguments: [String]) throws -> ServerCommand {
        let applies = arguments.first == "apply"
        guard applies || arguments.first == "preview" else { throw ParseError.invalidArguments }
        let values = try parseFlags(Array(arguments.dropFirst()),
                                    withValue: applies ? ["--workout", "--exercise", "--digest", "--operation", "--user"]
                                        : ["--workout", "--exercise", "--user"])
        guard let workoutID = values["--workout"], !workoutID.isEmpty,
              let exerciseIndex = values["--exercise"].flatMap(Int.init), exerciseIndex >= 0
        else { throw ParseError.invalidArguments }
        let user = try oneUser(values)
        guard applies else {
            return .activityCorrectionPreview(workoutID: workoutID, exerciseIndex: exerciseIndex, userID: user)
        }
        guard let digest = values["--digest"], isSixtyFourHex(digest),
              let operationID = values["--operation"], !operationID.isEmpty
        else { throw ParseError.invalidArguments }
        return .activityCorrectionApply(workoutID: workoutID, exerciseIndex: exerciseIndex,
                                        digest: digest, operationID: operationID, userID: user)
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

    /// `--confirm` repeats the exact id, and is refused without `--apply`.
    /// `--erase-owner-account` is refused where it would do nothing, so nobody
    /// learns to type it out of habit. An owner erase without it does parse,
    /// because the erase's own refusal explains more than the usage text can.
    private static func parseAccountErase(_ flags: [String]) throws -> ServerCommand {
        let values = try parseFlags(flags, withValue: ["--user", "--confirm"], alone: ["--apply", "--erase-owner-account"])
        let apply = values["--apply"] != nil
        let includingOwner = values["--erase-owner-account"] != nil
        guard let user = values["--user"], isAccountID(user),
              values["--confirm"] == (apply ? user : nil),
              !includingOwner || (apply && user == UserID.owner.rawValue)
        else { throw ParseError.invalidArguments }
        return .accountErase(userID: user, apply: apply, includingOwner: includingOwner)
    }

    /// Known flags only, each at most once, in any order. A flag that takes no
    /// value is present as an empty string.
    private static func parseFlags(_ flags: [String], withValue: Set<String>, alone: Set<String> = []) throws -> [String: String] {
        var values: [String: String] = [:]
        var index = 0
        while index < flags.count {
            let flag = flags[index]
            guard values[flag] == nil else { throw ParseError.invalidArguments }
            if alone.contains(flag) {
                values[flag] = ""
                index += 1
            } else if withValue.contains(flag), index + 1 < flags.count {
                values[flag] = flags[index + 1]
                index += 2
            } else {
                throw ParseError.invalidArguments
            }
        }
        return values
    }

    /// The commands that let a player in, sign one out or close an account. Nil
    /// for any other command.
    private static func parseAccountChange(_ arguments: [String]) throws -> ServerCommand? {
        let flags = Array(arguments.dropFirst())
        func words(_ values: [String: String]) throws -> String {
            guard let words = values["--words"], words.wholeMatch(of: #/[a-z]{1,20}-[a-z]{1,20}/#) != nil
            else { throw ParseError.invalidArguments }
            return words
        }
        func user(_ values: [String: String]) throws -> String {
            guard let user = values["--user"], isAccountID(user) else { throw ParseError.invalidArguments }
            return user
        }
        switch arguments.first {
        case "account-admit":
            let values = try parseFlags(flags, withValue: ["--words", "--label"])
            guard let label = values["--label"], !label.isEmpty, !label.hasPrefix("-") else { throw ParseError.invalidArguments }
            return .accountAdmit(words: try words(values), label: label)
        case "account-link":
            let values = try parseFlags(flags, withValue: ["--words", "--user"], alone: ["--replace"])
            return .accountLink(words: try words(values), userID: try user(values), replacing: values["--replace"] != nil)
        case "account-refuse":
            return .accountRefuse(words: try words(parseFlags(flags, withValue: ["--words"])))
        case "account-sign-out":
            let values = try parseFlags(flags, withValue: ["--user"], alone: ["--all", "--unlink"])
            if values["--all"] != nil {
                guard values["--user"] == nil else { throw ParseError.invalidArguments }
                return .accountSignOutEveryone(unlinking: values["--unlink"] != nil)
            }
            guard values["--unlink"] == nil else { throw ParseError.invalidArguments }
            return .accountSignOut(userID: try user(values))
        case "account-close":
            return .accountClose(userID: try user(parseFlags(flags, withValue: ["--user"])))
        default:
            return nil
        }
    }

    /// `--apply` is a valid user id, so a flag whose value was forgotten would
    /// otherwise become the account.
    private static func isAccountID(_ value: String) -> Bool { !value.hasPrefix("-") && (try? UserID(value)) != nil }

    /// Whose record a repair command works on: the owner's when it is not said.
    private static func oneUser(_ values: [String: String]) throws -> String {
        guard let user = values["--user"] else { return UserID.owner.rawValue }
        guard isAccountID(user) else { throw ParseError.invalidArguments }
        return user
    }

    /// `--operation <name>` exactly once, `--dry-run` and `--user <id>` at most
    /// once, any order.
    private static func parseOperationAndDryRun(_ flags: [String]) throws -> (String, Bool, String?) {
        let values = try parseFlags(flags, withValue: ["--operation", "--user"], alone: ["--dry-run"])
        // A name that looks like a flag would turn a mistyped rehearsal
        // (`--operation --dry-run`) into a real run.
        guard let operation = values["--operation"], !operation.hasPrefix("-"), ProjectionOperations.isValidOperationID(operation)
        else { throw ParseError.invalidArguments }
        return (operation, values["--dry-run"] != nil, try values["--user"].map { _ in try oneUser(values) })
    }

    private static func isSixtyFourHex(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
