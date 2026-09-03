import Foundation

/// One QA session action, already fully parsed and validated against the
/// grammar. `IronroadQA` builds this so it is unit-testable; the executable
/// (`ironroad-qa`) only ever pattern-matches on the result and does the I/O.
public enum QACommand: Equatable, Sendable {
    case capture(hevyWorkoutID: String, name: String, force: Bool)
    case captureTemplates
    case send(names: [String], repeatCount: Int, every: QADuration)
    case clock
    case clockAdvance(QADuration)
    case clockSet(Date)
    case push(payloadPath: String, bundleID: String?, device: String)
    case reset
    case help
}

/// Why `QACommandLine.parse` could not turn a run of arguments into a
/// `QACommand`. Every case names exactly the text a corrected invocation
/// needs to change.
public enum QACommandLineError: Error, Equatable, CustomStringConvertible {
    /// The first argument (or its absence, `""`) does not name a recognised
    /// command.
    case unknownCommand(String)
    /// `command` needed `argument` — a positional, or an option's value —
    /// and no further argument was there to supply it.
    case missingArgument(command: String, argument: String)
    /// `option` looks like a flag (`--something`) but is not recognised for
    /// the command it appeared under.
    case unknownOption(String)
    /// `option` was given `value`, but `value` fails validation. `reason`
    /// explains why, in UK English, fit to print directly.
    case invalidValue(option: String, value: String, reason: String)
    /// An argument was present where the grammar expected nothing more.
    case unexpectedArgument(String)

    public var description: String {
        switch self {
        case .unknownCommand(let name):
            return name.isEmpty
                ? "No command given."
                : "Unknown command '\(name)'."
        case let .missingArgument(command, argument):
            return "'\(command)' needs \(argument), which was not given."
        case .unknownOption(let option):
            return "Unknown option '\(option)'."
        case let .invalidValue(option, value, reason):
            return "'\(option)' was given '\(value)', which \(reason)."
        case .unexpectedArgument(let argument):
            return "Unexpected argument '\(argument)'."
        }
    }
}

/// The `ironroad-qa` grammar: a hand-written recursive-descent parser over
/// the fixed set of commands below. Five commands, each with at most two
/// options, do not justify pulling in `swift-argument-parser`.
public enum QACommandLine {

    /// Every default `parse` falls back to when an optional part of the
    /// grammar is omitted, so a caller can retune them without editing the
    /// parser.
    public struct Constants: Sendable, Equatable {
        public var defaultRepeatCount: Int = 1
        public var defaultEvery: QADuration = QADuration(seconds: 86_400)
        public var defaultDevice: String = "booted"

        public init(
            defaultRepeatCount: Int = 1,
            defaultEvery: QADuration = QADuration(seconds: 86_400),
            defaultDevice: String = "booted"
        ) {
            self.defaultRepeatCount = defaultRepeatCount
            self.defaultEvery = defaultEvery
            self.defaultDevice = defaultDevice
        }

        public static let `default` = Constants()
    }

    /// One line per command, UK English, printed on `help` and alongside
    /// every parse error.
    public static let usage = """
    Usage:
      ironroad-qa capture <hevy-workout-id> --as <name> [--force]
      ironroad-qa capture templates
      ironroad-qa send <name>... [--repeat <n>] [--every <duration>]
      ironroad-qa clock
      ironroad-qa clock advance <duration>
      ironroad-qa clock set <iso8601>
      ironroad-qa push <payload.apns> [--bundle <id>] [--device <udid|booted>]
      ironroad-qa reset
      ironroad-qa help
    """

    /// `arguments` excludes the executable name (`CommandLine.arguments.dropFirst()`).
    public static func parse(
        _ arguments: [String],
        constants: Constants = .default
    ) throws -> QACommand {
        guard let commandToken = arguments.first else {
            throw QACommandLineError.unknownCommand("")
        }
        let rest = Array(arguments.dropFirst())

        switch commandToken {
        case "capture":
            return try parseCapture(rest)
        case "send":
            return try parseSend(rest, constants: constants)
        case "clock":
            return try parseClock(rest)
        case "push":
            return try parsePush(rest, constants: constants)
        case "reset":
            guard rest.isEmpty else { throw QACommandLineError.unexpectedArgument(rest[0]) }
            return .reset
        case "help":
            guard rest.isEmpty else { throw QACommandLineError.unexpectedArgument(rest[0]) }
            return .help
        default:
            throw QACommandLineError.unknownCommand(commandToken)
        }
    }

    // MARK: - capture

    private static func parseCapture(_ rest: [String]) throws -> QACommand {
        guard let first = rest.first, !first.hasPrefix("--") else {
            throw QACommandLineError.missingArgument(command: "capture", argument: "hevy-workout-id")
        }

        if first == "templates" {
            let remaining = Array(rest.dropFirst())
            guard remaining.isEmpty else {
                throw QACommandLineError.unexpectedArgument(remaining[0])
            }
            return .captureTemplates
        }

        let hevyWorkoutID = first
        var name: String?
        var force = false

        var index = 1
        while index < rest.count {
            let token = rest[index]
            switch token {
            case "--as":
                index += 1
                guard index < rest.count else {
                    throw QACommandLineError.missingArgument(command: "capture", argument: "--as")
                }
                let value = rest[index]
                // FixtureCodec.fixtureURL(named: "") resolves to a sibling of
                // the fixtures directory, not a file inside it — an empty
                // name must never reach it.
                guard !value.isEmpty else {
                    throw QACommandLineError.invalidValue(
                        option: "--as",
                        value: value,
                        reason: "must not be empty"
                    )
                }
                name = value
                index += 1
            case "--force":
                force = true
                index += 1
            default:
                throw token.hasPrefix("--")
                    ? QACommandLineError.unknownOption(token)
                    : QACommandLineError.unexpectedArgument(token)
            }
        }

        guard let resolvedName = name else {
            throw QACommandLineError.missingArgument(command: "capture", argument: "--as")
        }

        return .capture(hevyWorkoutID: hevyWorkoutID, name: resolvedName, force: force)
    }

    // MARK: - send

    private static func parseSend(_ rest: [String], constants: Constants) throws -> QACommand {
        var names: [String] = []
        var index = 0
        while index < rest.count, !rest[index].hasPrefix("--") {
            let value = rest[index]
            guard !value.isEmpty else {
                throw QACommandLineError.invalidValue(
                    option: "send",
                    value: value,
                    reason: "must not be an empty name"
                )
            }
            names.append(value)
            index += 1
        }
        guard !names.isEmpty else {
            throw QACommandLineError.missingArgument(command: "send", argument: "name")
        }

        var repeatCount = constants.defaultRepeatCount
        var every = constants.defaultEvery

        while index < rest.count {
            let token = rest[index]
            switch token {
            case "--repeat":
                index += 1
                guard index < rest.count else {
                    throw QACommandLineError.missingArgument(command: "send", argument: "--repeat")
                }
                let value = rest[index]
                guard let parsed = Int(value), parsed > 0 else {
                    throw QACommandLineError.invalidValue(
                        option: "--repeat",
                        value: value,
                        reason: "must be a positive whole number"
                    )
                }
                repeatCount = parsed
                index += 1
            case "--every":
                index += 1
                guard index < rest.count else {
                    throw QACommandLineError.missingArgument(command: "send", argument: "--every")
                }
                let value = rest[index]
                do {
                    every = try QADuration.parse(value)
                } catch {
                    throw QACommandLineError.invalidValue(
                        option: "--every",
                        value: value,
                        reason: durationFailureReason(error)
                    )
                }
                index += 1
            default:
                throw token.hasPrefix("--")
                    ? QACommandLineError.unknownOption(token)
                    : QACommandLineError.unexpectedArgument(token)
            }
        }

        return .send(names: names, repeatCount: repeatCount, every: every)
    }

    // MARK: - clock

    private static func parseClock(_ rest: [String]) throws -> QACommand {
        guard let sub = rest.first else {
            return .clock
        }
        let remaining = Array(rest.dropFirst())

        switch sub {
        case "advance":
            guard let durationText = remaining.first else {
                throw QACommandLineError.missingArgument(command: "clock advance", argument: "duration")
            }
            let extra = Array(remaining.dropFirst())
            guard extra.isEmpty else {
                throw QACommandLineError.unexpectedArgument(extra[0])
            }
            do {
                return .clockAdvance(try QADuration.parse(durationText))
            } catch {
                throw QACommandLineError.invalidValue(
                    option: "clock advance",
                    value: durationText,
                    reason: durationFailureReason(error)
                )
            }
        case "set":
            guard let dateText = remaining.first else {
                throw QACommandLineError.missingArgument(command: "clock set", argument: "iso8601")
            }
            let extra = Array(remaining.dropFirst())
            guard extra.isEmpty else {
                throw QACommandLineError.unexpectedArgument(extra[0])
            }
            guard let date = parseISO8601(dateText) else {
                throw QACommandLineError.invalidValue(
                    option: "clock set",
                    value: dateText,
                    reason: "is not a valid ISO 8601 date-time"
                )
            }
            return .clockSet(date)
        default:
            throw QACommandLineError.unexpectedArgument(sub)
        }
    }

    // MARK: - push

    private static func parsePush(_ rest: [String], constants: Constants) throws -> QACommand {
        guard let payloadPath = rest.first, !payloadPath.hasPrefix("--") else {
            throw QACommandLineError.missingArgument(command: "push", argument: "payload")
        }

        var bundleID: String?
        var device = constants.defaultDevice

        var index = 1
        while index < rest.count {
            let token = rest[index]
            switch token {
            case "--bundle":
                index += 1
                guard index < rest.count else {
                    throw QACommandLineError.missingArgument(command: "push", argument: "--bundle")
                }
                bundleID = rest[index]
                index += 1
            case "--device":
                index += 1
                guard index < rest.count else {
                    throw QACommandLineError.missingArgument(command: "push", argument: "--device")
                }
                device = rest[index]
                index += 1
            default:
                throw token.hasPrefix("--")
                    ? QACommandLineError.unknownOption(token)
                    : QACommandLineError.unexpectedArgument(token)
            }
        }

        return .push(payloadPath: payloadPath, bundleID: bundleID, device: device)
    }

    // MARK: - helpers

    /// `QADuration.parse`'s only throwing type is `QADuration.ParseError`,
    /// which is itself `CustomStringConvertible`; this reaches its
    /// `description` without the caller needing to know that concrete type.
    private static func durationFailureReason(_ error: Error) -> String {
        (error as? QADuration.ParseError)?.description ?? "\(error)"
    }

    /// Accepts both `2027-01-01T00:00:00Z` and `2027-01-01T00:00:00.500Z`:
    /// `ISO8601DateFormatter` rejects fractional seconds unless
    /// `.withFractionalSeconds` is set, and rejects a whole-second timestamp
    /// when it is — so both option sets are tried in turn rather than one
    /// formatter being asked to handle both.
    private static func parseISO8601(_ text: String) -> Date? {
        let withFractionalSeconds = ISO8601DateFormatter()
        withFractionalSeconds.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractionalSeconds.date(from: text) {
            return date
        }

        let wholeSeconds = ISO8601DateFormatter()
        wholeSeconds.formatOptions = [.withInternetDateTime]
        return wholeSeconds.date(from: text)
    }
}
