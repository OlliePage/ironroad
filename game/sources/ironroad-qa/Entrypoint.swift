import AsyncHTTPClient
import Foundation
import IronroadQA

/// Every exit status `ironroad-qa` can return, named so a script driving
/// this CLI can distinguish "the operation was refused" from "the tool
/// itself is misconfigured" without parsing prose. Most are numbered after
/// the closest `sysexits(3)` equivalent where one exists (`EX_USAGE` 64,
/// `EX_DATAERR` 65, `EX_UNAVAILABLE` 69, `EX_SOFTWARE` 70, `EX_IOERR` 74,
/// `EX_CONFIG` 78) — `ok`, `refused`, `partialEffectDoNotRepeat` and
/// `noEffectSafeToRetry` are this tool's own, not a sysexits borrowing.
///
/// The last two deliberately do **not** use 71 and 72's actual sysexits
/// meanings (`EX_OSERR`, `EX_OSFILE`) even though nothing else here claims
/// either number: `EX_OSFILE` ("a critical OS file is missing") would
/// actively counter-signal in a rig that already routes a genuinely missing
/// critical file — a missing `QA_TLS_CERTIFICATE` — to 78, and the honest
/// sysexits fit for "safe to retry" is `EX_TEMPFAIL` (75), which
/// `serverStillRunning` below already claims for its own, unrelated reason.
/// Forcing either new code into a sysexits slot it would only collide with
/// or misrepresent was rejected in favour of declaring both this tool's
/// own — the "do not repeat" vs "safe to retry" distinction they exist to
/// encode matters more than a numbering this rig cannot fully honour
/// anyway (recorded in the plan at `68f3007`, so the two agree).
///
/// `clock`, `clock advance` and `clock set` are implemented (Task 20, via
/// `ClockCommands`); `capture` and `capture templates` are implemented
/// (Task 21, via `CaptureCommands`); `send` is implemented (Task 22, via
/// `SendCommands`); `reset` is implemented (Task 24, via `ResetCommand`);
/// `push` is implemented (Task 25, via `PushCommand`) — every command but
/// `help` now has a body; the `default` branch in `main()` below exists only
/// as a backstop against a future command being declared here without one.
/// They were all declared together, rather than added one at a time, so a
/// later task never had to renumber one a script had already started
/// depending on.
enum QAExitCode: Int32 {
    case ok = 0
    /// The QA server refused the request outright — for example, a `clock
    /// set` that would move the clock backwards.
    case refused = 1
    case usage = 64
    case dataError = 65
    /// The QA server could not be reached, (for `push`) `xcrun` is absent,
    /// or (for `capture`, the one command that reaches an external
    /// dependency outside this rig at all) Hevy itself did not answer
    /// usably — rate-limited, a 5xx, or the connection failed outright. This
    /// code alone does not distinguish which of those it was; the printed
    /// message always names the actual subsystem (`HevyError.description`
    /// says "Hevy …" explicitly), so a human reading the output is never
    /// left guessing even though a script checking only the number is.
    case unavailable = 69
    /// The command ran but the operation itself failed — for example, a
    /// `send` replay the server rejected after accepting the request.
    case software = 70
    /// A request had a side effect that did not fully complete, and
    /// repeating the same request would compound that side effect rather
    /// than fix it. `clock advance`/`clock set`'s 502 is this: the clock
    /// moved, but the QA server's expiry sweep at the new instant failed.
    /// Never retry the same command on this exit code — see the printed
    /// message for the safe next step. Distinct from `.software` so a
    /// script driving this CLI can tell "do not retry" apart from every
    /// other kind of failure without parsing prose (Task 20 review, the
    /// Minor on 502 and 503 sharing one exit code).
    case partialEffectDoNotRepeat = 71
    /// A request had no effect at all — nothing changed — so retrying it is
    /// safe. `clock advance`/`clock set`'s 503 is this: the move itself
    /// failed before the QA server's expiry sweep could even run.
    case noEffectSafeToRetry = 72
    case ioError = 74
    case serverStillRunning = 75
    case configuration = 78
}

/// `ironroad-qa`'s composition root. Deliberately thin: the grammar lives in
/// `QACommandLine` and the settings resolution in `QAToolSettings`, both in
/// `IronroadQA` and both unit-tested there — this file only reads the
/// environment, parses, and dispatches. Each command's body is added here by
/// Tasks 20–25, one at a time; until a given command gains one, it falls
/// through to the final two lines below and exits `.software` with "not
/// implemented yet".
///
/// Every command that talks to the QA server follows the same shape, set by
/// Task 20: build a `QAServerClient` (and the `HTTPClient` backing it), hand
/// it and the parsed `QACommand` to that command's own file (`ClockCommands`;
/// later tasks add their own), then shut the `HTTPClient` down and `exit`
/// with whatever `QAExitCode` the command decided. AsyncHTTPClient traps at
/// deinit if a client is released without being shut down, so that shutdown
/// must run on every exit path a command can take — which is exactly why the
/// command bodies return a `QAExitCode` rather than calling `exit` themselves.
///
/// `capture` and `capture templates` (Task 21, `CaptureCommands`) are the
/// one exception to that shape: they never talk to the QA server at all, so
/// there is no `QAServerClient` and no owned `HTTPClient` to build or shut
/// down. `HevyClient(apiKey:httpClient: .shared)` uses AsyncHTTPClient's own
/// globally shared client instead, which cannot be shut down by a caller and
/// does not need to be — this process exits shortly after either way. The
/// command bodies still return a `QAExitCode` rather than calling `exit`
/// themselves, for the same reason every other command's does: `Entrypoint`
/// stays the one place that terminates the process.
@main
struct Entrypoint {
    static func main() async {
        let realEnvironment = ProcessInfo.processInfo.environment
        let settings = QAToolSettings.fromEnvironment(realEnvironment)

        // Parse before touching qa.env. The brief originally called for
        // loading qa.env first, but that let a malformed file (a bare
        // pasted credential, missing its `KEY=` prefix — precisely the
        // mistake `QAEnvironmentFile.FileError.malformedLine`'s own
        // documentation anticipates) disable `help` and the parse-error
        // path themselves: the one command, and the one path, that could
        // actually tell the operator how to fix it. Parsing first means a
        // bad invocation (`bogus`) or a request for `help` never touches
        // qa.env at all, so neither can be taken down by it (Task 19
        // review, Important 4).
        let arguments = Array(CommandLine.arguments.dropFirst())
        let command: QACommand
        do {
            command = try QACommandLine.parse(arguments)
        } catch {
            let description = (error as? QACommandLineError)?.description ?? "\(error)"
            writeStandardError(description)
            writeStandardError(QACommandLine.usage)
            exit(QAExitCode.usage.rawValue)
        }

        guard command != .help else {
            print(QACommandLine.usage)
            exit(QAExitCode.ok.rawValue)
        }

        // Not every command needs a credential out of qa.env (the clock
        // commands do — see below — and `capture`/`capture templates`,
        // below, need `HEVY_API_KEY`); loading it unconditionally here for every
        // other command too is a simplicity choice, not a requirement every
        // command shares — it means one load site rather than each command
        // body deciding for itself whether to read qa.env. `help` (already
        // handled above) is the one command exempted, so it can never be
        // disabled by a malformed file. `QAEnvironmentFile.load`'s own
        // contract is "real environment wins": a key already present in
        // `realEnvironment` — blank or not — is left untouched; only a key
        // missing from it altogether is filled in from the file.
        let mergedEnvironment: [String: String]
        do {
            mergedEnvironment = try QAEnvironmentFile.load(from: settings.environmentFile, into: realEnvironment)
        } catch {
            writeStandardError("\(error)")
            exit(QAExitCode.dataError.rawValue)
        }

        switch command {
        case .clock, .clockAdvance, .clockSet:
            await runClockCommand(
                command,
                settings: settings,
                environment: mergedEnvironment,
                realEnvironment: realEnvironment
            )
        case .capture, .captureTemplates:
            await runCaptureCommand(command, settings: settings, environment: mergedEnvironment)
        case .send:
            await runSendCommand(
                command,
                settings: settings,
                environment: mergedEnvironment,
                realEnvironment: realEnvironment
            )
        case .reset:
            await runResetCommand(
                settings: settings,
                environment: mergedEnvironment,
                realEnvironment: realEnvironment
            )
        case .push:
            // Like `capture`, `push` talks to no QA server at all — no
            // `QAServerClient` and no owned `HTTPClient` to build or shut
            // down. See `PushCommand`'s own documentation.
            exit(PushCommand.run(command, settings: settings).rawValue)
        case .fightReplay:
            await runFightCommand(
                command,
                settings: settings,
                environment: mergedEnvironment,
                realEnvironment: realEnvironment
            )
        case .replay, .revise, .weighIn:
            await runProgressionCommand(command, settings: settings,
                environment: mergedEnvironment, realEnvironment: realEnvironment)
        default:
            writeStandardError("Not implemented yet.")
            exit(QAExitCode.software.rawValue)
        }
    }

    /// Resolves the two credentials every server-talking command needs,
    /// checks the TLS certificate, and builds a `QAServerClient` and the
    /// `HTTPClient` backing it. Calls `exit(.configuration)` directly on any
    /// failure — never returns in that case — so a caller can treat this as
    /// always producing a usable pair.
    ///
    /// Shared by `runClockCommand` (Task 20) and `runSendCommand` (Task 22):
    /// both talk to the same QA server with the same two credentials and the
    /// same certificate, and duplicating this setup across two functions
    /// would leave the certificate diagnostics and the credential-missing
    /// message able to drift apart from each other — exactly the kind of gap
    /// this rig's own lessons warn about elsewhere. `runCaptureCommand`
    /// deliberately does *not* share this helper: it needs a different
    /// credential (`HEVY_API_KEY`) and no `QAServerClient` at all — see its
    /// own documentation.
    ///
    /// `realEnvironment` is passed separately from `environment` (the
    /// qa.env-merged one) purely so the certificate check below can tell
    /// "the operator set `QA_TLS_CERTIFICATE`" from "this is the built-in
    /// default" — `settings.certificatePath` itself, already resolved by
    /// `QAToolSettings.fromEnvironment(realEnvironment)` before this
    /// function is ever called, cannot be asked which of the two it came
    /// from.
    private static func makeServerClient(
        settings: QAToolSettings,
        environment: [String: String],
        realEnvironment: [String: String]
    ) async -> (client: QAServerClient, httpClient: HTTPClient) {
        guard let webhookSecret = requiredCredential(named: "HEVY_WEBHOOK_SECRET", from: environment, settings: settings)
        else {
            exit(QAExitCode.configuration.rawValue)
        }
        guard let readAPIKey = requiredCredential(named: "READ_API_KEY", from: environment, settings: settings) else {
            exit(QAExitCode.configuration.rawValue)
        }

        // A missing certificate file is a client-configuration fault, not
        // "the server is not running" — but `QAServerClient` itself never
        // checks (see its own documentation), so without this it would
        // surface only once the first request fails, wrapped in a
        // confusing `NIOSSLError` inside `.unreachable`, exit 69, with no
        // hint that the fix is on this machine rather than the server. This
        // rig regenerates certificates on `reset`, so a stale path here is a
        // realistic state, not a hypothetical one (Task 20 review,
        // Important 4).
        guard FileManager.default.fileExists(atPath: settings.certificatePath) else {
            if isPresentAndNotBlank(realEnvironment["QA_TLS_CERTIFICATE"]) {
                // The operator explicitly named this path — reuse
                // production's own "missing TLS file" diagnostic verbatim,
                // by calling the public type that owns it, rather than
                // inlining a second copy of its text (Task 20 review
                // round 2: the earlier version of this branch was exactly
                // such a second copy).
                let missingFile = QAServerConfiguration.ConfigurationError.missingTLSFile(
                    variable: "QA_TLS_CERTIFICATE",
                    path: settings.certificatePath
                )
                writeStandardError("\(missingFile)")
            } else {
                // `QA_TLS_CERTIFICATE` was never set — `settings.certificatePath`
                // is the built-in default, resolved relative to the current
                // directory. Blaming a variable the operator never touched
                // (as the branch above does, correctly, when they did) would
                // misdirect someone who simply ran this from the wrong
                // directory (Task 20 review round 2, smaller correction 1).
                writeStandardError(
                    "No certificate found at \(settings.certificatePath). QA_TLS_CERTIFICATE is not set, "
                        + "so this is the default path, resolved relative to the current directory — check "
                        + "you are running ironroad-qa from the repository root, or run "
                        + "./tools/scripts/make-qa-certificate.sh."
                )
            }
            exit(QAExitCode.configuration.rawValue)
        }

        let httpClient = QAServerClient.makeHTTPClient(settings: settings)
        let client = QAServerClient(
            settings: settings,
            webhookSecret: webhookSecret,
            readAPIKey: readAPIKey,
            httpClient: httpClient
        )
        return (client, httpClient)
    }

    /// Builds a `QAServerClient` via `makeServerClient`, dispatches to
    /// `ClockCommands`, shuts the `HTTPClient` down, then exits with the
    /// `QAExitCode` the command decided. Never returns.
    private static func runClockCommand(
        _ command: QACommand,
        settings: QAToolSettings,
        environment: [String: String],
        realEnvironment: [String: String]
    ) async -> Never {
        let (client, httpClient) = await makeServerClient(
            settings: settings, environment: environment, realEnvironment: realEnvironment
        )

        let exitCode = await ClockCommands.run(command, client: client)

        do {
            try await httpClient.shutdown()
        } catch {
            // AsyncHTTPClient itself traps if a client is released without
            // an attempted shutdown; a shutdown that runs but does not
            // complete cleanly is reported here but does not override the
            // exit code the command itself already decided — the command's
            // own outcome, not this cleanup step, is what a caller of this
            // CLI needs reflected in the process's exit status.
            writeStandardError("Warning: could not cleanly shut down the HTTP client: \(error)")
        }

        exit(exitCode.rawValue)
    }

    /// Builds a `QAServerClient` via `makeServerClient`, dispatches to
    /// `SendCommands`, shuts the `HTTPClient` down, then exits with the
    /// `QAExitCode` the command decided. Never returns.
    ///
    /// `send` needs the same two credentials `runClockCommand` does —
    /// `HEVY_WEBHOOK_SECRET` for `stashWorkout`/`putExerciseTemplates`/
    /// `fireWebhook`, `READ_API_KEY` for `skills` — and the same TLS
    /// certificate, hence sharing `makeServerClient` rather than
    /// reimplementing the same checks a second time.
    private static func runSendCommand(
        _ command: QACommand,
        settings: QAToolSettings,
        environment: [String: String],
        realEnvironment: [String: String]
    ) async -> Never {
        let (client, httpClient) = await makeServerClient(
            settings: settings, environment: environment, realEnvironment: realEnvironment
        )

        let exitCode = await SendCommands.run(
            command,
            client: client,
            fixturesDirectory: settings.fixturesDirectory,
            ingestPollInterval: settings.ingestPollInterval,
            ingestPollTimeout: settings.ingestPollTimeout
        )

        do {
            try await httpClient.shutdown()
        } catch {
            // Same reasoning as `runClockCommand`'s identical catch: a
            // cleanup failure is reported but never overrides the exit code
            // the command itself already decided.
            writeStandardError("Warning: could not cleanly shut down the HTTP client: \(error)")
        }

        exit(exitCode.rawValue)
    }

    /// Builds a `QAServerClient` via `makeServerClient`, dispatches to
    /// `FightCommands`, shuts the `HTTPClient` down, then exits with the
    /// `QAExitCode` the command decided. Never returns.
    ///
    /// `fight replay` needs the same two credentials `runClockCommand` does
    /// — `HEVY_WEBHOOK_SECRET` authenticates `POST /dev/fights/replay`
    /// exactly as every other `/dev` route requires it — and the same TLS
    /// certificate, hence sharing `makeServerClient` rather than
    /// reimplementing the same checks a second time.
    private static func runProgressionCommand(
        _ command: QACommand, settings: QAToolSettings,
        environment: [String: String], realEnvironment: [String: String]
    ) async -> Never {
        let appWriteAPIKey: String?
        if case .weighIn = command {
            guard let key = requiredCredential(named: "APP_WRITE_API_KEY", from: environment, settings: settings) else {
                exit(QAExitCode.configuration.rawValue)
            }
            appWriteAPIKey = key
        } else { appWriteAPIKey = nil }
        let (client, httpClient) = await makeServerClient(
            settings: settings, environment: environment, realEnvironment: realEnvironment)
        let result = await ProgressionCommands.run(command, client: client,
            fixturesDirectory: settings.fixturesDirectory, appWriteAPIKey: appWriteAPIKey)
        do { try await httpClient.shutdown() }
        catch { writeStandardError("Could not cleanly shut down the QA HTTP client.") }
        exit(result.rawValue)
    }

    private static func runFightCommand(
        _ command: QACommand,
        settings: QAToolSettings,
        environment: [String: String],
        realEnvironment: [String: String]
    ) async -> Never {
        let (client, httpClient) = await makeServerClient(
            settings: settings, environment: environment, realEnvironment: realEnvironment
        )

        let exitCode = await FightCommands.run(command, client: client)

        do {
            try await httpClient.shutdown()
        } catch {
            // Same reasoning as `runClockCommand`'s identical catch: a
            // cleanup failure is reported but never overrides the exit code
            // the command itself already decided.
            writeStandardError("Warning: could not cleanly shut down the HTTP client: \(error)")
        }

        exit(exitCode.rawValue)
    }

    /// Builds a `QAServerClient` and dispatches to `ResetCommand`, shuts the
    /// `HTTPClient` down, then exits with the `QAExitCode` the command
    /// decided. Never returns.
    ///
    /// Deliberately does **not** go through `makeServerClient`: that helper
    /// `exit`s outright when `HEVY_WEBHOOK_SECRET` or `READ_API_KEY` is
    /// missing, but `reset` is the one command whose entire job includes
    /// *creating* those credentials when qa.env does not exist yet — gating
    /// it on their presence would make a freshly installed rig unable to
    /// ever generate its first `qa.env`. The only thing `reset` needs a
    /// client for is `probeHealth()` (`GET /health`), which is unauthenticated
    /// in both production and the QA server, so the two placeholder strings
    /// below are never read for that call, or for any other reason — they
    /// exist only to satisfy `QAServerClient.init`'s signature.
    ///
    /// `ResetCommand.run`'s **authoritative** answer to "is it safe to
    /// delete `qa.sqlite`" no longer comes through this client, or through
    /// any file, at all — it attempts an exclusive hold on the database
    /// itself (`QADatabaseLock`). The client built here is used only for
    /// `probeHealth()`'s best-effort, secondary corroboration (see
    /// `ResetCommand.run`'s own documentation for why a probe can never be
    /// the authority), built against `resetProbeSettings(...)` rather than
    /// `settings` directly purely so that best-effort probe still tries the
    /// address a real server would most plausibly be answering on, without
    /// disturbing `settings` itself — `ResetCommand.run` receives the
    /// original, unmodified `settings` for everything that actually matters
    /// (locating the data directory, `qa.env`, and `qa.sqlite`).
    private static func runResetCommand(
        settings: QAToolSettings,
        environment: [String: String],
        realEnvironment: [String: String]
    ) async -> Never {
        let probeSettings = resetProbeSettings(
            settings: settings, environment: environment, realEnvironment: realEnvironment
        )
        let httpClient = QAServerClient.makeHTTPClient(settings: probeSettings)
        let client = QAServerClient(
            settings: probeSettings,
            webhookSecret: "unused-by-reset-health-probe",
            readAPIKey: "unused-by-reset-health-probe",
            httpClient: httpClient
        )

        let exitCode = await ResetCommand.run(client: client, settings: settings, environment: environment)

        do {
            try await httpClient.shutdown()
        } catch {
            // Same reasoning as `runClockCommand`'s identical catch: a
            // cleanup failure is reported but never overrides the exit code
            // the command itself already decided.
            writeStandardError("Warning: could not cleanly shut down the HTTP client: \(error)")
        }

        exit(exitCode.rawValue)
    }

    /// The `QAToolSettings` `reset`'s own **secondary, best-effort** health
    /// probe should use — built separately from `settings` (which locates
    /// the data directory, `qa.env` and `qa.sqlite`, and must keep
    /// resolving those from the real environment alone) so the two are free
    /// to disagree about `serverURL` without disagreeing about anything
    /// else.
    ///
    /// This function is exactly the mechanism two rounds of review found
    /// could not be made authoritative, however it was refined — see
    /// `QADatabaseLock`'s own documentation for the full account of why
    /// `reset` no longer infers liveness from anything written or
    /// configured at all. It survives only as a corroborating signal, worth
    /// keeping because it is cheap and occasionally catches a server the
    /// database probe's own narrow failure mode could not (an unrelated
    /// permissions problem opening `qa.sqlite`, say, which reads as
    /// `.failed` there and is refused anyway — this probe is genuinely
    /// redundant in that case, not load-bearing) — never because it can be
    /// trusted to prove "not running".
    ///
    /// If the operator has explicitly set `QA_SERVER_URL`, that override is
    /// trusted exactly as every other command trusts it — they clearly mean
    /// to point the whole toolchain somewhere specific. Otherwise, rather
    /// than assume `settings.serverURL`'s built-in default port, this reads
    /// `PORT` from `environment`. That is **not** guaranteed to be the port
    /// the real server actually bound: it is this *process's* merged
    /// environment, and the server is a *different* process that merges the
    /// same `qa.env` into its *own* environment — an inline `PORT` at
    /// server start (`PORT=8445 ironroad-qa-server`) wins there while
    /// `environment` here still reads whatever `qa.env` says, and the two
    /// can genuinely disagree (Task 24 review, round 2 — an earlier version
    /// of this comment claimed they were "the same dictionary", which that
    /// exact reproduction disproved). This is precisely why the probe this
    /// function feeds is no longer the authority; it is best-effort by
    /// construction, not merely in name.
    private static func resetProbeSettings(
        settings: QAToolSettings,
        environment: [String: String],
        realEnvironment: [String: String]
    ) -> QAToolSettings {
        guard !isPresentAndNotBlank(realEnvironment["QA_SERVER_URL"]) else {
            return settings
        }

        let port = environment["PORT"].flatMap(Int.init) ?? QAServerConfiguration.Defaults.default.port
        var probeEnvironment = realEnvironment
        probeEnvironment["QA_SERVER_URL"] = "https://\(QAServerConfiguration.Defaults.default.host):\(port)"
        return QAToolSettings.fromEnvironment(probeEnvironment)
    }

    /// Resolves `HEVY_API_KEY` from the merged environment, dispatches to
    /// `CaptureCommands`, then exits with the `QAExitCode` it decided. Never
    /// returns.
    ///
    /// Unlike `runClockCommand`, this builds no `HTTPClient` and no
    /// `QAServerClient` of its own — see this file's own header comment for
    /// why `capture` is the one exception to that shape.
    ///
    /// `HEVY_API_KEY` never appears in the message below alongside `qa.env`,
    /// unlike `requiredCredential`'s "Add it to `qa.env`, or export it" for
    /// `HEVY_WEBHOOK_SECRET`/`READ_API_KEY`. That is deliberate, not an
    /// oversight: those two credentials sit in `qa.env` by design, but the
    /// whole point of `HEVY_API_KEY` is that it never touches disk at all —
    /// suggesting the operator add it to a file, even a gitignored one,
    /// would counter that. The message instead tells the operator to
    /// `read -rs` it straight into the shell and `export` it for the
    /// session, per the Task 21 brief's own pinned text.
    private static func runCaptureCommand(
        _ command: QACommand,
        settings: QAToolSettings,
        environment: [String: String]
    ) async -> Never {
        guard isPresentAndNotBlank(environment["HEVY_API_KEY"]), let apiKey = environment["HEVY_API_KEY"] else {
            writeStandardError("HEVY_API_KEY is not set. read -rs HEVY_API_KEY && export HEVY_API_KEY")
            exit(QAExitCode.configuration.rawValue)
        }

        let exitCode = await CaptureCommands.run(
            command,
            apiKey: apiKey,
            fixturesDirectory: settings.fixturesDirectory
        )
        exit(exitCode.rawValue)
    }

    /// `environment[key]`, checked for blankness the same way
    /// `QAToolSettings.resolved` and `QAText.isBlank` (both inside
    /// `IronroadQA`) do it — trim, then test for emptiness — restated here
    /// rather than calling `QAText` directly, since that type is internal to
    /// the `IronroadQA` module and this executable target cannot import it.
    ///
    /// Unlike `QAToolSettings.resolved`, the *returned* value is never
    /// trimmed — only used, untrimmed, for the blankness check. This is
    /// deliberate, not a partial port of that rule: `resolved` trims a
    /// plain setting, but the values this function reads are credentials,
    /// and `QAEnvironmentFile`'s own documented policy is that a value is
    /// "taken verbatim — a webhook secret can and does contain a space
    /// (`Bearer <token>`), so trimming or tokenising the remainder would
    /// corrupt it." Trimming the return here would risk exactly that
    /// corruption for the sake of a rule that only ever needed to apply to
    /// the blankness check.
    ///
    /// Prints a message naming both the variable and `qa.env`'s path and
    /// returns `nil` when absent or blank, so the caller can
    /// `exit(.configuration)` without repeating that message itself.
    private static func requiredCredential(
        named key: String,
        from environment: [String: String],
        settings: QAToolSettings
    ) -> String? {
        guard isPresentAndNotBlank(environment[key]) else {
            writeStandardError(
                "\(key) is not set. Add it to \(settings.environmentFile.path), "
                    + "or export it in the real environment."
            )
            return nil
        }
        return environment[key]
    }

    /// Whether `value` is present and non-blank once trimmed — the same
    /// present-but-blank-is-absent rule this rig applies everywhere else
    /// (`QAToolSettings.resolved`, `QAText.isBlank` inside `IronroadQA`),
    /// shared here by `requiredCredential` and the `QA_TLS_CERTIFICATE`
    /// check in `makeServerClient` so the two agree on what "set" means.
    ///
    /// `static`, not `private`: `ResetCommand` needs this exact same rule for
    /// `BODY_MASS_KG` (a present-but-blank value must not be treated as
    /// "set" there either), and a second, private copy of one line is
    /// exactly the kind of duplication this rig's own review history has
    /// flagged repeatedly as free to drift apart silently — see
    /// `ClockCommands.exitCode(for:)`'s identical reasoning for why that
    /// function is `static` rather than `private`.
    static func isPresentAndNotBlank(_ value: String?) -> Bool {
        guard let value else { return false }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
