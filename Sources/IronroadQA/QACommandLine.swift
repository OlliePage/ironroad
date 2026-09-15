import Foundation
import IronroadCore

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
    case fightReplay(fixturePath: String)
    case replay(fromWorkoutID: String?)
    case revise(fixtureName: String, revisionID: String, deleted: Bool)
    case weighIn(kilograms: Double, measuredAt: Date?, readingID: String?)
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
    /// explains why, in UK English. `description` composes it after a
    /// colon rather than continuing a "which …" clause, because `reason` is
    /// sometimes itself a complete sentence — `QADuration.ParseError.description`,
    /// wrapped here by `send --every` and `clock advance`, is one — not
    /// always a short fragment like "must not be blank". A "which …" clause
    /// reads fine for the fragments but is ungrammatical for a sentence like
    /// "a duration is required, for example \"2d\""; a colon reads fine for
    /// both.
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
            return "'\(option)' was given '\(value)': \(reason)."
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
      ironroad-qa fight replay <fixture-path>
      ironroad-qa replay [--from <workout-id>]
      ironroad-qa revise <fixture-name> --revision <stable-id> [--delete]
      ironroad-qa weigh-in <kg> [--at <iso8601>] [--id <mass-uuid>]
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
        case "fight":
            return try parseFight(rest)
        case "replay", "revise", "weigh-in":
            return try parseProgression(command: commandToken, rest: rest)
        case "help":
            guard rest.isEmpty else { throw QACommandLineError.unexpectedArgument(rest[0]) }
            return .help
        default:
            throw QACommandLineError.unknownCommand(commandToken)
        }
    }

    // MARK: - capture

    private static func parseProgression(command: String, rest: [String]) throws -> QACommand {
        var index = 0
        var positional: String?
        if command != "replay" {
            guard let first = rest.first, !first.hasPrefix("--"), !QAText.isBlank(first) else {
                throw QACommandLineError.missingArgument(command: command,
                    argument: command == "revise" ? "fixture-name" : "kg")
            }
            positional = first
            index = 1
        }
        let allowed: Set<String> = switch command {
        case "replay": ["--from"]
        case "revise": ["--revision", "--delete"]
        default: ["--at", "--id"]
        }
        var seen = Set<String>()
        var values: [String: String] = [:]
        while index < rest.count {
            let option = rest[index]
            guard allowed.contains(option) else {
                throw option.hasPrefix("--") ? QACommandLineError.unknownOption(option)
                    : QACommandLineError.unexpectedArgument(option)
            }
            guard seen.insert(option).inserted else {
                throw QACommandLineError.invalidValue(option: option, value: option, reason: "must occur only once")
            }
            if option == "--delete" { index += 1; continue }
            let value = try nextValue(rest, index: &index, command: command, option: option)
            guard !QAText.isBlank(value) else {
                throw QACommandLineError.invalidValue(option: option, value: value, reason: "must not be blank")
            }
            values[option] = value
        }
        if command == "replay" {
            if let id = values["--from"], !QAProgressionValidation.isWorkoutID(id) {
                throw QACommandLineError.invalidValue(option: "--from", value: id, reason: "must be a valid workout ID")
            }
            return .replay(fromWorkoutID: values["--from"])
        }
        if command == "revise" {
            guard let revision = values["--revision"] else {
                throw QACommandLineError.missingArgument(command: command, argument: "--revision")
            }
            guard QAProgressionValidation.isStableID(revision) else {
                throw QACommandLineError.invalidValue(option: "--revision", value: revision,
                    reason: "use 1–128 ASCII letters, digits, '.', '_' or '-'")
            }
            return .revise(fixtureName: positional!, revisionID: revision, deleted: seen.contains("--delete"))
        }
        guard let kilograms = Double(positional!), BodyMass.validate(kilograms: kilograms) else {
            throw QACommandLineError.invalidValue(option: "kg", value: positional!, reason: "must be a finite number from 40 to 250")
        }
        let measuredAt: Date?
        if let raw = values["--at"] {
            guard let date = parseISO8601(raw) else {
                throw QACommandLineError.invalidValue(option: "--at", value: raw, reason: "must be a valid ISO 8601 date-time")
            }
            measuredAt = date
        } else { measuredAt = nil }
        if let id = values["--id"] {
            guard id.hasPrefix("mass-"), let uuid = UUID(uuidString: String(id.dropFirst(5))),
                  id == "mass-" + uuid.uuidString.lowercased() else {
                throw QACommandLineError.invalidValue(option: "--id", value: id, reason: "must be mass- followed by a lowercase UUID")
            }
        }
        return .weighIn(kilograms: kilograms, measuredAt: measuredAt, readingID: values["--id"])
    }

    private static func parseCapture(_ rest: [String]) throws -> QACommand {
        // A missing positional and a flag-shaped one (`capture --as x`, the
        // ID left off entirely) are the same failure: there is no usable ID
        // text at this position either way.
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

        // An ID that is present but blank (`capture "" --as x`) would reach
        // `HevyClient.workout(id:)`, which builds `/v1/workouts/` with no ID
        // segment at all — Hevy's **list** endpoint, not a 404. The list
        // envelope decodes cleanly against `HevyWorkout`'s all-optional
        // shape, so this would surface as a bogus fixture or a confusing
        // `FixtureCodecError.notAWorkout` deep in Task 21 rather than a
        // clean usage error here.
        guard !QAText.isBlank(first) else {
            throw QACommandLineError.invalidValue(
                option: "hevy-workout-id",
                value: first,
                reason: "must not be blank"
            )
        }

        let hevyWorkoutID = first
        var name: String?
        var force = false

        var index = 1
        while index < rest.count {
            let token = rest[index]
            switch token {
            case "--as":
                let value = try nextValue(rest, index: &index, command: "capture", option: "--as")
                // This is a cheap, generic guard on the RAW value only:
                // blank as typed (`--as ""`, or `--as "  "`), checked with
                // the same trim-then-check-empty rule as everywhere else in
                // this module (`QAText.isBlank`), not a bare `.isEmpty`, so
                // `--as "  "` is caught too. It is deliberately NOT the full
                // fixture-name guard. `FixtureCodec.fixtureURL(named:in:)`
                // owns that (Task 19 review, Important 3) and now THROWS
                // `.blankFixtureName`/`.reservedFixtureName` — it no longer
                // resolves a blank name to a sibling of the fixtures
                // directory, which is what this comment used to (and no
                // longer correctly) claim. A name that only becomes blank
                // once reduced to its last path component — `"/"`, `"//"`,
                // `"a/  "` — passes this raw check (it is not blank as
                // typed) and is instead caught later, either by
                // `CaptureFixtureName`'s character check (a bare `"/"`
                // contains no character `^[A-Za-z0-9._-]+$` allows) or by
                // `fixtureURL` itself for a shape that check does not cover.
                // `CaptureCommands` runs both before constructing a
                // `HevyClient`, so the diagnostic still arrives before
                // anything is sent to Hevy — it simply arrives as a data
                // error (exit 65) once the command body runs, rather than a
                // usage error (exit 64) during parsing. That trade-off is
                // deliberate: duplicating fixtureURL's reduction rule here
                // just to catch it one step sooner would risk exactly the
                // drift this module has already been bitten by once (two
                // independent definitions of "blank", Task 19 Important 2).
                guard !QAText.isBlank(value) else {
                    throw QACommandLineError.invalidValue(
                        option: "--as",
                        value: value,
                        reason: "must not be blank"
                    )
                }
                name = value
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
            guard !QAText.isBlank(value) else {
                throw QACommandLineError.invalidValue(
                    option: "send",
                    value: value,
                    reason: "must not be a blank name"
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
                let value = try nextValue(rest, index: &index, command: "send", option: "--repeat")
                guard let parsed = Int(value), parsed > 0 else {
                    throw QACommandLineError.invalidValue(
                        option: "--repeat",
                        value: value,
                        reason: "must be a positive whole number"
                    )
                }
                repeatCount = parsed
            case "--every":
                let value = try nextValue(rest, index: &index, command: "send", option: "--every")
                do {
                    every = try QADuration.parse(value)
                } catch {
                    throw QACommandLineError.invalidValue(
                        option: "--every",
                        value: value,
                        reason: durationFailureReason(error)
                    )
                }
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
            // A missing positional and a flag-shaped one (`clock advance
            // --force`, the duration left off entirely) are the same
            // failure, exactly as `capture`'s and `push`'s positionals
            // already treat it: there is no usable duration text at this
            // position either way. Without this check, `--force` reaches
            // `QADuration.parse`, which reports "\"e\" is not a recognised
            // unit" — a confusing diagnostic for what is really "you left
            // the duration off".
            guard let durationText = remaining.first, !durationText.hasPrefix("--") else {
                throw QACommandLineError.missingArgument(command: "clock advance", argument: "duration")
            }
            let extra = Array(remaining.dropFirst())
            guard extra.isEmpty else {
                throw QACommandLineError.unexpectedArgument(extra[0])
            }
            do {
                // `allowZero: true` — the one caller of `QADuration.parse`
                // that admits it, since `clock advance 0s` is this rig's own
                // documented way to retry a clock move's expiry sweep
                // without moving the clock again (Task 20 review,
                // Important 1). `send --every` deliberately does not pass
                // this: a zero-length repeat interval is meaningless there.
                return .clockAdvance(try QADuration.parse(durationText, allowZero: true))
            } catch {
                throw QACommandLineError.invalidValue(
                    option: "clock advance",
                    value: durationText,
                    reason: durationFailureReason(error)
                )
            }
        case "set":
            // Same family as `clock advance` above: a flag-shaped positional
            // (`clock set --force`) is treated as absent rather than fed to
            // `parseISO8601`, which would otherwise report "must be a valid
            // ISO 8601 date-time" for what is really a missing argument.
            guard let dateText = remaining.first, !dateText.hasPrefix("--") else {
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
                    reason: "must be a valid ISO 8601 date-time"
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
        guard !QAText.isBlank(payloadPath) else {
            throw QACommandLineError.invalidValue(
                option: "payload",
                value: payloadPath,
                reason: "must not be blank"
            )
        }

        var bundleID: String?
        var device = constants.defaultDevice

        var index = 1
        while index < rest.count {
            let token = rest[index]
            switch token {
            case "--bundle":
                let value = try nextValue(rest, index: &index, command: "push", option: "--bundle")
                guard !QAText.isBlank(value) else {
                    throw QACommandLineError.invalidValue(
                        option: "--bundle",
                        value: value,
                        reason: "must not be blank"
                    )
                }
                bundleID = value
            case "--device":
                let value = try nextValue(rest, index: &index, command: "push", option: "--device")
                guard !QAText.isBlank(value) else {
                    throw QACommandLineError.invalidValue(
                        option: "--device",
                        value: value,
                        reason: "must not be blank"
                    )
                }
                device = value
            default:
                throw token.hasPrefix("--")
                    ? QACommandLineError.unknownOption(token)
                    : QACommandLineError.unexpectedArgument(token)
            }
        }

        return .push(payloadPath: payloadPath, bundleID: bundleID, device: device)
    }

    // MARK: - fight

    /// The fight's only subcommand today: `fight replay <fixture-path>`.
    /// Follows `clock`'s shape (a required subcommand token, then that
    /// subcommand's own positional) rather than `capture`'s (`capture
    /// templates` is one of two top-level shapes with no further
    /// subcommand): unlike `clock`, which is a complete command with no
    /// subcommand at all, `fight` alone is never useful — the grammar this
    /// task's interface names is `fight replay <fixture-path>`, so a bare
    /// `fight` is `missingArgument`, not a distinct no-op command.
    private static func parseFight(_ rest: [String]) throws -> QACommand {
        guard let sub = rest.first else {
            throw QACommandLineError.missingArgument(command: "fight", argument: "replay")
        }
        let remaining = Array(rest.dropFirst())

        guard sub == "replay" else {
            throw QACommandLineError.unexpectedArgument(sub)
        }

        // A missing positional and a flag-shaped one are the same failure,
        // exactly as every other command's first positional already treats
        // it (`capture`'s hevy-workout-id, `clock advance`'s duration,
        // `push`'s payload path): there is no usable fixture path at this
        // position either way.
        guard let fixturePath = remaining.first, !fixturePath.hasPrefix("--") else {
            throw QACommandLineError.missingArgument(command: "fight replay", argument: "fixture-path")
        }
        guard !QAText.isBlank(fixturePath) else {
            throw QACommandLineError.invalidValue(
                option: "fixture-path",
                value: fixturePath,
                reason: "must not be blank"
            )
        }

        let extra = Array(remaining.dropFirst())
        guard extra.isEmpty else {
            throw QACommandLineError.unexpectedArgument(extra[0])
        }

        return .fightReplay(fixturePath: fixturePath)
    }

    // MARK: - helpers

    /// Consumes the value that follows the option token at `rest[index]`
    /// (which must be the option flag itself, e.g. `"--as"`) and advances
    /// `index` past both. Throws `missingArgument` both when no further
    /// token remains and when the next token is itself flag-shaped
    /// (`--something`) — without the second check, `capture w1 --as --force`
    /// would silently bind `"--force"` as `--as`'s value and leave `force`
    /// unset, which is exactly the bug this closes. Reuses the same
    /// `hasPrefix("--")` predicate that already separates positionals from
    /// options everywhere else in this parser, applied uniformly to every
    /// option that takes a value rather than only the ones a test happened
    /// to try it against.
    private static func nextValue(
        _ rest: [String],
        index: inout Int,
        command: String,
        option: String
    ) throws -> String {
        index += 1
        guard index < rest.count, !rest[index].hasPrefix("--") else {
            throw QACommandLineError.missingArgument(command: command, argument: option)
        }
        let value = rest[index]
        index += 1
        return value
    }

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
