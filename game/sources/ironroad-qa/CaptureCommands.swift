import AsyncHTTPClient
import Foundation
import HevyKit
import IronroadQA

/// Runs `capture <hevy-workout-id> --as <name> [--force]` and
/// `capture templates` — the one command in this rig, and the one file in
/// this executable, that constructs a `HevyClient` and reaches
/// `api.hevyapp.com` (`HevyClient.Configuration.default.baseURL`,
/// `HevyClient.swift:27` — not `api.hevy.com`, a hostname that appears
/// nowhere in this package and that an earlier version of the isolation
/// check below matched by mistake). Every other command talks only to the
/// loopback QA server via `QAServerClient`; this file is the deliberate,
/// sole exception the rig's mechanical isolation check — `grep -rnE
/// "HevyClient\(|api\.hevyapp\.com" game/sources/IronroadQA
/// game/sources/ironroad-qa-server` — does not, and must not, cover: `capture`
/// writes fixtures the QA server later replays from disk, and never runs
/// alongside it or shares a process with it.
///
/// `Entrypoint` resolves `HEVY_API_KEY` from the merged environment and
/// hands it here as a plain `String`; this file passes it to exactly one
/// place, `HevyClient.init(apiKey:httpClient:)`, and never prints, logs, or
/// writes it anywhere else. The Task 21 brief's own mechanical check for
/// that — grepping this directory for the credential variable's name beside
/// a call to print something — is deliberately not quoted verbatim here: a
/// doc comment naming that exact pattern would itself be a line the check
/// matches.
///
/// Every workout-fixture write is guarded, in order, by: the fixture name's
/// character shape (`CaptureFixtureName`, `IronroadQA` — unit-tested),
/// `FixtureCodec.fixtureURL(named:in:)`'s existing blank/reserved-name guard
/// (`IronroadQA` — unit-tested), and the overwrite-without-`--force` check
/// below. All three run, and can all fail, **before** a `HevyClient` is ever
/// constructed — so an invalid `capture` request is refused without
/// anything being sent to Hevy (Task 21 brief: "the name is validated before
/// a `HevyClient` is constructed"). Only `workout.id == requested` and
/// `FixtureReplay.duration(of:)` succeeding (`CaptureValidation`,
/// `IronroadQA` — unit-tested) need the fetched workout itself, so those two
/// run afterwards, before the fixture is written to disk.
///
/// Returns a `QAExitCode` rather than calling `exit` itself, matching
/// `ClockCommands`'s own reasoning — this executable's process lifetime and
/// exit call are `Entrypoint`'s job alone — even though, unlike
/// `ClockCommands`, nothing here owns an `HTTPClient` that must be shut
/// down: `HevyClient(apiKey:httpClient: .shared)` uses AsyncHTTPClient's own
/// globally shared client, which cannot be (and does not need to be) shut
/// down.
enum CaptureCommands {

    static func run(_ command: QACommand, apiKey: String, fixturesDirectory: URL) async -> QAExitCode {
        switch command {
        case let .capture(hevyWorkoutID, name, force):
            return await runCapture(
                hevyWorkoutID: hevyWorkoutID,
                name: name,
                force: force,
                apiKey: apiKey,
                fixturesDirectory: fixturesDirectory
            )
        case .captureTemplates:
            return await runCaptureTemplates(apiKey: apiKey, fixturesDirectory: fixturesDirectory)
        default:
            // `Entrypoint` only ever calls this for the two capture-shaped
            // commands above; anything else is a wiring mistake in this
            // executable, not a state a user's arguments can reach — the
            // same contract `ClockCommands.run`'s own `preconditionFailure`
            // already documents.
            preconditionFailure("CaptureCommands.run was called with a non-capture command: \(command)")
        }
    }

    private static func runCapture(
        hevyWorkoutID: String,
        name: String,
        force: Bool,
        apiKey: String,
        fixturesDirectory: URL
    ) async -> QAExitCode {
        // 1. The fixture name's own character policy — capture-specific,
        // unit-tested in IronroadQA. Nothing below this point has run yet,
        // and no HevyClient exists.
        do {
            try CaptureFixtureName.validate(name)
        } catch let error as CaptureFixtureNameError {
            writeStandardError(error.description)
            return .dataError
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        // 2. FixtureCodec's own blank/reserved-name guard, which also gives
        // us the destination path for the overwrite check below and the
        // eventual write. Still no HevyClient.
        let destination: URL
        do {
            destination = try FixtureCodec.fixtureURL(named: name, in: fixturesDirectory)
        } catch let error as FixtureCodecError {
            writeStandardError(error.description)
            return .dataError
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        // 3. An existing workout fixture is never silently overwritten.
        // Checked before the Hevy fetch below, not only before the write, so
        // a request this command is going to refuse anyway never spends an
        // API call first.
        if !force, FileManager.default.fileExists(atPath: destination.path) {
            writeStandardError(
                "\(destination.path) already exists. Pass --force to overwrite it, "
                    + "or choose a different --as name."
            )
            return .dataError
        }

        // 4. Only now does a HevyClient exist — every guard above has run
        // and passed.
        let client = HevyClient(apiKey: apiKey, httpClient: .shared)

        let workout: HevyWorkout
        do {
            workout = try await client.workout(id: hevyWorkoutID)
        } catch let error as HevyError {
            writeStandardError(error.description)
            return exitCode(for: error)
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        // 5. A fixture the scorer or `send` would refuse is refused here,
        // with its reason, rather than written and refused again on every
        // later replay.
        let duration: TimeInterval
        do {
            duration = try CaptureValidation.validate(workout, requested: hevyWorkoutID)
        } catch let error as CapturedWorkoutError {
            writeStandardError(error.description)
            return .dataError
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        do {
            let data = try FixtureCodec.encode(workout)
            try FileManager.default.createDirectory(at: fixturesDirectory, withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
        } catch {
            writeStandardError("Could not write \(destination.path): \(error)")
            return .ioError
        }

        print(CaptureOutcomeMessage.workoutCaptured(path: destination, workout: workout, duration: duration))
        return .ok
    }

    private static func runCaptureTemplates(apiKey: String, fixturesDirectory: URL) async -> QAExitCode {
        // `capture templates` has no `--as` name to validate and no
        // overwrite guard: the brief is explicit that this file "is always
        // replaced, because it is a snapshot of a library rather than a
        // curated session." It does still refuse an EMPTY library before
        // writing (see the guard below) — that is a content-validity check,
        // not an overwrite guard: a good, non-empty library is always
        // replaced with a good, non-empty one; only the write that would
        // clobber it with `[]` is refused.
        let client = HevyClient(apiKey: apiKey, httpClient: .shared)

        let templates: [HevyExerciseTemplate]
        do {
            templates = try await client.allExerciseTemplates()
        } catch let error as HevyError {
            writeStandardError(error.description)
            return exitCode(for: error)
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        // An empty library is decodable but useless — see
        // FixtureCodecError.emptyExerciseTemplateLibrary's own
        // documentation — and, unlike a merely unusual workout, is
        // GUARANTEED to break the very next `swift test`:
        // CommittedFixturesTests decodes every committed fixture, and
        // decodeExerciseTemplates throws exactly this error for `[]`.
        // Without this guard, `allExerciseTemplates()` returning `[]` (a
        // 200 whose first page has `pageCount: 0` or empty `items` —
        // HevyClient's own documented, reachable shape) would silently
        // overwrite a good committed library, print a success message, and
        // exit 0 — the tool's only signal would be success, with the
        // failure surfacing later as a broken build. Refused here, before
        // the write, for the same reason step 5 of `runCapture` refuses a
        // workout fixture the scorer or `send` would refuse (Task 21
        // review, fix round 1 — the workout-side reasoning in that step
        // applies here too, one type over, and was missed in the first
        // round because it considered only the write-side siblings and not
        // this stricter, guaranteed-to-fire decode gate).
        guard !templates.isEmpty else {
            writeStandardError(FixtureCodecError.emptyExerciseTemplateLibrary.description)
            return .dataError
        }

        let destination = FixtureCodec.exerciseTemplatesURL(in: fixturesDirectory)
        do {
            let data = try FixtureCodec.encode(templates)
            try FileManager.default.createDirectory(at: fixturesDirectory, withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
        } catch {
            writeStandardError("Could not write \(destination.path): \(error)")
            return .ioError
        }

        print(CaptureOutcomeMessage.templatesCaptured(path: destination, count: templates.count))
        return .ok
    }

    /// Maps a `HevyError` the fetch itself threw to a `QAExitCode`.
    ///
    /// `.unauthorised` is a configuration fault — the key this command was
    /// given is wrong or revoked — the same slot the clock commands already
    /// use for a credential mismatch (`ClockCommands.exitCode(for:)`).
    /// `.workoutNotFound` names a bad **value** the operator supplied (a
    /// workout id that does not exist on this Hevy account), which is
    /// exactly `.dataError`'s own purpose elsewhere in this executable.
    /// `.rateLimited`, `.serverError` and `.transport` mean this command
    /// never got a usable response from an external dependency it needed —
    /// `.unavailable`, whose own documentation already covers "the QA server
    /// could not be reached": naming Hevy as a second, legitimate meaning of
    /// that same code, rather than repurposing a different code and
    /// misattributing the failure to the wrong subsystem (the mistake Task
    /// 20's review caught twice, in the 502/503 messages). `.badRequest` and
    /// `.decodingFailed` are this client's own mismatch against Hevy's
    /// actual API shape — never fixed by retrying, and not something the
    /// operator's environment did wrong — so `.software`.
    private static func exitCode(for error: HevyError) -> QAExitCode {
        switch error {
        case .unauthorised:
            return .configuration
        case .workoutNotFound:
            return .dataError
        case .rateLimited, .serverError, .transport:
            return .unavailable
        case .badRequest, .decodingFailed:
            return .software
        }
    }

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
