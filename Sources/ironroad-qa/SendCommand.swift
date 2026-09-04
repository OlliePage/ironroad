import Foundation
import HevyKit
import IronroadCore
import IronroadQA

#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Runs `send <name>... [--repeat N] [--every <duration>]` — the speedrun
/// itself: replay a captured workout `N` times across simulated months,
/// through the real webhook, watching levels actually move.
///
/// Every step below matches the Task 22 brief's own six-step design, plus
/// one precondition a review of this task added ahead of step 1: `--repeat`
/// must be at least the number of names given (exit 64 otherwise), so every
/// fixture named on the command line is actually scheduled at least once —
/// see `SendPlan.PlanError.insufficientRepeatCount`.
///
/// 1. Load every named fixture up front (exit 65 naming the first that is
///    missing); load `exercise-templates.json` (exit 65, naming
///    `capture templates` as the fix, when absent). Check `--every` against
///    every fixture's own captured duration (exit 64 on the first that does
///    not fit).
/// 2. `GET /skills` and print the total level before anything fires.
/// 3. `PUT` the template library once, before the first webhook.
/// 4. For each replay, in the cycling order `SendPlan.schedule` computes:
///    read the QA clock, mint a fresh ID and rewrite the fixture to end at
///    that instant, stash it, fire the webhook, then poll
///    `GET /dev/ingest/<id>` until the ledger reaches a terminal state.
/// 5. Advance the QA clock by `--every`, if any replays remain — never
///    after a failed one.
/// 6. `GET /skills` again, print the total level after, and the standing
///    note that the last replay's own XP is not in that figure yet.
///
/// The actual planning decisions — the cycling order, the interval
/// precondition, and the poll-to-terminal state machine — are none of them
/// made here: they live in `IronroadQA`'s `SendPlan` and `SendIngestPoll`,
/// which are unit-tested, precisely because this executable target carries
/// no automated tests by this rig's own design ("the CLI is a driver, not a
/// thing under test" — `QAClockCommandOutcome`'s own documentation, Task 20
/// review, Important 5). This file's only remaining job is transport,
/// filesystem access and printing: opening fixture files, calling
/// `QAServerClient`, sleeping between polls, and composing the exit code.
///
/// Returns a `QAExitCode` rather than calling `exit` itself, matching every
/// other command body in this executable — `Entrypoint` alone owns the
/// process's exit and the `HTTPClient` shutdown that must happen first.
enum SendCommands {

    /// Every constant this command's own transport loop uses beyond what
    /// `QAToolSettings` already supplies, so nothing here is inlined where
    /// it could later drift.
    struct Constants: Sendable, Equatable {
        /// The ceiling `Task.sleep`'s nanosecond conversion is clamped to,
        /// so a pathological `ingestPollInterval` (non-finite, or simply
        /// enormous) cannot overflow `UInt64` — never reachable through
        /// `QAToolSettings.Defaults`'s own compiled-in value, but this
        /// function accepts the interval as a plain `TimeInterval` from a
        /// caller that could in principle construct a different `Defaults`.
        var maximumSleepNanoseconds: UInt64

        init(maximumSleepNanoseconds: UInt64 = UInt64(600) * 1_000_000_000) {
            self.maximumSleepNanoseconds = maximumSleepNanoseconds
        }

        static let `default` = Constants()
    }

    static func run(
        _ command: QACommand,
        client: QAServerClient,
        fixturesDirectory: URL,
        ingestPollInterval: TimeInterval,
        ingestPollTimeout: TimeInterval,
        constants: Constants = .default
    ) async -> QAExitCode {
        guard case let .send(names, repeatCount, every) = command else {
            // `Entrypoint` only ever calls this for `.send`; anything else
            // is a wiring mistake in this executable, not a state a user's
            // arguments can reach — the same contract `ClockCommands.run`'s
            // and `CaptureCommands.run`'s own `preconditionFailure`s already
            // document.
            preconditionFailure("SendCommands.run was called with a non-send command: \(command)")
        }

        // `send` is the one command in this executable that can run long
        // enough, and print enough lines, for stdout's default buffering to
        // matter — `clock` and `capture` each print one or two lines and
        // exit; a multi-hundred-replay `send` can run for minutes. Under
        // redirection (a log file, a pipe — never a TTY), C's stdio defaults
        // to a ~4 KiB full buffer rather than flushing per line, while
        // `writeStandardError` below writes straight to the unbuffered `fd
        // 2`. A review of this task caught the result live: with the server
        // killed mid-run, a progress line was torn exactly at a 4 KiB
        // boundary, and the unbuffered error line printed by the *next*
        // request landed inside it and before it in the file — a replay that
        // completed strictly before the server died was made to read as
        // having happened after. Worse under SIGINT: the process's default
        // disposition terminates it immediately with no unwind and no
        // flush, so whatever sat in that ~4 KiB buffer — up to a dozen or
        // more completed replays' own progress lines — was lost outright,
        // not merely delayed. Forcing line buffering here makes every
        // `print` below (each of which ends its own line) reach the
        // underlying file descriptor the moment it is written, so stdout and
        // stderr interleave in true chronological order and neither a kill
        // nor a Ctrl-C can erase a line already printed.
        enableLineBufferedStandardOutput()

        // Checked before anything is loaded from disk: every fixture named
        // on the command line must actually be scheduled at least once. A
        // review of this task found `send a b` (repeat defaulting to 1)
        // loading and interval-validating both fixtures, then silently
        // sending only "a" — exit 0, no line printed for "b" at all, the
        // same "looks like it worked and moved nothing" shape property 1
        // exists to prevent, but for a fixture named outright rather than
        // one repeated under the hood. See `SendPlan.PlanError
        // .insufficientRepeatCount`'s own documentation.
        do {
            try SendPlan.validateRepeatCount(names: names, repeatCount: repeatCount)
        } catch let error as SendPlan.PlanError {
            writeStandardError(error.description)
            return .usage
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        // Step 1a: load every named fixture up front, in the order given.
        //
        // Deliberately resolved through `FixtureCodec.fixtureURL(named:in:)`
        // — the same call `CaptureCommands` uses to decide where a fixture
        // is *written* — rather than a bare
        // `fixturesDirectory.appendingPathComponent(name).appendingPathExtension("json")`.
        // That function's own documentation names exactly this command as
        // its reason for stripping a trailing `.json`: "a caller who types
        // the extension out of habit (`send --fixture heavy-legs.json`)
        // still reads back the exact file `capture` wrote." Task 22's own
        // brief flagged that, before this file existed, that affordance had
        // no reachable caller at all — `FixtureStash` (the QA *server*'s
        // stash, keyed on Hevy's own workout IDs) rejects any ID carrying a
        // `.json` extension outright, and nothing else called `fixtureURL`
        // with a name a human might type with the extension attached. This
        // is the deliberate fix: routing `send`'s own positional names
        // through the identical function `capture` uses to name its output
        // makes `send heavy-legs` and `send heavy-legs.json` resolve to the
        // same file, restores the affordance's only caller, and keeps the
        // two commands agreeing on what a fixture name may look like — the
        // exact drift the brief's own Important 4 warned this task to
        // decide about rather than leave to accident. `checkReservedName`
        // is left at its default `true`, so `send exercise-templates` is
        // refused for the same reason `capture --as exercise-templates`
        // already is: that name is reserved for the template library, not a
        // workout.
        var fixturesByName: [String: HevyWorkout] = [:]
        var durations: [(name: String, seconds: TimeInterval)] = []
        for name in names {
            let url: URL
            do {
                url = try FixtureCodec.fixtureURL(named: name, in: fixturesDirectory)
            } catch let error as FixtureCodecError {
                writeStandardError(error.description)
                return .dataError
            } catch {
                writeStandardError("\(error)")
                return .software
            }

            guard FileManager.default.fileExists(atPath: url.path) else {
                writeStandardError(SendOutcomeMessage.missingFixture(name: name, path: url.path))
                return .dataError
            }

            let workout: HevyWorkout
            do {
                let data = try Data(contentsOf: url)
                workout = try FixtureCodec.decodeWorkout(data)
            } catch let error as FixtureCodecError {
                writeStandardError(error.description)
                return .dataError
            } catch {
                writeStandardError("Could not read \(url.path): \(error)")
                return .dataError
            }

            let seconds: TimeInterval
            do {
                seconds = try FixtureReplay.duration(of: workout)
            } catch let error as FixtureReplay.ReplayError {
                writeStandardError(error.description)
                return .dataError
            } catch {
                writeStandardError("\(error)")
                return .software
            }

            fixturesByName[name] = workout
            durations.append((name: name, seconds: seconds))
        }

        // Step 1b: load the exercise-template library.
        let templatesURL = FixtureCodec.exerciseTemplatesURL(in: fixturesDirectory)
        guard FileManager.default.fileExists(atPath: templatesURL.path) else {
            writeStandardError(SendOutcomeMessage.missingExerciseTemplates(path: templatesURL.path))
            return .dataError
        }
        let templates: [HevyExerciseTemplate]
        do {
            let data = try Data(contentsOf: templatesURL)
            templates = try FixtureCodec.decodeExerciseTemplates(data)
        } catch let error as FixtureCodecError {
            writeStandardError(error.description)
            return .dataError
        } catch {
            writeStandardError("Could not read \(templatesURL.path): \(error)")
            return .dataError
        }

        // Step 1c: --every must not be shorter than any named fixture.
        do {
            try SendPlan.validateInterval(every: every, durations: durations)
        } catch let error as SendPlan.PlanError {
            writeStandardError(error.description)
            return .usage
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        // Step 2: the total level before anything fires.
        let before: SkillsPayload
        do {
            before = try await client.skills()
        } catch let error as QAServerClient.ClientError {
            writeStandardError(error.description)
            return ClockCommands.exitCode(for: error)
        } catch {
            writeStandardError("\(error)")
            return .software
        }
        print(SendOutcomeMessage.totalLevelBefore(before.totalLevel))

        // Step 3: the template library is stashed exactly once, before the
        // first webhook — never per replay.
        do {
            _ = try await client.putExerciseTemplates(templates)
        } catch let error as QAServerClient.ClientError {
            writeStandardError(error.description)
            return ClockCommands.exitCode(for: error)
        } catch {
            writeStandardError("\(error)")
            return .software
        }

        // Step 4/5: fire each replay in turn, advancing the clock between
        // them — never after a failed one.
        let schedule = SendPlan.schedule(names: names, repeatCount: repeatCount)
        var completedCount = 0

        for (position, name) in schedule.enumerated() {
            let index = position + 1
            let total = schedule.count

            guard let fixture = fixturesByName[name] else {
                // Unreachable: `schedule` only ever contains entries drawn
                // from `names`, and every entry in `names` was loaded into
                // `fixturesByName` above before `schedule` was computed —
                // this executable's own wiring mistake, not a state a
                // user's arguments can reach.
                preconditionFailure("No fixture was loaded for '\(name)', which SendPlan.schedule returned.")
            }

            let now: Date
            do {
                now = try await client.clock().now
            } catch let error as QAServerClient.ClientError {
                writeStandardError(error.description)
                return ClockCommands.exitCode(for: error)
            } catch {
                writeStandardError("\(error)")
                return .software
            }

            let workoutID = FixtureReplay.mintID()
            let rewritten: HevyWorkout
            do {
                rewritten = try FixtureReplay.rewrite(fixture, endingAt: now, id: workoutID)
            } catch let error as FixtureReplay.ReplayError {
                writeStandardError(error.description)
                return .dataError
            } catch {
                writeStandardError("\(error)")
                return .software
            }

            do {
                try await client.stashWorkout(rewritten)
            } catch let error as QAServerClient.ClientError {
                writeStandardError(error.description)
                return ClockCommands.exitCode(for: error)
            } catch {
                writeStandardError("\(error)")
                return .software
            }

            do {
                try await client.fireWebhook(workoutID: workoutID)
            } catch let error as QAServerClient.ClientError {
                writeStandardError(error.description)
                return ClockCommands.exitCode(for: error)
            } catch {
                writeStandardError("\(error)")
                return .software
            }

            // Poll until the ledger reaches a terminal state. The clock is
            // never advanced until this loop returns `.completed` — that is
            // what stops a `send` run from opening `SQLiteIngestLedger`'s
            // 300-second `staleAfter` window artificially by moving
            // simulated time while this row is still in flight (Task 22
            // brief, Important 2; the actual decision behind this loop is
            // `SendIngestPoll.evaluate`, unit-tested in isolation).
            let pollStart = Date()
            var outcome: SendIngestOutcome = .stillWaiting
            pollLoop: while true {
                let status: QAIngestStatusPayload?
                do {
                    status = try await client.ingestStatus(workoutID: workoutID)
                } catch let error as QAServerClient.ClientError {
                    writeStandardError(error.description)
                    return ClockCommands.exitCode(for: error)
                } catch {
                    writeStandardError("\(error)")
                    return .software
                }

                let elapsed = Date().timeIntervalSince(pollStart)
                outcome = SendIngestPoll.evaluate(status: status, elapsed: elapsed, timeout: ingestPollTimeout)

                switch outcome {
                case .stillWaiting:
                    try? await Task.sleep(nanoseconds: sleepNanoseconds(for: ingestPollInterval, constants: constants))
                    continue pollLoop
                case .completed, .failed, .timedOut:
                    break pollLoop
                }
            }

            switch outcome {
            case .completed(let completedAt):
                completedCount += 1
                print(
                    SendOutcomeMessage.replayCompleted(
                        index: index, total: total, name: name, workoutID: workoutID, completedAt: completedAt
                    )
                )
            case .failed(let error):
                writeStandardError(
                    SendOutcomeMessage.replayFailed(
                        index: index, total: total, name: name, workoutID: workoutID, error: error
                    )
                )
                return .software
            case .timedOut:
                writeStandardError(
                    SendOutcomeMessage.replayTimedOut(
                        index: index, total: total, name: name, workoutID: workoutID, timeout: ingestPollTimeout
                    )
                )
                return .software
            case .stillWaiting:
                // Unreachable: `pollLoop` only exits via `break pollLoop`,
                // which never happens for `.stillWaiting` — that case
                // always `continue`s instead. This executable's own wiring
                // mistake, not a state the loop above can actually produce.
                preconditionFailure("The poll loop exited while still waiting, which it must never do.")
            }

            // Step 5: advance the clock only when replays remain, and only
            // once the replay just fired has reached a terminal state.
            if index < total {
                let moved: QAClockPayload
                do {
                    moved = try await client.advanceClock(by: every)
                } catch let error as QAServerClient.ClientError {
                    writeStandardError(error.description)
                    return ClockCommands.exitCode(for: error)
                } catch {
                    writeStandardError("\(error)")
                    return .software
                }
                print(SendOutcomeMessage.clockAdvanced(by: every, to: moved.now))
            }
        }

        // Step 6: the total level after, and the standing note that the
        // last replay's own XP is not reflected in it yet.
        let after: SkillsPayload
        do {
            after = try await client.skills()
        } catch let error as QAServerClient.ClientError {
            writeStandardError(error.description)
            return ClockCommands.exitCode(for: error)
        } catch {
            writeStandardError("\(error)")
            return .software
        }
        print(SendOutcomeMessage.totalLevelAfter(after.totalLevel))
        if let note = SendOutcomeMessage.pendingEnergyOutcomeNote(replaysCompleted: completedCount) {
            print(note)
        }

        return .ok
    }

    /// `seconds` converted to nanoseconds for `Task.sleep`, clamped to
    /// `constants.maximumSleepNanoseconds` for a non-finite or pathologically
    /// large interval, and floored at zero for a non-positive one — `Task.sleep`
    /// itself accepts `0` (it still yields), so there is no need to special-case
    /// it further.
    private static func sleepNanoseconds(for seconds: TimeInterval, constants: Constants) -> UInt64 {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        let nanoseconds = seconds * 1_000_000_000
        guard nanoseconds.isFinite, nanoseconds < Double(constants.maximumSleepNanoseconds) else {
            return constants.maximumSleepNanoseconds
        }
        return UInt64(nanoseconds)
    }

    // `QAServerClient.ClientError` → `QAExitCode` mapping used to be
    // restated here in full, including a second copy of
    // `ClockCommands.exitCode(forClockOutcome:)`'s switch over
    // `QAClockCommandOutcome` — a review of this task caught it as exactly
    // the kind of drift risk this rig's own lessons warn about: a
    // script-facing contract (`partialEffectDoNotRepeat` vs
    // `noEffectSafeToRetry`) duplicated byte-for-byte across two files
    // neither of which this rig's own test suite exercises. The blocker this
    // file's own comment gave for not calling `ClockCommands.exitCode(for:)`
    // directly — that the function was `private` — was itself the thing to
    // fix, not a reason to duplicate: `ClockCommands.swift` is already a
    // file this executable target's own commands share understanding of
    // (`send` reaches two of the three clock routes, never `POST
    // /dev/clock/set`, through the same `QAClockCommandOutcome` cases, via
    // `QAServerClient.clock()` and `advanceClock(by:)`), so the meaning a
    // 502 or 503 carries must stay identical for both callers regardless of
    // which file states it.
    // `ClockCommands.exitCode(for:)` and `exitCode(forClockOutcome:)` are
    // now `static` rather than `private` for exactly that reason, and this
    // file calls them directly — see every `ClockCommands.exitCode(for:
    // error)` call site above.

    private static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data("\(message)\n".utf8))
    }
}
