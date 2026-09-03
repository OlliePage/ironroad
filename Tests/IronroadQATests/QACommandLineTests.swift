import Foundation
import Testing

@testable import IronroadQA

@Suite("QA command-line grammar")
struct QACommandLineTests {

    // MARK: - capture

    @Test("capture <id> --as <name> parses to the capture command")
    func captureParses() throws {
        let command = try QACommandLine.parse(["capture", "w123", "--as", "heavy-legs"])
        #expect(command == .capture(hevyWorkoutID: "w123", name: "heavy-legs", force: false))
    }

    @Test("capture <id> --as <name> --force sets force")
    func captureForceParses() throws {
        let command = try QACommandLine.parse(["capture", "w123", "--as", "heavy-legs", "--force"])
        #expect(command == .capture(hevyWorkoutID: "w123", name: "heavy-legs", force: true))
    }

    @Test("--as may precede --force")
    func captureOptionOrderIndependent() throws {
        let command = try QACommandLine.parse(["capture", "w123", "--force", "--as", "heavy-legs"])
        #expect(command == .capture(hevyWorkoutID: "w123", name: "heavy-legs", force: true))
    }

    @Test("capture templates parses to the captureTemplates command")
    func captureTemplatesParses() throws {
        let command = try QACommandLine.parse(["capture", "templates"])
        #expect(command == .captureTemplates)
    }

    @Test("capture with no hevy-workout-id is a missing argument")
    func captureMissingWorkoutID() {
        #expect(throws: QACommandLineError.missingArgument(command: "capture", argument: "hevy-workout-id")) {
            try QACommandLine.parse(["capture"])
        }
    }

    @Test("capture without --as is a missing argument")
    func captureMissingAs() {
        #expect(throws: QACommandLineError.missingArgument(command: "capture", argument: "--as")) {
            try QACommandLine.parse(["capture", "w123"])
        }
    }

    @Test("capture --as with no value is a missing argument, not an empty one")
    func captureAsWithNoValue() {
        // Without this, the loop would run past the end of `rest` and trap —
        // proof this guard is reachable, not merely defensive-looking.
        #expect(throws: QACommandLineError.missingArgument(command: "capture", argument: "--as")) {
            try QACommandLine.parse(["capture", "w123", "--as"])
        }
    }

    @Test("An empty --as value is rejected rather than reaching the fixture stash")
    func captureEmptyAsRejected() {
        // Without the emptiness guard, this would return
        // .capture(hevyWorkoutID: "w123", name: "", force: false) — a value
        // that later reaches FixtureCodec.fixtureURL(named:), which resolves
        // an empty name to a sibling of the fixtures directory rather than a
        // file inside it.
        #expect(throws: QACommandLineError.invalidValue(
            option: "--as", value: "", reason: "must not be empty"
        )) {
            try QACommandLine.parse(["capture", "w123", "--as", ""])
        }
    }

    @Test("An unknown option under capture is reported as such")
    func captureUnknownOption() {
        #expect(throws: QACommandLineError.unknownOption("--bogus")) {
            try QACommandLine.parse(["capture", "w123", "--as", "n", "--bogus"])
        }
    }

    @Test("A stray positional after capture's options is unexpected")
    func captureTrailingPositionalUnexpected() {
        #expect(throws: QACommandLineError.unexpectedArgument("extra")) {
            try QACommandLine.parse(["capture", "w123", "--as", "n", "extra"])
        }
    }

    @Test("A trailing argument after capture templates is unexpected")
    func captureTemplatesTrailingUnexpected() {
        #expect(throws: QACommandLineError.unexpectedArgument("extra")) {
            try QACommandLine.parse(["capture", "templates", "extra"])
        }
    }

    // MARK: - send

    @Test("send <name> defaults repeat to 1 and every to 1 day")
    func sendDefaults() throws {
        let command = try QACommandLine.parse(["send", "x"])
        #expect(command == .send(names: ["x"], repeatCount: 1, every: QADuration(seconds: 86_400)))
    }

    @Test("send accepts several names")
    func sendSeveralNames() throws {
        let command = try QACommandLine.parse(["send", "x", "y", "z"])
        #expect(command == .send(names: ["x", "y", "z"], repeatCount: 1, every: QADuration(seconds: 86_400)))
    }

    @Test("send --repeat and --every override the defaults")
    func sendRepeatAndEvery() throws {
        let command = try QACommandLine.parse(["send", "x", "--repeat", "60", "--every", "2d"])
        #expect(command == .send(names: ["x"], repeatCount: 60, every: QADuration(seconds: 172_800)))
    }

    @Test("--repeat and --every may precede the options in either order")
    func sendOptionOrderIndependent() throws {
        let command = try QACommandLine.parse(["send", "x", "--every", "2d", "--repeat", "60"])
        #expect(command == .send(names: ["x"], repeatCount: 60, every: QADuration(seconds: 172_800)))
    }

    @Test("send with no names is a missing argument")
    func sendNoNames() {
        #expect(throws: QACommandLineError.missingArgument(command: "send", argument: "name")) {
            try QACommandLine.parse(["send"])
        }
    }

    @Test("send with no names before its options is still a missing argument")
    func sendNoNamesBeforeOptions() {
        #expect(throws: QACommandLineError.missingArgument(command: "send", argument: "name")) {
            try QACommandLine.parse(["send", "--repeat", "5"])
        }
    }

    @Test("send with an empty name is an invalid value")
    func sendEmptyName() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "send", value: "", reason: "must not be an empty name"
        )) {
            try QACommandLine.parse(["send", ""])
        }
    }

    @Test("--repeat 0 is not positive")
    func sendRepeatZero() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "--repeat", value: "0", reason: "must be a positive whole number"
        )) {
            try QACommandLine.parse(["send", "x", "--repeat", "0"])
        }
    }

    @Test("--repeat that is not a number is an invalid value")
    func sendRepeatNotANumber() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "--repeat", value: "many", reason: "must be a positive whole number"
        )) {
            try QACommandLine.parse(["send", "x", "--repeat", "many"])
        }
    }

    @Test("--every 2w has no recognised unit")
    func sendEveryUnknownUnit() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "--every",
            value: "2w",
            reason: QADuration.ParseError.unknownUnit("w").description
        )) {
            try QACommandLine.parse(["send", "x", "--every", "2w"])
        }
    }

    @Test("send --repeat with no value is a missing argument")
    func sendRepeatMissingValue() {
        #expect(throws: QACommandLineError.missingArgument(command: "send", argument: "--repeat")) {
            try QACommandLine.parse(["send", "x", "--repeat"])
        }
    }

    // MARK: - clock

    @Test("clock with no subcommand parses to the clock command")
    func clockParses() throws {
        let command = try QACommandLine.parse(["clock"])
        #expect(command == .clock)
    }

    @Test("clock advance <duration> parses")
    func clockAdvanceParses() throws {
        let command = try QACommandLine.parse(["clock", "advance", "2d"])
        #expect(command == .clockAdvance(QADuration(seconds: 172_800)))
    }

    @Test("clock advance without a duration is a missing argument")
    func clockAdvanceMissingDuration() {
        #expect(throws: QACommandLineError.missingArgument(command: "clock advance", argument: "duration")) {
            try QACommandLine.parse(["clock", "advance"])
        }
    }

    @Test("clock set parses a whole-second ISO 8601 timestamp")
    func clockSetWholeSeconds() throws {
        let command = try QACommandLine.parse(["clock", "set", "2027-01-01T00:00:00Z"])
        guard case let .clockSet(date) = command else {
            Issue.record("Expected .clockSet, got \(command)")
            return
        }
        #expect(abs(date.timeIntervalSince1970 - 1_798_761_600) < 0.001)
    }

    @Test("clock set parses an ISO 8601 timestamp with fractional seconds")
    func clockSetFractionalSeconds() throws {
        let command = try QACommandLine.parse(["clock", "set", "2027-01-01T00:00:00.250Z"])
        guard case let .clockSet(date) = command else {
            Issue.record("Expected .clockSet, got \(command)")
            return
        }
        #expect(abs(date.timeIntervalSince1970 - 1_798_761_600.25) < 0.001)
    }

    @Test("clock set with an unparseable date is an invalid value")
    func clockSetInvalidDate() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "clock set", value: "not-a-date", reason: "is not a valid ISO 8601 date-time"
        )) {
            try QACommandLine.parse(["clock", "set", "not-a-date"])
        }
    }

    @Test("clock set without a date is a missing argument")
    func clockSetMissingDate() {
        #expect(throws: QACommandLineError.missingArgument(command: "clock set", argument: "iso8601")) {
            try QACommandLine.parse(["clock", "set"])
        }
    }

    @Test("A stray trailing argument after clock is unexpected")
    func clockTrailingArgumentUnexpected() {
        #expect(throws: QACommandLineError.unexpectedArgument("nonsense")) {
            try QACommandLine.parse(["clock", "nonsense"])
        }
    }

    @Test("A stray trailing argument after clock advance's duration is unexpected")
    func clockAdvanceTrailingArgumentUnexpected() {
        #expect(throws: QACommandLineError.unexpectedArgument("extra")) {
            try QACommandLine.parse(["clock", "advance", "2d", "extra"])
        }
    }

    // MARK: - push

    @Test("push <payload> defaults bundle to nil and device to booted")
    func pushDefaults() throws {
        let command = try QACommandLine.parse(["push", "payload.apns"])
        #expect(command == .push(payloadPath: "payload.apns", bundleID: nil, device: "booted"))
    }

    @Test("push --bundle and --device override the defaults")
    func pushOverrides() throws {
        let command = try QACommandLine.parse([
            "push", "payload.apns", "--bundle", "uk.co.ollie.ironroad", "--device", "ABCD-1234"
        ])
        #expect(command == .push(
            payloadPath: "payload.apns",
            bundleID: "uk.co.ollie.ironroad",
            device: "ABCD-1234"
        ))
    }

    @Test("push with no payload path is a missing argument")
    func pushMissingPayload() {
        #expect(throws: QACommandLineError.missingArgument(command: "push", argument: "payload")) {
            try QACommandLine.parse(["push"])
        }
    }

    // MARK: - reset, help

    @Test("reset parses with no arguments")
    func resetParses() throws {
        #expect(try QACommandLine.parse(["reset"]) == .reset)
    }

    @Test("A trailing argument after reset is unexpected")
    func resetTrailingArgumentUnexpected() {
        #expect(throws: QACommandLineError.unexpectedArgument("extra")) {
            try QACommandLine.parse(["reset", "extra"])
        }
    }

    @Test("help parses with no arguments")
    func helpParses() throws {
        #expect(try QACommandLine.parse(["help"]) == .help)
    }

    // MARK: - top-level errors

    @Test("An unrecognised command names itself")
    func unknownCommand() {
        #expect(throws: QACommandLineError.unknownCommand("bogus")) {
            try QACommandLine.parse(["bogus"])
        }
    }

    @Test("No arguments at all is treated as no command given")
    func noArgumentsAtAll() {
        #expect(throws: QACommandLineError.unknownCommand("")) {
            try QACommandLine.parse([])
        }
    }

    // MARK: - Constants

    @Test("Custom constants change send's defaults")
    func customConstantsChangeSendDefaults() throws {
        let constants = QACommandLine.Constants(
            defaultRepeatCount: 3,
            defaultEvery: QADuration(seconds: 3_600),
            defaultDevice: "booted"
        )
        let command = try QACommandLine.parse(["send", "x"], constants: constants)
        #expect(command == .send(names: ["x"], repeatCount: 3, every: QADuration(seconds: 3_600)))
    }

    @Test("Custom constants change push's default device")
    func customConstantsChangePushDefaultDevice() throws {
        let constants = QACommandLine.Constants(defaultDevice: "ABCD-EF01")
        let command = try QACommandLine.parse(["push", "payload.apns"], constants: constants)
        #expect(command == .push(payloadPath: "payload.apns", bundleID: nil, device: "ABCD-EF01"))
    }

    // MARK: - usage

    @Test("usage mentions every command")
    func usageMentionsEveryCommand() {
        for keyword in ["capture", "send", "clock", "push", "reset", "help"] {
            #expect(QACommandLine.usage.contains(keyword))
        }
    }
}
