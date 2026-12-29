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

    @Test("--force may precede --as")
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

    @Test("A flag-shaped hevy-workout-id is treated as absent, not as a literal value")
    func captureFlagShapedWorkoutIDIsMissing() {
        // Without the `!first.hasPrefix("--")` check, this would bind
        // "--as" itself as the workout ID and then fail one step later on a
        // missing "--as" — the wrong diagnostic for what is really "you left
        // the ID off".
        #expect(throws: QACommandLineError.missingArgument(command: "capture", argument: "hevy-workout-id")) {
            try QACommandLine.parse(["capture", "--as", "heavy-legs"])
        }
    }

    @Test("An empty hevy-workout-id is rejected rather than requesting Hevy's list endpoint")
    func captureBlankWorkoutIDRejected() {
        // `HevyClient.workout(id:)` builds "/v1/workouts/\(id)" with no
        // emptiness check: an empty ID requests Hevy's *list* endpoint, not
        // a 404, and the list envelope decodes cleanly against
        // `HevyWorkout`'s all-optional shape. Without this guard, `capture`
        // would reach that silently instead of failing here with one line
        // of usage.
        #expect(throws: QACommandLineError.invalidValue(
            option: "hevy-workout-id", value: "", reason: "must not be blank"
        )) {
            try QACommandLine.parse(["capture", "", "--as", "heavy-legs"])
        }
    }

    @Test("A whitespace-only hevy-workout-id is rejected too")
    func captureWhitespaceWorkoutIDRejected() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "hevy-workout-id", value: "   ", reason: "must not be blank"
        )) {
            try QACommandLine.parse(["capture", "   ", "--as", "heavy-legs"])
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
        // Without the blank guard, this would return
        // .capture(hevyWorkoutID: "w123", name: "", force: false) — a value
        // that later reaches FixtureCodec.fixtureURL(named:), which resolves
        // an empty name to a sibling of the fixtures directory rather than a
        // file inside it.
        #expect(throws: QACommandLineError.invalidValue(
            option: "--as", value: "", reason: "must not be blank"
        )) {
            try QACommandLine.parse(["capture", "w123", "--as", ""])
        }
    }

    @Test("A whitespace-only --as value is rejected too, not only the literal empty string")
    func captureWhitespaceAsRejected() {
        // Before this guard trimmed, only "" was caught: "--as \"  \"" would
        // have sailed through and produced "tools/qa/fixtures/  .json" — a file
        // whose name is invisible in a directory listing. `QAText.isBlank`
        // is the same trim-then-check-empty rule `QAToolSettings` already
        // uses for environment variables, applied here for the first time
        // to a CLI argument value.
        #expect(throws: QACommandLineError.invalidValue(
            option: "--as", value: "   ", reason: "must not be blank"
        )) {
            try QACommandLine.parse(["capture", "w123", "--as", "   "])
        }
    }

    @Test("A flag-shaped --as value is not silently bound; the real flag it looks like is missing")
    func captureAsFlagShapedValueRejected() {
        // Without the flag-shaped check, this would return
        // .capture(hevyWorkoutID: "w123", name: "--force", force: false) —
        // exactly the failure mode a reviewer demonstrated: someone typing
        // "capture w1 --as --force" believes they set --force, but it is
        // consumed as --as's value instead.
        #expect(throws: QACommandLineError.missingArgument(command: "capture", argument: "--as")) {
            try QACommandLine.parse(["capture", "w123", "--as", "--force"])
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

    @Test("--every may precede --repeat")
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
            option: "send", value: "", reason: "must not be a blank name"
        )) {
            try QACommandLine.parse(["send", ""])
        }
    }

    @Test("send with a whitespace-only name is rejected too")
    func sendWhitespaceNameRejected() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "send", value: "   ", reason: "must not be a blank name"
        )) {
            try QACommandLine.parse(["send", "   "])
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

    @Test("A flag-shaped --repeat value is treated as missing, not parsed as text")
    func sendRepeatFlagShapedValueRejected() {
        // Before this guard, "many" and "--every" would both fail
        // Int(value) and land on the same "must be a positive whole number"
        // diagnostic — technically correct, but for the wrong reason: this
        // is "you left --repeat's value off, and the next flag got mistaken
        // for it", not "you typed a non-number".
        #expect(throws: QACommandLineError.missingArgument(command: "send", argument: "--repeat")) {
            try QACommandLine.parse(["send", "x", "--repeat", "--every"])
        }
    }

    @Test("A flag-shaped --every value is treated as missing, not parsed as a duration")
    func sendEveryFlagShapedValueRejected() {
        #expect(throws: QACommandLineError.missingArgument(command: "send", argument: "--every")) {
            try QACommandLine.parse(["send", "x", "--every", "--repeat"])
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

    @Test("clock advance --force does not swallow the flag as if it were the duration")
    func clockAdvanceFlagShapedDurationRejected() {
        // Without a `!durationText.hasPrefix("--")` check — the same guard
        // `capture`'s and `push`'s positionals already use — this reaches
        // `QADuration.parse("--force")`, which treats "e" as the unit
        // character and throws "\"e\" is not a recognised unit": a
        // confusing diagnostic for what is really "you left the duration
        // off".
        #expect(throws: QACommandLineError.missingArgument(command: "clock advance", argument: "duration")) {
            try QACommandLine.parse(["clock", "advance", "--force"])
        }
    }

    @Test("clock advance 0s parses — the documented way to retry only a failed sweep")
    func clockAdvanceZeroSecondsParses() throws {
        // Task 20 review, Important 1: the client's own 502 diagnostic
        // tells an operator to run `clock advance 0s`; that advice is
        // worthless if this grammar rejects it the way `QADuration.parse`
        // does by default (`send --every 0s` must still be rejected, so the
        // fix is scoped to `clock advance` specifically via
        // `allowZero: true`, not a global relaxation).
        let command = try QACommandLine.parse(["clock", "advance", "0s"])
        #expect(command == .clockAdvance(QADuration(seconds: 0)))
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
            option: "clock set", value: "not-a-date", reason: "must be a valid ISO 8601 date-time"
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

    @Test("clock set --force does not swallow the flag as if it were the date")
    func clockSetFlagShapedDateRejected() {
        // Same family as `clockAdvanceFlagShapedDurationRejected` above:
        // without the guard, this reaches `parseISO8601("--force")`, which
        // fails to parse and throws `invalidValue` with an "ISO 8601"
        // reason — again the wrong diagnostic for a duration/date that was
        // simply never given.
        #expect(throws: QACommandLineError.missingArgument(command: "clock set", argument: "iso8601")) {
            try QACommandLine.parse(["clock", "set", "--force"])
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

    @Test("An empty payload path is rejected")
    func pushBlankPayloadRejected() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "payload", value: "", reason: "must not be blank"
        )) {
            try QACommandLine.parse(["push", ""])
        }
    }

    @Test("An empty --bundle value is rejected")
    func pushBlankBundleRejected() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "--bundle", value: "", reason: "must not be blank"
        )) {
            try QACommandLine.parse(["push", "payload.apns", "--bundle", ""])
        }
    }

    @Test("A whitespace-only --device value is rejected")
    func pushBlankDeviceRejected() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "--device", value: "   ", reason: "must not be blank"
        )) {
            try QACommandLine.parse(["push", "payload.apns", "--device", "   "])
        }
    }

    @Test("A flag-shaped --bundle value is treated as missing, not bound as the bundle ID")
    func pushBundleFlagShapedValueRejected() {
        // Reviewer-demonstrated failure: "push p.apns --bundle --device"
        // previously bound bundleID = "--device" and left device at its
        // default, silently discarding the --device flag that followed.
        #expect(throws: QACommandLineError.missingArgument(command: "push", argument: "--bundle")) {
            try QACommandLine.parse(["push", "p.apns", "--bundle", "--device"])
        }
    }

    @Test("A flag-shaped --device value is treated as missing, not bound as the device")
    func pushDeviceFlagShapedValueRejected() {
        // Reviewer-demonstrated failure: "push p.apns --device --bundle"
        // previously bound device = "--bundle".
        #expect(throws: QACommandLineError.missingArgument(command: "push", argument: "--device")) {
            try QACommandLine.parse(["push", "p.apns", "--device", "--bundle"])
        }
    }

    // MARK: - fight replay

    @Test("fight replay <fixture-path> parses to the fightReplay command")
    func fightReplayParses() throws {
        let command = try QACommandLine.parse(["fight", "replay", "fixtures/moor-bandit-win.json"])
        #expect(command == .fightReplay(fixturePath: "fixtures/moor-bandit-win.json"))
    }

    @Test("fight with no subcommand is a missing argument")
    func fightMissingSubcommand() {
        #expect(throws: QACommandLineError.missingArgument(command: "fight", argument: "replay")) {
            try QACommandLine.parse(["fight"])
        }
    }

    @Test("An unrecognised fight subcommand is unexpected")
    func fightUnknownSubcommand() {
        #expect(throws: QACommandLineError.unexpectedArgument("bogus")) {
            try QACommandLine.parse(["fight", "bogus"])
        }
    }

    @Test("fight replay with no fixture path is a missing argument")
    func fightReplayMissingFixturePath() {
        #expect(throws: QACommandLineError.missingArgument(command: "fight replay", argument: "fixture-path")) {
            try QACommandLine.parse(["fight", "replay"])
        }
    }

    @Test("A flag-shaped fixture path is treated as absent, not as a literal value")
    func fightReplayFlagShapedFixturePathIsMissing() {
        #expect(throws: QACommandLineError.missingArgument(command: "fight replay", argument: "fixture-path")) {
            try QACommandLine.parse(["fight", "replay", "--force"])
        }
    }

    @Test("An empty fixture path is rejected")
    func fightReplayBlankFixturePathRejected() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "fixture-path", value: "", reason: "must not be blank"
        )) {
            try QACommandLine.parse(["fight", "replay", ""])
        }
    }

    @Test("A whitespace-only fixture path is rejected too")
    func fightReplayWhitespaceFixturePathRejected() {
        #expect(throws: QACommandLineError.invalidValue(
            option: "fixture-path", value: "   ", reason: "must not be blank"
        )) {
            try QACommandLine.parse(["fight", "replay", "   "])
        }
    }

    @Test("A stray trailing argument after fight replay's fixture path is unexpected")
    func fightReplayTrailingArgumentUnexpected() {
        #expect(throws: QACommandLineError.unexpectedArgument("extra")) {
            try QACommandLine.parse(["fight", "replay", "fixture.json", "extra"])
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
        for keyword in ["capture", "send", "clock", "push", "reset", "fight", "help"] {
            #expect(QACommandLine.usage.contains(keyword))
        }
    }

    // MARK: - invalidValue's description composes readable English

    // These pin the exact rendered string, by hand, rather than rebuilding
    // it from the same pieces the production code composes it from — a
    // test that reconstructed the expected string via string interpolation
    // of `reason` could not fail if the composition itself read badly, only
    // if it disagreed with itself. Written out literally, a human reading
    // this file can see that both compose into a normal English sentence.

    @Test("A fragment reason composes as a plain sentence")
    func invalidValueDescriptionComposesFragmentReason() {
        let error = QACommandLineError.invalidValue(
            option: "--as", value: "", reason: "must not be blank"
        )
        #expect(error.description == "'--as' was given '': must not be blank.")
    }

    @Test("clock set's own reason — the one call site none of the other description tests covered — composes readably")
    func invalidValueDescriptionComposesClockSetReason() {
        // Fix round 2: this exact call site regressed once, unnoticed,
        // because every description test up to this point exercised either
        // a "must ..." fragment coined for this task or a wrapped
        // QADuration.ParseError sentence — never clock set's own reason
        // text. It had been worded "is not a valid ISO 8601 date-time",
        // which read fine after the old ", which ..." composition but
        // produced "was given 'not-a-date': is not a valid ISO 8601
        // date-time." once the composition switched to a colon — a
        // dangling predicate with no stated subject. Reworded to the same
        // "must be ..." imperative shape every other fragment in this file
        // uses, which reads correctly after a colon.
        let error = QACommandLineError.invalidValue(
            option: "clock set", value: "not-a-date", reason: "must be a valid ISO 8601 date-time"
        )
        #expect(error.description == "'clock set' was given 'not-a-date': must be a valid ISO 8601 date-time.")
    }

    @Test("A wrapped QADuration.ParseError reason — itself a complete sentence — still composes readably")
    func invalidValueDescriptionComposesFullSentenceReason() {
        // Before the "which ..." composition was replaced with a colon,
        // this rendered as "'--every' was given '', which a duration is
        // required, for example \"2d\"." — ungrammatical, because `reason`
        // here is already a full clause, not a continuation of "which".
        let error = QACommandLineError.invalidValue(
            option: "--every",
            value: "",
            reason: QADuration.ParseError.empty.description
        )
        #expect(error.description == "'--every' was given '': a duration is required, for example \"2d\".")
    }

    @Test("A reason that itself repeats the value still reads as two distinct, grammatical clauses")
    func invalidValueDescriptionComposesRepeatedValueReason() {
        // QADuration.ParseError.nonPositive's own description already
        // quotes the offending text ("\"0d\" must be a positive duration"),
        // so the composed result does mention "0d" twice — but as two
        // separate, independently correct clauses ("was given '0d'" and
        // "\"0d\" must be..."), not as one broken sentence.
        let error = QACommandLineError.invalidValue(
            option: "--every",
            value: "0d",
            reason: QADuration.ParseError.nonPositive("0d").description
        )
        #expect(error.description == "'--every' was given '0d': \"0d\" must be a positive duration.")
    }
}
